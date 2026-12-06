// SFITvNowCard - what the TV plays, as a remote (as Music's Now Playing): the picture large, the state,
// title, channel and "Endet um", the scrubber like the player's (the TV's position counted on between
// status answers - SFITvClock - dragging seeks the TV), −10 s, the big play/pause, +10 s, "Auf dem iPhone
// fortsetzen" and Beenden. A seek shows its target at once; status
// answers that overtake it are ignored until the TV has answered the seek.
#import <UIKit/UIKit.h>
#import "SFIModel.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFITvNowCard : UIView
- (instancetype)initWithHost:(UIViewController *)host;   // the screen it is on (notes, alerts)
- (void)showState:(SFITvState *)tv at:(NSTimeInterval)uptime;
- (CGFloat)heightForWidth:(CGFloat)width;
@end

NS_ASSUME_NONNULL_END
