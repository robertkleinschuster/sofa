#import "SFIAccount.h"
#import <Security/Security.h>

NSNotificationName const SFIAccountChanged = @"SFIAccountChanged";

static NSString *const kHostKey = @"sofa.host";
static NSString *const kKeychainService = @"sofa.device-token";
static const NSInteger kDiscoverPort = 7443;

@implementation SFIPairingLink

+ (instancetype)linkFromURL:(NSURL *)url {
    if (![url.scheme isEqualToString:@"https"] || ![url.path hasSuffix:@"/pair"] || !url.fragment.length) return nil;
    NSURLComponents *f = [NSURLComponents new];
    f.percentEncodedQuery = url.fragment;   // the fragment is query-shaped: host=...&code=...
    NSString *host = nil, *code = nil;
    for (NSURLQueryItem *q in f.queryItems) {
        if ([q.name isEqualToString:@"host"]) host = q.value;
        if ([q.name isEqualToString:@"code"]) code = q.value;
    }
    if (!host.length || !code.length) return nil;
    SFIPairingLink *l = [self new];
    l->_host = host;
    l->_code = code;
    return l;
}

@end

@implementation SFIAccount {
    SFIAPI *_api;
}

+ (instancetype)shared {
    static SFIAccount *a;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ a = [self new]; });
    return a;
}

- (instancetype)init {
    if ((self = [super init])) {
        NSString *host = [NSUserDefaults.standardUserDefaults stringForKey:kHostKey];
        NSString *token = host ? [self.class readToken] : nil;
        if (host && token) _api = [[SFIAPI alloc] initWithHost:host token:token];
    }
    return self;
}

- (NSString *)host { return _api.host; }
- (BOOL)paired { return _api.token != nil; }
- (SFIAPI *)api { return _api; }

+ (NSDictionary *)clientInfo {
    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    NSString *version = info[@"CFBundleShortVersionString"] ?: @"0";
    return @{@"kind": @"ios", @"app": @"Sofa", @"version": version};
}

- (void)discover:(NSString *)shortName done:(void (^)(NSString *, NSError *))done {
    NSString *name = [[shortName stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"http://%@:%ld/discover", name, (long)kDiscoverPort]];
    if (!name.length || !url) { done(nil, [NSError errorWithDomain:SFIErrorDomain code:0 userInfo:@{NSLocalizedDescriptionKey: @"Bitte den Namen des Macs eingeben."}]); return; }
    NSURLRequest *r = [NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:10];
    [[NSURLSession.sharedSession dataTaskWithRequest:r completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
        NSDictionary *d = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSString *host = [d isKindOfClass:NSDictionary.class] && [d[@"host"] isKindOfClass:NSString.class] ? d[@"host"] : nil;
        NSNumber *port = [d isKindOfClass:NSDictionary.class] && [d[@"port"] isKindOfClass:NSNumber.class] ? d[@"port"] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (host && port) done([NSString stringWithFormat:@"%@:%@", host, port], nil);
            else done(nil, error ?: [NSError errorWithDomain:SFIErrorDomain code:0 userInfo:@{NSLocalizedDescriptionKey: @"Unter diesem Namen antwortet kein Sofa."}]);
        });
    }] resume];
}

- (void)pairWithHost:(NSString *)host code:(NSString *)code name:(NSString *)name done:(void (^)(NSError *))done {
    SFIAPI *api = [[SFIAPI alloc] initWithHost:host token:nil];
    NSDictionary *body = @{@"code": code, @"name": name, @"client": [self.class clientInfo]};
    [api post:@"pair" body:body done:^(NSDictionary *json, NSError *error) {
        NSString *token = [json isKindOfClass:NSDictionary.class] && [json[@"token"] isKindOfClass:NSString.class] ? json[@"token"] : nil;
        if (!error && !token) error = [NSError errorWithDomain:SFIErrorDomain code:0 userInfo:@{NSLocalizedDescriptionKey: @"Sofa hat keinen Schlüssel geschickt."}];
        if (error) { done(error); return; }
        if (![self.class writeToken:token]) { done([NSError errorWithDomain:SFIErrorDomain code:0 userInfo:@{NSLocalizedDescriptionKey: @"Der Schlüssel ließ sich nicht sicher speichern."}]); return; }
        [NSUserDefaults.standardUserDefaults setObject:host forKey:kHostKey];
        api.token = token;
        self->_api = api;
        [NSNotificationCenter.defaultCenter postNotificationName:SFIAccountChanged object:self];
        done(nil);
    }];
}

- (void)forgetTellingSofa:(BOOL)tell {
    SFIAPI *api = _api;
    if (tell && api.token) [api post:@"unpair" body:@{} done:^(id json, NSError *error) {}];
    _api = nil;
    [self.class deleteToken];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:kHostKey];
    [NSNotificationCenter.defaultCenter postNotificationName:SFIAccountChanged object:self];
}

// --- the token in the Keychain: this device only, readable after the first unlock ---

+ (NSDictionary *)tokenQuery {
    return @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword, (__bridge id)kSecAttrService: kKeychainService,
             (__bridge id)kSecAttrAccount: @"sofa"};
}

+ (NSString *)readToken {
    NSMutableDictionary *q = [[self tokenQuery] mutableCopy];
    q[(__bridge id)kSecReturnData] = @YES;
    q[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef out = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)q, &out) != errSecSuccess || !out) return nil;
    NSData *data = (__bridge_transfer NSData *)out;
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

+ (BOOL)writeToken:(NSString *)token {
    [self deleteToken];
    NSMutableDictionary *q = [[self tokenQuery] mutableCopy];
    q[(__bridge id)kSecValueData] = [token dataUsingEncoding:NSUTF8StringEncoding];
    q[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    return SecItemAdd((__bridge CFDictionaryRef)q, NULL) == errSecSuccess;
}

+ (void)deleteToken {
    SecItemDelete((__bridge CFDictionaryRef)[self tokenQuery]);
}

@end
