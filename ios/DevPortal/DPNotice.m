#import "DPNotice.h"

static const NSTimeInterval kDay = 86400;

@implementation DPNotice {
    NSMutableSet *_dismissedBuilds;   // builds whose update notice was closed (this launch)
    NSDate *_expiryDismissed;         // when the expiry warning was closed (this launch)
}

- (instancetype)init {
    if ((self = [super init])) {
        _warnBefore = 30 * kDay;
        _dismissedBuilds = [NSMutableSet set];
    }
    return self;
}

- (BOOL)expiresSoon:(NSDate *)expiry now:(NSDate *)now {
    return expiry && [expiry timeIntervalSinceDate:now] <= _warnBefore;
}

- (DPNoticeKind)noticeFor:(DPRelease *)release expiry:(NSDate *)expiry now:(NSDate *)now busy:(BOOL)busy {
    if (busy) return DPNoticeNone;
    if (release) return [_dismissedBuilds containsObject:release.build] ? DPNoticeNone : DPNoticeUpdate;
    if (![self expiresSoon:expiry now:now]) return DPNoticeNone;
    if (_expiryDismissed && [now timeIntervalSinceDate:_expiryDismissed] < kDay) return DPNoticeNone;
    return DPNoticeExpiry;
}

- (void)dismiss:(DPNoticeKind)kind release:(DPRelease *)release now:(NSDate *)now {
    if (kind == DPNoticeUpdate && release) [_dismissedBuilds addObject:release.build];
    if (kind == DPNoticeExpiry) _expiryDismissed = now;
}

@end
