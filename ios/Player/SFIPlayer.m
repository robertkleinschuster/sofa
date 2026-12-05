#import "SFIPlayer.h"
#import <AVKit/AVKit.h>
#import "SFIConnection.h"
#import "SFIFormats.h"
#import "SFIImages.h"

static const NSTimeInterval kReportEvery = 10;   // while it plays, as the PWA (REPORT_EVERY_MS)

@interface SFIPlayer () <AVPlayerViewControllerDelegate>
@end

@implementation SFIPlayer {
    SFIItem *_item;
    SFIStream *_stream;
    AVPlayer *_player;
    AVPlayerViewController *_controller;
    id _clock;                  // the periodic report
    NSString *_reported;        // the last state reported
    BOOL _played, _closing, _replaying;
    AVPlayerItem *_observed;    // the item whose status is observed
    BOOL _offline;              // a video kept on this device
}

static SFIPlayer *current;      // one playback at a time; it keeps itself alive while it plays

+ (void)play:(SFIItem *)item from:(UIViewController *)from fromStart:(BOOL)fromStart {
    if (!item.stored) { [self tell:@"Dieses Video lässt sich hier nicht abspielen." from:from]; return; }
    [current close];
    SFIPlayer *p = [SFIPlayer new];
    p->_item = item;
    current = p;
    [p open:from at:fromStart ? 0 : -1];
}

+ (void)playOffline:(AVURLAsset *)asset item:(SFIItem *)item from:(UIViewController *)from {
    [current close];
    SFIPlayer *p = [SFIPlayer new];
    p->_item = item;
    p->_offline = YES;
    current = p;
    p->_controller = [AVPlayerViewController new];
    p->_controller.delegate = p;
    p->_controller.allowsPictureInPicturePlayback = YES;
    p->_controller.canStartPictureInPictureAutomaticallyFromInline = YES;
    p->_controller.modalPresentationStyle = UIModalPresentationFullScreen;
    [from presentViewController:p->_controller animated:YES completion:nil];
    AVPlayerItem *pi = [AVPlayerItem playerItemWithAsset:asset];
    pi.externalMetadata = [p metadata];
    p->_player = [AVPlayer playerWithPlayerItem:pi];
    p->_controller.player = p->_player;
    double at = [NSUserDefaults.standardUserDefaults doubleForKey:[@"sofa.offline.at." stringByAppendingString:item.itemID ?: @""]];
    if (at > 1) [p->_player seekToTime:CMTimeMakeWithSeconds(at, 600) toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero];
    [p->_player play];
}

+ (void)tell:(NSString *)message from:(UIViewController *)from {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [from presentViewController:a animated:YES completion:nil];
}

// POST /play; at >= 0: a replay that seeks there (else the stream's own start)
- (void)open:(UIViewController *)from at:(double)at {
    SFIAPI *api = SFIConnection.shared.api;
    if (!_controller) {
        _controller = [AVPlayerViewController new];
        _controller.delegate = self;
        _controller.allowsPictureInPicturePlayback = YES;
        _controller.canStartPictureInPictureAutomaticallyFromInline = YES;
        _controller.modalPresentationStyle = UIModalPresentationFullScreen;
        [from presentViewController:_controller animated:YES completion:nil];
    }
    __weak SFIPlayer *me = self;
    [api post:@"play" body:@{@"item": _item.stored, @"formats": SFIFormats.preferred} done:^(id json, NSError *error) {
        SFIPlayer *s = me;
        if (!s || s->_closing) return;
        SFIStream *stream = error ? nil : [SFIStream streamWithJSON:json];
        if (!stream) { [s fail:error ? [SFIAPI messageOf:error] : @"Sofa hat keinen Stream geschickt."]; return; }
        [s start:stream at:at];
    }];
}

- (void)start:(SFIStream *)stream at:(double)at {
    _stream = stream;
    _reported = nil;
    _replaying = NO;
    NSURL *url = [SFIConnection.shared.api urlForPath:stream.url];
    AVPlayerItem *pi = [AVPlayerItem playerItemWithURL:url];
    pi.externalMetadata = [self metadata];
    [self observe:pi];
    if (!_player) {
        _player = [AVPlayer playerWithPlayerItem:pi];
        _player.allowsExternalPlayback = YES;
        [_player addObserver:self forKeyPath:@"timeControlStatus" options:0 context:NULL];
        __weak SFIPlayer *me = self;
        _clock = [_player addPeriodicTimeObserverForInterval:CMTimeMakeWithSeconds(kReportEvery, 1) queue:dispatch_get_main_queue() usingBlock:^(CMTime t) {
            SFIPlayer *s = me;
            if (s && s->_player.timeControlStatus == AVPlayerTimeControlStatusPlaying) [s report:@"playing" force:YES];
        }];
        _controller.player = _player;
    } else [_player replaceCurrentItemWithPlayerItem:pi];
    double from = at >= 0 ? at : stream.start;
    if (from > 1 && !stream.live) [_player seekToTime:CMTimeMakeWithSeconds(from, 600) toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero];
    [_player play];
}

// the lock screen's and Control Center's title, subtitle and picture
- (NSArray *)metadata {
    NSMutableArray *m = [NSMutableArray array];
    void (^add)(AVMetadataIdentifier, id) = ^(AVMetadataIdentifier key, id value) {
        if (!value) return;
        AVMutableMetadataItem *i = [AVMutableMetadataItem new];
        i.identifier = key;
        i.value = value;
        i.extendedLanguageTag = @"und";
        [m addObject:i];
    };
    add(AVMetadataCommonIdentifierTitle, _item.title ?: _stream.title);
    add(AVMetadataIdentifieriTunesMetadataTrackSubTitle, _item.sub);
    add(AVMetadataCommonIdentifierDescription, _item.plot);
    return m;
}

- (void)observe:(AVPlayerItem *)pi {
    [NSNotificationCenter.defaultCenter removeObserver:self name:nil object:nil];
    [_observed removeObserver:self forKeyPath:@"status"];
    _observed = pi;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(ended:) name:AVPlayerItemDidPlayToEndTimeNotification object:pi];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(failed:) name:AVPlayerItemFailedToPlayToEndTimeNotification object:pi];
    [pi addObserver:self forKeyPath:@"status" options:0 context:NULL];
    // the picture for Now Playing, once loaded
    NSString *art = _item.img ?: _item.imgFallback;
    __weak AVPlayerItem *weakItem = pi;
    if (art) [[SFIImages shared] load:art size:CGSizeMake(320, 180) done:^(UIImage *img) {
        AVPlayerItem *it = weakItem;
        if (!img || !it) return;
        AVMutableMetadataItem *a = [AVMutableMetadataItem new];
        a.identifier = AVMetadataCommonIdentifierArtwork;
        a.value = UIImageJPEGRepresentation(img, 0.85);
        a.dataType = (__bridge NSString *)kCMMetadataBaseDataType_JPEG;
        a.extendedLanguageTag = @"und";
        it.externalMetadata = [it.externalMetadata arrayByAddingObject:a];
    }];
}

- (void)observeValueForKeyPath:(NSString *)key ofObject:(id)obj change:(NSDictionary *)change context:(void *)ctx {
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([key isEqualToString:@"timeControlStatus"]) [self statusChanged];
        else if ([key isEqualToString:@"status"] && [obj isKindOfClass:AVPlayerItem.class] && ((AVPlayerItem *)obj).status == AVPlayerItemStatusFailed)
            [self itemFailed:((AVPlayerItem *)obj).error];
    });
}

- (void)statusChanged {
    switch (_player.timeControlStatus) {
        case AVPlayerTimeControlStatusPlaying: _played = YES; [self report:@"playing" force:NO]; break;
        case AVPlayerTimeControlStatusPaused: if (!_closing) [self report:@"paused" force:NO]; break;
        case AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate: [self report:@"buffering" force:NO]; break;
    }
}

- (void)ended:(NSNotification *)n { [self report:@"ended" force:NO]; }
- (void)failed:(NSNotification *)n { [self itemFailed:n.userInfo[AVPlayerItemFailedToPlayToEndTimeErrorKey]]; }

// a stream that failed after it played: play again from where it was (the stream may be gone)
- (void)itemFailed:(NSError *)error {
    if (_closing || _replaying) return;
    NSString *why = [NSString stringWithFormat:@"%@ %ld: %@", error.domain, (long)error.code, error.localizedDescription];
    [self report:@"failed" error:why];
    if (_played) { [self replay]; return; }
    [self fail:@"Dieses Video lässt sich auf diesem Gerät nicht abspielen."];
}

- (void)replay {
    _replaying = YES;
    double at = CMTimeGetSeconds(_player.currentTime);
    [self open:_controller at:isfinite(at) ? at : 0];
}

- (double)position { double t = CMTimeGetSeconds(_player.currentTime); return isfinite(t) && t > 0 ? t : 0; }
- (double)duration {
    double d = CMTimeGetSeconds(_player.currentItem.duration);
    return isfinite(d) && d > 0 ? d : _stream.duration;
}

- (void)report:(NSString *)state force:(BOOL)force {
    if (!force && [state isEqualToString:_reported]) return;
    [self report:state error:nil];
}

- (void)report:(NSString *)state error:(NSString *)error {
    if (!_stream) return;
    _reported = state;
    NSMutableDictionary *r = [@{@"state": state, @"position": @(self.position)} mutableCopy];
    if (self.duration > 0) r[@"duration"] = @(self.duration);
    if (error) r[@"error"] = error.length > 300 ? [error substringToIndex:300] : error;
    NSString *stream = _stream.streamID;
    __weak SFIPlayer *me = self;
    [SFIConnection.shared.api post:[@"stream/" stringByAppendingString:stream] body:r done:^(id json, NSError *e) {
        NSString *code = [SFIAPI codeOf:e];
        SFIPlayer *s = me;
        // the stream is gone (ended after a long pause): play again where it was, when the viewer plays
        if (s && !s->_closing && ([code isEqualToString:SFIStreamGone] || e.code == 404) && [state isEqualToString:@"playing"]) [s replay];
    }];
}

- (void)fail:(NSString *)message {
    UIViewController *from = _controller.presentingViewController;
    [self close];
    if (from) [from dismissViewControllerAnimated:YES completion:^{ [SFIPlayer tell:message from:from]; }];
}

// the viewer closed the player (or another playback starts): "closed" ends the stream on Sofa
- (void)close {
    if (_closing) return;
    _closing = YES;
    if (_offline) {
        double at = self.position, d = self.duration;
        NSString *key = [@"sofa.offline.at." stringByAppendingString:_item.itemID ?: @""];
        if (d > 0 && at > d - 30) [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
        else [NSUserDefaults.standardUserDefaults setDouble:at forKey:key];
        [_player pause];
        if (current == self) current = nil;
        return;
    }
    [self report:@"closed" error:nil];
    [NSNotificationCenter.defaultCenter removeObserver:self];
    if (_player) {
        [_player pause];
        [_player removeTimeObserver:_clock];
        [_player removeObserver:self forKeyPath:@"timeControlStatus"];
        [_observed removeObserver:self forKeyPath:@"status"];
        _observed = nil;
    }
    if (current == self) current = nil;
}

// --- AVPlayerViewControllerDelegate ---

- (void)playerViewController:(AVPlayerViewController *)pvc willEndFullScreenPresentationWithAnimationCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    [coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> ctx) {
        if (!ctx.isCancelled && !pvc.presentingViewController) [self close];
    }];
}

// Picture in Picture closed with its X (not back into the app): the playback is over
- (void)playerViewControllerDidStopPictureInPicture:(AVPlayerViewController *)pvc {
    dispatch_async(dispatch_get_main_queue(), ^{ if (!pvc.presentingViewController) [self close]; });
}

- (BOOL)playerViewControllerShouldAutomaticallyDismissAtPictureInPictureStart:(AVPlayerViewController *)pvc { return YES; }

- (void)playerViewController:(AVPlayerViewController *)pvc restoreUserInterfaceForPictureInPictureStopWithCompletionHandler:(void (^)(BOOL))done {
    UIViewController *top = UIApplication.sharedApplication.connectedScenes.allObjects.firstObject ?
        ((UIWindowScene *)UIApplication.sharedApplication.connectedScenes.allObjects.firstObject).keyWindow.rootViewController : nil;
    while (top.presentedViewController) top = top.presentedViewController;
    if (top && pvc.presentingViewController == nil) [top presentViewController:pvc animated:YES completion:^{ done(YES); }];
    else done(YES);
}

@end
