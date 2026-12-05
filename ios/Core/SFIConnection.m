#import "SFIConnection.h"
#import "SFIModel.h"   // SFIDict, SFIStr, SFINum

NSNotificationName const SFIConnectionChanged = @"SFIConnectionChanged";

static NSString *const kHostKey = @"sofa.host";
static const NSInteger kDiscoverPort = 7443;   // Sofa's own port: there with or without the standard ports

static NSError *Failure(NSString *text) {
    return [NSError errorWithDomain:SFIErrorDomain code:0 userInfo:@{NSLocalizedDescriptionKey: text}];
}

@implementation SFIConnectLink

+ (instancetype)linkFromURL:(NSURL *)url {
    if (![url.scheme.lowercaseString isEqualToString:@"sofa"] || ![url.host.lowercaseString isEqualToString:@"connect"]) return nil;
    NSDictionary *q = SFIQueryParse(url.query ?: @"");
    NSString *host = q[@"host"], *port = q[@"port"];
    NSCharacterSet *name = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-"];
    NSCharacterSet *digits = [NSCharacterSet characterSetWithCharactersInString:@"0123456789"];
    if (!host.length || [host rangeOfCharacterFromSet:name.invertedSet].location != NSNotFound) return nil;
    if (!port.length || port.length > 5 || [port rangeOfCharacterFromSet:digits.invertedSet].location != NSNotFound) return nil;
    SFIConnectLink *l = [self new];
    l->_host = [NSString stringWithFormat:@"%@:%@", host.lowercaseString, port];
    return l;
}

@end

@implementation SFIConnection {
    SFIAPI *_api;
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
        if (host.length) _api = [[SFIAPI alloc] initWithHost:host];
    }
    return self;
}

- (NSString *)host { return _api.host; }
- (SFIAPI *)api { return _api; }
- (BOOL)usable { return _api != nil && _refusal == nil; }

- (void)changed { [NSNotificationCenter.defaultCenter postNotificationName:SFIConnectionChanged object:self]; }

- (void)discover:(NSString *)shortName done:(void (^)(NSString *, NSError *))done {
    NSString *name = [[shortName stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
    NSURL *url = name.length ? [NSURL URLWithString:[NSString stringWithFormat:@"http://%@:%ld/discover", name, (long)kDiscoverPort]] : nil;
    if (!url) { done(nil, Failure(@"Bitte den Namen des Macs eingeben.")); return; }
    NSURLRequest *r = [NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:10];
    [[NSURLSession.sharedSession dataTaskWithRequest:r completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
        NSDictionary *d = SFIDict(data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil);
        NSString *host = SFIStr(d[@"host"]);
        NSNumber *port = SFINum(d[@"port"]);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (host && port) done([NSString stringWithFormat:@"%@:%@", host, port], nil);
            else done(nil, error ?: Failure(@"Unter diesem Namen antwortet kein Sofa."));
        });
    }] resume];
}

// GET /hello: nil error when allowed; the refusal as the error's text when not
- (void)hello:(SFIAPI *)api done:(void (^)(NSError *error, BOOL refused))done {
    [api get:@"hello" query:nil done:^(id json, NSError *error) {
        NSDictionary *h = SFIDict(json);
        if (error) { done(error, [[SFIAPI codeOf:error] isEqualToString:SFINotAllowed]); return; }
        if (![SFIStr(h[@"name"]) isEqualToString:@"Sofa"] || !SFINum(h[@"allowed"])) { done(Failure(@"Dort antwortet kein Sofa."), NO); return; }
        if (SFINum(h[@"allowed"]).boolValue) { done(nil, NO); return; }
        done(Failure(SFIStr(h[@"refusal"]).length ? h[@"refusal"] : @"Dieses Gerät darf Sofa nicht benutzen."), YES);
    }];
}

- (void)connectTo:(NSString *)host done:(void (^)(NSError *))done {
    SFIAPI *api = [[SFIAPI alloc] initWithHost:host];
    [self hello:api done:^(NSError *error, BOOL refused) {
        if (error && !refused) { done(error); return; }
        BOOL other = ![self->_api.host isEqualToString:host];
        self->_api = other ? api : self->_api;
        self->_refusal = error ? error.localizedDescription : nil;
        [NSUserDefaults.standardUserDefaults setObject:host forKey:kHostKey];
        [self changed];
        done(error);
    }];
}

- (void)check:(void (^)(NSError *))done {
    SFIAPI *api = _api;
    if (!api) { if (done) done(Failure(@"Noch mit keinem Sofa verbunden.")); return; }
    [self hello:api done:^(NSError *error, BOOL refused) {
        if (api != self->_api) return;   // forgotten or replaced meanwhile
        NSString *refusal = refused ? error.localizedDescription : (error ? self->_refusal : nil);
        if (!(refusal == self->_refusal || [refusal isEqualToString:self->_refusal])) { self->_refusal = refusal; [self changed]; }
        if (done) done(error);
    }];
}

- (BOOL)noteRefusal:(NSError *)error {
    if (![[SFIAPI codeOf:error] isEqualToString:SFINotAllowed]) return NO;
    if (!_refusal) { _refusal = error.localizedDescription; [self changed]; }
    return YES;
}

- (void)forget {
    _api = nil;
    _refusal = nil;
    [NSUserDefaults.standardUserDefaults removeObjectForKey:kHostKey];
    [self changed];
}

@end
