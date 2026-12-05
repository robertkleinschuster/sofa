#import "SFIInfo.h"
#import "SFIConnection.h"
#import "SFIModel.h"

@implementation SFIApp
+ (instancetype)appWithJSON:(id)json {
    NSDictionary *d = SFIDict(json);
    if (!SFIStr(d[@"id"]) || !SFIStr(d[@"name"])) return nil;
    SFIApp *a = [self new];
    a->_appID = d[@"id"]; a->_name = d[@"name"]; a->_summary = SFIStr(d[@"summary"]) ?: @"";
    a->_search = SFINum(d[@"search"]).boolValue; a->_searchPlaceholder = SFIStr(d[@"searchPlaceholder"]);
    a->_channels = SFINum(d[@"channels"]).boolValue;
    return a;
}
@end

@implementation SFIInfo {
    NSMutableArray *_waiting;
}

+ (instancetype)shared {
    static SFIInfo *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [self new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _apps = @[]; _themes = @{};
        // a new pairing may be another Sofa: forget what the last one offered
        [NSNotificationCenter.defaultCenter addObserverForName:SFIConnectionChanged object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
            self->_loaded = NO; self->_apps = @[]; self->_themes = @{};
        }];
    }
    return self;
}

- (SFIApp *)app:(NSString *)appID {
    for (SFIApp *a in _apps) if ([a.appID isEqualToString:appID ?: @""]) return a;
    return nil;
}

- (SFIThemeTokens *)theme:(NSString *)name {
    return (name ? _themes[name] : nil) ?: _themes[@"home"] ?: SFIThemeTokens.fallback;
}

// home first: every other theme's missing tokens are home's (the spec's Theme)
+ (NSDictionary *)themesWithJSON:(id)json {
    NSDictionary *d = SFIDict(json);
    SFIThemeTokens *home = [SFIThemeTokens tokensWithJSON:d[@"home"] name:@"home" base:SFIThemeTokens.fallback] ?: SFIThemeTokens.fallback;
    NSMutableDictionary *out = [NSMutableDictionary dictionaryWithObject:home forKey:@"home"];
    [d enumerateKeysAndObjectsUsingBlock:^(id name, id x, BOOL *stop) {
        SFIThemeTokens *t = SFIStr(name) && ![name isEqualToString:@"home"] ? [SFIThemeTokens tokensWithJSON:x name:name base:home] : nil;
        if (t) out[name] = t;
    }];
    return out;
}

- (void)load:(void (^)(NSError *))done {
    if (_loaded) { done(nil); return; }
    BOOL asking = _waiting.count > 0;
    if (!_waiting) _waiting = [NSMutableArray array];
    [_waiting addObject:[done copy]];
    if (asking) return;
    [SFIConnection.shared.api get:@"info" query:nil done:^(NSDictionary *json, NSError *error) {
        if (!error && SFIDict(json)) {
            NSMutableArray *apps = [NSMutableArray array];
            for (id x in SFIArr(json[@"apps"])) { SFIApp *a = [SFIApp appWithJSON:x]; if (a) [apps addObject:a]; }
            self->_apps = apps;
            self->_themes = [SFIInfo themesWithJSON:json[@"themes"]];
            self->_device = SFIStr(json[@"device"]); self->_host = SFIStr(json[@"host"]);
            self->_loaded = YES;
        }
        NSArray *w = self->_waiting;
        self->_waiting = nil;
        for (void (^d)(NSError *) in w) d(error);
    }];
}

@end
