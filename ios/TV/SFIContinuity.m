#import "SFIContinuity.h"
#import "SFIPlayback.h"
#import "SFIStatus.h"
#import "SFITimeline.h"
#import "SFITv.h"
#import "SFIActions.h"

NSNotificationName const SFIContinuedOnTV = @"SFIContinuedOnTV";

// how long the phone may take to show the TV's video before the TV is left as it is: /play, then the
// first segments of a converted stream (a segment may wait up to 60 s, docs/api.md "Access")
static const NSTimeInterval kPhoneStartTimeout = 90;

// "Auf dem iPhone fortsetzen" stops the TV only once the phone plays (its first `playing`): a phone that
// can't play leaves the TV running, and the viewer hears why. One at a time.
@interface SFIPhoneTakeover : NSObject
+ (void)watch:(SFIItem *)item from:(UIViewController *)from;
@end

@implementation SFIPhoneTakeover {
    SFIItem *_item;               // the phone's playback of the TV's item (identity: another one ends this)
    UIViewController *_from;
    id _observer;
}

static SFIPhoneTakeover *current;

+ (void)watch:(SFIItem *)item from:(UIViewController *)from {
    [current finish];
    SFIPhoneTakeover *t = [self new];
    t->_item = item;
    t->_from = from;
    current = t;
    __weak SFIPhoneTakeover *weak = t;
    t->_observer = [NSNotificationCenter.defaultCenter addObserverForName:SFIPlaybackChanged object:nil queue:NSOperationQueue.mainQueue
                                                               usingBlock:^(NSNotification *n) { [weak check]; }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kPhoneStartTimeout * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weak timedOut];
    });
    [t check];
}

- (void)check {
    SFIPlayback *p = SFIPlayback.shared;
    if (p.item != _item) { [self finish]; return; }   // closed here, or another video: the TV stays as it is
    if (p.state == SFIPlaybackPlaying) {
        [SFITv control:@"stop" from:_from];
        [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeSuccess];
        [self finish];
    } else if (p.state == SFIPlaybackFailed) {
        [self tell:@"Auf dem iPhone ließ sich das Video nicht starten – der Fernseher spielt weiter."];
    }
}

// the phone didn't start in time: its attempt ends (one player per video - never both later on), the TV
// plays on
- (void)timedOut {
    if (current != self) return;
    if (_observer) [NSNotificationCenter.defaultCenter removeObserver:_observer];   // closing below is no "closed here"
    _observer = nil;
    SFIPlayback *p = SFIPlayback.shared;
    if (p.item == _item && p.state != SFIPlaybackPlaying) [p close];
    [self tell:@"Das iPhone hat das Video nicht rechtzeitig gestartet – der Fernseher spielt weiter."];
}

// shown over whatever is in front (the player tab, where the phone's playback is)
- (void)tell:(NSString *)message {
    if (current != self) return;
    UIViewController *vc = _from.tabBarController ?: _from;
    while (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed) vc = vc.presentedViewController;
    [SFIActions tell:message from:vc];
    [self finish];
}

- (void)finish {
    if (_observer) [NSNotificationCenter.defaultCenter removeObserver:_observer];
    _observer = nil;
    if (current == self) current = nil;
}

@end

@implementation SFIContinuity

+ (void)toTVFrom:(UIViewController *)from {
    SFIPlayback *p = SFIPlayback.shared;
    SFIItem *item = p.item;
    if (!item.stored) return;
    BOOL wasPlaying = p.wantsToPlay;
    // the phone's position - unknown while its first /play is on its way: then none, and the TV resumes
    // at Sofa's stored position as the phone was about to
    double at = p.live || !p.positionKnown ? -1 : p.position;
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
    [SFIPlayback.shared play:tv.item at:tv.live ? -1 : at];
    [SFIPhoneTakeover watch:SFIPlayback.shared.item from:from];   // the TV stops once the phone plays
}

@end
