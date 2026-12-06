#import "SFIPlayerScreen.h"
#import "SFIPlayback.h"
#import "SFIVideoSurface.h"
#import "SFIPlayerControls.h"
#import "SFIPlayerIdleView.h"
#import "SFIPlayerInfoView.h"
#import "SFIEndCardsView.h"
#import "SFIContinuity.h"
#import "SFIConnection.h"
#import "SFIStatus.h"
#import "SFIActions.h"
#import "SFIOpen.h"
#import "SFIGlow.h"
#import "SFITheme.h"

// newer UIKit than iOS 17 is checked by respondsToSelector: (no @available here: SFIRoot.m says why)
#pragma clang diagnostic ignored "-Wunguarded-availability-new"

@implementation SFIPlayerScreen {
    UIView *_videoBox;              // hosts the surface, the controls and the end cards
    SFIPlayerControls *_controls;
    SFIEndCardsView *_endCards;
    SFIPlayerInfoView *_info;
    SFIGlow *_glow;
    SFIPlayerIdleView *_idle;
    BOOL _forcedFull;               // iPad: full screen without turning
    NSTimer *_minute;               // "Endet um" moves on while paused
}

- (instancetype)init {
    if ((self = [super initWithNibName:nil bundle:nil])) self.title = @"Wiedergabe";
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SFITheme.home.background;
    __weak SFIPlayerScreen *me = self;
    _glow = [SFIGlow new];
    [self.view addSubview:_glow];
    _videoBox = [UIView new];
    _videoBox.backgroundColor = UIColor.blackColor;
    _videoBox.clipsToBounds = YES;
    [self.view addSubview:_videoBox];
    _controls = [SFIPlayerControls new];
    _controls.onClose = ^{ [me closePlayback]; };
    _controls.onFullScreen = ^{ [me toggleFullScreen]; };
    _controls.onToTV = ^{ SFIPlayerScreen *s = me; if (s) [SFIContinuity toTVFrom:s]; };
    _controls.onShownChanged = ^(BOOL shown) { SFIPlayerScreen *s = me; if (s) s->_endCards.controlsShown = shown; };
    [_videoBox addSubview:_controls];
    _endCards = [SFIEndCardsView new];   // above the controls: it takes only touches on its tiles
    _endCards.controlsShown = _controls.shown;
    _endCards.onShownChanged = ^(BOOL shown) { SFIPlayerScreen *s = me; if (s) s->_controls.yieldsToEndCards = shown; };
    _endCards.onOpen = ^(SFIEndCard *card) { [me openCard:card]; };
    [_videoBox addSubview:_endCards];
    _info = [SFIPlayerInfoView new];
    _info.onToTV = ^{ SFIPlayerScreen *s = me; if (s) [SFIContinuity toTVFrom:s]; };
    _info.onShow = ^(SFIItem *item) { [me browse:^(UIViewController *from) { [SFIOpen show:item from:from]; }]; };
    _info.menu = ^UIMenu *(SFIItem *item) { SFIPlayerScreen *s = me; return s ? [SFIActions menuFor:item here:nil from:s changed:^(SFIItem *now) {}] : nil; };
    [self.view addSubview:_info];
    _idle = [SFIPlayerIdleView new];
    _idle.onContinueHere = ^{ SFIPlayerScreen *s = me; if (s) [SFIContinuity toPhoneFrom:s]; };
    _idle.onBrowse = ^{ [me browse:nil]; };
    [self.view addSubview:_idle];
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(update) name:SFIPlaybackChanged object:nil];
    [nc addObserver:_idle selector:@selector(update) name:SFIStatusChanged object:nil];
    // turned (landscape is the full screen on a phone)
    [self registerForTraitChanges:@[UITraitVerticalSizeClass.class] withAction:@selector(applyFullScreen)];
    [self update];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [SFIVideoSurface.shared claim:_videoBox];
    [_videoBox sendSubviewToBack:SFIVideoSurface.shared];
    [SFIStatus.shared addListener:self];   // the TV's video for "Auf dem iPhone fortsetzen"
    [self update];
    [self applyFullScreen];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [SFIVideoSurface.shared unclaim:_videoBox];
    [SFIStatus.shared removeListener:self];
    [_minute invalidate];
    _minute = nil;
}

#pragma mark State

- (void)update {
    SFIPlayback *p = SFIPlayback.shared;
    BOOL idle = p.state == SFIPlaybackNone;
    _idle.hidden = !idle;
    _videoBox.hidden = _info.hidden = _glow.hidden = idle;
    if (idle) { [_idle update]; [self.view setNeedsLayout]; return; }
    [_info update];
    [_glow showPicture:p.item.img ?: p.item.imgFallback];
    if (!_minute && self.view.window) {
        __weak SFIPlayerScreen *me = self;
        _minute = [NSTimer scheduledTimerWithTimeInterval:30 repeats:YES block:^(NSTimer *t) { SFIPlayerScreen *s = me; [s->_info updateMeta]; }];
        _minute.tolerance = 5;
    }
    [self.view setNeedsLayout];
}

- (void)closePlayback {
    [SFIPlayback.shared close];
    if (self.fullScreen) [self toggleFullScreen];
    if (self.onClose) self.onClose();
}

// a page from here opens on Start; the playback goes on above the tabs
- (void)browse:(void (^)(UIViewController *from))open {
    if (self.onBrowse) self.onBrowse(open);
}

#pragma mark End cards

// as a tile's tap: a video plays here, a playlist or channel opens its page, follow follows (or stops)
- (void)openCard:(SFIEndCard *)card {
    SFIItem *item = card.item;
    switch (card.kind) {
        case SFIEndCardVideo:
            if (item.drm) { [SFIActions tell:@"Dieses Video ist kopiergeschützt (DRM) und lässt sich mit Sofa nicht abspielen." from:self]; return; }
            [SFIPlayback.shared play:item fromStart:NO];
            return;
        case SFIEndCardPlaylist:
        case SFIEndCardChannel: {
            [self browse:^(UIViewController *from) { [SFIOpen item:item from:from]; }];
            return;
        }
        case SFIEndCardFollow:
            [self toggleFollow:card];
            return;
    }
}

- (void)toggleFollow:(SFIEndCard *)card {
    BOOL follow = ![_endCards followingOf:card];
    [_endCards setFollowing:follow forCard:card];   // at once; the answer confirms it or takes it back
    NSString *t = card.title ?: @"";
    __weak SFIPlayerScreen *me = self;
    [SFIConnection.shared.api post:@"state" body:@{@"item": card.item.stored ?: @{}, @"follow": @(follow)} done:^(NSDictionary *json, NSError *error) {
        SFIPlayerScreen *s = me;
        if (!s) return;
        SFIItem *now = error ? nil : [SFIItem itemWithJSON:json[@"item"]];
        if (!now || !now.followable) {
            [s->_endCards setFollowing:!follow forCard:card];
            [SFIActions toast:error ? [SFIAPI messageOf:error] : @"Diesem Kanal kann hier nicht gefolgt werden." from:s];
            return;
        }
        [s->_endCards setFollowing:now.following forCard:card];
        [SFIActions toast:now.following ? [NSString stringWithFormat:@"Du folgst „%@“ – neue Videos erscheinen unter „Neue Folgen“", t]
                                         : [NSString stringWithFormat:@"„%@“ entfernt", t] from:s];
    }];
}

#pragma mark Full screen

- (BOOL)fullScreen {
    return SFIPlayback.shared.state != SFIPlaybackNone
        && (self.traitCollection.verticalSizeClass == UIUserInterfaceSizeClassCompact || _forcedFull);
}

- (void)toggleFullScreen {
    if (self.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
        _forcedFull = !_forcedFull;
        [UIView animateWithDuration:0.3 animations:^{ [self applyFullScreen]; [self.view layoutIfNeeded]; }];
        return;
    }
    // a phone turns: landscape is the full screen
    BOOL full = self.traitCollection.verticalSizeClass == UIUserInterfaceSizeClassCompact;
    UIWindowSceneGeometryPreferencesIOS *g = [[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:
        full ? UIInterfaceOrientationMaskPortrait : UIInterfaceOrientationMaskLandscapeRight];
    [self.view.window.windowScene requestGeometryUpdateWithPreferences:g errorHandler:^(NSError *e) { NSLog(@"sofa: rotate: %@", e); }];
}

- (void)applyFullScreen {
    BOOL full = self.fullScreen;
    _controls.fullScreen = full;
    UITabBarController *tabs = self.tabBarController;
    if (tabs && self.view.window) {
        if ([tabs respondsToSelector:@selector(setTabBarHidden:animated:)]) [tabs setTabBarHidden:full animated:NO];   // iOS 18
        else tabs.tabBar.hidden = full;
    }
    [self setNeedsStatusBarAppearanceUpdate];
    [self setNeedsUpdateOfHomeIndicatorAutoHidden];
    [self.view setNeedsLayout];
}

- (BOOL)prefersStatusBarHidden { return self.fullScreen; }
- (BOOL)prefersHomeIndicatorAutoHidden { return self.fullScreen; }
- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

#pragma mark Layout

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = self.view.bounds;
    UIEdgeInsets safe = self.view.safeAreaInsets;
    _idle.frame = CGRectMake(0, safe.top, b.size.width, b.size.height - safe.top - safe.bottom);
    SFIVideoSurface *surface = SFIVideoSurface.shared;
    if (self.fullScreen) {
        _videoBox.frame = b;
        _info.hidden = _glow.hidden = YES;
    } else {
        _info.hidden = _glow.hidden = _videoBox.hidden;
        CGFloat w = b.size.width, vh = round(MIN(w * 9 / 16, b.size.height * 0.5));
        _videoBox.frame = CGRectMake(0, safe.top, w, vh);
        CGFloat top = CGRectGetMaxY(_videoBox.frame);
        _glow.frame = CGRectMake(0, top, w, MIN(420, b.size.height - top));
        _info.frame = CGRectMake(0, top, w, b.size.height - top);
        _info.contentInset = UIEdgeInsetsMake(0, 0, safe.bottom, 0);
    }
    _controls.frame = _endCards.frame = _videoBox.bounds;
    if (surface.superview == _videoBox) surface.frame = _videoBox.bounds;
}

@end
