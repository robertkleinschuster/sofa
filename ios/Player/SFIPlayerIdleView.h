// SFIPlayerIdleView - the player with nothing to play: what the tab is for, and - when the TV plays
// something - that video with "Auf dem iPhone fortsetzen" (SFIContinuity).
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SFIPlayerIdleView : UIView
@property (nonatomic, copy, nullable) void (^onContinueHere)(void);
- (void)update;   // the TV's status changed
@end

NS_ASSUME_NONNULL_END
