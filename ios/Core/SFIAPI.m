#import "SFIAPI.h"

NSErrorDomain const SFIErrorDomain = @"sofa.api";
NSString *const SFIErrorCodeKey = @"code";
NSString *const SFIErrorStatusKey = @"status";
NSString *const SFIErrorBodyKey = @"body";
NSString *const SFINotPaired = @"not_paired";
NSString *const SFIPageGone = @"page_gone";
NSString *const SFIStreamGone = @"stream_gone";
NSString *const SFITvBusy = @"tv_busy";

static const NSTimeInterval kRequestTimeout = 30;   // a page may take a while (an app's source online)
static const NSTimeInterval kPollTimeout = 45;      // the status long poll answers within 25 s (docs/api.md)

@implementation SFIAPI {
    NSURLSession *_session;
}

- (instancetype)initWithHost:(NSString *)host token:(NSString *)token {
    if ((self = [super init])) {
        _host = [host copy];
        _token = [token copy];
        NSURLSessionConfiguration *c = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        c.timeoutIntervalForRequest = kPollTimeout + 5;
        c.HTTPMaximumConnectionsPerHost = 6;
        c.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        _session = [NSURLSession sessionWithConfiguration:c];
    }
    return self;
}

- (NSURL *)urlForPath:(NSString *)path {
    return [NSURL URLWithString:[NSString stringWithFormat:@"https://%@%@", _host, [path hasPrefix:@"/"] ? path : [@"/" stringByAppendingString:path]]];
}

- (NSURL *)apiURL:(NSString *)path query:(NSDictionary *)query {
    NSURLComponents *u = [NSURLComponents componentsWithURL:[self urlForPath:[@"/api/v1/" stringByAppendingString:path]] resolvingAgainstBaseURL:NO];
    if (query.count) {
        NSMutableArray *items = [NSMutableArray array];
        for (NSString *k in [query.allKeys sortedArrayUsingSelector:@selector(compare:)]) [items addObject:[NSURLQueryItem queryItemWithName:k value:query[k]]];
        u.queryItems = items;
    }
    return u.URL;
}

- (NSMutableURLRequest *)request:(NSURL *)url timeout:(NSTimeInterval)timeout {
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:timeout];
    [r setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    if (_token) [r setValue:[@"Bearer " stringByAppendingString:_token] forHTTPHeaderField:@"Authorization"];
    return r;
}

- (NSURLSessionDataTask *)get:(NSString *)path query:(NSDictionary *)query done:(SFIDone)done {
    return [self run:[self request:[self apiURL:path query:query] timeout:kRequestTimeout] done:done];
}

- (NSURLSessionDataTask *)poll:(NSString *)path query:(NSDictionary *)query done:(SFIDone)done {
    return [self run:[self request:[self apiURL:path query:query] timeout:kPollTimeout] done:done];
}

- (NSURLSessionDataTask *)post:(NSString *)path body:(NSDictionary *)body done:(SFIDone)done {
    NSMutableURLRequest *r = [self request:[self apiURL:path query:nil] timeout:kRequestTimeout];
    r.HTTPMethod = @"POST";
    [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    r.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    return [self run:r done:done];
}

// the answer on the main queue: 2xx JSON, or an NSError carrying the API's {error, code}
- (NSURLSessionDataTask *)run:(NSURLRequest *)r done:(SFIDone)done {
    NSURLSessionDataTask *t = [_session dataTaskWithRequest:r completionHandler:^(NSData *data, NSURLResponse *resp, NSError *netError) {
        id json = nil;
        NSError *error = netError;
        if (!error) {
            NSInteger status = [resp isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)resp).statusCode : 0;
            json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            if (status < 200 || status >= 300) {
                NSDictionary *body = [json isKindOfClass:NSDictionary.class] ? json : @{};
                NSString *message = [body[@"error"] isKindOfClass:NSString.class] ? body[@"error"]
                    : [NSString stringWithFormat:@"Sofa antwortet mit Fehler %ld.", (long)status];
                NSMutableDictionary *info = [@{NSLocalizedDescriptionKey: message, SFIErrorStatusKey: @(status), SFIErrorBodyKey: body} mutableCopy];
                if ([body[@"code"] isKindOfClass:NSString.class]) info[SFIErrorCodeKey] = body[@"code"];
                error = [NSError errorWithDomain:SFIErrorDomain code:status userInfo:info];
                json = nil;
            } else if (data.length && !json) {
                error = [NSError errorWithDomain:SFIErrorDomain code:status userInfo:@{NSLocalizedDescriptionKey: @"Sofa hat eine unlesbare Antwort geschickt."}];
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(json, error); });
    }];
    [t resume];
    return t;
}

+ (NSString *)codeOf:(NSError *)error {
    return [error.domain isEqualToString:SFIErrorDomain] ? error.userInfo[SFIErrorCodeKey] : nil;
}

+ (NSString *)messageOf:(NSError *)error {
    if ([error.domain isEqualToString:SFIErrorDomain]) return error.localizedDescription;
    if ([error.domain isEqualToString:NSURLErrorDomain]) {
        switch (error.code) {
            case NSURLErrorNotConnectedToInternet: return @"Keine Internetverbindung.";
            case NSURLErrorTimedOut: return @"Sofa antwortet nicht.";
            case NSURLErrorCannotFindHost:
            case NSURLErrorCannotConnectToHost:
            case NSURLErrorDNSLookupFailed: return @"Sofa ist nicht erreichbar. Läuft Tailscale auf diesem Gerät?";
            case NSURLErrorCancelled: return @"Abgebrochen.";
        }
    }
    return error.localizedDescription;
}

@end
