#import "SFINowPlaying.h"
#import <MediaPlayer/MediaPlayer.h>
#import "SFIPlayback.h"
#import "SFIImages.h"
#import "SFIInfo.h"

static const double kSkip = 10;

@implementation SFINowPlaying {
    SFIItem *_artFor;          // the item whose picture is loaded (or on its way)
    MPMediaItemArtwork *_art;
}

+ (void)start {
    static SFINowPlaying *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [self new]; [s commands]; });
}

- (instancetype)init {
    if ((self = [super init])) {
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserver:self selector:@selector(update) name:SFIPlaybackChanged object:nil];
        [nc addObserver:self selector:@selector(update) name:SFIPlaybackSought object:nil];
    }
    return self;
}

- (void)commands {
    MPRemoteCommandCenter *c = MPRemoteCommandCenter.sharedCommandCenter;
    SFIPlayback *p = SFIPlayback.shared;
    [c.playCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *e) {
        if (!p.item) return MPRemoteCommandHandlerStatusNoActionableNowPlayingItem;
        [p resume]; return MPRemoteCommandHandlerStatusSuccess;
    }];
    [c.pauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *e) {
        if (!p.item) return MPRemoteCommandHandlerStatusNoActionableNowPlayingItem;
        [p pause]; return MPRemoteCommandHandlerStatusSuccess;
    }];
    [c.togglePlayPauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *e) {
        if (!p.item) return MPRemoteCommandHandlerStatusNoActionableNowPlayingItem;
        [p toggle]; return MPRemoteCommandHandlerStatusSuccess;
    }];
    c.skipForwardCommand.preferredIntervals = @[@(kSkip)];
    c.skipBackwardCommand.preferredIntervals = @[@(kSkip)];
    [c.skipForwardCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *e) {
        if (!p.item || p.live) return MPRemoteCommandHandlerStatusCommandFailed;
        [p skip:kSkip]; return MPRemoteCommandHandlerStatusSuccess;
    }];
    [c.skipBackwardCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *e) {
        if (!p.item || p.live) return MPRemoteCommandHandlerStatusCommandFailed;
        [p skip:-kSkip]; return MPRemoteCommandHandlerStatusSuccess;
    }];
    [c.changePlaybackPositionCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *e) {
        if (!p.item || p.live) return MPRemoteCommandHandlerStatusCommandFailed;
        [p seekTo:((MPChangePlaybackPositionCommandEvent *)e).positionTime]; return MPRemoteCommandHandlerStatusSuccess;
    }];
    // next/previous have no meaning here; the skip buttons take their place
    c.nextTrackCommand.enabled = NO;
    c.previousTrackCommand.enabled = NO;
}

- (void)update {
    SFIPlayback *p = SFIPlayback.shared;
    MPNowPlayingInfoCenter *center = MPNowPlayingInfoCenter.defaultCenter;
    if (!p.item || p.state == SFIPlaybackNone) { center.nowPlayingInfo = nil; _artFor = nil; _art = nil; return; }
    BOOL live = p.live;
    MPRemoteCommandCenter *c = MPRemoteCommandCenter.sharedCommandCenter;
    c.skipForwardCommand.enabled = c.skipBackwardCommand.enabled = c.changePlaybackPositionCommand.enabled = !live;
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    info[MPMediaItemPropertyTitle] = p.item.title ?: @"Sofa";
    NSString *sub = p.item.channel ?: p.item.sub;
    if (sub) info[MPMediaItemPropertyArtist] = sub;
    NSString *app = [SFIInfo.shared app:p.item.source].name;   // where it is from (YouTube, ZDF, ...), as Music's album line
    info[MPMediaItemPropertyAlbumTitle] = app.length ? [@"Sofa · " stringByAppendingString:app] : @"Sofa";
    info[MPNowPlayingInfoPropertyMediaType] = @(MPNowPlayingInfoMediaTypeVideo);
    info[MPNowPlayingInfoPropertyIsLiveStream] = @(live);
    if (!live && p.duration > 0) info[MPMediaItemPropertyPlaybackDuration] = @(p.duration);
    if (!live) info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = @(p.position);
    info[MPNowPlayingInfoPropertyPlaybackRate] = @(p.state == SFIPlaybackPlaying ? 1.0 : 0.0);   // buffering: the bar waits too
    if (p.item.itemID) info[MPNowPlayingInfoPropertyExternalContentIdentifier] = p.item.itemID;
    if (!live && p.duration > 0) info[MPNowPlayingInfoPropertyPlaybackProgress] = @(MIN(1, MAX(0, p.position / p.duration)));
    info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = @1.0;
    if (_art && _artFor == p.item) info[MPMediaItemPropertyArtwork] = _art;
    center.nowPlayingInfo = info;
    [self loadArt:p.item];
}

- (void)loadArt:(SFIItem *)item {
    if (_artFor == item) return;
    _artFor = item;
    _art = nil;
    NSString *path = item.img ?: item.imgFallback;
    if (!path) return;
    __weak SFINowPlaying *me = self;
    [[SFIImages shared] load:path size:CGSizeMake(480, 270) done:^(UIImage *img) {
        SFINowPlaying *s = me;
        if (!s || !img || s->_artFor != item) return;
        s->_art = [[MPMediaItemArtwork alloc] initWithBoundsSize:img.size requestHandler:^UIImage *(CGSize size) { return img; }];
        [s update];
    }];
}

@end
