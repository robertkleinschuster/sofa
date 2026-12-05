#import "SFIContinuity.h"
#import "SFIPlayback.h"
#import "SFIStatus.h"
#import "SFITimeline.h"
#import "SFITv.h"

NSNotificationName const SFIContinuedOnTV = @"SFIContinuedOnTV";

@implementation SFIContinuity

+ (void)toTVFrom:(UIViewController *)from {
    SFIPlayback *p = SFIPlayback.shared;
    SFIItem *item = p.item;
    if (!item.stored) return;
    BOOL wasPlaying = p.wantsToPlay;
    double at = p.live ? -1 : p.position;
    [p pause];   // no sound from both while the TV starts
    [SFITv play:item from:from at:at done:^(BOOL sent) {
        if (!sent) { if (wasPlaying && p.item == item) [p resume]; return; }
        if (p.item == item) [p handOver];
        [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeSuccess];
        [NSNotificationCenter.defaultCenter postNotificationName:SFIContinuedOnTV object:nil];
    }];
}

+ (BOOL)canContinueOnPhone {
    SFITvState *tv = SFIStatus.shared.tv;
    return tv.item.stored != nil && !tv.item.drm && ![tv.state isEqualToString:@"failed"];
}

+ (void)toPhoneFrom:(UIViewController *)from {
    SFIStatus *status = SFIStatus.shared;
    SFITvState *tv = status.tv;
    if (![self canContinueOnPhone]) return;
    double at = [[SFITvClock clockWithState:tv at:status.tvAt] positionAt:NSProcessInfo.processInfo.systemUptime];
    if ([tv.state isEqualToString:@"ended"]) at = 0;
    [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeSuccess];
    [SFIPlayback.shared play:tv.item at:tv.live ? -1 : at];
    [SFITv control:@"stop" from:from];
}

@end
