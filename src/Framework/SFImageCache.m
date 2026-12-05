// SFImageCache - pictures for the image layers: decoded at the size shown (memory, NSCache), the
// downloaded bytes on disk (SFImageDiskLRU, 150 MB), one fetch per picture however many ask.
#import "SFImageCache.h"
#import "SFNet.h"
#import <ImageIO/ImageIO.h>
#import <CommonCrypto/CommonDigest.h>
#import "SFCurl.h"
#import "SFRuntime.h"
#import "SFUserAgent.h"
#import "SFWebP.h"
#import "SFHostFetch.h"
#import "SFImageDiskLRU.h"
#pragma mark - Image cache

static const long long kDiskCacheMaxBytes = 150LL * 1024 * 1024;
BOOL SFImageDiskWritesPaused = NO;

@implementation SFImageCache {
    NSCache *_mem;
    NSMutableSet *_missing;   // remote sources the server answered 404/410 for (this session): no refetch
    NSOperationQueue *_decode;
    NSOperationQueue *_net;
    NSOperationQueue *_routed;   // hosts with a source's own client (SFHostFetch): their waits never hold up _net
    NSOperationQueue *_disk;     // the disk copies: a picture fetched before never waits behind downloads
    NSString *_diskDir;
    SFImageDiskLRU *_lru;        // which disk copies were used last (no atime on this Mac)
    NSURLSession *_session;
    NSMutableDictionary *_pending;
}

+ (instancetype)shared {
    static SFImageCache *s; static dispatch_once_t o;
    dispatch_once(&o, ^{ s = [SFImageCache new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _mem = [NSCache new];
        _missing = [NSMutableSet new];
        _mem.totalCostLimit = 350 * 1024 * 1024;  // decoded pixels
        _decode = [NSOperationQueue new];
        _decode.maxConcurrentOperationCount = 3;
        _net = [NSOperationQueue new];
        _net.maxConcurrentOperationCount = 6;
        _routed = [NSOperationQueue new];
        _routed.maxConcurrentOperationCount = 6;
        _disk = [NSOperationQueue new];
        _disk.maxConcurrentOperationCount = 2;   // one spinning disk: more readers only seek more
        _diskDir = [SFCacheDir() stringByAppendingPathComponent:@"img"];
        [[NSFileManager defaultManager] createDirectoryAtPath:_diskDir withIntermediateDirectories:YES attributes:nil error:nil];
        _lru = [[SFImageDiskLRU alloc] initWithDirectory:_diskDir maxBytes:kDiskCacheMaxBytes];
        NSURLSessionConfiguration *c = [NSURLSessionConfiguration defaultSessionConfiguration];
        c.HTTPMaximumConnectionsPerHost = 4;
        c.timeoutIntervalForRequest = 20;
        c.URLCache = nil;
        _session = [NSURLSession sessionWithConfiguration:c delegate:SFTrustAllSessionDelegate() delegateQueue:nil];
        _pending = [NSMutableDictionary new];
        [self trimDiskAfter:60];
    }
    return self;
}

- (void)trim { [_mem removeAllObjects]; }

// The pictures on disk had no limit (332 MB, 5149 files after two weeks, 2026-11-17): at most
// 150 MB, the least recently used go first (SFImageDiskLRU - Sofa counts the uses itself, the disk
// keeps no access times). Shortly after launch, then daily, at background priority.
- (void)trimDiskAfter:(NSTimeInterval)delay {
    __weak SFImageCache *ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0), ^{
        SFImageCache *me = ws;
        [me trimDiskNow];
        [me trimDiskAfter:86400];
    });
}

- (void)trimDiskNow { [_lru trimAt:0]; }

// a picture in the log: host and file, without query (signatures, sizes)
static NSString *SFImageLogName(NSString *src) {
    NSURL *u = [NSURL URLWithString:src];
    return u.host ? [u.host stringByAppendingString:u.path ?: @""] : src.lastPathComponent;
}

static NSString *hashString(NSString *s) {
    unsigned char d[CC_SHA1_DIGEST_LENGTH];
    NSData *data = [s dataUsingEncoding:NSUTF8StringEncoding];
    CC_SHA1(data.bytes, (CC_LONG)data.length, d);
    NSMutableString *o = [NSMutableString string];
    for (int i = 0; i < CC_SHA1_DIGEST_LENGTH; i++) [o appendFormat:@"%02x", d[i]];
    return o;
}

// SVG (e.g. conference logos): ImageIO cannot do SVG on 10.9 -> rasterize once to a PNG via
// rsvg-convert (librsvg, MacPorts, native); the PNG then replaces the cache entry.
static BOOL looksLikeSVG(NSData *d) {
    if (d.length < 5) return NO;
    NSString *head = [[NSString alloc] initWithData:[d subdataWithRange:NSMakeRange(0, MIN(d.length, (NSUInteger)1024))] encoding:NSUTF8StringEncoding];
    if (!head) head = [[NSString alloc] initWithData:[d subdataWithRange:NSMakeRange(0, MIN(d.length, (NSUInteger)1024))] encoding:NSISOLatin1StringEncoding];
    return [head rangeOfString:@"<svg" options:NSCaseInsensitiveSearch].location != NSNotFound;
}
static NSData *rasterizeSVG(NSData *svg) {
    NSString *tool = SFTool(@"rsvg-convert");
    if (![[NSFileManager defaultManager] isExecutableFileAtPath:tool]) return nil;
    NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
    NSString *in = [tmp stringByAppendingPathExtension:@"svg"], *out = [tmp stringByAppendingPathExtension:@"png"];
    if (![svg writeToFile:in atomically:NO]) return nil;
    NSData *png = nil;   // keep the aspect ratio, 1024 px wide
    if (SFRunProcess(tool, @[@"-a", @"-w", @"1024", @"-f", @"png", @"-o", out, in], 20, NO, NULL) == 0) png = [NSData dataWithContentsOfFile:out];
    [[NSFileManager defaultManager] removeItemAtPath:in error:nil];
    [[NSFileManager defaultManager] removeItemAtPath:out error:nil];
    if (!png.length) SFLog(@"image: SVG not rasterized");
    return png.length ? png : nil;
}

static CGImageRef decodeThumb(CGImageSourceRef src, CGFloat px) CF_RETURNS_RETAINED;
static CGImageRef decodeThumb(CGImageSourceRef src, CGFloat px) {
    if (!src) return NULL;
    NSDictionary *o = @{(id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                        (id)kCGImageSourceThumbnailMaxPixelSize: @(MAX(16, px)),
                        (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
                        (id)kCGImageSourceShouldCacheImmediately: @YES};
    return CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)o);
}

// How long one picture fetch may hold a fetch slot (tests shorten it)
static NSTimeInterval SFImageFetchLimit(void) {
    static NSTimeInterval t; static dispatch_once_t o;
    dispatch_once(&o, ^{ t = SFDevSeconds(@"SOFA_IMAGE_FETCH_LIMIT", 30); });
    return t;
}

- (void)imageForSource:(NSString *)src maxPixel:(CGFloat)px blurred:(BOOL)blur
            completion:(void (^)(CGImageRef))done {
    if (!src.length) { done(NULL); return; }
    @synchronized (_missing) { if ([_missing containsObject:src]) { done(NULL); return; } }
    if (blur) px = 64;  // decode tiny, the GPU scales up smoothly = cheap blur
    px = ceil(px / 64) * 64;
    NSString *key = [NSString stringWithFormat:@"%@|%.0f", src, px];
    id hit = [_mem objectForKey:key];
    if (hit) { done((__bridge CGImageRef)hit); return; }

    @synchronized (_pending) {
        NSMutableArray *w = _pending[key];
        if (w) { [w addObject:[done copy]]; return; }
        _pending[key] = [NSMutableArray arrayWithObject:[done copy]];
    }
    void (^finish)(CGImageRef) = ^(CGImageRef img) {
        if (img) {
            size_t cost = CGImageGetBytesPerRow(img) * CGImageGetHeight(img);
            [self->_mem setObject:(__bridge id)img forKey:key cost:cost];
        }
        CGImageRef keep = img ? CGImageRetain(img) : NULL;
        dispatch_async(dispatch_get_main_queue(), ^{
            NSArray *ws;
            @synchronized (self->_pending) { ws = self->_pending[key]; [self->_pending removeObjectForKey:key]; }
            for (void (^cb)(CGImageRef) in ws) cb(keep);
            if (keep) CGImageRelease(keep);
        });
    };

    BOOL remote = [src hasPrefix:@"http://"] || [src hasPrefix:@"https://"];
    if (!remote) {
        [_decode addOperationWithBlock:^{
            CGImageSourceRef s = NULL;
            if ([src.pathExtension.lowercaseString isEqualToString:@"svg"]) {
                NSData *png = rasterizeSVG([NSData dataWithContentsOfFile:src]);
                s = png ? CGImageSourceCreateWithData((__bridge CFDataRef)png, NULL) : NULL;
            } else {
                NSData *d = [NSData dataWithContentsOfFile:src options:NSDataReadingMappedIfSafe error:nil];
                if (SFIsWebP(d)) { CGImageRef w = SFDecodeWebP(d, px); finish(w); if (w) CGImageRelease(w); return; }
                s = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:src], NULL);
            }
            CGImageRef img = decodeThumb(s, px);
            if (s) CFRelease(s);
            finish(img);
            if (img) CGImageRelease(img);
        }];
        return;
    }
    NSString *disk = [_diskDir stringByAppendingPathComponent:hashString(src)];
    void (^decodeData)(NSData *) = ^(NSData *raw) {
        [self->_decode addOperationWithBlock:^{
            NSData *data = raw;
            if (looksLikeSVG(data)) {   // rasterize once, the PNG replaces the cache entry
                data = rasterizeSVG(data);
                if (data && !SFImageDiskWritesPaused && [data writeToFile:disk atomically:YES]) [self->_lru noteUse:disk.lastPathComponent];
            }
            if (SFIsWebP(data)) { CGImageRef w = SFDecodeWebP(data, px); finish(w); if (w) CGImageRelease(w); return; }
            CGImageSourceRef s = data ? CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL) : NULL;
            CGImageRef img = decodeThumb(s, px);
            if (s) CFRelease(s);
            finish(img);
            if (img) CGImageRelease(img);
        }];
    };
    NSURL *url = [NSURL URLWithString:src];
    SFHostFetcher own = url ? SFHostFetcherFor(url) : nil;
    void (^stored)(NSData *, NSInteger) = ^(NSData *data, NSInteger st) {
        if (data.length && st < 400) { if (!SFImageDiskWritesPaused && [data writeToFile:disk atomically:YES]) [self->_lru noteUse:disk.lastPathComponent]; decodeData(data); return; }
        BOOL first;
        @synchronized (self->_missing) { first = ![self->_missing containsObject:src]; if (st == 404 || st == 410) [self->_missing addObject:src]; }
        // which pictures fail and why (tiles without a picture, 2026-11-25) - a remembered 404 once
        if (first) SFLog(@"images: %@ -> %@%@", SFImageLogName(src), st ? @(st) : @"no answer", data && !data.length ? @" (empty)" : @"");
        finish(NULL);
    };
    // The disk copy first, on its own queue: it used to be read inside the download slots, so a
    // picture on disk waited behind up to six downloads of tiles scrolled past - it came late and
    // faded in where it could have been at once (2026-12-05). Only a miss is downloaded.
    [_disk addOperationWithBlock:^{
        NSData *cached = [NSData dataWithContentsOfFile:disk];
        if (cached.length) { [self->_lru noteUse:disk.lastPathComponent]; decodeData(cached); return; }
        if (own) [self fetchRouted:url with:own stored:stored finish:finish];
        else [self fetch:src url:url stored:stored finish:finish];
    }];
}

// From the source's own client, never natively (SFHostFetch.h).
- (void)fetchRouted:(NSURL *)url with:(SFHostFetcher)own stored:(void (^)(NSData *, NSInteger))stored finish:(void (^)(CGImageRef))finish {
    [_routed addOperationWithBlock:^{
        dispatch_semaphore_t sem = dispatch_semaphore_create(0);
        own(url, ^(NSData *data, NSInteger st) { stored(data, st); dispatch_semaphore_signal(sem); });   // promises an answer (its calls time out)
        // bounded like _net below: a fetcher that broke its promise must not hold one of the
        // six slots for the session; the waiters get no picture, a late answer still fills the cache
        if (dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(SFImageFetchLimit() * NSEC_PER_SEC)))) {
            SFLog(@"images: %@ gave no answer in %.0f s", url.host, SFImageFetchLimit());
            finish(NULL);
        }
    }];
}

// Natively: NSURLSession, or curl for a host whose TLS needs the bridge.
- (void)fetch:(NSString *)src url:(NSURL *)url stored:(void (^)(NSData *, NSInteger))stored finish:(void (^)(CGImageRef))finish {
    [_net addOperationWithBlock:^{
        if (!url) { finish(NULL); return; }
        if (SFHostNeedsCurl(url.host)) {   // TLS bridge (e.g. ORF images)
            NSInteger st = 0;
            stored(SFCurlFetch(src, @"GET", nil, nil, &st, NULL), st);
            return;
        }
        dispatch_semaphore_t sem = dispatch_semaphore_create(0);
        NSMutableURLRequest *rq = [NSMutableURLRequest requestWithURL:url];
        [rq setValue:SFNativeUserAgent() forHTTPHeaderField:@"User-Agent"];
        [[self->_session dataTaskWithRequest:rq completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
            NSInteger code = [(NSHTTPURLResponse *)r statusCode];
            if (SFIsTLSError(e)) SFMarkHostNeedsCurl(url.host);   // next attempt via curl
            stored(data, data ? code : 0);
            dispatch_semaphore_signal(sem);
        }] resume];
        dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(SFImageFetchLimit() * NSEC_PER_SEC)));
    }];
}
@end
