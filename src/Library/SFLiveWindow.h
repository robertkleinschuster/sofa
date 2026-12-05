// SFLiveWindow - the media playlist of a live presentation Sofa makes (SFLiveTranscode, docs/streaming.md
// "Lives"): segments numbered as they are made, the newest `listed` of them in the playlist - a sliding
// window (EXT-X-MEDIA-SEQUENCE) -, the ones that slid out still answered for as long as RFC 8216 6.2.2
// asks (the playlist's length plus a segment), then gone: the memory is a window, never the whole live.
// Every rendition (an encoder, a frame rate, the source's own video) has its own init section; a
// segment after a change opens with EXT-X-DISCONTINUITY and the new EXT-X-MAP. No requests, no
// threads of its own: its owner's queue; tested in tests/units/livewindow.m.
#import <Foundation/Foundation.h>

@interface SFLiveWindow : NSObject
// `listed` segments in the playlist, each about `target` seconds (EXT-X-TARGETDURATION, never lower)
- (instancetype)initWithListed:(NSUInteger)listed target:(double)target;
// A new rendition's init section: the segments added after it belong to it (init/<number>.mp4)
- (NSUInteger)addInit:(NSData *)init;
- (void)addSegment:(NSData *)data seconds:(double)seconds;   // the next number
@property (nonatomic, readonly) NSUInteger nextNumber;      // the number the next segment gets
@property (nonatomic, readonly) NSUInteger listedCount;     // segments in the playlist now
- (NSData *)segment:(NSUInteger)n;                          // nil: not made yet, or gone
- (BOOL)isGone:(NSUInteger)n;                               // made once, no longer kept
- (NSData *)mapSection:(NSUInteger)k;                      // nil: unknown or no segment kept needs it
- (void)dropSegments;                                       // none kept (the numbering goes on)
@property (nonatomic) BOOL ended;                           // the source ended: EXT-X-ENDLIST
@property (nonatomic, readonly) NSUInteger bytes;           // what it holds
- (NSString *)playlist;                                     // nil before the first segment
@end
