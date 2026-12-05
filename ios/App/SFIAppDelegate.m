#import "SFIAppDelegate.h"
#import <AVFoundation/AVFoundation.h>
#import "SFIOffline.h"
#import "SFINowPlaying.h"

@implementation SFIAppDelegate

- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    // playback: plays with the silent switch on and on with the screen locked (UIBackgroundModes audio)
    NSError *e = nil;
    if (![AVAudioSession.sharedInstance setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeMoviePlayback options:0 error:&e])
        NSLog(@"sofa: audio session: %@", e);
    [SFIOffline shared];   // reattaches to downloads the system kept going
    [SFINowPlaying start];   // the lock screen's controls for the playback
    return YES;
}

// a download of the background session finished while the app was gone
- (void)application:(UIApplication *)app handleEventsForBackgroundURLSession:(NSString *)identifier completionHandler:(void (^)(void))done {
    [SFIOffline.shared handleBackgroundEvents:identifier done:done];
}

@end
