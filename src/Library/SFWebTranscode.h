// SFWebTranscode - a playback of the web API's client cut into HLS segments on demand (docs/streaming.md
// "The segmenter"): a source its player can't play as it is (a stored YouTube video's VP9/AV1 + Opus
// WebM tracks, a local MKV) becomes fragmented-MP4 HLS - every track copied where the client decodes its
// codec (AV1, HEVC, H.264, AAC), else encoded (H.264: VideoToolbox, then x264; AAC) - and so does
// an online one the caller wants in fewer bytes (a mediathek's H.264 as AV1: SVT-AV1). Nothing is
// made ahead of need: a job starts at the segment asked for (a seek is a new job), runs a few
// segments ahead of the player and waits, stops when nobody asked for a while; segments are kept in
// memory within a bound and go with the session. One session encodes video at a time.
#import <Foundation/Foundation.h>
#import "SFLocalHTTP.h"
#import "SFSegmentJob.h"
#import "SFEncoderSlot.h"

@interface SFWebTranscode : NSObject <SFEncoderHolder>
// A session for a stream; nil + *why when another device's playback encodes right now (one at a time).
+ (instancetype)sessionWithPlan:(SFSegmentPlan *)plan stream:(NSString *)streamID device:(NSString *)device error:(NSString **)why;
// Its first job from the segment at `seconds`; done(nil) once the init is there (the encoder opened),
// done(why) when it failed. Main thread.
- (void)prepareAt:(double)seconds done:(void (^)(NSString *failure))done;
@property (nonatomic, readonly, copy) NSString *playlist;   // the HLS media playlist (init.mp4, s/<n>.m4s)
@property (nonatomic, readonly) double duration;            // s (the plan's)
@property (nonatomic, readonly, copy) NSString *mode;       // for the log and the answer: "copy+aac", "h264_videotoolbox+copy", ...
// The server's queue: GET init.mp4 / s/<n>.m4s
- (void)serveInit:(SFHTTPExchange *)x;
- (void)serveSegment:(NSUInteger)n to:(SFHTTPExchange *)x;
- (void)close;    // the stream ended: the job stops, the segments go
- (void)dropSegments;   // the stream waits paused: its made segments go (made again when asked for)
+ (NSUInteger)activeJobsForTesting;
@end

@interface SFWebTranscode (Plan)   // SFWebTranscode+Plan.m
// How `video` (+ `audio`, nil: in the video's input) becomes something a client decoding `formats`
// (SFAVHLSCodec names: avc1, hvc1, av01, mp4a) plays. Blocking (a background queue):
// reads the source's headers. nil when it needs no segmenter (*asIs: one MP4 file or an HLS media
// playlist of codecs the client plays) or can't help (*why, for the log). `keyframes` (s): where the video's segments may start, when
// the caller knows them (a fragmented MP4's sidx); else the container's index. The video goes into the
// most efficient codec the client decodes and Sofa encodes, unless the source is as efficient already
// (then copied): the viewer's line is narrow.
+ (SFSegmentPlan *)planVideo:(NSString *)video audio:(NSString *)audio formats:(NSSet *)formats
                   keyframes:(NSArray *)keyframes asIs:(BOOL *)asIs error:(NSString **)why;
// Sofa can send this client something more efficient than H.264 (it decodes AV1, an AV1 encoder works):
// worth sending even an H.264 source the client plays as it is through the segmenter
+ (BOOL)encodesBetterThanH264For:(NSSet *)formats;
+ (int)maxHeightFor:(NSString *)codec;   // the most lines a video is encoded into (avc1 1080, av01 720)
// A live source (`video` + `audio`: live HLS media playlists through the media proxy, read from
// `pool`'s liveStart) for a client decoding `formats`: its renditions, best first (docs/streaming.md
// "Lives") - AV1 at the source's frame rate, AV1 at half of it (a source faster than 30 fps), the
// source's own video copied (when the client decodes it); the audio copied where it is AAC, else AAC.
// nil when there is nothing better than the source to send (*asIs) or it can't be (*why). Blocking.
+ (NSArray *)planLive:(NSString *)video audio:(NSString *)audio formats:(NSSet *)formats pool:(SFAVInputPool *)pool
                 asIs:(BOOL *)asIs error:(NSString **)why;
@end
