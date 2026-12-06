// SFITv - the TV as a target (docs/ios.md "The TV"): play an item there (asking before replacing
// another video - 409 tv_busy - then `replace`), control what it plays (play, pause, stop, seek), and
// press its remote's buttons.
#import <UIKit/UIKit.h>
#import "SFIModel.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFITv : NSObject
// at >= 0: hand over a playback from this device at that position. done(YES) once the TV plays it
// (not called when the viewer keeps the TV's video)
+ (void)play:(SFIItem *)item from:(UIViewController *)from at:(double)at done:(nullable void (^)(BOOL sent))done;
+ (void)control:(NSString *)action from:(UIViewController *)from;   // play pause stop
// seek to `position` (seconds); done gets the TV's state right after it (nil: it failed - told)
+ (void)seek:(double)position from:(UIViewController *)from done:(void (^)(SFITvState *_Nullable now))done;
// a button of the TV's remote (feature tv-remote: up down left right select menu play selecthold
// menuhold volumeup volumedown); a refusal is told
+ (void)press:(NSString *)key from:(UIViewController *)from;
@end

NS_ASSUME_NONNULL_END
