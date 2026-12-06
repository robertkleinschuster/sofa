// SFIPlayerIdleView - the player with nothing to play. When the TV plays something: that video, big,
// with "Auf dem iPhone fortsetzen" (SFIContinuity); else what the tab is for and the way to something
// to watch („Videos entdecken“: Start).
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SFIPlayerIdleView : UIView
@property (nonatomic, copy, nullable) void (^onContinueHere)(void);
@property (nonatomic, copy, nullable) void (^onBrowse)(void);
- (void)update;   // the TV's status changed
@end

NS_ASSUME_NONNULL_END
