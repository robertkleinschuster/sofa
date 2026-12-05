#import "SFIStatus.h"
#import "SFIAccount.h"

NSNotificationName const SFIStatusChanged = @"SFIStatusChanged";
static const NSTimeInterval kRetryAfter = 5;   // a failed poll waits before the next

@implementation SFIStatus {
    NSHashTable *_listeners;
    NSString *_gen;
    NSURLSessionDataTask *_task;
    NSUInteger _round;
}

+ (instancetype)shared {
    static SFIStatus *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [self new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _listeners = [NSHashTable weakObjectsHashTable];
        _downloads = @[];
        _active = YES;
    }
    return self;
}

- (void)addListener:(id)l { [_listeners addObject:l]; [self update]; }
- (void)removeListener:(id)l { [_listeners removeObject:l]; [self update]; }
- (void)setActive:(BOOL)active { _active = active; [self update]; }

- (BOOL)wanted { return _active && _listeners.allObjects.count > 0 && SFIAccount.shared.paired; }

- (void)update {
    if (self.wanted && !_task) [self poll];
    else if (!self.wanted && _task) { [_task cancel]; _task = nil; _round++; }
}

- (void)refresh {
    [_task cancel];
    _task = nil;
    _gen = nil;
    _round++;
    [self update];
}

- (void)poll {
    NSUInteger round = ++_round;
    __weak SFIStatus *me = self;
    _task = [SFIAccount.shared.api poll:@"status" query:_gen ? @{@"since": _gen} : nil done:^(NSDictionary *json, NSError *error) {
        SFIStatus *s = me;
        if (!s || round != s->_round) return;   // cancelled or superseded
        s->_task = nil;
        if (error || !SFIStr(json[@"gen"])) {
            if ([[SFIAPI codeOf:error] isEqualToString:SFINotPaired]) return;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kRetryAfter * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (round == s->_round) [s update];
            });
            return;
        }
        s->_gen = json[@"gen"];
        s->_tv = [SFITvState stateWithJSON:json[@"tv"]];
        NSMutableArray *dl = [NSMutableArray array];
        for (id x in SFIArr(json[@"downloads"])) { SFIItem *i = [SFIItem itemWithJSON:x]; if (i) [dl addObject:i]; }
        s->_downloads = dl;
        s->_known = YES;
        [NSNotificationCenter.defaultCenter postNotificationName:SFIStatusChanged object:s];
        [s update];
    }];
}

@end
