#import "SFIOffline.h"
#import "SFIConnection.h"
#import "SFIFormats.h"

NSNotificationName const SFIOfflineChanged = @"SFIOfflineChanged";
static NSString *const kSession = @"sofa.offline";
static const NSTimeInterval kTVCheckEvery = 15;   // while the TV loads its copy (app in front)

@interface SFIOfflineVideo ()
@property (nonatomic, readwrite) SFIOfflineState state;
@property (nonatomic, readwrite) double progress;
@property (nonatomic, readwrite, nullable) NSString *failure;
@property (nonatomic, copy, nullable) NSString *path;     // the download, relative to the home directory
@property (nonatomic, copy, nullable) NSString *stream;   // the stream being fetched (closed when done)
@property (nonatomic, copy, nullable) NSString *host;     // the Sofa it comes from: only that one is asked
@property (nonatomic, readwrite) NSString *key;
@property (nonatomic, readwrite) SFIItem *item;
@end

@implementation SFIOfflineVideo
- (AVURLAsset *)asset {
    return _state == SFIOfflineDone && _path ? [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:_path]] options:nil] : nil;
}
- (long long)bytes {
    if (!_path) return 0;
    NSString *root = [NSHomeDirectory() stringByAppendingPathComponent:_path];
    long long n = 0;
    NSDirectoryEnumerator *e = [NSFileManager.defaultManager enumeratorAtPath:root];
    while ([e nextObject]) n += [e.fileAttributes[NSFileSize] longLongValue];
    return n;
}
@end

@interface SFIOffline () <AVAssetDownloadDelegate>
@end

@implementation SFIOffline {
    NSMutableArray *_videos;
    AVAssetDownloadURLSession *_session;
    void (^_backgroundDone)(void);
    NSTimer *_tvCheck;
}

+ (instancetype)shared {
    static SFIOffline *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [self new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _videos = [NSMutableArray array];
        [self load];
        NSURLSessionConfiguration *c = [NSURLSessionConfiguration backgroundSessionConfigurationWithIdentifier:kSession];
        c.sessionSendsLaunchEvents = YES;
        _session = [AVAssetDownloadURLSession sessionWithConfiguration:c assetDownloadDelegate:self delegateQueue:NSOperationQueue.mainQueue];
        // downloads the system kept going while the app was gone report to the delegate; one the list
        // says is loading but the system no longer has (the app was removed from the switcher) failed -
        // a tap retries it
        __weak SFIOffline *me = self;
        [_session getAllTasksWithCompletionHandler:^(NSArray *tasks) {
            NSMutableSet *running = [NSMutableSet set];
            for (NSURLSessionTask *t in tasks) if (t.taskDescription) [running addObject:t.taskDescription];
            dispatch_async(dispatch_get_main_queue(), ^{
                SFIOffline *s = me;
                for (SFIOfflineVideo *v in s.videos.copy)
                    if (v.state == SFIOfflineLoading && ![running containsObject:v.key]) [s fail:v why:@"Der Download ist abgebrochen – zum Wiederholen tippen."];
            });
        }];
    }
    return self;
}

- (NSArray *)videos { return _videos; }

- (SFIOfflineVideo *)videoFor:(SFIItem *)item {
    for (SFIOfflineVideo *v in _videos) if ([v.key isEqualToString:item.itemID]) return v;
    return nil;
}

- (SFIOfflineVideo *)videoForKey:(NSString *)key {
    for (SFIOfflineVideo *v in _videos) if ([v.key isEqualToString:key]) return v;
    return nil;
}

// --- the list on disk ---

- (NSString *)file {
    NSString *dir = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"Sofa"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return [dir stringByAppendingPathComponent:@"offline.json"];
}

- (void)load {
    NSData *d = [NSData dataWithContentsOfFile:self.file];
    for (NSDictionary *r in SFIArr(d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil)) {
        SFIItem *item = [SFIItem itemWithJSON:r[@"item"]];
        if (!item || !SFIStr(r[@"key"])) continue;
        SFIOfflineVideo *v = [SFIOfflineVideo new];
        v.key = r[@"key"]; v.item = item; v.state = (SFIOfflineState)SFINum(r[@"state"]).integerValue;
        v.failure = SFIStr(r[@"failure"]); v.path = SFIStr(r[@"path"]); v.stream = SFIStr(r[@"stream"]);
        v.host = SFIStr(r[@"host"]) ?: SFIConnection.shared.host;   // kept before hosts were: the one Sofa used then
        [_videos addObject:v];
    }
}

- (void)save {
    NSMutableArray *out = [NSMutableArray array];
    for (SFIOfflineVideo *v in _videos) {
        NSMutableDictionary *r = [@{@"key": v.key, @"item": v.item.json, @"state": @(v.state)} mutableCopy];
        if (v.failure) r[@"failure"] = v.failure;
        if (v.path) r[@"path"] = v.path;
        if (v.stream) r[@"stream"] = v.stream;
        if (v.host) r[@"host"] = v.host;
        [out addObject:r];
    }
    [[NSJSONSerialization dataWithJSONObject:out options:0 error:nil] writeToFile:self.file options:NSDataWritingAtomic error:nil];
    [NSNotificationCenter.defaultCenter postNotificationName:SFIOfflineChanged object:self];
}

// --- adding: the TV's copy first, then this device's ---

- (void)add:(SFIItem *)item {
    if (!item.itemID || !item.stored) return;
    SFIOfflineVideo *v = [self videoFor:item];
    if (v && v.state != SFIOfflineFailed) return;
    if (!v) {
        v = [SFIOfflineVideo new];
        v.key = item.itemID;
        [_videos insertObject:v atIndex:0];
    }
    v.item = item;
    v.host = SFIConnection.shared.host;
    v.failure = nil;
    v.progress = 0;
    v.state = SFIOfflineOnTV;
    [self save];
    [self checkTV:v];
}

// the client of the Sofa a video comes from - while the app uses that one (another Mac answers for other
// items); nil: it waits until the app is back on it
- (SFIAPI *)apiFor:(SFIOfflineVideo *)v {
    SFIConnection *c = SFIConnection.shared;
    return c.usable && [c.host isEqualToString:v.host] ? c.api : nil;
}

// asks the TV for its copy (POST /mark, download:true when it has none) and starts this device's when there
- (void)checkTV:(SFIOfflineVideo *)v {
    SFIAPI *api = [self apiFor:v];
    if (!api) return;
    __weak SFIOffline *me = self;
    [api post:@"state" body:@{@"item": v.item.stored} done:^(NSDictionary *json, NSError *error) {
        SFIOffline *s = me;
        SFIItem *now = [SFIItem itemWithJSON:json[@"item"]];
        if (!s || v.state != SFIOfflineOnTV || error || !now) return;   // an error: the next check asks again
        NSString *state = now.dl.state;
        if ([state isEqualToString:@"done"]) { [s fetch:v]; return; }
        if ([state isEqualToString:@"failed"]) { [s fail:v why:now.dl.failure ?: @"Der Fernseher konnte das Video nicht laden."]; return; }
        if (!state || [state isEqualToString:@"none"])
            [api post:@"state" body:@{@"item": v.item.stored, @"download": @YES} done:^(id j, NSError *e) {
                if (e) [s fail:v why:[SFIAPI messageOf:e]];
            }];
        [s scheduleTVCheck];
    }];
}

- (void)scheduleTVCheck {
    if (_tvCheck) return;
    __weak SFIOffline *me = self;
    _tvCheck = [NSTimer scheduledTimerWithTimeInterval:kTVCheckEvery repeats:NO block:^(NSTimer *t) {
        SFIOffline *s = me;
        if (!s) return;
        s->_tvCheck = nil;
        [s resume];
    }];
}

- (void)resume {
    if (!SFIConnection.shared.usable) return;
    for (SFIOfflineVideo *v in _videos) if (v.state == SFIOfflineOnTV) [self checkTV:v];
}

// this device's copy: the stream of the TV's copy, fetched whole
- (void)fetch:(SFIOfflineVideo *)v {
    SFIAPI *api = [self apiFor:v];
    if (!api) return;
    v.state = SFIOfflineLoading;
    [self save];
    __weak SFIOffline *me = self;
    [api post:@"play" body:@{@"item": v.item.stored, @"formats": SFIFormats.preferred} done:^(id json, NSError *error) {
        SFIOffline *s = me;
        SFIStream *stream = error ? nil : [SFIStream streamWithJSON:json];
        if (!s) return;
        if (!stream) { [s fail:v why:error ? [SFIAPI messageOf:error] : @"Sofa hat keinen Stream geschickt."]; return; }
        if (stream.live) { [s fail:v why:@"Live-Sender lassen sich nicht herunterladen."]; return; }
        v.stream = stream.streamID;
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[api urlForPath:stream.url] options:nil];
        AVAssetDownloadConfiguration *conf = [AVAssetDownloadConfiguration downloadConfigurationWithAsset:asset title:v.item.title ?: stream.title];
        AVAssetDownloadTask *task = [s->_session assetDownloadTaskWithConfiguration:conf];
        task.taskDescription = v.key;
        [task resume];
        [s save];
    }];
}

- (void)fail:(SFIOfflineVideo *)v why:(NSString *)why {
    v.state = SFIOfflineFailed;
    v.failure = why;
    [self closeStream:v];
    [self save];
}

- (void)closeStream:(SFIOfflineVideo *)v {
    SFIAPI *api = [self apiFor:v];
    if (!v.stream || !api) return;   // another Sofa in use: its stream ends there by itself (paused streams expire)
    [api post:[@"stream/" stringByAppendingString:v.stream] body:@{@"state": @"closed"} done:^(id j, NSError *e) {}];
    v.stream = nil;
}

- (void)remove:(SFIOfflineVideo *)v {
    [_session getAllTasksWithCompletionHandler:^(NSArray *tasks) {
        for (NSURLSessionTask *t in tasks) if ([t.taskDescription isEqualToString:v.key]) [t cancel];
    }];
    if (v.path) [NSFileManager.defaultManager removeItemAtPath:[NSHomeDirectory() stringByAppendingPathComponent:v.path] error:nil];
    [self closeStream:v];
    [_videos removeObject:v];
    [self save];
}

// --- AVAssetDownloadDelegate ---

- (void)URLSession:(NSURLSession *)session assetDownloadTask:(AVAssetDownloadTask *)task didLoadTimeRange:(CMTimeRange)range
    totalTimeRangesLoaded:(NSArray<NSValue *> *)loaded timeRangeExpectedToLoad:(CMTimeRange)expected {
    SFIOfflineVideo *v = [self videoForKey:task.taskDescription];
    double total = CMTimeGetSeconds(expected.duration), have = 0;
    for (NSValue *r in loaded) have += CMTimeGetSeconds(r.CMTimeRangeValue.duration);
    if (!v || total <= 0) return;
    v.progress = MIN(1, have / total);
    [NSNotificationCenter.defaultCenter postNotificationName:SFIOfflineChanged object:self];
}

- (void)URLSession:(NSURLSession *)session assetDownloadTask:(AVAssetDownloadTask *)task didFinishDownloadingToURL:(NSURL *)location {
    SFIOfflineVideo *v = [self videoForKey:task.taskDescription];
    NSString *home = NSHomeDirectory();
    if (v && [location.path hasPrefix:home]) v.path = [location.path substringFromIndex:home.length + 1];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    SFIOfflineVideo *v = [self videoForKey:task.taskDescription];
    if (!v) return;   // removed (its task cancelled)
    if (error || !v.path) { [self fail:v why:error.localizedDescription ?: @"Der Download ist abgebrochen."]; return; }
    v.state = SFIOfflineDone;
    v.progress = 1;
    [self closeStream:v];
    [self save];
}

- (void)handleBackgroundEvents:(NSString *)identifier done:(void (^)(void))done {
    if ([identifier isEqualToString:kSession]) _backgroundDone = [done copy]; else done();
}

- (void)URLSessionDidFinishEventsForBackgroundURLSession:(NSURLSession *)session {
    void (^d)(void) = _backgroundDone;
    _backgroundDone = nil;
    if (d) d();
}

@end
