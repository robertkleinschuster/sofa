#import "SFIAppDelegate.h"
#import <AVFoundation/AVFoundation.h>

@implementation SFIAppDelegate

- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    // playback: plays with the silent switch on and on with the screen locked (UIBackgroundModes audio)
    NSError *e = nil;
    if (![AVAudioSession.sharedInstance setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeMoviePlayback options:0 error:&e])
        NSLog(@"sofa: audio session: %@", e);
    return YES;
}

@end
