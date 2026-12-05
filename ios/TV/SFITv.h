// SFITv - the TV as a target (docs/ios.md "The TV"): play an item there (asking before replacing
// another video - 409 tv_busy - then `replace`), and control what it plays (play, pause, stop).
#import <UIKit/UIKit.h>
#import "SFIModel.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFITv : NSObject
// at >= 0: hand over a playback from this device at that position
+ (void)play:(SFIItem *)item from:(UIViewController *)from at:(double)at;
+ (void)control:(NSString *)action from:(UIViewController *)from;   // play pause stop
@end

NS_ASSUME_NONNULL_END
