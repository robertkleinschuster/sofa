// SFIContinuity - one playback moving between this device and the TV, the position kept:
// - "Auf dem Fernseher fortsetzen": this device pauses, the TV plays the item from here (POST /tv/play
//   with `at`, asking before it replaces another video). Once the TV has it, this device's stream is
//   ended (Sofa ends it too: one player per video and person) and the player here stays paused, ready
//   to take it back. Kept as it was when the viewer keeps the TV's video.
// - "Auf dem iPhone fortsetzen": this device plays the TV's item from the TV's position now (counted on
//   from the last status), and once it plays (not before: a phone that fails leaves the TV running) the
//   TV stops - as MENU leaves its player: the TV keeps the position in its
//   history, one player per video and person (the mirror of the TV taking a video from the phone).
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const SFIContinuedOnTV;   // the TV took the playback: show the TV

@interface SFIContinuity : NSObject
+ (void)toTVFrom:(UIViewController *)from;
+ (void)toPhoneFrom:(UIViewController *)from;
+ (BOOL)canContinueOnPhone;   // the TV plays something this device can play
@end

NS_ASSUME_NONNULL_END
