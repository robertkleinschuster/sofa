// SFIPlayback - the one playback on this device (docs/ios.md "Playing"): an item streamed from Sofa
// (POST /play with the device's formats, reported to POST /stream/<id>) or a video kept on the device
// (SFIOffline). One AVPlayer for the app's life: the player screen, the bar above the tabs, Picture in
// Picture and the lock screen all show this one playback. Changes are posted (main thread).
#import <AVFoundation/AVFoundation.h>
#import "SFIModel.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SFIPlaybackState) {
    SFIPlaybackNone,        // nothing to play
    SFIPlaybackLoading,     // asking Sofa, opening the stream, the first picture
    SFIPlaybackPlaying,
    SFIPlaybackPaused,
    SFIPlaybackBuffering,   // should play, waits for media
    SFIPlaybackEnded,
    SFIPlaybackFailed,      // `failure` says why
};

extern NSNotificationName const SFIPlaybackChanged;   // the state, the item or the duration changed
extern NSNotificationName const SFIPlaybackSought;    // the position jumped (a seek, a new start)
extern NSNotificationName const SFIPlaybackOpened;    // the viewer chose something to play: show the player

@interface SFIPlayback : NSObject
+ (instancetype)shared;
@property (nonatomic, readonly) AVPlayer *player;
@property (nonatomic, readonly, nullable) SFIItem *item;
@property (nonatomic, readonly) SFIPlaybackState state;
@property (nonatomic, readonly, nullable) NSString *failure;   // German, for the viewer
@property (nonatomic, readonly) BOOL offline;                   // a video kept on this device
@property (nonatomic, readonly) BOOL live;
@property (nonatomic, readonly) BOOL wantsToPlay;               // playing, or on its way to (loading, buffering)
@property (nonatomic, readonly) double position;                // seconds; a seek's target until it is there
// NO while the first /play is on its way without a start of its own (Sofa's stored position, not known
// here yet): `position` is 0 then, not where the playback will start
@property (nonatomic, readonly) BOOL positionKnown;
@property (nonatomic, readonly) double duration;                // seconds; 0 = not known (yet), live
@property (nonatomic, readonly) NSArray *endCards;              // SFIEndCard of the open stream (none offline)

// on from Sofa's stored position, or from the start
- (void)play:(SFIItem *)item fromStart:(BOOL)fromStart;
// a playback continued from elsewhere (the TV) at its position
- (void)play:(SFIItem *)item at:(double)position;
- (void)playOffline:(AVURLAsset *)asset item:(SFIItem *)item;

- (void)resume;                 // play; after the end from the start, after a failure or a hand-over: again
- (void)pause;
- (void)toggle;
- (void)seekTo:(double)position;
- (void)skip:(double)delta;
// while the viewer drags the scrubber: a video on this device shows the spot at once (keyframes);
// a stream waits for the release (seekTo:) - every look would fetch a segment
- (void)scrubTo:(double)position;
// handed over to the TV: paused, its stream ended (the TV takes the item); playing again here opens a
// fresh stream where it was
- (void)handOver;
// the viewer is done: the stream is closed and nothing is shown
- (void)close;
@end

NS_ASSUME_NONNULL_END
