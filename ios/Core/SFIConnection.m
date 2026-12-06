#import "SFIConnection.h"
#import "SFIHello.h"
#import "SFIBackoff.h"
#import "SFIModel.h"   // SFIDict, SFIStr, SFINum

NSNotificationName const SFIConnectionChanged = @"SFIConnectionChanged";

static NSString *const kHostKey = @"sofa.host";
// where /discover answers: the standard port (Sofa's own node), then 7443 (a Sofa at the Mac's address)
static const NSInteger kDiscoverPorts[] = {80, 7443};
static NSString *const kNotTailnet = @"Diese Adresse ist kein Sofa in deinem Tailnet – Sofa-Adressen enden auf „.ts.net“.";

static NSError *Failure(NSString *text) {
    return [NSError errorWithDomain:SFIErrorDomain code:0 userInfo:@{NSLocalizedDescriptionKey: text}];
}

static BOOL IsName(NSString *s) {
    NSCharacterSet *name = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz0123456789.-"];
    return s.length && [s rangeOfCharacterFromSet:name.invertedSet].location == NSNotFound;
}

static BOOL IsPort(NSString *s) {
    NSCharacterSet *digits = [NSCharacterSet characterSetWithCharactersInString:@"0123456789"];
    return s.length && s.length <= 5 && [s rangeOfCharacterFromSet:digits.invertedSet].location == NSNotFound && s.integerValue > 0 && s.integerValue < 65536;
}

BOOL SFITailnetHost(NSString *host) {
    NSArray *parts = [host componentsSeparatedByString:@":"];
    if (parts.count != 2 || !IsName(parts[0]) || !IsPort(parts[1])) return NO;
    NSString *name = parts[0];
    // at least one label before ".ts.net", none empty
    return [name hasSuffix:@".ts.net"] && name.length > @".ts.net".length && ![name hasPrefix:@"."] && [name rangeOfString:@".."].location == NSNotFound;
}

NSString *SFIShortName(NSString *host) {
    return [[host componentsSeparatedByString:@":"].firstObject componentsSeparatedByString:@"."].firstObject ?: host;
}

@implementation SFIConnectLink

+ (instancetype)linkFromURL:(NSURL *)url {
    if (![url.scheme.lowercaseString isEqualToString:@"sofa"] || ![url.host.lowercaseString isEqualToString:@"connect"]) return nil;
    NSDictionary *q = SFIQueryParse(url.query ?: @"");
    NSString *host = [q[@"host"] lowercaseString], *port = q[@"port"];
    SFIConnectLink *l = [self new];
    NSString *full = host && port ? [NSString stringWithFormat:@"%@:%@", host, port] : nil;
    if (SFITailnetHost(full)) l->_host = full;
    else l->_problem = IsName(host) && IsPort(port) ? kNotTailnet : @"Dieser Link ist kein gültiger Sofa-Link.";
    return l;
}

@end

@implementation SFIConnection {
    SFIAPI *_api;
    SFIBackoff *_checkAgain, *_connectAgain;
    NSUInteger _checks;              // the latest check: an older one's answer is ignored
    NSUInteger _connects;            // the latest connect: an older one's answer is ignored
    void (^_connectRetry)(void);     // a connect waiting for Sofa to decide (run when the app is in front)
    NSString *_following;            // the address Sofa named for itself, being connected to
    NSArray *_features;              // the last allowed hello's
}

+ (instancetype)shared {
    static SFIConnection *c;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ c = [self new]; });
    return c;
}

- (instancetype)init {
    if ((self = [super init])) {
        NSString *host = [NSUserDefaults.standardUserDefaults stringForKey:kHostKey];
        if (SFITailnetHost(host)) _api = [[SFIAPI alloc] initWithHost:host];
        _checkAgain = [SFIBackoff new];
        _connectAgain = [SFIBackoff new];
        _active = YES;
    }
    return self;
}

- (NSString *)host { return _api.host; }
- (SFIAPI *)api { return _api; }
- (BOOL)usable { return _api != nil && _refusal == nil; }

- (void)changed { [NSNotificationCenter.defaultCenter postNotificationName:SFIConnectionChanged object:self]; }

// away from the front nothing is asked; back in front a waiting connect asks at once (a check comes
// from the scene)
- (void)setActive:(BOOL)active {
    _active = active;
    if (!active) { [_checkAgain cancel]; [_connectAgain cancel]; return; }
    void (^retry)(void) = _connectRetry;
    _connectRetry = nil;
    if (retry) retry();
}

- (void)discover:(NSString *)shortName done:(void (^)(NSString *, NSError *))done {
    NSString *name = [[shortName stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
    if (!IsName(name)) { done(nil, Failure(@"Bitte den Namen des Macs eingeben.")); return; }
    [self discover:name at:0 done:done];
}

// one port after the other: the first that names a tailnet Sofa wins
- (void)discover:(NSString *)name at:(NSUInteger)i done:(void (^)(NSString *, NSError *))done {
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"http://%@:%ld/discover", name, (long)kDiscoverPorts[i]]];
    NSURLRequest *r = [NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:10];
    BOOL last = i + 1 >= sizeof kDiscoverPorts / sizeof kDiscoverPorts[0];
    __weak SFIConnection *me = self;
    [[NSURLSession.sharedSession dataTaskWithRequest:r completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
        NSDictionary *d = SFIDict(data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil);
        NSString *host = [SFIStr(d[@"host"]) lowercaseString];
        NSNumber *port = SFINum(d[@"port"]);
        NSString *full = host && port ? [NSString stringWithFormat:@"%@:%@", host, port] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (SFITailnetHost(full)) done(full, nil);
            else if (!last) [me discover:name at:i + 1 done:done];
            else done(nil, full ? Failure(kNotTailnet) : error ?: Failure(@"Unter diesem Namen antwortet kein Sofa."));
        });
    }] resume];
}

#pragma mark Connecting

- (void)connectTo:(NSString *)host waiting:(void (^)(void))waiting done:(void (^)(NSError *))done {
    [_connectAgain reset];
    _connectRetry = nil;
    NSUInteger round = ++_connects;
    if (!SFITailnetHost(host)) { done(Failure(kNotTailnet)); return; }
    [self ask:[[SFIAPI alloc] initWithHost:host] round:round waiting:waiting done:done];
}

- (void)ask:(SFIAPI *)api round:(NSUInteger)round waiting:(void (^)(void))waiting done:(void (^)(NSError *))done {
    __weak SFIConnection *me = self;
    [api get:@"hello" query:nil done:^(id json, NSError *error) {
        SFIConnection *s = me;
        if (!s || round != s->_connects) return;   // another connect, or forgotten, since
        SFIHello *h = [SFIHello helloWithJSON:json error:error];
        if (h.access == SFIAccessUndecided && h.notReady) {   // Sofa will know soon: ask again
            if (waiting) waiting();
            s->_connectRetry = ^{ [me ask:api round:round waiting:waiting done:done]; };
            if (s->_active) [s->_connectAgain after:^{ SFIConnection *c = me; void (^r)(void) = c->_connectRetry; c->_connectRetry = nil; if (r) r(); }];
            return;
        }
        [s->_connectAgain reset];
        BOOL switching = s.usable && ![s.host isEqualToString:api.host];
        if (h.access == SFIAccessAllowed) { s->_features = h.features; [s adopt:api refusal:nil]; }
        if (h.access == SFIAccessAllowed) [s follow:h.address];
        else if (h.access == SFIAccessRefused && !switching) [s adopt:api refusal:h.message];   // shown with "Erneut versuchen"
        done(h.access == SFIAccessAllowed ? nil : Failure(h.message));
    }];
}

// the Sofa in use is now api's host (its API object kept when it is the same)
- (void)adopt:(SFIAPI *)api refusal:(NSString *)refusal {
    if (![_api.host isEqualToString:api.host]) {
        _api = api;
        _checks++;               // a check of the one before decides nothing here
        [_checkAgain reset];
    }
    _refusal = refusal;
    [NSUserDefaults.standardUserDefaults setObject:api.host forKey:kHostKey];
    [self changed];
}

#pragma mark Checking

- (void)check:(void (^)(NSError *))done {
    SFIAPI *api = _api;
    if (!api) { if (done) done(Failure(@"Noch mit keinem Sofa verbunden.")); return; }
    [_checkAgain cancel];
    NSUInteger round = ++_checks;
    __weak SFIConnection *me = self;
    [api get:@"hello" query:nil done:^(id json, NSError *error) {
        SFIConnection *s = me;
        if (!s || round != s->_checks || api != s->_api) return;   // asked again, forgotten or replaced meanwhile
        SFIHello *h = [SFIHello helloWithJSON:json error:error];
        NSString *refusal = [h refusalAfter:s->_refusal];
        if (!(refusal == s->_refusal || [refusal isEqualToString:s->_refusal])) { s->_refusal = refusal; [s changed]; }
        if (h.access == SFIAccessAllowed && ![h.features isEqualToArray:s.features]) { s->_features = h.features; [s changed]; }
        if (h.access == SFIAccessAllowed) [s follow:h.address];
        if (h.access != SFIAccessUndecided) [s->_checkAgain reset];
        else if (s->_active) [s->_checkAgain after:^{ [me check:nil]; }];
        if (done) done(h.access == SFIAccessAllowed ? nil : Failure(h.message));
    }];
}

// Sofa names another address for itself (it moved to its own tailnet node): connect there - adopted
// once its hello says allowed, else this one stays. Asked at most once at a time.
- (void)follow:(NSString *)address {
    if (!address || [address isEqualToString:_api.host] || [address isEqualToString:_following]) return;
    _following = address;
    __weak SFIConnection *me = self;
    [self connectTo:address waiting:nil done:^(NSError *error) {
        SFIConnection *s = me;
        if (s) s->_following = nil;
    }];
}

- (BOOL)noteRefusal:(NSError *)error {
    if (![[SFIAPI codeOf:error] isEqualToString:SFINotAllowed]) return NO;
    if (!_refusal) { _refusal = error.localizedDescription; [self changed]; }
    return YES;
}

- (NSArray *)features { return _features ?: @[]; }
- (BOOL)offers:(NSString *)feature { return [self.features containsObject:feature]; }

- (void)forget {
    _features = nil;
    _api = nil;
    _refusal = nil;
    _checks++;
    _connects++;
    _connectRetry = nil;
    [_checkAgain reset];
    [_connectAgain reset];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:kHostKey];
    [self changed];
}

@end
