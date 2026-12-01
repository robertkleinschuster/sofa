// SFYTEngine (Sessions) - a video opened as a session of the engine (or from the media store), the
// focus preload, and the session's fire-and-forget calls (close, start point, the player's state,
// diagnostics). Split from SFYTEngine.m (lifecycle, the page, the call channel) by responsibility.
#import "SFModel.h"
#import "SFYTEngine+Private.h"
#import "SFYTBreaker.h"
#import "SFJSON.h"
#import "SFRest.h"

// open: ~10 ms from the cache, 2-4 s with a player request, longer on the first (BotGuard)
static const NSTimeInterval kOpenTimeout = 60;
static const NSTimeInterval kCallTimeout = 30;   // as SFYTEngine.m's
// focus preloads: at most this many player requests per window
static const NSUInteger kPreloadBudget = 8;
static const NSTimeInterval kPreloadWindow = 600;

@implementation SFYTEngine (Sessions)

// JSON null -> key absent: the player code treats every value as a string/number
static id Clean(id v) {
    if ([v isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary *d = [NSMutableDictionary new];
        [(NSDictionary *)v enumerateKeysAndObjectsUsingBlock:^(id k, id o, BOOL *stop) { if (o != [NSNull null]) d[k] = Clean(o); }];
        return d;
    }
    if ([v isKindOfClass:[NSArray class]]) {
        NSMutableArray *a = [NSMutableArray new];
        for (id o in v) if (o != [NSNull null]) [a addObject:Clean(o)];
        return a;
    }
    return v;
}

- (void)open:(NSString *)vid background:(BOOL)bg stored:(BOOL)stored done:(void (^)(NSDictionary *, NSError *))done {
    if (stored && [self openStored:vid done:done]) return;   // complete on disk: Sofa serves it alone
    // prefetch off: mpv's own reads (at the resume position) drive what SABR pulls
    // critical heat (SFRest level 3, the last step): new videos at most 720p - less to decode
    [self open:vid request:@{@"v": vid ?: @"", @"bg": @(bg), @"maxHeight": @([SFRest thermalLevel] >= 3 ? 720 : 1080), @"lang": @"de", @"prefetch": @NO} done:done];
}

- (void)open:(NSString *)vid request:(NSDictionary *)req done:(void (^)(NSDictionary *, NSError *))done {
    if (!vid.length) { done(nil, SFError(@"Video nicht abspielbar.")); return; }
    NSDate *t0 = [NSDate date];
    [self call:@"open" args:@[req] timeout:kOpenTimeout done:^(id v, NSError *e) {
        NSDictionary *j = dict(v);
        BOOL playable = str(j[@"video"]) || str(j[@"hls"]);
        if (e || j[@"error"] || !playable) {
            NSMutableDictionary *info = [(e ? e.userInfo : j) mutableCopy] ?: [NSMutableDictionary new];
            NSString *msg = str(info[@"error"]) ?: e.localizedDescription ?: @"no video";
            SFLog(@"yt-engine: open %@ failed: %@%@", vid, msg, [info[@"bot"] boolValue] ? @" (bot check)" : @"");
            if ([info[@"bot"] boolValue]) [[SFYTBreaker shared] noteBlockedUntil:[info[@"blocked_until"] doubleValue]];
            info[NSLocalizedDescriptionKey] = msg;
            done(nil, [NSError errorWithDomain:@"SFYTEngine" code:1 userInfo:Clean(info)]);
            return;
        }
        if (j[@"hls"]) SFLog(@"yt-engine: opened %@ -> %@ HLS %@p%@ in %.1fs%@", vid, [j[@"live"] boolValue] ? @"live" : @"post-live",
                             j[@"height"], j[@"fps"], -[t0 timeIntervalSinceNow], [j[@"cached"] boolValue] ? @" (cached)" : @"");
        else SFLog(@"yt-engine: opened %@ -> %@p%@ %@/%@ audio %@ in %.1fs%@", vid, j[@"height"], j[@"fps"], j[@"vcodec"], j[@"acodec"],
                   str(j[@"alang"]) ?: @"?", -[t0 timeIntervalSinceNow], [j[@"cached"] boolValue] ? @" (cached)" : @"");
        // a client's formats (Sofa im Browser, the apps): the session's tracks are buffer of the item,
        // not its format - the manifest (what a download or an offline play means) stays the TV's
        if (req[@"vcodecs"]) [self noteSession:str(j[@"sid"]) video:str(j[@"id"]) stored:NO tracks:dict(j[@"tracks"])];
        else [self noteOpened:j];
        done(Clean(j), nil);
    }];
}

- (void)prepare:(NSString *)vid done:(void (^)(NSDictionary *, NSError *))done {
    [self open:vid request:@{@"v":vid ?: @"", @"bg":@YES, @"isolated":@YES, @"prefetch":@NO, @"maxHeight":@1080, @"lang":@"de"} done:done];
}

- (BOOL)preloadOnFocus:(NSString *)vid {
    if (!vid.length || !self.available || [SFYTBreaker shared].blockedUntil || [SFRest backgroundDeferred]) return NO;   // warm: none
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;
    while (_preloads.count && now - [_preloads[0] doubleValue] > kPreloadWindow) [_preloads removeObjectAtIndex:0];
    if (_preloads.count >= kPreloadBudget) return NO;
    [_preloads addObject:@(now)];
    // the engine caches the player response: the click then opens without a player request
    [self open:vid background:YES stored:YES done:^(NSDictionary *r, NSError *e) {}];   // (stored: no request)
    return YES;
}

- (void)closeSession:(NSString *)sid {
    if (!sid.length || _state != SFYTEngineReady) return;
    [self request:@"close" args:@[sid] timeout:kCallTimeout done:^(id v, NSError *e) {}];
}

- (void)session:(NSString *)sid startsAt:(NSTimeInterval)seconds {
    if (!sid.length || _state != SFYTEngineReady) return;
    [self request:@"startsAt" args:@[sid, @(MAX(0, seconds) * 1000)] timeout:kCallTimeout done:^(id v, NSError *e) {}];
}

- (void)report:(NSString *)sid state:(NSDictionary *)state {
    if (!sid.length || _state != SFYTEngineReady) return;
    [self request:@"report" args:@[sid, state] timeout:kCallTimeout done:^(id v, NSError *e) {}];
}

- (void)sessionStatus:(NSString *)sid done:(void (^)(NSDictionary *))done {
    if (!sid.length || _state != SFYTEngineReady) { done(nil); return; }
    // a hanging engine must not hold up the player's decision
    [self request:@"status" args:@[sid] timeout:3 done:^(id v, NSError *e) { SFMain(^{ done(dict(v)); }); }];
}

@end
