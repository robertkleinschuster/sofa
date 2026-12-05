// SFLiveTranscode - a live source (a channel's HLS) sent to the web API's client as Sofa's own live HLS
// presentation (docs/streaming.md "Lives"): a client decoding AV1 gets the channel in AV1 - the line to
// the viewer is narrow. One job (SFSegmentJob, live) runs from a little before the live end on, as long as
// the client asks for anything; its fragmented-MP4 segments go into a sliding window (SFLiveWindow), the
// playlist slides with it. The job's own work per segment is measured against the segment's length
// (SFLivePace): an encoder that falls behind real time by a whole segment gives way to the next rendition
// of the plan (AV1 at half the frame rate, then the source's own video) - the player never waits on it.
// Encoding holds the encoder slot (SFEncoderSlot: one device at a time).
#import <Foundation/Foundation.h>
#import "SFLocalHTTP.h"
#import "SFEncoderSlot.h"
@class SFSegmentPlan;

@interface SFLiveTranscode : NSObject <SFEncoderHolder>
// `renditions` (SFWebTranscode planLive:, best first) for a stream; nil + *why while another device's
// playback encodes (one at a time)
+ (instancetype)sessionWithRenditions:(NSArray *)renditions stream:(NSString *)streamID device:(NSString *)device
                                error:(NSString **)why;
// Its job from the live source's start; done(nil) once the first segment is made (the source read, the
// encoder works), done(why) when it can't. Main thread.
- (void)startWithDone:(void (^)(NSString *failure))done;
@property (nonatomic, readonly, copy) NSString *mode;   // the rendition now, as the play answer names it: "libsvtav1+copy"
// The server's queue: GET index.m3u8 / init/<k>.mp4 / s/<n>.m4s
- (void)servePlaylist:(SFHTTPExchange *)x;
- (void)serveInit:(NSUInteger)k to:(SFHTTPExchange *)x;
- (void)serveSegment:(NSUInteger)n to:(SFHTTPExchange *)x;
- (void)dropSegments;   // the stream waits paused: what it made goes (the numbering goes on)
- (void)close;          // the stream ended: the job stops, the segments go
@end
