// SFIPlayer - playing an item on this device (docs/ios.md "Playing"): POST /play with the device's
// formats, AVPlayerViewController (system controls, Picture in Picture, AirPlay, Now Playing on the
// lock screen), starting at the stored position; reports to POST /stream/<id> (playing, paused,
// buffering, ended, closed, failed) as the TV learns the progress; a stream that is gone (404/410)
// is played again and sought to where it was (docs/api.md "Client rule").
#import <UIKit/UIKit.h>
#import "SFIModel.h"

@class AVURLAsset;

@interface SFIPlayer : NSObject
// on from where it was (the stream's start: Sofa's resume), or from the start
+ (void)play:(SFIItem *)item from:(UIViewController *)from fromStart:(BOOL)fromStart;
+ (void)tell:(NSString *)message from:(UIViewController *)from;   // an alert with OK
// a video kept on this device (SFIOffline): no stream, no reports; the position is remembered here
+ (void)playOffline:(AVURLAsset *)asset item:(SFIItem *)item from:(UIViewController *)from;
@end
