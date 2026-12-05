// Shared by SFWebStreams.m (opening, reports, lifetime) and SFWebStreams+Serve.m (the media routes).
#import "SFWebStreams.h"
#import "SFApp.h"
#import "SFWebHLS.h"
#import "SFWebTranscode.h"

typedef NS_ENUM(NSInteger, SFWebStreamKind) {
    SFWebStreamDash,       // a video + audio pair of fragmented MP4 tracks -> HLS (SFWebHLS)
    SFWebStreamHLS,        // a local HLS playlist (media proxy, engine lives) -> relayed, URIs rewritten
    SFWebStreamFile,       // a local route serving one file (media proxy, the store)
    SFWebStreamLocalFile,  // a file on this disk (an old download)
    SFWebStreamSegmented,  // cut into HLS segments on demand, tracks copied or encoded (SFWebTranscode)
};

@interface SFWebStream : NSObject
@property (nonatomic, copy) NSString *identifier, *device;
@property (nonatomic, strong) SFItem *item;
@property (nonatomic, copy) NSDictionary *source;      // the resolver's stream description (SFMPVSourceFor)
@property (nonatomic) SFWebStreamKind kind;
@property (nonatomic, strong) NSURL *upstream;         // file: its route or path; HLS: the root playlist
@property (nonatomic, strong) NSURL *video, *audio;    // dash: the tracks' routes
@property (nonatomic, copy) NSString *master, *videoPlaylist, *audioPlaylist;   // dash
@property (nonatomic, copy) NSArray *prefixes;         // local URLs this stream may reach (route prefixes)
@property (nonatomic, strong) NSURL *proxied;          // a media proxy session opened for it (released at the end)
@property (nonatomic, strong) SFWebTranscode *transcode;   // segmented: its session (closed at the end)
@property (nonatomic) BOOL live, saved, everSaved, everPlayed;
@property (atomic) BOOL paused;                        // its last report said "paused" (it may stay unused longer)
@property (atomic) NSTimeInterval lastUsed;
@property (nonatomic) NSUInteger requestsSeen;          // media requests so far (the first are logged)
@property (nonatomic) NSTimeInterval opened;            // when it was asked for (its start time counts from here)
// What the viewer waited for, from its reports (only on a change, not every periodic report): the
// first picture after `opened`, and how long each "buffering" lasted until it played again. nil: nothing new.
- (NSString *)waitedFor:(NSString *)state position:(double)position;
@end

@interface SFWebStreams ()
- (SFWebStream *)streamWithID:(NSString *)identifier;   // any queue; notes it as used
- (double)startOf:(SFWebStream *)s;                      // where its playback begins (the stored position, as the TV resumes)
- (void)opened:(SFWebStream *)s app:(Class<SFApp>)app duration:(NSTimeInterval)duration
          done:(void (^)(NSDictionary *, NSInteger, NSString *, NSString *))done;
@end

@interface SFWebStreams (Transcode)   // SFWebStreams+Transcode.m
// `s` (video + audio: paths or local URLs; audio nil: in the video's input) as HLS segments for the client
// decoding `formats`, when the segmenter is needed and can help: done(YES) with `s` segmented (its
// session's init made - the encoder works). done(NO, asIs): the source plays as it is (asIs) or the
// segmenter can't help (*why): the caller goes on as before. The codec: SFWebTranscode's planVideo (the
// most efficient the client decodes). Main thread.
- (void)segment:(SFWebStream *)s video:(NSString *)video audio:(NSString *)audio keyframes:(NSArray *)keyframes
        formats:(NSSet *)formats done:(void (^)(BOOL segmented, BOOL asIs, NSString *why))done;
// An HLS presentation on demand (`s` HLS: ORF's, online or stored) for a client Sofa can send something
// better than H.264 (SFWebTranscode encodesBetterThanH264For:): the
// variant the media proxy keeps (the best up to 720 lines, the AV1 cap) and its default audio rendition re-encoded by
// the segmenter; done(NO) leaves `s` as the playlist. Main thread.
- (void)segmentHLS:(SFWebStream *)s formats:(NSSet *)formats done:(void (^)(BOOL segmented))done;
@end
