// SFIPlayback's parts (SFIPlayback.m: the player and its state; SFIPlayback+Stream.m: Sofa's stream and
// the reports) share these.
#import "SFIPlayback.h"
#import "SFIModel.h"

@interface SFIPlayback () {
    @package
    SFIStream *_stream;          // nil: none open (offline, loading, handed over)
    NSUInteger _session;         // per opened item: a late answer of an earlier one is ignored
    NSString *_reported;         // the last state reported
    BOOL _played;                // this stream has played (a later failure replays it)
    BOOL _replaying;
    BOOL _loading;               // POST /play on its way
    BOOL _ended;
    BOOL _hold;                  // paused before it could play: opens paused
    double _seekTarget;          // >= 0 while a seek is on its way
    double _resumeAt;            // >= 0: where a fresh stream starts (a hand-over, a replay)
}
- (void)setFailure:(NSString *)failure;
- (void)update;                  // derive the state, post it
- (BOOL)handedOver;              // its stream ended here, the picture stays (playing again opens one)
- (void)startItem:(AVPlayerItem *)pi at:(double)at;   // at < 0: from where it is
- (void)reportNow;               // the periodic report while playing
@end

@interface SFIPlayback (Stream)   // SFIPlayback+Stream.m
- (void)openAt:(double)at;       // POST /play; at >= 0 seeks there, else the stream's start
- (void)report:(NSString *)state;
- (void)reportFailure:(NSString *)error;
- (void)closeStream;             // "closed"
- (void)itemFailed:(NSError *)error;
- (void)replay;                  // the stream again, where it was
@end
