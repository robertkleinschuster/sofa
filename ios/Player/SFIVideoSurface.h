// SFIVideoSurface - the one picture of SFIPlayback (an AVPlayerLayer) and its Picture in Picture. It moves
// to where the playback is shown: the player screen while it is open, else the thumbnail of the bar above
// the tabs - so Picture in Picture starts by itself when the app goes to the background from any tab
// (canStartPictureInPictureAutomaticallyFromInline). In the background without Picture in Picture the
// layer lets go of the player, so the sound plays on (an attached video layer would pause it).
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const SFIPictureInPictureChanged;   // possible or active changed
extern NSNotificationName const SFIPlayerRestore;             // Picture in Picture back into the app: show the player

@interface SFIVideoSurface : UIView
+ (instancetype)shared;
// a host wants the picture (topmost claim wins while it is in a window); the host keeps the surface's
// frame its own bounds
- (void)claim:(UIView *)host;
- (void)unclaim:(UIView *)host;
- (void)place;                                   // a host appeared or went: the picture to the right one
@property (nonatomic, readonly) BOOL pictureInPicturePossible, pictureInPictureActive;
- (void)togglePictureInPicture;
@end

NS_ASSUME_NONNULL_END
