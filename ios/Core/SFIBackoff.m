#import "SFIBackoff.h"

const NSTimeInterval SFIBackoffFirst = 1, SFIBackoffMax = 30;

@implementation SFIBackoff {
    NSTimeInterval _wait;
    NSUInteger _generation;   // a scheduled try runs only while it is still the latest
}

- (instancetype)init {
    if ((self = [super init])) _wait = SFIBackoffFirst;
    return self;
}

- (NSTimeInterval)next {
    NSTimeInterval w = _wait;
    _wait = MIN(_wait * 2, SFIBackoffMax);
    return w;
}

- (void)reset {
    [self cancel];
    _wait = SFIBackoffFirst;
}

- (void)cancel {
    _generation++;
    _waiting = NO;
}

- (void)after:(void (^)(void))block {
    NSUInteger generation = ++_generation;
    _waiting = YES;
    __weak SFIBackoff *me = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)([self next] * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SFIBackoff *s = me;
        if (!s || s->_generation != generation) return;
        s->_waiting = NO;
        block();
    });
}

@end
