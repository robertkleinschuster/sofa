#import "DPUpdateCheck.h"

static const NSTimeInterval kTimeout = 30;
static const NSTimeInterval kRetryFirst = 1, kRetryMax = 300;

static NSString *Str(id v) { return [v isKindOfClass:[NSString class]] && [v length] ? v : nil; }

@implementation DPAnswer

+ (instancetype)answerWithStatus:(NSInteger)status body:(NSData *)body error:(NSError *)error bundle:(NSString *)bundle {
    DPAnswer *a = [self new];
    id json = body.length ? [NSJSONSerialization JSONObjectWithData:body options:0 error:nil] : nil;
    NSDictionary *d = [json isKindOfClass:[NSDictionary class]] ? json : nil;
    NSString *code = Str(d[@"code"]);
    DPRelease *r = status == 200 ? [DPRelease releaseWithJSON:d] : nil;
    if (r && [r.bundle isEqualToString:bundle]) {
        a->_kind = DPAnswerPublished;
        a->_published = r;
    } else if (status == 404 && [code isEqualToString:@"not_published"]) {
        a->_kind = DPAnswerNotPublished;
    } else if (status == 403 && [code isEqualToString:@"not_allowed"]) {
        a->_kind = DPAnswerRefused;
        a->_message = Str(d[@"message"]) ?: @"Dieses Gerät darf keine Updates vom Portal laden.";
    } else {
        a->_kind = DPAnswerUndecided;
        if (status == 503 && [code isEqualToString:@"not_ready"]) a->_message = @"Das Portal ist noch nicht bereit.";
        else if (!status || error) a->_message = @"Das Portal ist gerade nicht erreichbar.";
        else a->_message = @"Das Portal gab eine unerwartete Antwort.";
    }
    return a;
}

@end

@implementation DPUpdateCheck {
    NSUInteger _retries;      // retries in a row (the next one's delay)
    NSUInteger _generation;   // a scheduled retry runs only while it is the latest
}

- (instancetype)initWithPortal:(NSURL *)portal bundle:(NSString *)bundle installedBuild:(NSString *)build {
    if ((self = [super init])) {
        BOOL usable = [portal.scheme isEqualToString:@"https"] && portal.host.length && [portal.absoluteString hasSuffix:@"/"];
        _portal = usable ? portal : nil;
        _bundle = [bundle copy];
        _installedBuild = [build copy];
        _state = _portal && DPIsBuild(build) && bundle.length ? DPUpdateUnknown : DPUpdateOff;
        if (_state == DPUpdateOff) _portal = nil;
        _fetch = ^(NSURLRequest *request, DPFetchDone done) {
            NSURLSessionConfiguration *c = [NSURLSessionConfiguration ephemeralSessionConfiguration];
            c.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
            NSURLSession *session = [NSURLSession sessionWithConfiguration:c];
            [[session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
                NSInteger status = [response isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)response).statusCode : 0;
                dispatch_async(dispatch_get_main_queue(), ^{ done(status, data, error); });
            }] resume];
            [session finishTasksAndInvalidate];
        };
    }
    return self;
}

- (NSURL *)requestURL {
    if (!_portal) return nil;
    NSString *bundle = [_bundle stringByAddingPercentEncodingWithAllowedCharacters:
        [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"]];
    // the build is digits and periods (DPIsBuild, checked in init): nothing to escape
    NSString *path = [NSString stringWithFormat:@"api/apps/%@?installed=%@", bundle, _installedBuild];
    return [[NSURL URLWithString:path relativeToURL:_portal] absoluteURL];
}

+ (NSTimeInterval)retryDelay:(NSUInteger)n {
    return n >= 9 ? kRetryMax : MIN(kRetryMax, kRetryFirst * (double)(1u << n));
}

- (void)setActive:(BOOL)active {
    _active = active;
    if (!active) _generation++;   // a waiting retry is dropped
}

- (void)check {
    if (!_portal || _asking) return;
    _generation++;
    _asking = YES;
    [self changedNow];
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:self.requestURL cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:kTimeout];
    [r setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    __weak DPUpdateCheck *me = self;
    self.fetch(r, ^(NSInteger status, NSData *body, NSError *error) {
        [me answered:[DPAnswer answerWithStatus:status body:body error:error bundle:me.bundle ?: @""]];
    });
}

- (void)answered:(DPAnswer *)a {
    _asking = NO;
    _message = a.message;
    switch (a.kind) {
        case DPAnswerPublished:
            _published = a.published;
            _state = DPCompareBuilds(a.published.build, _installedBuild) == NSOrderedDescending ? DPUpdateAvailable : DPUpdateCurrent;
            break;
        case DPAnswerNotPublished: _published = nil; _state = DPUpdateNotPublished; break;
        case DPAnswerRefused: _published = nil; _state = DPUpdateRefused; break;
        case DPAnswerUndecided: break;   // the state stays as it was
    }
    if (a.kind == DPAnswerUndecided) [self retry]; else _retries = 0;
    [self changedNow];
}

- (void)retry {
    if (!_active) return;
    NSUInteger generation = ++_generation;
    NSTimeInterval wait = [DPUpdateCheck retryDelay:_retries++];
    __weak DPUpdateCheck *me = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DPUpdateCheck *s = me;
        if (s && s->_generation == generation && s->_active) [s check];
    });
}

- (void)changedNow {
    if (_changed) _changed();
}

@end
