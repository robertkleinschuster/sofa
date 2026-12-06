// SFWebTV - "Auf dem Fernseher abspielen" for the web API's client (docs/streaming.md "The TV"). An
// item from the client opens in the TV's own player through the shell's player host, exactly as when chosen with the remote:
// SFPlayerScreen resumes, keeps the history and the marks, autoplays as always. The screen wakes as for
// the phone remote (SFPlayerHost wakeAndFront; playing ends a rest). The client's own stream of that item
// ends first - one player per video and person (YouTube: never a second session of the same video for
// someone who moved it to the TV). Also what the TV plays, for the client's "Am Fernseher", and
// play / pause / stop / seek for it, and its remote's buttons. Main thread.
#import "SFModel.h"
#import "SFPlayerHost.h"

@interface SFWebTV : NSObject
+ (instancetype)shared;
@property (nonatomic, weak) id<SFPlayerHost> host;   // the shell's, at launch; nil = no TV (answers 503)
// Plays `item` on the TV. `at` > 0: from there (a playback handed over from the client); else
// `fromStart` or, as the remote does, from the stored position. Another video playing on the TV is
// replaced only with `replace` - else done(409, {error, busy: {title}}). The same video already playing
// is not reopened (it plays on, at `at` if given). done(200, {tv: -state}) or (status, {error}).
- (void)play:(SFItem *)item fromStart:(BOOL)fromStart at:(NSTimeInterval)at replace:(BOOL)replace device:(NSString *)device
        done:(void (^)(NSInteger status, NSDictionary *answer))done;
// What the TV's player shows: {item, state: playing|paused|buffering|ended|failed, position, duration, live};
// nil = no player on the TV.
- (NSDictionary *)state;
// play | pause | stop (stop leaves the player as MENU does: the position is kept) | seek to `position`
// (seconds, clamped into the video; the player's own seek, as the remote's). Returns nil when done, else
// the error answer with *status: 404 tv_idle (no player), 400 bad_action (unknown), 400 bad_request (seek
// without a position), 409 not_seekable (a live programme).
- (NSDictionary *)control:(NSString *)action position:(NSNumber *)position status:(NSInteger *)status;
// A button of the TV's remote pressed on the client (`/tv/remote`): up down left right select menu play
// (Play/Pause) selecthold menuhold - taken as the Apple Remote's press (SFNavigator sendKey:, waking the
// screen and bringing Sofa to the front as a press does) - and volumeup / volumedown (the volume a 1/16
// step, with its indicator). nil when taken, else the error answer with *status: 400 bad_request (an
// unknown key), 503 not_ready (no TV).
- (NSDictionary *)press:(NSString *)key status:(NSInteger *)status;
@end
