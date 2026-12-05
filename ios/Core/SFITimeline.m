#import "SFITimeline.h"

const double SFIEndMargin = 2;

NSString *SFIClockText(double seconds) {
    long t = isfinite(seconds) && seconds > 0 ? lround(floor(seconds)) : 0;
    return t >= 3600 ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", t / 3600, t / 60 % 60, t % 60]
                     : [NSString stringWithFormat:@"%ld:%02ld", t / 60, t % 60];
}

NSString *SFIRemainingText(double position, double duration) {
    // the remaining whole seconds, so elapsed + remaining always add up to the duration
    double left = ceil(MAX(0, duration) - floor(MAX(0, position)));
    return [@"−" stringByAppendingString:SFIClockText(MAX(0, left))];
}

NSString *SFIEndsAtText(double remaining, NSDate *now) {
    static NSDateFormatter *f;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        f = [NSDateFormatter new];
        f.dateFormat = @"HH:mm";
    });
    f.timeZone = NSTimeZone.localTimeZone;
    return [@"Endet um " stringByAppendingString:[f stringFromDate:[now dateByAddingTimeInterval:MAX(0, remaining)]]];
}

double SFISeekTarget(double from, double delta, double duration) {
    double t = MAX(0, (isfinite(from) ? from : 0) + delta);
    return duration > 0 ? MIN(t, MAX(0, duration - SFIEndMargin)) : t;
}

@implementation SFITvClock {
    double _position;
    NSTimeInterval _at;
}

+ (instancetype)clockWithState:(SFITvState *)state at:(NSTimeInterval)uptime {
    SFITvClock *c = [self new];
    c->_state = state;
    c->_position = state.live ? 0 : MAX(0, state.position);
    c->_at = uptime;
    c->_running = !state.live && [state.state isEqualToString:@"playing"];
    return c;
}

- (instancetype)clockAtPosition:(double)position at:(NSTimeInterval)uptime {
    SFITvClock *c = [SFITvClock clockWithState:_state at:uptime];
    c->_position = MAX(0, position);
    return c;
}

- (double)positionAt:(NSTimeInterval)uptime {
    double p = _position + (_running ? MAX(0, uptime - _at) : 0);
    double d = _state.duration;
    return d > 0 ? MIN(p, d) : p;
}

@end
