// SFWebAmbient - the TV's picture as light for a lamp behind it (`GET /api/v1/tv/ambient?since=`,
// docs/api.md "The TV's picture as light"): {gen, state, color, luma, screen, room}, long-polled as /status.
// While a client asks (until kActive after its last request) and the TV plays, the player's frames are
// sampled (SFFrameSampler: reduced on the GPU, read back without waiting), measured on a background
// queue (SFAmbientColor) and smoothed; the display's brightness and the room's light (SFRoomLight, smoothed)
// are read every kScreenEvery. A new generation comes at a clearly visible change - the state, the picture,
// the screen, the room - and at most every
// kMinGap; waiting clients get it at once, else after 25 s the current one. Main thread.
#import "SFLocalHTTP.h"

@interface SFWebAmbient : NSObject
+ (instancetype)shared;
// Main thread; answers on the exchange's queue.
- (void)answer:(SFHTTPExchange *)x since:(NSString *)since;
@end
