#import "SFLounge.h"
#import "SFLoungeRetry.h"
#import "SFYTEngine.h"
#import "SFStore.h"
#import "SFModel.h"
#import "SFPlayerScreen.h"
#import "SFVolume.h"
#import "SFLoungeMessages.h"
#import "SFLoungeForm.h"
#import "SFYouTubeApp.h"

NSString *const SFLoungeRemotesDidChangeNotification = @"SFLoungeRemotesDidChangeNotification";
static NSString *const kAPI = @"https://www.youtube.com/api/lounge";
static NSString *const kScreenName = @"Sofa";   // keep ASCII (double escaping with special characters)

@interface SFLounge ()
- (void)feed:(NSData *)d;
@end

@implementation SFLounge {
    dispatch_queue_t _q;            // session state + sending (serial)
    NSString *_screenID, *_screenSecret, *_deviceID, *_token;
    NSString *_sid, *_gsid;
    NSInteger _aid, _rid, _ofs;
    NSMutableData *_frameBuf;
    NSMutableDictionary *_remotes;  // id -> name
    BOOL _running;
    NSUInteger _loopGen;
    NSDate *_lastAlive;
    NSString *_refusal;             // the last refusal's text (SFLoungeScreenGone); on _q
    NSDate *_screenRenewed;
    NSString *_cpn;
    NSTimer *_tick;
    SFPlaybackState _lastState;
    NSString *_lastVideo;
}

+ (instancetype)shared {
    static SFLounge *s; static dispatch_once_t o;
    dispatch_once(&o, ^{ s = [SFLounge new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _q = dispatch_queue_create("sofa.lounge", DISPATCH_QUEUE_SERIAL);
        _remotes = [NSMutableDictionary new];
        _aid = -1;
        _lastState = SFPlaybackIdle;
        _cpn = [self newCPN];
    }
    return self;
}

- (NSString *)newCPN {
    static const char cs[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
    char b[17]; for (int i = 0; i < 16; i++) b[i] = cs[arc4random_uniform(64)]; b[16] = 0;
    return @(b);
}

- (NSArray *)remoteNames { @synchronized (_remotes) { return [_remotes.allValues sortedArrayUsingSelector:@selector(compare:)]; } }
- (BOOL)online { return _sid != nil; }

#pragma mark Identity / token

- (NSString *)key:(NSString *)k { return [@"lounge." stringByAppendingString:k]; }

// One request, made by the YouTube engine's page like youtube.com/tv makes it (SFYTEngine
// loungeRequest) - the lounge is part of YouTube's one client. Blocking: on _q, never main.
- (NSData *)http:(NSString *)method url:(NSString *)url body:(NSString *)body status:(NSInteger *)st {
    __block NSData *data = nil;
    __block NSInteger status = 0;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [[SFYTEngine shared] loungeRequest:method url:url body:body done:^(NSData *d, NSInteger code) {
        data = d; status = code;
        dispatch_semaphore_signal(sem);
    }];
    dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);   // the engine call times out on its own
    if (!status) SFLog(@"lounge: %@ %@ -> no answer", method, ((NSString *)[url componentsSeparatedByString:@"?"][0]).lastPathComponent);
    *st = status;
    return data;
}

- (BOOL)ensureIdentity {   // on _q
    SFStore *st = [SFStore shared];
    _deviceID = [st setting:[self key:@"deviceId"]];
    if (!_deviceID) { _deviceID = [[[NSUUID UUID] UUIDString] lowercaseString]; [st setSetting:_deviceID forKey:[self key:@"deviceId"]]; }
    _screenID = [st setting:[self key:@"screenId"]];
    _screenSecret = [st setting:[self key:@"screenSecret"]];
    // empty = "all phones disconnected", or one from before the secret (SFLoungeForm.h) -> a new screen
    if (!_screenID.length || !_screenSecret.length) {
        NSInteger code = 0;
        NSData *d = [self http:@"GET" url:[kAPI stringByAppendingString:@"/pairing/generate_screen_id?enable_screen_id_secret_generation=true"] body:nil status:&code];
        NSString *secret = nil, *sid = code == 200 ? SFLoungeScreenFrom(d, &secret) : nil;
        if (!sid) { SFLog(@"lounge: no screen identity (%ld)", (long)code); return NO; }
        _screenID = sid; _screenSecret = secret;
        [st setSetting:sid forKey:[self key:@"screenId"]];
        [st setSetting:secret forKey:[self key:@"screenSecret"]];
        [st setSetting:@"" forKey:[self key:@"token"]];   // a token is the old screen's
    }
    _token = [st setting:[self key:@"token"]];
    double refreshAt = [[st setting:[self key:@"tokenRefresh"]] doubleValue];
    if (!_token.length || [[NSDate date] timeIntervalSince1970] > refreshAt) return [self refreshToken];
    return YES;
}

- (BOOL)refreshToken {     // on _q
    NSInteger code = 0;
    NSData *d = [self http:@"POST" url:[kAPI stringByAppendingString:@"/pairing/get_lounge_token_batch"]
                      body:formBody(@[@[@"screen_ids", _screenID]]) status:&code];
    NSDictionary *j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
    NSDictionary *scr = [j isKindOfClass:[NSDictionary class]] ? [j[@"screens"] firstObject] : nil;
    NSString *tok = [scr isKindOfClass:[NSDictionary class]] ? scr[@"loungeToken"] : nil;
    if (code != 200 || ![tok isKindOfClass:[NSString class]]) { SFLog(@"lounge: token fetch failed (%ld)", (long)code); return NO; }
    _token = tok;
    double refreshMs = [scr[@"refreshIntervalInMillis"] doubleValue] ?: 1123200000.0;
    [[SFStore shared] setSetting:tok forKey:[self key:@"token"]];
    [[SFStore shared] setSetting:[NSString stringWithFormat:@"%.0f", [[NSDate date] timeIntervalSince1970] + refreshMs / 1000.0] forKey:[self key:@"tokenRefresh"]];
    SFLog(@"lounge: new lounge token");
    return YES;
}

// A new screenId when YouTube no longer knows this one (SFLoungeScreenGone) - at most once an hour.
// On _q; NO when not now or the new one could not be had.
- (BOOL)renewScreen {
    if (_screenRenewed && -[_screenRenewed timeIntervalSinceNow] < SFLoungeScreenRenewMin) return NO;
    _screenRenewed = [NSDate date];
    [self clearScreen];
    SFLog(@"lounge: YouTube no longer knows this screen - a new screenId (phones pair again)");
    return [self ensureIdentity];
}

// This screen's identity gone (on _q): its phones too - the next ensureIdentity makes a new one
- (void)clearScreen {
    for (NSString *k in @[@"screenId", @"screenSecret", @"token", @"tokenRefresh"]) [[SFStore shared] setSetting:@"" forKey:[self key:k]];
    _screenID = nil; _screenSecret = nil; _token = nil; _sid = nil; _refusal = nil;
    @synchronized (_remotes) { [_remotes removeAllObjects]; }
    SFMain(^{
        [[NSNotificationCenter defaultCenter] postNotificationName:SFLoungeRemotesDidChangeNotification object:self];
        [[NSNotificationCenter defaultCenter] postNotificationName:@"SFLibraryDidChange" object:nil];   // relabel the phone tile (YouTube -> Mehr)
    });
}

- (void)fetchPairingCode:(void (^)(NSString *, NSError *))done {
    dispatch_async(_q, ^{
        NSString *code = nil;
        NSInteger st = 0;
        for (int attempt = 0; attempt < 2 && !code; attempt++) {
            BOOL gone = attempt == 1 && SFLoungeScreenGone(st, self->_refusal);
            if (attempt == 1 && !SFLoungeRetryWithNewToken(st) && !gone) break;   // SFLoungeRetry.h
            if (gone) { if (![self renewScreen]) break; }
            else if (attempt == 1 || !self->_token || !self->_screenID) { if (![self ensureIdentity] || (attempt == 1 && ![self refreshToken])) break; }
            NSString *body = formBody([@[@[@"access_type", @"permanent"], @[@"app", @"sofa"], @[@"lounge_token", self->_token],
                                         @[@"screen_id", self->_screenID], @[@"screen_name", kScreenName], @[@"device_id", self->_deviceID]]
                                       arrayByAddingObjectsFromArray:SFLoungeSecretParams(self->_screenSecret)]);
            NSData *d = [self http:@"POST" url:[kAPI stringByAppendingString:@"/pairing/get_pairing_code?ctx=pair"] body:body status:&st];
            NSString *s = [[[NSString alloc] initWithData:d ?: [NSData data] encoding:NSUTF8StringEncoding] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (st == 200 && s.length == 12) code = s;
            else SFLog(@"lounge: pairing code refused (%ld): %@", (long)st, self->_refusal = SFLoungeRefusalText(d));
        }
        SFMain(^{ done(code, code ? nil : SFError(@"Kein Code verfügbar – YouTube nicht erreichbar.")); });
    });
}

#pragma mark Bind channel

- (NSString *)commonParams {
    return formBody(@[@[@"device", @"LOUNGE_SCREEN"], @[@"id", _deviceID], @[@"name", kScreenName], @[@"app", @"sofa"],
                      @[@"theme", @"cl"], @[@"capabilities", @"dsp,mic,dpa,ntb"], @[@"mdxVersion", @"2"],
                      @[@"loungeIdToken", _token ?: @""], @[@"VER", @"8"], @[@"v", @"2"], @[@"t", @"1"],
                      SFLoungeSecretParams(_screenSecret)[0], SFLoungeSecretParams(_screenSecret)[1]]);
}

- (NSString *)deviceInfo {
    return @"{\"brand\":\"Apple\",\"model\":\"iMac\",\"year\":0,\"os\":\"Mac OS X\",\"osVersion\":\"10.9.5\",\"chipset\":\"\",\"clientName\":\"TVHTML5\",\"dialAdditionalDataSupportLevel\":\"unsupported\",\"mdxDialServerType\":\"MDX_DIAL_SERVER_TYPE_UNKNOWN\"}";
}

// New session (on _q). Returns: HTTP status
- (NSInteger)openSession {
    _sid = nil; _gsid = nil; _aid = -1; _ofs = 0;
    _rid = 10000 + arc4random_uniform(80000);
    NSString *url = [NSString stringWithFormat:@"%@/bc/bind?%@&RID=%ld&CVER=1&%@&zx=%@", kAPI, [self commonParams], (long)_rid++,
                     formBody(@[@[@"deviceInfo", [self deviceInfo]]]), zx()];
    NSInteger st = 0;
    NSData *d = [self http:@"POST" url:url body:@"count=0" status:&st];
    if (st != 200 || !d) {
        _refusal = SFLoungeRefusalText(d);
        if (st) SFLog(@"lounge: bind refused (%ld): %@", (long)st, _refusal);
        return st ?: -1;
    }
    _frameBuf = [NSMutableData new];
    [self feed:d];
    if (!_sid) return -2;
    SFLog(@"lounge: session open");
    return 200;
}

- (BOOL)paused { return [[[SFStore shared] setting:[self key:@"paused"]] isEqualToString:@"1"]; }
- (void)setPaused:(BOOL)p {
    if (p == self.paused) return;
    [[SFStore shared] setSetting:p ? @"1" : @"0" forKey:[self key:@"paused"]];
    SFLog(@"lounge: connection %@", p ? @"paused" : @"resumed");
    if (p) { [self stop]; [self dropSession]; }
    else [self start];
    [[NSNotificationCenter defaultCenter] postNotificationName:SFLoungeRemotesDidChangeNotification object:self];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"SFLibraryDidChange" object:nil];   // relabel the phone tile (YouTube -> Mehr)
}
- (BOOL)sharesAllPlayback { return [[[SFStore shared] setting:[self key:@"shareAll"]] isEqualToString:@"1"]; }
- (void)setSharesAllPlayback:(BOOL)s {
    [[SFStore shared] setSetting:s ? @"1" : @"0" forKey:[self key:@"shareAll"]];
    _lastVideo = nil;
    [self greet];   // bring the phone up to date right away (possibly "nothing playing")
}

// Drop the session locally (pairing/screenId stays)
- (void)dropSession {
    dispatch_sync(_q, ^{ self->_sid = nil; });
    @synchronized (_remotes) { [_remotes removeAllObjects]; }
}

- (void)forgetAllPhones {
    BOOL wasPaused = self.paused;
    [self stop];
    dispatch_sync(_q, ^{ [self clearScreen]; });
    SFLog(@"lounge: all phones disconnected (new screenId)");
    if (!wasPaused) [self start];
}

- (void)start {
    if (_running || self.paused) return;
    _running = YES;
    _loopGen++;
    [[NSNotificationCenter defaultCenter] removeObserver:self name:SFPlayerStateNotification object:nil];   // resume: not twice
    [[NSNotificationCenter defaultCenter] removeObserver:self name:SFPlayerSubtitlesNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(playerChanged:) name:SFPlayerStateNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(subtitlesChanged:) name:SFPlayerSubtitlesNotification object:nil];
    // report the running position regularly (phone progress bar)
    [_tick invalidate];
    _tick = [NSTimer scheduledTimerWithTimeInterval:10 target:self selector:@selector(periodic) userInfo:nil repeats:YES];
    [NSThread detachNewThreadSelector:@selector(runLoop) toTarget:self withObject:nil];
}

- (void)stop {
    if (!_running) return;
    _running = NO;
    _loopGen++;
    [_tick invalidate]; _tick = nil;
    [[NSNotificationCenter defaultCenter] removeObserver:self name:SFPlayerStateNotification object:nil];
    [[NSNotificationCenter defaultCenter] removeObserver:self name:SFPlayerSubtitlesNotification object:nil];
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    dispatch_async(_q, ^{ if (self->_sid) [self sendNow:@[@[@"loungeScreenDisconnected", @{}]]]; dispatch_semaphore_signal(sem); });
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)));   // best effort
}

- (void)runLoop {
    @autoreleasepool { [[NSThread currentThread] setName:@"sofa.lounge.poll"]; }
    double backoff = 1;
    NSUInteger gen = _loopGen;   // pause/resume starts a new loop; the old one ends here
    while (_running && gen == _loopGen) {
        @autoreleasepool {
            __block BOOL ok = NO;
            __block NSInteger st = 0;
            dispatch_sync(_q, ^{
                if (!self->_sid) {
                    if (![self ensureIdentity]) return;
                    st = [self openSession];
                    if (st == 401 || st == 410) { [self refreshToken]; st = [self openSession]; }
                    if (SFLoungeScreenGone(st, self->_refusal) && [self renewScreen]) st = [self openSession];
                    if (st == 200) dispatch_async(dispatch_get_main_queue(), ^{ [self greet]; });
                }
                ok = self->_sid != nil;
            });
            if (!ok) {
                SFLog(@"lounge: offline (%ld), retry in %.0fs", (long)st, backoff);
                [NSThread sleepForTimeInterval:backoff];
                backoff = MIN(backoff * 2, 120);
                continue;
            }
            NSInteger code = [self longPoll];
            if (gen != _loopGen) break;                              // paused/restarted meanwhile: the old loop ends silently
            if (code == 200) { backoff = 1; continue; }            // normal end after ~5 min
            __block BOOL reset = NO;
            dispatch_sync(_q, ^{
                if (code == 400 || code == 404) reset = YES;                         // Unknown SID
                else if (code == 401 || code == 410) { [self refreshToken]; reset = YES; }
                else if (-[self->_lastAlive timeIntervalSinceNow] > 40) reset = YES;  // idle limit ~45-60 s
                if (reset) { self->_sid = nil; SFLog(@"lounge: session reset (%ld)", (long)code); }
            });
            if (!reset) { [NSThread sleepForTimeInterval:backoff]; backoff = MIN(backoff * 2, 8); }
        }
    }
}

// The bind channel's long poll through the engine page: its bytes are fed as they come; returns
// the status of a poll that ended normally (200 after ~5 min), -1 when it was cut off. Own thread.
- (NSInteger)longPoll {
    __block NSString *url = nil;
    dispatch_sync(_q, ^{
        url = [NSString stringWithFormat:@"%@/bc/bind?%@&RID=rpc&SID=%@&gsessionid=%@&CI=0&AID=%ld&TYPE=xmlhttp&zx=%@",
               kAPI, [self commonParams], self->_sid, formEncode(self->_gsid), (long)self->_aid, zx()];
        self->_frameBuf = [NSMutableData new];
    });
    __block NSInteger code = 0;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    __weak SFLounge *ws = self;
    [[SFYTEngine shared] loungePoll:url data:^(NSData *chunk) {
        SFLounge *s = ws;
        if (s) dispatch_async(s->_q, ^{ [s feed:chunk]; });
    } done:^(NSInteger st) {
        code = st;
        dispatch_semaphore_signal(sem);
    }];
    dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);   // the poll ends on its own (SFYTEngine+Lounge)
    dispatch_sync(_q, ^{});   // its last bytes are fed before the next poll's AID is read
    return code ?: -1;
}

// frame: "<len>\n<json>" (len incl. the trailing \n); on _q
- (void)feed:(NSData *)d {
    _lastAlive = [NSDate date];
    [_frameBuf appendData:d];
    while (_frameBuf.length) {
        const char *b = _frameBuf.bytes;
        const char *nl = memchr(b, '\n', _frameBuf.length);
        if (!nl) return;
        NSUInteger hl = nl - b;
        NSInteger len = [[[NSString alloc] initWithBytes:b length:hl encoding:NSASCIIStringEncoding] integerValue];
        if (len <= 0) { [_frameBuf replaceBytesInRange:NSMakeRange(0, hl + 1) withBytes:NULL length:0]; continue; }
        if (_frameBuf.length < hl + 1 + len) return;
        NSData *js = [_frameBuf subdataWithRange:NSMakeRange(hl + 1, len)];
        [_frameBuf replaceBytesInRange:NSMakeRange(0, hl + 1 + len) withBytes:NULL length:0];
        NSArray *arr = [NSJSONSerialization JSONObjectWithData:js options:0 error:nil];
        if (![arr isKindOfClass:[NSArray class]]) continue;
        for (NSArray *entry in arr) {
            if (![entry isKindOfClass:[NSArray class]] || entry.count < 2) continue;
            NSInteger idx = [entry[0] integerValue];
            if (idx <= _aid) continue;     // already seen
            _aid = idx;
            NSArray *msg = entry[1];
            if (![msg isKindOfClass:[NSArray class]] || !msg.count) continue;
            NSString *name = msg[0];
            if ([name isEqualToString:@"c"]) { _sid = msg.count > 1 ? msg[1] : nil; continue; }
            if ([name isEqualToString:@"S"]) { _gsid = msg.count > 1 ? msg[1] : nil; continue; }
            if ([name isEqualToString:@"noop"]) continue;
            NSDictionary *args = msg.count > 1 && [msg[1] isKindOfClass:[NSDictionary class]] ? msg[1] : @{};
            dispatch_async(dispatch_get_main_queue(), ^{ [self handle:name args:args]; });
        }
    }
}

#pragma mark Sending

// on _q: one POST with all messages, ofs strictly sequential
- (void)sendNow:(NSArray *)msgs {
    if (!_sid || !msgs.count) return;
    NSMutableArray *pairs = [NSMutableArray arrayWithObjects:@[@"count", [@(msgs.count) stringValue]], @[@"ofs", [@(_ofs) stringValue]], nil];
    for (NSUInteger i = 0; i < msgs.count; i++) {
        NSArray *m = msgs[i];
        [pairs addObject:@[[NSString stringWithFormat:@"req%lu__sc", (unsigned long)i], m[0]]];
        [(NSDictionary *)m[1] enumerateKeysAndObjectsUsingBlock:^(id k, id v, BOOL *stop) {
            [pairs addObject:@[[NSString stringWithFormat:@"req%lu_%@", (unsigned long)i, k], [v description]]];
        }];
    }
    NSString *url = [NSString stringWithFormat:@"%@/bc/bind?%@&SID=%@&gsessionid=%@&RID=%ld&AID=%ld&zx=%@",
                     kAPI, [self commonParams], _sid, formEncode(_gsid), (long)_rid++, (long)_aid, zx()];
    NSInteger st = 0;
    [self http:@"POST" url:url body:formBody(pairs) status:&st];
    if (st == 200) _ofs += msgs.count;
    else SFLog(@"lounge: send %@ -> %ld", msgs.firstObject[0], (long)st);
}

- (void)send:(NSArray *)msgs { dispatch_async(_q, ^{ [self sendNow:msgs]; }); }

#pragma mark State -> phone

- (SFPlayerScreen *)player {
    id p = self.playerProvider ? self.playerProvider() : nil;
    return [p isKindOfClass:[SFPlayerScreen class]] ? p : nil;
}

- (NSString *)videoIDOf:(SFPlayerScreen *)p {
    // privacy: share playback started on the Sofa only when explicitly allowed
    if (!p.remoteListID && !self.sharesAllPlayback) return nil;
    NSString *v = p.item.externalID;
    return [p.item.source isEqualToString:@"youtube"] && v.length == 11 ? v : nil;
}

// the messages themselves: SFLoungeMessages (pure); here: what is shared (videoIDOf:) and this screen's cpn
- (NSDictionary *)stateArgs:(SFPlayerScreen *)p { return [SFLoungeMessages stateOf:p video:[self videoIDOf:p] cpn:_cpn]; }
- (NSDictionary *)nowPlayingArgs:(SFPlayerScreen *)p { return [SFLoungeMessages nowPlayingOf:p video:[self videoIDOf:p] cpn:_cpn]; }
- (NSArray *)subtitlesMessage:(SFPlayerScreen *)p state:(NSDictionary *)st { return [SFLoungeMessages subtitles:st video:[self videoIDOf:p]]; }

- (void)subtitlesChanged:(NSNotification *)n {
    SFPlayerScreen *p = n.object;
    if (![self videoIDOf:p]) return;   // non-YouTube / not shared: nothing to report
    NSArray *m = [self subtitlesMessage:p state:n.userInfo];
    SFLog(@"lounge: -> onSubtitlesTrackChanged %@", m[1][@"vss_id"] ?: @"off");
    [self send:@[m]];
}

- (void)greet { SFPlayerScreen *p = [self player]; [self send:[SFLoungeMessages fullStateOf:p video:[self videoIDOf:p] cpn:_cpn]]; }

- (void)playerChanged:(NSNotification *)n {
    SFPlayerScreen *p = n.object;
    BOOL closed = [n.userInfo[@"closed"] boolValue];
    if (closed) {
        if (_lastVideo) { _lastVideo = nil; _lastState = SFPlaybackIdle; [self send:@[@[@"nowPlaying", @{}], @[@"onStateChange", [self stateArgs:nil]]]]; }
        return;
    }
    NSString *vid = [self videoIDOf:p];
    SFPlaybackState s = p.playbackState;
    if (!vid && !_lastVideo) return;   // non-YouTube playback: nothing to report
    if (!(vid == _lastVideo || [vid isEqualToString:_lastVideo])) {
        _lastVideo = vid; _lastState = s; _cpn = [self newCPN];
        SFYTRemoteFillAhead(p);   // the queue's next entry, now that this one plays
        [self send:@[@[@"nowPlaying", [self nowPlayingArgs:p]], @[@"onStateChange", [self stateArgs:p]],
                     @[@"onHasPreviousNextChanged", @{@"hasPrevious": p.hasPrevious ? @"true" : @"false", @"hasNext": p.hasNext ? @"true" : @"false"}],
                     [self subtitlesMessage:p state:p.subtitleState]]];   // new video: the old one's subtitles no longer apply
        return;
    }
    if (s != _lastState) {
        _lastState = s;
        if (vid) [self send:@[@[@"onStateChange", [self stateArgs:p]]]];
    }
}

- (void)periodic {
    SFPlayerScreen *p = [self player];
    @synchronized (_remotes) { if (!_remotes.count) return; }
    if (p && [self videoIDOf:p] && p.playbackState == SFPlaybackPlaying) [self send:@[@[@"onStateChange", [self stateArgs:p]]]];
}

#pragma mark Commands from the phone (main thread)

- (void)updateRemotesFromStatus:(NSDictionary *)args {
    NSArray *devs = [NSJSONSerialization JSONObjectWithData:[args[@"devices"] ?: @"[]" dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if (![devs isKindOfClass:[NSArray class]]) return;
    NSMutableDictionary *now = [NSMutableDictionary new];
    for (NSDictionary *d in devs) {
        if (![d isKindOfClass:[NSDictionary class]] || ![d[@"type"] isEqualToString:@"REMOTE_CONTROL"]) continue;
        now[d[@"id"] ?: @"?"] = d[@"name"] ?: @"Handy";
    }
    BOOL newOne = NO;
    @synchronized (_remotes) {
        for (NSString *k in now) if (!_remotes[k]) newOne = YES;
        [_remotes setDictionary:now];
    }
    if (newOne) [self greet];
    [[NSNotificationCenter defaultCenter] postNotificationName:SFLoungeRemotesDidChangeNotification object:self];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"SFLibraryDidChange" object:nil];   // relabel the phone tile (YouTube -> Mehr)
}

- (void)handle:(NSString *)cmd args:(NSDictionary *)args {
    if (self.paused) return;   // paused: accept nothing more (not even via a still open old connection)
    if (![cmd isEqualToString:@"getNowPlaying"]) SFLog(@"lounge: <- %@", cmd);
    SFPlayerScreen *p = [self player];
    if ([cmd isEqualToString:@"loungeStatus"]) { [self updateRemotesFromStatus:args]; return; }
    if ([cmd isEqualToString:@"remoteConnected"]) {
        @synchronized (_remotes) { _remotes[args[@"id"] ?: @"?"] = args[@"name"] ?: @"Handy"; }
        [self greet];
        [[NSNotificationCenter defaultCenter] postNotificationName:SFLoungeRemotesDidChangeNotification object:self];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"SFLibraryDidChange" object:nil];   // relabel the phone tile (YouTube -> Mehr)
    } else if ([cmd isEqualToString:@"remoteDisconnected"]) {
        @synchronized (_remotes) { [_remotes removeObjectForKey:args[@"id"] ?: @"?"]; }
        [[NSNotificationCenter defaultCenter] postNotificationName:SFLoungeRemotesDidChangeNotification object:self];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"SFLibraryDidChange" object:nil];   // relabel the phone tile (YouTube -> Mehr)
    } else if ([cmd isEqualToString:@"getNowPlaying"]) {
        [self send:@[@[@"nowPlaying", [self nowPlayingArgs:p]]]];
        return;
    } else if ([cmd isEqualToString:@"getVolume"]) {
        [self send:@[[SFLoungeMessages volume]]];
        return;
    } else if ([cmd isEqualToString:@"setVolume"]) {
        if (!SFDevMode) {
            if (args[@"volume"]) [SFVolume setVolume:[args[@"volume"] floatValue] / 100.0f];
            else if (args[@"delta"]) [SFVolume setVolume:MAX(0, MIN(1, [SFVolume volume] + [args[@"delta"] floatValue] / 100.0f))];
            if (args[@"muted"]) [SFVolume setMuted:[args[@"muted"] isEqualToString:@"true"]];
        }
        [self send:@[[SFLoungeMessages volume]]];
        return;
    } else if ([cmd isEqualToString:@"getSubtitlesTrack"]) {
        [self send:@[[self subtitlesMessage:p state:p.subtitleState]]];
        return;
    } else if ([cmd isEqualToString:@"setAutoplayMode"]) {
        [self send:@[@[@"onAutoplayModeChanged", @{@"autoplayMode": @"UNSUPPORTED"}]]];
        return;
    } else if ([cmd isEqualToString:@"setPlaylist"] || [cmd isEqualToString:@"setVideo"]) {
        // report "loading" right away, otherwise the phone shows nothing for a long time
        NSString *vid = args[@"videoId"];
        if (vid) [self send:@[@[@"nowPlaying", @{@"videoId": vid, @"state": @"3", @"currentTime": args[@"currentTime"] ?: @"0", @"duration": @"0",
                                                 @"currentIndex": args[@"currentIndex"] ?: @"0", @"listId": args[@"listId"] ?: @"", @"cpn": _cpn,
                                                 @"loadedTime": @"0", @"seekableStartTime": @"0", @"seekableEndTime": @"0"}],
                              @[@"onStateChange", @{@"state": @"3", @"currentTime": args[@"currentTime"] ?: @"0", @"duration": @"0", @"cpn": _cpn,
                                                    @"loadedTime": @"0", @"seekableStartTime": @"0", @"seekableEndTime": @"0"}]]];
    }
    if (self.commandHandler) self.commandHandler(cmd, args);
}
@end
