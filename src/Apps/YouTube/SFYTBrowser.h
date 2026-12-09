// The YouTube engine's browser (docs/youtube-engine.md): Firefox (port firefox-x11) on an invisible
// display of its own (Xvfb, port xorg-server-xvfb), started the way a user starts it - no remote
// agent: YouTube refuses a browser under remote control - on Sofa's engine profile, with the engine
// extension installed and pointed at Sofa's channel. One profile = one identity (cookies, storage).
// No orphans: a watcher ends browser and display when Sofa dies - after a grace in which the next
// Sofa takes the running browser over (an update, a crash: same page, no new attestation) - and a
// later launch ends whatever a run recorded next to the profile, still runs and is not taken over.
#import "SFCore.h"

@interface SFYTBrowser : NSObject
- (instancetype)initWithProfile:(NSString *)profileDir;
@property (nonatomic, readonly) BOOL available;   // Firefox, Xvfb and the built extension are there
@property (nonatomic, readonly) BOOL running;
// Seconds the browser outlives Sofa so that the next Sofa can take it over; 0 (default): it ends
// with Sofa, and a launch never takes one over (dev instances, tests).
@property (nonatomic) int handoverGrace;
// The last launch installed a new extension build: Firefox starts its engine twice then - the first
// document is replaced a moment later (measured 2026-11-07/08). Set by the launch, cleared by the
// engine when it has seen that first start.
@property (atomic) BOOL secondStartPending;
// Takes over the browser an earlier Sofa left running (handoverGrace > 0), or prepares the profile
// (prefs, extension + its config) and starts display and browser, which opens
// https://www.youtube.com/. On a background queue; done on the main queue - adopted: the page was
// already loaded (and its engine possibly started), no new document will report itself.
- (void)launchWithChannelPort:(uint16_t)port token:(NSString *)token done:(void (^)(BOOL ok, BOOL adopted))done;
// Ends browser and display (blocking up to a few seconds), also within the grace. No onExit for a stop.
- (void)stop;
// A user's click on the browser's display (SFYTPointer: trusted events), `rect` in screen pixels.
// done(NO) when no display runs or the click could not be made. Main queue.
- (void)clickInRect:(CGRect)rect done:(void (^)(BOOL ok))done;
// One line per browser process (pid, %cpu, rss, command) - what the browser is doing right now,
// for the log when the page stops answering. Blocking (ps, ~50 ms); nil when it is not running.
- (NSString *)processSnapshot;
// Memory all the browser's processes really use together (MB, top's MEM: SFYTTopMemory.h), their
// resident size into residentMB (ps RSS, for the log); 0 when it is not running. Blocking (ps, top).
- (NSUInteger)memoryUsedMB:(NSUInteger *)residentMB;
// Sofa rests (SFRest): every browser process and the display at background priority - the kernel
// throttles their CPU and disk I/O (PRIO_DARWIN_BG; same user, reversible). Setting it applies it;
// applyPriority applies it again (processes started since, a taken-over or new browser). Both run
// on one serial queue that reads the wanted state when it runs - the last run always sets the
// current one, whatever the order of calls.
@property (atomic) BOOL wantBackground;
- (void)applyPriority;
// As stop, but the processes end on that serial queue (seconds when they are slow): the main thread
// goes on at once; a launch waits until they are gone (one profile).
- (void)stopInBackground;
// The browser or its display ended on its own. Main queue.
@property (nonatomic, copy) void (^onExit)(NSString *why);
@end
