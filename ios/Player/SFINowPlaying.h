// SFINowPlaying - the playback on the lock screen, in Control Center and on headphones and CarPlay-like
// remotes: Now Playing (title, subtitle, picture, duration, position, rate) and the remote commands
// (play, pause, play/pause, ±10 s, seeking on the lock screen's bar) - all on SFIPlayback.
#import <Foundation/Foundation.h>

@interface SFINowPlaying : NSObject
+ (void)start;   // once, at launch
@end
