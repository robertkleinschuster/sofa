#import "SFIPlayerScreen.h"
#import "SFIPlayback.h"
#import "SFIVideoSurface.h"
#import "SFIPlayerControls.h"
#import "SFIPlayerIdleView.h"
#import "SFIContinuity.h"
#import "SFIStatus.h"
#import "SFITimeline.h"
#import "SFITheme.h"
#import "SFIMetrics.h"

// newer UIKit than iOS 17 is checked by respondsToSelector: (no @available here: SFIRoot.m says why)
#pragma clang diagnostic ignored "-Wunguarded-availability-new"

@implementation SFIPlayerScreen {
    UIView *_videoBox;              // hosts the surface and the controls
    SFIPlayerControls *_controls;
    UIScrollView *_info;
    UILabel *_title, *_meta, *_plot;
    UIButton *_toTV;
    SFIPlayerIdleView *_idle;
    BOOL _forcedFull;               // iPad: full screen without turning
    NSTimer *_minute;               // "Endet um" moves on while paused
}

- (instancetype)init {
    if ((self = [super initWithNibName:nil bundle:nil])) self.title = @"Wiedergabe";
    return self;
}

- (UILabel *)label:(UIFont *)font color:(UIColor *)color lines:(NSInteger)lines {
    UILabel *l = [UILabel new];
    l.font = font; l.textColor = color; l.numberOfLines = lines;
    return l;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SFITheme.home.background;
    _videoBox = [UIView new];
    _videoBox.backgroundColor = UIColor.blackColor;
    _videoBox.clipsToBounds = YES;
    [self.view addSubview:_videoBox];
    _controls = [SFIPlayerControls new];
    __weak SFIPlayerScreen *me = self;
    _controls.onClose = ^{ [me closePlayback]; };
    _controls.onFullScreen = ^{ [me toggleFullScreen]; };
    _controls.onToTV = ^{ SFIPlayerScreen *s = me; if (s) [SFIContinuity toTVFrom:s]; };
    [_videoBox addSubview:_controls];
    _info = [UIScrollView new];
    _info.alwaysBounceVertical = YES;
    [self.view addSubview:_info];
    _title = [self label:[UIFont systemFontOfSize:21 weight:UIFontWeightBold] color:SFITheme.home.text lines:3];
    _title.accessibilityTraits = UIAccessibilityTraitHeader;
    _meta = [self label:[UIFont systemFontOfSize:14 weight:UIFontWeightRegular] color:SFITheme.home.textDim lines:2];
    _plot = [self label:[SFITheme.home type:SFITypeBody] color:SFITheme.home.textDim lines:0];
    UIButtonConfiguration *c = [UIButtonConfiguration filledButtonConfiguration];
    c.title = @"Auf dem Fernseher fortsetzen";
    c.image = [UIImage systemImageNamed:@"tv"];
    c.imagePadding = 8;
    c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    c.baseBackgroundColor = SFITheme.home.surface;
    c.baseForegroundColor = SFITheme.home.text;
    _toTV = [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(UIAction *a) {
        SFIPlayerScreen *s = me;
        if (s) [SFIContinuity toTVFrom:s];
    }]];
    for (UIView *v in @[_title, _meta, _toTV, _plot]) [_info addSubview:v];
    _idle = [SFIPlayerIdleView new];
    _idle.onContinueHere = ^{ SFIPlayerScreen *s = me; if (s) [SFIContinuity toPhoneFrom:s]; };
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
    _videoBox.hidden = _info.hidden = idle;
    if (idle) { [_idle update]; [self.view setNeedsLayout]; return; }
    _title.text = p.item.title;
    _plot.text = p.item.plot;
    [self updateMeta];
    _toTV.hidden = !p.item.stored;
    if (!_minute && self.view.window) {
        __weak SFIPlayerScreen *me = self;
        _minute = [NSTimer scheduledTimerWithTimeInterval:30 repeats:YES block:^(NSTimer *t) { [me updateMeta]; }];
        _minute.tolerance = 5;
    }
    [self.view setNeedsLayout];
}

// the channel or subtitle, and when it ends if it played on from now
- (void)updateMeta {
    SFIPlayback *p = SFIPlayback.shared;
    NSMutableArray *parts = [NSMutableArray array];
    NSString *who = p.item.channel ?: p.item.sub;
    if (who.length) [parts addObject:who];
    if (p.live) [parts addObject:@"Live"];
    else if (p.duration > 0 && p.state != SFIPlaybackEnded && p.state != SFIPlaybackFailed)
        [parts addObject:SFIEndsAtText(p.duration - p.position, NSDate.date)];
    if (p.offline) [parts addObject:@"Auf dem iPhone"];
    _meta.text = [parts componentsJoinedByString:@" · "];
}

- (void)closePlayback {
    [SFIPlayback.shared close];
    if (self.fullScreen) [self toggleFullScreen];
    if (self.onClose) self.onClose();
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
        _controls.frame = b;
        if (surface.superview == _videoBox) surface.frame = _videoBox.bounds;
        _info.hidden = YES;
        return;
    }
    _info.hidden = _videoBox.hidden;
    CGFloat w = b.size.width, vh = round(MIN(w * 9 / 16, b.size.height * 0.5));
    _videoBox.frame = CGRectMake(0, safe.top, w, vh);
    _controls.frame = _videoBox.bounds;
    if (surface.superview == _videoBox) surface.frame = _videoBox.bounds;
    CGFloat top = CGRectGetMaxY(_videoBox.frame);
    _info.frame = CGRectMake(0, top, w, b.size.height - top);
    _info.contentInset = UIEdgeInsetsMake(0, 0, safe.bottom, 0);
    CGFloat m = SFIMetrics.margin + 4, cw = MIN(w - 2 * m, 640), x = (w - cw) / 2, y = 18;
    CGFloat th = [_title sizeThatFits:CGSizeMake(cw, CGFLOAT_MAX)].height;
    _title.frame = CGRectMake(x, y, cw, th); y += th + 6;
    CGFloat mh = [_meta sizeThatFits:CGSizeMake(cw, CGFLOAT_MAX)].height;
    _meta.frame = CGRectMake(x, y, cw, mh); y += mh + 18;
    if (!_toTV.hidden) { _toTV.frame = CGRectMake(x, y, cw, 48); y += 48 + 22; }
    CGFloat ph = _plot.text.length ? [_plot sizeThatFits:CGSizeMake(cw, CGFLOAT_MAX)].height : 0;
    _plot.frame = CGRectMake(x, y, cw, ph); y += ph + 24;
    _info.contentSize = CGSizeMake(w, y);
}

@end
