#import "SFLivePace.h"

@implementation SFLivePace {
    double _segment;
}

- (instancetype)initWithSegment:(double)seconds {
    if ((self = [super init])) _segment = MAX(seconds, 0.1);
    return self;
}

- (BOOL)madeSeconds:(double)seconds cost:(double)cost {
    _speed = cost > 0 ? seconds / cost : 0;
    _behind = MAX(0, _behind + cost - seconds);
    return _behind >= _segment;
}
@end
