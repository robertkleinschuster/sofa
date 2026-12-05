// SFIScrubber - a playback's position as a bar with the elapsed and the remaining time below (as the TV's
// player bar), and seeking by dragging or tapping it. Shared by the phone's player and the TV remote.
// The bar moves by itself while `running` (a Core Animation animation to the end at real time: smooth at
// any frame rate, no work per frame); the caller sets the position again only when it jumps or the state
// changes. The texts change once a second. Dragging: the bar thickens, the times show the target; the
// release seeks. VoiceOver: an adjustable element (±10 s).
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SFIScrubber : UIControl
// running: the position moves on in real time from now (playing)
- (void)setPosition:(double)position duration:(double)duration running:(BOOL)running;
@property (nonatomic) BOOL live;                       // a live programme: no bar, "LIVE"
@property (nonatomic, readonly) BOOL scrubbing;        // the viewer drags
@property (nonatomic, readonly) double position;       // shown now (the drag's target while dragging)
@property (nonatomic, copy, nullable) void (^onScrub)(double position);   // while dragging
@property (nonatomic, copy, nullable) void (^onSeek)(double position);    // released, tapped, VoiceOver
// the bar's colour: the seek bar of the playing item's theme (the TV's player bar); home's until set
@property (nonatomic, strong) UIColor *fillColor;
@property (nonatomic) BOOL compact;                    // without the time texts (the bar above the tabs)
+ (CGFloat)height;                                     // with the texts
@end

NS_ASSUME_NONNULL_END
