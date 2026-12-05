// SFAVInput - one track of a media source read with libavformat (the FFmpeg libraries libmpv uses,
// bundled in Contents/Frameworks), for the segmenter (SFSegmentJob, docs/streaming.md): a file
// or a local route (Sofa's media proxy, the YouTube engine's stored sessions - http://127.0.0.1),
// only the packets of the chosen stream, every blocking read bounded by a deadline and cancellable
// from another thread. Also what a source is (SFAVProbe): codecs as Apple's HLS names them, size,
// frame rate, duration and the keyframes its index names - read from the container, never guessed.
#import <Foundation/Foundation.h>
#include <libavformat/avformat.h>
#include <libavcodec/avcodec.h>

// The sample entry (RFC 6381) of a codec Apple's HLS plays in fragmented MP4 - avc1, hvc1, av01, mp4a
// (AAC) - the names of the web API's `formats`; nil for any other (the segmenter encodes those: VP9,
// Opus, MPEG-2, AC-3, ...)
NSString *SFAVHLSCodec(enum AVCodecID codec);

@interface SFAVInput : NSObject
// Opens `url` (a path or an http://127.0.0.1 route) and picks the best stream of `type`; nil + *why
// when it can't. Seconds: the bound of every single blocking step (open, a read, a seek).
+ (instancetype)open:(NSString *)url type:(enum AVMediaType)type timeout:(NSTimeInterval)seconds error:(NSString **)why;
// ... a live HLS media playlist (docs/streaming.md "Lives"): read from `segmentsBack` segments before its
// live end on, as the source delivers - never sought (a seek is a no-op: the tracks cut where they start)
+ (instancetype)open:(NSString *)url type:(enum AVMediaType)type timeout:(NSTimeInterval)seconds
           liveStart:(int)segmentsBack error:(NSString **)why;
@property (nonatomic, readonly) BOOL live;
@property (nonatomic, readonly) AVFormatContext *format;
@property (nonatomic, readonly) AVStream *stream;
// The next packet of the stream (the caller unrefs it): 0, AVERROR_EOF or another error
- (int)read:(AVPacket *)packet;
// To the last keyframe at or before `us` (microseconds of the source's timeline); NO on an error
- (BOOL)seek:(int64_t)us;
// Where the source's timeline starts, in the stream's timestamps as µs (SFAVProbe originUs; default 0):
// a position is its timestamp minus this
@property (nonatomic) int64_t originUs;
- (int64_t)microseconds:(int64_t)ts;      // a timestamp of the stream as a position (µs; AV_NOPTS_VALUE stays)
- (int64_t)durationMicroseconds:(int64_t)d;   // a duration in the stream's time base, in µs
// µs spent blocked in reads and seeks so far (waiting for the source, not working): a live job's own
// cost is its time minus this (SFLivePace)
@property (nonatomic, readonly) int64_t waitedUs;
- (void)cancel;                           // any thread: the current and every later read fails
@property (nonatomic, readonly) BOOL cancelled;
// No read or seek of it failed or was cut off (a cancel between reads leaves it whole): another job may
// go on with it after -reuse (the cancel undone)
@property (nonatomic, readonly) BOOL reusable;
- (void)reuse;
@end

// Open inputs kept for the next job of a playback (SFSegmentJob): opening a source again - its headers,
// an HLS playlist and first segment through the media proxy - took ~0.4-0.7 s per track (ORF, measured
// 2026-11-27); the probe's inputs serve the first job, a cancelled job's the next (a seek). At most one
// per source and type; any thread.
@interface SFAVInputPool : NSObject
// > 0: its sources are live HLS playlists, opened that many segments before their live end (SFAVInput)
@property (atomic) int liveStart;
// a kept input of `url` and `type` (reused), else a new one
- (SFAVInput *)open:(NSString *)url type:(enum AVMediaType)type timeout:(NSTimeInterval)seconds error:(NSString **)why;
- (void)keep:(SFAVInput *)input url:(NSString *)url;   // when it is reusable
- (void)drain;                                         // none kept (the playback waits or ended)
@end

// What a source is: its video and audio tracks (`audioURL` nil: the audio is in the video's input)
@interface SFAVProbe : NSObject
+ (instancetype)probeVideo:(NSString *)videoURL audio:(NSString *)audioURL timeout:(NSTimeInterval)seconds error:(NSString **)why;
// ... its inputs opened as `pool` opens them (a live source: its liveStart) and left there for the first job
+ (instancetype)probeVideo:(NSString *)videoURL audio:(NSString *)audioURL pool:(SFAVInputPool *)pool
                   timeout:(NSTimeInterval)seconds error:(NSString **)why;
@property (nonatomic, readonly) enum AVCodecID videoCodec, audioCodec;   // AV_CODEC_ID_NONE: no such track
@property (nonatomic, readonly, copy) NSString *videoTag, *audioTag;     // SFAVHLSCodec (nil: none / not one of Apple's HLS codecs)
// its packets go into MP4 as they are: AAC with its config, or ADTS (MPEG-TS, packed audio) - its
// headers become the config (SFSegmentCopy: aac_adtstoasc)
@property (nonatomic, readonly) BOOL audioCopyable;
@property (nonatomic, readonly) int width, height, bitDepth;
@property (nonatomic, readonly) double fps, duration;                    // frames per second, seconds
@property (nonatomic, readonly) BOOL mp4File;                            // one MP4 file (video + audio) the client's player reads as is
@property (nonatomic, readonly) BOOL hls;                                // an HLS media playlist (the client's player reads it as is)
// The timeline's start in the video's timestamps (µs): a broadcast container's (HLS, MPEG-TS) first
// video timestamp - they don't start at 0 by design (a packager's 10 s, a channel's clock); 0 for a
// file (MP4, WebM: their timestamps are the timeline, edit lists and pre-skip included). The audio of
// a separate rendition shares the video's clock (RFC 8216), so the same origin holds for both.
@property (nonatomic, readonly) int64_t originUs;
// Keyframe times (s, ascending) from the container's index (WebM cues, an MP4's sync samples); nil
// when it names none beyond the first (a fragmented MP4 - its sidx is read by SFWebHLS)
@property (nonatomic, readonly, copy) NSArray *keyframes;
@property (nonatomic, readonly, copy) NSString *summary;                 // for the log: "vp9 1920x1080 60 fps + opus"
// The inputs it opened go to `pool` (the first job goes on with them)
- (void)keepInputsIn:(SFAVInputPool *)pool video:(NSString *)videoURL audio:(NSString *)audioURL;
@end
