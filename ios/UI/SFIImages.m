#import "SFIImages.h"
#import "SFIConnection.h"

@implementation SFIImages {
    NSURLSession *_session;
    NSCache *_memory;
}

+ (instancetype)shared {
    static SFIImages *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [self new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        NSURLSessionConfiguration *c = [NSURLSessionConfiguration defaultSessionConfiguration];
        // the picture URLs are signed and stable (persistent-images): cache them on disk
        c.URLCache = [[NSURLCache alloc] initWithMemoryCapacity:8 << 20 diskCapacity:200 << 20 directoryURL:
                      [[NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject URLByAppendingPathComponent:@"images"]];
        c.requestCachePolicy = NSURLRequestReturnCacheDataElseLoad;
        c.HTTPMaximumConnectionsPerHost = 6;
        _session = [NSURLSession sessionWithConfiguration:c];
        _memory = [NSCache new];
        _memory.totalCostLimit = 60 << 20;
    }
    return self;
}

- (id)load:(NSString *)path size:(CGSize)points done:(void (^)(UIImage *))done {
    SFIAPI *api = SFIConnection.shared.api;
    if (!path.length || !api) { done(nil); return nil; }
    CGFloat scale = UIScreen.mainScreen.scale;
    CGSize px = CGSizeMake(ceil(points.width * scale), ceil(points.height * scale));
    NSString *key = [NSString stringWithFormat:@"%@@%.0fx%.0f", path, px.width, px.height];
    UIImage *hit = [_memory objectForKey:key];
    if (hit) { done(hit); return nil; }
    NSURL *url = [api urlForPath:path];
    NSURLSessionDataTask *t = [_session dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
        UIImage *img = data && !error ? [self decode:data size:px scale:scale] : nil;
        if (img) [self->_memory setObject:img forKey:key cost:(NSUInteger)(px.width * px.height * 4)];
        dispatch_async(dispatch_get_main_queue(), ^{ done(img); });
    }];
    [t resume];
    return t;
}

- (void)cancel:(id)token {
    if ([token isKindOfClass:NSURLSessionTask.class]) [(NSURLSessionTask *)token cancel];
}

// decoded at the size it is shown (aspect fill), so scrolling never decodes on the main thread
- (UIImage *)decode:(NSData *)data size:(CGSize)px scale:(CGFloat)scale {
    UIImage *src = [UIImage imageWithData:data];
    if (!src || px.width < 1 || px.height < 1) return src;
    CGSize s = src.size;
    CGFloat f = MAX(px.width / s.width, px.height / s.height);
    CGSize draw = CGSizeMake(s.width * f, s.height * f);
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.scale = 1;
    fmt.opaque = YES;
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:px format:fmt];
    UIImage *out = [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [src drawInRect:CGRectMake((px.width - draw.width) / 2, (px.height - draw.height) / 2, draw.width, draw.height)];
    }];
    return [UIImage imageWithCGImage:out.CGImage scale:scale orientation:UIImageOrientationUp];
}

@end
