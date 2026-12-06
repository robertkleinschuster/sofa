#import <UIKit/UIKit.h>
#import "SFIPlayback+Private.h"
#import "SFITimeline.h"
#import "SFIConnection.h"

NSNotificationName const SFIPlaybackChanged = @"SFIPlaybackChanged";
NSNotificationName const SFIPlaybackSought = @"SFIPlaybackSought";
NSNotificationName const SFIPlaybackOpened = @"SFIPlaybackOpened";

static const NSTimeInterval kReportEvery = 10;      // while it plays: the TV learns the progress (docs/api.md "Streams")
static NSString *const kOfflineAt = @"sofa.offline.at.";   // + the item's id: where a kept video was left

@implementation SFIPlayback {
    id _clock;                   // the periodic report
    AVPlayerItem *_observed;     // the item whose status is observed
    AVURLAsset *_asset;          // offline: the kept video
    BOOL _scrubbing, _scrubPending;
    double _scrubNext;
    SFIItem *_postedItem;        // what the last SFIPlaybackChanged said
    double _postedDuration;
}

+ (instancetype)shared {
    static SFIPlayback *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [self new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _seekTarget = -1;
        _resumeAt = -1;
        _player = [AVPlayer new];
        _player.allowsExternalPlayback = YES;   // AirPlay: the video to an Apple TV, not only the sound
        [_player addObserver:self forKeyPath:@"timeControlStatus" options:0 context:NULL];
        __weak SFIPlayback *me = self;
        _clock = [_player addPeriodicTimeObserverForInterval:CMTimeMakeWithSeconds(kReportEvery, 1) queue:dispatch_get_main_queue() usingBlock:^(CMTime t) {
            [me reportNow];
        }];
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserver:self selector:@selector(itemEnded:) name:AVPlayerItemDidPlayToEndTimeNotification object:nil];
        [nc addObserver:self selector:@selector(itemStopped:) name:AVPlayerItemFailedToPlayToEndTimeNotification object:nil];
        // the app leaves the front: a kept video remembers where it is (the system may end the app)
        [nc addObserver:self selector:@selector(remember) name:UIApplicationDidEnterBackgroundNotification object:nil];
        // a playback belongs to its Sofa: another Sofa, or none usable, ends it
        [nc addObserver:self selector:@selector(connectionChanged) name:SFIConnectionChanged object:nil];
    }
    return self;
}

#pragma mark Starting

- (void)begin:(SFIItem *)item offline:(AVURLAsset *)asset {
    [self finish];
    _session++;
    _item = item;
    _offline = asset != nil;
    _asset = asset;
    _api = asset ? nil : SFIConnection.shared.api;   // a kept video needs no Sofa
    _live = item.kind == SFIItemLive;
    _failure = nil;
    _ended = NO;
    _seekTarget = -1;
    _resumeAt = -1;
    _hold = NO;
    _played = NO;
    _replaying = NO;
    NSError *e = nil;
    if (![AVAudioSession.sharedInstance setActive:YES error:&e]) NSLog(@"sofa: audio session: %@", e);
    [NSNotificationCenter.defaultCenter postNotificationName:SFIPlaybackOpened object:self];
}

- (void)play:(SFIItem *)item fromStart:(BOOL)fromStart {
    if (!item.stored) { [self begin:item offline:nil]; [self setFailure:@"Dieses Video lässt sich hier nicht abspielen."]; return; }
    [self begin:item offline:nil];
    [self openAt:fromStart ? 0 : -1];
}

- (void)play:(SFIItem *)item at:(double)position {
    [self begin:item offline:nil];
    if (!item.stored) { [self setFailure:@"Dieses Video lässt sich hier nicht abspielen."]; return; }
    [self openAt:item.kind == SFIItemLive ? -1 : MAX(0, position)];
}

- (void)playOffline:(AVURLAsset *)asset item:(SFIItem *)item {
    [self begin:item offline:asset];
    double at = [NSUserDefaults.standardUserDefaults doubleForKey:[kOfflineAt stringByAppendingString:item.itemID ?: @""]];
    [self startItem:[AVPlayerItem playerItemWithAsset:asset] at:at > 1 ? at : 0];
}

// a new player item, sought to `at` (< 0: from where it starts) before it plays
- (void)startItem:(AVPlayerItem *)pi at:(double)at {
    [self observe:pi];
    _ended = NO;
    [_player replaceCurrentItemWithPlayerItem:pi];
    if (at < 0 && _resumeAt >= 0) at = _resumeAt;
    _resumeAt = -1;
    if (at > 1 && !_live) [self seekPlayer:at];
    if (!_hold) [_player play];
    [NSNotificationCenter.defaultCenter postNotificationName:SFIPlaybackSought object:self];
    [self update];
}

- (void)observe:(AVPlayerItem *)pi {
    [self unobserve];
    _observed = pi;
    [pi addObserver:self forKeyPath:@"status" options:0 context:NULL];
    [pi addObserver:self forKeyPath:@"duration" options:0 context:NULL];
}

- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)obj change:(NSDictionary *)change context:(void *)ctx {
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([key isEqualToString:@"status"] && obj == self->_observed && self->_observed.status == AVPlayerItemStatusFailed) [self itemFailed:self->_observed.error];
        else [self update];
    });
}

- (void)itemEnded:(NSNotification *)n {
    if (n.object != _observed) return;
    dispatch_async(dispatch_get_main_queue(), ^{ self->_ended = YES; [self update]; });
}

- (void)itemStopped:(NSNotification *)n {
    if (n.object != _observed) return;
    NSError *error = n.userInfo[AVPlayerItemFailedToPlayToEndTimeErrorKey];
    dispatch_async(dispatch_get_main_queue(), ^{ [self itemFailed:error]; });
}

- (NSArray *)endCards { return _stream.endCards ?: @[]; }

#pragma mark Transport

- (void)resume {
    if (!_item) return;
    if (_failure || (!_stream && !_offline && !_loading)) {   // again: a failure, a hand-over, a stream gone
        double at = _resumeAt >= 0 ? _resumeAt : self.position;
        _failure = nil;
        _hold = NO;
        if (_offline) [self startItem:[AVPlayerItem playerItemWithAsset:_asset] at:at];
        else [self openAt:_live ? -1 : at];
        return;
    }
    _hold = NO;
    if (_ended) { _ended = NO; [self seekTo:0]; }
    NSError *e = nil;
    if (![AVAudioSession.sharedInstance setActive:YES error:&e]) NSLog(@"sofa: audio session: %@", e);
    [_player play];
    [self update];
}

- (void)pause {
    if (_loading) _hold = YES;   // asked to pause while the stream is on its way: it opens paused
    [_player pause];
    [self remember];
    [self update];
}

- (void)toggle { if (self.wantsToPlay) [self pause]; else [self resume]; }

- (void)seekTo:(double)position {
    if (!_player.currentItem || _live) return;
    double t = SFISeekTarget(position, 0, self.duration);
    if (self.handedOver) {   // no stream to seek in: playing again starts there
        _resumeAt = t;
        _ended = NO;
        [NSNotificationCenter.defaultCenter postNotificationName:SFIPlaybackSought object:self];
        [self update];
        return;
    }
    _ended = NO;
    _scrubPending = NO;   // a look still waiting must not follow (and cancel) this seek
    [self seekPlayer:t];
    [NSNotificationCenter.defaultCenter postNotificationName:SFIPlaybackSought object:self];
    [self update];
}

// the player to t exactly; t is the position until this seek - the latest - is through, whether it got
// there or a later look (scrubbing) took over: then the player's own time counts again
- (void)seekPlayer:(double)t {
    _seekTarget = t;
    NSUInteger gen = ++_seekGen, session = _session;
    __weak SFIPlayback *me = self;
    [_player seekToTime:CMTimeMakeWithSeconds(t, 600) toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero completionHandler:^(BOOL done) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SFIPlayback *s = me;
            if (!s || s->_session != session || s->_seekGen != gen) return;   // a later seek rules
            s->_seekTarget = -1;
            [s update];
        });
    }];
}

- (void)skip:(double)delta { [self seekTo:SFISeekTarget(self.position, delta, self.duration)]; }

// one look at a time: the next waits for the one on its way (no queue of stale seeks)
- (void)scrubTo:(double)position {
    if (!_offline || !_player.currentItem) return;   // a stream: every look would fetch a segment
    _scrubNext = position;
    if (_scrubbing) { _scrubPending = YES; return; }
    _scrubbing = YES;
    __weak SFIPlayback *me = self;
    CMTime tol = CMTimeMakeWithSeconds(1, 600);
    [_player seekToTime:CMTimeMakeWithSeconds(position, 600) toleranceBefore:tol toleranceAfter:tol completionHandler:^(BOOL done) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SFIPlayback *s = me;
            if (!s) return;
            s->_scrubbing = NO;
            if (s->_scrubPending) { s->_scrubPending = NO; [s scrubTo:s->_scrubNext]; }
        });
    }];
}

- (void)handOver {
    _resumeAt = self.position;
    if (_loading) {   // the stream on its way is not wanted anymore: its answer is dropped (and closed)
        _session++;
        _loading = NO;
        _hold = NO;
        _seekTarget = -1;
    }
    [_player pause];
    [self closeStream];
    [self update];
}

- (void)close {
    [self finish];
    _item = nil;
    _api = nil;
    _asset = nil;
    _offline = NO;
    _failure = nil;
    [self update];
}

// the current item's end: reported ("closed"), the player emptied
- (void)finish {
    [self remember];
    [self closeStream];
    _session++;
    _loading = NO;
    _scrubPending = NO;
    [_player pause];
    [self unobserve];
    [_player replaceCurrentItemWithPlayerItem:nil];
}

- (void)unobserve {
    [_observed removeObserver:self forKeyPath:@"status"];
    [_observed removeObserver:self forKeyPath:@"duration"];
    _observed = nil;
}

- (void)connectionChanged {
    SFIConnection *c = SFIConnection.shared;
    if (_item && _api && (!c.usable || ![c.host isEqualToString:_api.host])) [self close];
}

// a kept video's position on this device (Sofa never hears of it); near the end it starts over next time
- (void)remember {
    if (!_offline || !_item.itemID) return;
    double at = self.position, d = self.duration;
    NSString *key = [kOfflineAt stringByAppendingString:_item.itemID];
    if (d > 0 && at > d - 30) [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
    else if (at > 1) [NSUserDefaults.standardUserDefaults setDouble:at forKey:key];
}

#pragma mark State

// the stream was ended here (handed over to the TV, or gone): the item stays, its picture paused
- (BOOL)handedOver { return _item && !_offline && !_stream && !_loading && _player.currentItem; }

- (BOOL)positionKnown { return _seekTarget >= 0 || _resumeAt >= 0 || _player.currentItem != nil; }

- (double)position {
    if (_seekTarget >= 0) return _seekTarget;
    if ((!_player.currentItem || self.handedOver) && _resumeAt >= 0) return _resumeAt;
    double t = CMTimeGetSeconds(_player.currentTime);
    return isfinite(t) && t > 0 ? t : 0;
}

- (double)duration {
    if (_live) return 0;
    double d = CMTimeGetSeconds(_player.currentItem.duration);
    if (isfinite(d) && d > 0) return d;
    return _stream.duration > 0 ? _stream.duration : MAX(0, _item.duration);
}

- (BOOL)wantsToPlay {
    SFIPlaybackState s = _state;
    return s == SFIPlaybackPlaying || s == SFIPlaybackBuffering || (s == SFIPlaybackLoading && !_hold);
}

- (void)setFailure:(NSString *)failure {
    _failure = failure;
    _loading = NO;
    _replaying = NO;
    [_player pause];
    [self update];
}

- (SFIPlaybackState)derive {
    if (!_item) return SFIPlaybackNone;
    if (_failure) return SFIPlaybackFailed;
    if (_loading) return _hold ? SFIPlaybackPaused : SFIPlaybackLoading;
    if (!_player.currentItem) return SFIPlaybackPaused;   // handed over: here when the viewer wants it again
    if (_ended) return SFIPlaybackEnded;
    switch (_player.timeControlStatus) {
        case AVPlayerTimeControlStatusPlaying: return SFIPlaybackPlaying;
        case AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate:
            return _player.currentItem.status == AVPlayerItemStatusReadyToPlay && _seekTarget < 0 && !_replaying ? SFIPlaybackBuffering : SFIPlaybackLoading;
        case AVPlayerTimeControlStatusPaused: return SFIPlaybackPaused;
    }
    return SFIPlaybackPaused;
}

// the state now; reported to Sofa and posted when it, the item or the duration changed
- (void)update {
    SFIPlaybackState s = [self derive];
    double d = self.duration;
    if (s == _state && _item == _postedItem && d == _postedDuration) return;
    _state = s;
    _postedItem = _item;
    _postedDuration = d;
    switch (s) {
        case SFIPlaybackPlaying: _played = YES; _replaying = NO; [self report:@"playing"]; break;
        case SFIPlaybackPaused: if (_stream) [self report:@"paused"]; break;
        case SFIPlaybackBuffering: [self report:@"buffering"]; break;
        case SFIPlaybackEnded: [self report:@"ended"]; [self remember]; break;
        default: break;
    }
    [NSNotificationCenter.defaultCenter postNotificationName:SFIPlaybackChanged object:self];
}

- (void)reportNow {
    if (_player.timeControlStatus == AVPlayerTimeControlStatusPlaying) { _reported = nil; [self report:@"playing"]; }
}

@end
