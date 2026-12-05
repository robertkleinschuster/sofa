// SFLivePace - whether a live encoder keeps up with its source (SFLiveTranscode, docs/streaming.md "Lives"):
// per segment, the job's own work (its time minus the time its reads waited for the source) against the
// segment's length. Work beyond the length is time the encoder fell behind; time left over pays it back,
// never banks ahead. Once it is behind by a whole segment it is too slow for real time - measured, not
// guessed: the player keeps three segments from the live end (RFC 8216 6.3.3), one of them is spent,
// two are left for the next rendition to take over. Pure; tested in tests/units/livewindow.m.
#import <Foundation/Foundation.h>

@interface SFLivePace : NSObject
- (instancetype)initWithSegment:(double)seconds;
// one segment made: YES when the encoder is now a whole segment behind
- (BOOL)madeSeconds:(double)seconds cost:(double)cost;
@property (nonatomic, readonly) double behind;   // s behind real time
@property (nonatomic, readonly) double speed;    // the last segment: its length / its work
@end
