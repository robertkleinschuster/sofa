#import "SFPlayerScreen.h"
#import "SFMediaProxy.h"
#import "SFSettings.h"
#import "SFLayers.h"
#import "SFStore.h"
#import "SFMPVEngine.h"
#import "SFApp.h"
#import "SFPower.h"
#import "SFPrebuffer.h"

NSString *const SFPlayerStateNotification = @"SFPlayerStateNotification";

#import "SFPlayerScreen+Private.h"
#import "SFPlayerBar.h"

@implementation SFPlayerScreen

- (instancetype)initWithItem:(SFItem *)item queue:(NSArray *)queue index:(NSUInteger)index {
    if ((self = [super initWithTheme:[SFTheme themeNamed:item.source ?: @"home"]])) {
        [[SFPrebuffer shared] suspendForPlayer:self];
        _item = item;
        _queue = queue;
        _index = index;
        _seekBase = -1;
        _esFocus = -1;
    }
    return self;
}

- (void)dealloc { [self teardown]; }

#pragma mark Lifecycle

// How long a start may wait for its playable URL (an app's resolver: watch page, player request, ...)
static const NSTimeInterval kResolveLimit = 45;

- (void)didAppear {
    if (!_engine && !_closing) [self startItem];
    else if (_engine && !_engine.playing && !_ended && !_failed) [self showOSD:YES autoHide:NO];   // back from the info panel, paused: show where we are
    // Ended without a successor while an overlay (info panel) was open: the player stayed so the
    // panel was not pulled away; back on the video now -> leave as an ending video does
    else if (_ended && !_nextTimer && ![self nextItem]) {
        dispatch_async(dispatch_get_main_queue(), ^{ if (self.navigator.top == self && self->_ended && !self->_nextTimer) [self.navigator pop]; });
    }
}

// Leave the player even when an overlay (menu, info panel) is on top of it
- (void)close {
    SFNavigator *nav = self.navigator;
    [nav popAbove:self];
    if (nav.top == self) [nav pop];
}

- (void)willDisappear {
    SFLog(@"player: closed %@ at %.0f s", _item.identifier, [self current]);   // the log shows whether a player was open
    [self saveProgress];
    [self teardown];
    [[NSNotificationCenter defaultCenter] postNotificationName:SFPlayerStateNotification object:self userInfo:@{@"closed": @YES}];
}

- (void)startItem {
    _ended = NO; _failed = NO; _sessionLostPaused = NO;   // a new stream: a new session
    [self esReset];
    if (_item != _lastStartedItem) {
        _reopenedAt = -1; _carryTracks = nil; _subsApplied = NO;
        [_seekTimer invalidate]; _seekTimer = nil; _pendingSeek = 0; _seekBase = -1;   // a jump collected for the previous item
        _lastStartedItem = _item; [self forgetUpNext];
    }
    if (_queue.count && !_explicitQueue && self.remoteListID) _explicitQueue = YES;
    dispatch_async(dispatch_get_main_queue(), ^{ [self postState]; });
    [self updateTitles];
    [self showMessage:@""];
    [self showSpinner:YES];
    [self showOSD:YES autoHide:YES];
    SFItem *it = _item;
    if (it.drm && it.kind != SFItemLive) {       // defense in depth: any path that still lands on DRM
        SFLog(@"player: %@ is DRM-protected - not playable here", it.identifier);
        [self failShowing:SFDRMNotice];
        if ([self nextItem]) { _ended = YES; [self playNext]; }   // queue/autoplay: just move on
        return;
    }
    SFLog(@"player: resolve %@ (%@)", it.title, it.identifier);
    // one resolve per start: a late answer (after the time limit, or of an earlier start) is ignored
    id resolving = _resolving = [NSObject new];
    [it resolveURL:^(NSURL *url, NSError *err) {
        if (self->_closing || it != self->_item || resolving != self->_resolving) return;
        self->_resolving = nil;
        if (!url) {
            SFLog(@"player: resolve failed %@", err);
            [self failWith:err.localizedDescription.length ? err.localizedDescription : nil];
            return;
        }
        self->_holdPaused = self.startPaused;   // new item: paused only if explicitly requested
        [self playURL:url];
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kResolveLimit * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self->_closing || it != self->_item || resolving != self->_resolving) return;
        self->_resolving = nil;
        SFLog(@"player: resolve of %@ gave no answer in %.0f s", it.identifier, kResolveLimit);
        [self failWith:@"Das Video ließ sich nicht abrufen – bitte später noch einmal versuchen."];
    });
}

// The end state of a failed start or stream: the reason on screen, OK leaves (handleKey). A queue,
// playlist or next episode goes on after a moment (one dead entry used to stop a phone playlist);
// a recommendation does not start by itself after an error.
static const NSTimeInterval kFailedMoveOn = 5;
- (void)failShowing:(NSString *)text {
    _failed = YES;
    [self showSpinner:NO];
    SFItem *next = [self nextItem];
    BOOL goOn = next && next != _upNext;
    [self showMessage:[text stringByAppendingString:goOn ? [NSString stringWithFormat:@"\n\nGleich weiter mit „%@“ · OK – zurück", next.title ?: @"…"] : @"\n\nOK – zurück"]];
    [self postState];
    if (!goOn) return;
    SFItem *it = _item;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kFailedMoveOn * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!self->_failed || self->_closing || it != self->_item) return;
        SFLog(@"player: failed - moving on to the next entry");
        [self playNext];
    });
}
- (void)failWith:(NSString *)reason {
    [self failShowing:[@"Wiedergabe fehlgeschlagen\n" stringByAppendingString:reason ?: @"Das Video ließ sich nicht laden – bitte später noch einmal versuchen."]];
}

// One engine since 2026-11-06: mpv (libmpv) plays everything - AVFoundation, the fallback until
// then, rescued no playback in its last days (4 of 4 fallbacks failed the same way) and can't do
// VP9/AV1/Opus or DASH (user decision 2026-11-04 "AVFoundation entfernen", docs/codecs-research.md).
- (void)playURL:(NSURL *)url {
    [self teardownPlayer];
    _openURL = url;
    if (self.startPaused) _holdPaused = YES;
    NSDictionary *src = SFMPVSourceFor(url);
    NSURL *open = url, *audio = nil;
    _openedDash = src[@"video"] != nil;   // separate video/audio tracks (YouTube SABR)
    // a source's file or VOD playlist: through the media store (buffered on disk, docs/media-store.md);
    // a live stream goes to mpv directly (nothing of it is kept)
    if (!_openedDash && _item.identifier && _item.kind != SFItemLive && [SFMediaProxy canServe:url])
        open = [[SFMediaProxy shared] localURLFor:url item:_item.identifier];
    if (_openedDash) {
        open = [NSURL URLWithString:src[@"video"]];
        if (src[@"audio"]) audio = [NSURL URLWithString:src[@"audio"]];
    }
    _servedURL = open; _storedRanges = nil; _storedAsked = 0;
    _engine = [SFMPVEngine new];
    _engine.delegate = self;
    _engine.muted = SFDevMode;   // dev mode: don't disturb anyone
    SFNoAnimate(^{
        for (CALayer *l in [self->_videoHost.sublayers copy]) [l removeFromSuperlayer];
        CALayer *v = self->_engine.videoLayer;
        if (v) { [v removeFromSuperlayer]; v.frame = self->_videoHost.bounds; [self->_videoHost addSublayer:v]; }
    });
    SFLog(@"player: play %@ via %@%@%@", open.isFileURL ? open.path.lastPathComponent : open.host, _engine.engineName,
          _openedDash ? [NSString stringWithFormat:@" (%@p%@ %@, audio %@)", src[@"height"], src[@"fps"], src[@"vcodec"], src[@"alang"] ?: @"?"] : @"",
          [src[@"stored"] boolValue] ? @" from the store" : @"");
    __weak SFPlayerScreen *wself = self;
    // the service behind the app's session streams died: its local URLs are gone - reopen right
    // away instead of waiting for mpv's reconnects and the stall watchdog
    Class<SFApp> app = [SFAppRegistry appForItem:_item];
    NSString *lost = [app respondsToSelector:@selector(playbackSessionLostNotification)] ? [app playbackSessionLostNotification] : nil;
    if (_sabrObs) { [[NSNotificationCenter defaultCenter] removeObserver:_sabrObs]; _sabrObs = nil; }
    if (lost) _sabrObs = [[NSNotificationCenter defaultCenter] addObserverForName:lost object:nil
        queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) {
            [wself sessionServiceLost:n];
        }];
    if (!_powerObs) _powerObs = [[NSNotificationCenter defaultCenter] addObserverForName:SFPowerWillTurnOffNotification object:nil
        queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) {   // switched off: ended (rest), else paused
            [wself remotePause]; [wself saveProgress]; if ([n.userInfo[SFPowerStopPlaybackKey] boolValue]) [wself close]; }];

    NSTimeInterval resume = self.startFromBeginning ? 0 : [[SFStore shared] positionFor:_item.identifier];
    BOOL exact = self.startPosition > 0;
    if (exact) resume = self.startPosition;
    self.startFromBeginning = NO;
    self.startPosition = 0;
    BOOL live = _item.kind == SFItemLive;
    _openResume = live ? 0 : (exact ? resume : (resume > 15 ? resume - 3 : 0));
    BOOL paused = self.startPaused || _holdPaused;
    if ([app respondsToSelector:@selector(playback:startsAt:)]) [app playback:SFMPVSourceFor(open) startsAt:_openResume];
    [_engine openURL:open audioURL:audio start:_openResume exact:exact paused:paused];
    if (!exact && resume > 15 && !live) [self.navigator toast:[NSString stringWithFormat:@"Fortgesetzt bei %@", SFFormatDuration(_openResume)]];   // = actual start point (3 s lead-in)
    if (paused) { self.startPaused = NO; [self showOSD:YES autoHide:NO]; }
    else [self setAssertion:YES];
}

- (id)engineForDiagnostics { return _engine; }

#pragma mark Progress

- (NSTimeInterval)current { return _engine.currentTime; }

// Origin for jumps: while a jump is still in progress the player briefly reports the old
// position - then compute from the last target (otherwise fast forward/back jumps back and forth)
- (NSTimeInterval)seekOrigin {
    if (_engine && !_engine.started) return _openResume;   // before the first frame the position is 0, not the start point
    NSTimeInterval c = [self current];
    if (_seekBase >= 0 && _seekBaseAt && -[_seekBaseAt timeIntervalSinceNow] < 4 && fabs(c - _seekBase) > 1.5) return _seekBase;
    _seekBase = -1;
    return c;
}
- (SFItem *)item { return _item; }
- (NSTimeInterval)currentTime { double c = [self current]; return isnan(c) ? 0 : c; }
- (NSTimeInterval)shownTime { double c = [self seekOrigin]; return isnan(c) ? 0 : c; }
- (BOOL)isPaused { return _engine && !_engine.playing; }
- (NSTimeInterval)duration {
    double d = _engine.duration;
    return d > 0 ? d : _item.duration;
}

- (void)saveProgress {
    if (!_engine || _item.kind == SFItemLive || _failed) return;
    NSTimeInterval c = [self current], d = [self duration];
    if (_ended) c = d;
    if (c > 0 && d > 0) [[SFStore shared] savePosition:c duration:d forItem:_item];
}

- (void)tick {
    NSTimeInterval c = [self current];
    // autoplay: from the halfway point fetch the app's "up next" recommendation (once per video)
    NSTimeInterval dur = [self duration];
    if (dur > 0 && c > dur * 0.5) [self askUpNext];
    if (fabs(c - _lastSaved) > 15) { _lastSaved = c; [self saveProgress]; }
    if (_osdVisible) { [self updateBar]; [self refreshStoredRanges]; }
    [self esUpdate];
    if (_spinner && ![self awaitingPicture]) [self showSpinner:NO];
}

- (void)updateBar {
    NSTimeInterval d = [self duration];
    SFBarMode mode = SFBarModeFor(_item.kind, d);
    NSTimeInterval c = [self seekOrigin];
    NSTimeInterval shown = mode == SFBarVideo && _pendingSeek != 0 ? MAX(0, MIN(d, c + _pendingSeek)) : c;
    CGFloat w = _barBg.bounds.size.width;
    double frac = mode == SFBarLive ? 1 : mode == SFBarVideo ? shown / d : 0;
    double buf = mode == SFBarVideo ? _engine.bufferedUntil / d : 0;
    SFNoAnimate(^{
        self->_barFill.frame = CGRectMake(0, 0, w * frac, U(8));
        self->_barBuffer.frame = CGRectMake(0, 0, w * MIN(1, buf), U(8));
        self->_barKnob.position = CGPointMake(self->_barBg.frame.origin.x + w * frac, CGRectGetMidY(self->_barBg.frame));
        self->_barKnob.hidden = mode != SFBarVideo;
        self->_elapsed.text = SFBarElapsedText(mode, shown);
        self->_remaining.text = mode == SFBarVideo ? [@"−" stringByAppendingString:SFFormatDuration(MAX(1, d - shown))] : @"";
        self->_endsAt.text = mode == SFBarVideo ? [NSString stringWithFormat:@"Endet um %@", SFFormatClock([NSDate dateWithTimeIntervalSinceNow:d - shown])] : @"";
    });
}

#pragma mark OSD

- (void)showOSD:(BOOL)on autoHide:(BOOL)autoHide {
    [_osdTimer invalidate]; _osdTimer = nil;
    if (on) [self updateBar];
    if (on != _osdVisible) {
        _osdVisible = on;
        SFAnimate(on ? SFMotionQuick : SFMotionAway, ^{ self->_osd.opacity = on ? 1 : 0; });
    }
    if (on && autoHide && _engine.playing)
        _osdTimer = [NSTimer scheduledTimerWithTimeInterval:4 target:self selector:@selector(autoHide) userInfo:nil repeats:NO];
}
- (void)autoHide { if (_engine.playing && _pendingSeek == 0) [self showOSD:NO autoHide:NO]; }

- (void)postState {
    [[NSNotificationCenter defaultCenter] postNotificationName:SFPlayerStateNotification object:self];
}

- (NSDictionary *)playbackSource { return _openURL ? SFMPVSourceFor(_openURL) : nil; }

- (SFPlaybackState)playbackState {
    if (_closing || !_item) return SFPlaybackIdle;
    if (_ended) return SFPlaybackEnded;
    if (_failed) return SFPlaybackIdle;
    if (!_engine || _engine.status != SFEngineReady || !_engine.started || _pendingSeek != 0) return SFPlaybackBuffering;
    if (_engine.playing) return _engine.likelyToKeepUp ? SFPlaybackPlaying : SFPlaybackBuffering;
    return SFPlaybackPaused;
}

- (NSArray *)queue { return _queue; }
- (NSUInteger)queueIndex { return _index; }

- (void)updatePauseState {
    [self postState];
    BOOL paused = _engine && !_engine.playing && !_ended && !_failed && _engine.status == SFEngineReady;
    BOOL tiles = [self esEngaged];   // choosing among end screen tiles: no OSD/pause icon over them
    SFAnimate(SFMotionQuick, ^{ self->_pauseIcon.opacity = paused && !tiles ? 1 : 0; });
    if (paused) { if (!tiles) [self showOSD:YES autoHide:NO]; [self setAssertion:NO]; }
    else if (_engine.playing) {
        [self setAssertion:YES];
        if (_osdVisible && !_osdTimer && _pendingSeek == 0)
            _osdTimer = [NSTimer scheduledTimerWithTimeInterval:4 target:self selector:@selector(autoHide) userInfo:nil repeats:NO];
    }
}

- (void)togglePause {
    if (!_engine || _failed) return;
    if (_engine.status != SFEngineReady) {   // still loading: Play/Pause decides how it starts
        BOOL pause = !(self.startPaused || _holdPaused);
        self.startPaused = pause; _holdPaused = pause;
        if (pause) [_engine pause]; else [_engine play];
        SFLog(@"player: %@ while loading", pause ? @"pause" : @"play");
        [self showOSD:YES autoHide:!pause];
        [self postState];
        return;
    }
    self.startPaused = NO; _holdPaused = NO;
    if (_engine.playing) { [_engine pause]; [self saveProgress]; }
    else {
        if ([self reopenLostSessionOnPlay]) return;
        if (_ended) { [self leaveEnd]; [_engine seekTo:0 exact:NO]; }
        [_engine play];
        [self showOSD:YES autoHide:YES];
    }
}

// Back from the end (seek, play again): the up-next countdown and card go, no end flow is pending
- (void)leaveEnd {
    [_nextTimer invalidate]; _nextTimer = nil;
    _nextCard.hidden = YES;
    _esEndDeferred = NO;
    _endWaitsForUpNext = NO;
    _ended = NO;
}
@end
