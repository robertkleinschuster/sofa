#import "SFIPlayerControls.h"
#import <AVKit/AVKit.h>
#import "SFIPlayback.h"
#import "SFIVideoSurface.h"
#import "SFIScrubber.h"
#import "SFITimeline.h"
#import "SFITheme.h"

static const NSTimeInterval kHideAfter = 3.5;
static const double kSkip = 10;

@implementation SFIPlayerControls {
    UIView *_scrim;
    UIButton *_close, *_pip, *_full, *_tv, *_back, *_play, *_forward, *_retry;
    AVRoutePickerView *_route;
    UILabel *_title, *_failure;
    UIActivityIndicatorView *_spinner;
    SFIScrubber *_scrubber;
    UILabel *_skipLeft, *_skipRight;
    NSTimer *_hide;
    BOOL _shown;
    UISelectionFeedbackGenerator *_tick;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _tick = [UISelectionFeedbackGenerator new];
        _scrim = [UIView new];
        _scrim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.42];
        _scrim.userInteractionEnabled = NO;
        [self addSubview:_scrim];
        __weak SFIPlayerControls *me = self;
        SFIPlayback *p = SFIPlayback.shared;
        _close = [self button:@"xmark" size:18 label:@"Wiedergabe beenden" action:^{ SFIPlayerControls *s = me; if (s.onClose) s.onClose(); }];
        _tv = [self button:@"tv" size:18 label:@"Auf dem Fernseher fortsetzen" action:^{ SFIPlayerControls *s = me; if (s.onToTV) s.onToTV(); }];
        _pip = [self button:@"pip.enter" size:18 label:@"Bild-in-Bild" action:^{ [SFIVideoSurface.shared togglePictureInPicture]; }];
        _full = [self button:@"arrow.up.left.and.arrow.down.right" size:17 label:@"Vollbild" action:^{ SFIPlayerControls *s = me; if (s.onFullScreen) s.onFullScreen(); }];
        _back = [self button:@"gobackward.10" size:26 label:@"10 Sekunden zurück" action:^{ [me skip:-kSkip]; }];
        _play = [self button:@"pause.fill" size:38 label:@"Pause" action:^{ [p toggle]; [me show]; }];
        _forward = [self button:@"goforward.10" size:26 label:@"10 Sekunden vor" action:^{ [me skip:kSkip]; }];
        _route = [AVRoutePickerView new];
        _route.tintColor = UIColor.whiteColor;
        _route.activeTintColor = SFITheme.home.accent;
        _route.prioritizesVideoDevices = YES;
        _route.accessibilityLabel = @"AirPlay";
        [self addSubview:_route];
        _title = [UILabel new];
        _title.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
        _title.textColor = UIColor.whiteColor;
        [self addSubview:_title];
        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
        _spinner.color = UIColor.whiteColor;
        _spinner.hidesWhenStopped = YES;
        [self addSubview:_spinner];
        _failure = [UILabel new];
        _failure.font = [SFITheme.home type:SFITypeBody];
        _failure.textColor = UIColor.whiteColor;
        _failure.numberOfLines = 3;
        _failure.textAlignment = NSTextAlignmentCenter;
        [self addSubview:_failure];
        UIButtonConfiguration *rc = [UIButtonConfiguration filledButtonConfiguration];
        rc.title = @"Erneut versuchen";
        rc.image = [UIImage systemImageNamed:@"arrow.clockwise"];
        rc.imagePadding = 6;
        rc.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        rc.baseBackgroundColor = [UIColor colorWithWhite:1 alpha:0.2];
        rc.baseForegroundColor = UIColor.whiteColor;
        _retry = [UIButton buttonWithConfiguration:rc primaryAction:[UIAction actionWithHandler:^(UIAction *a) { [p resume]; }]];
        [self addSubview:_retry];
        _scrubber = [SFIScrubber new];
        _scrubber.onScrub = ^(double t) { [p scrubTo:t]; [me keepShown]; };
        _scrubber.onSeek = ^(double t) { [p seekTo:t]; [me show]; };
        [self addSubview:_scrubber];
        _skipLeft = [self skipLabel:@"gobackward.10"];
        _skipRight = [self skipLabel:@"goforward.10"];
        UITapGestureRecognizer *two = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(doubleTap:)];
        two.numberOfTapsRequired = 2;
        UITapGestureRecognizer *one = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap:)];
        [one requireGestureRecognizerToFail:two];
        [self addGestureRecognizer:two];
        [self addGestureRecognizer:one];
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserver:self selector:@selector(update) name:SFIPlaybackChanged object:nil];
        [nc addObserver:self selector:@selector(update) name:SFIPlaybackSought object:nil];
        [nc addObserver:self selector:@selector(updatePiP) name:SFIPictureInPictureChanged object:nil];
        _shown = YES;
        [self update];
        [self updatePiP];
    }
    return self;
}

- (UIButton *)button:(NSString *)symbol size:(CGFloat)size label:(NSString *)label action:(void (^)(void))action {
    UIButtonConfiguration *c = [UIButtonConfiguration plainButtonConfiguration];
    c.image = [UIImage systemImageNamed:symbol];
    c.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightSemibold];
    c.baseForegroundColor = UIColor.whiteColor;
    c.contentInsets = NSDirectionalEdgeInsetsZero;
    UIButton *b = [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(UIAction *a) { action(); }]];
    b.accessibilityLabel = label;
    b.pointerInteractionEnabled = YES;
    [self addSubview:b];
    return b;
}

- (UILabel *)skipLabel:(NSString *)symbol {
    UILabel *l = [UILabel new];
    NSTextAttachment *a = [NSTextAttachment textAttachmentWithImage:[[UIImage systemImageNamed:symbol withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:30 weight:UIImageSymbolWeightSemibold]] imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal]];
    l.attributedText = [NSAttributedString attributedStringWithAttachment:a];
    l.textAlignment = NSTextAlignmentCenter;
    l.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    l.clipsToBounds = YES;
    l.alpha = 0;
    l.isAccessibilityElement = NO;
    [self addSubview:l];
    return l;
}

#pragma mark State

- (void)update {
    SFIPlayback *p = SFIPlayback.shared;
    SFIPlaybackState st = p.state;
    BOOL failed = st == SFIPlaybackFailed;
    BOOL waiting = st == SFIPlaybackLoading || st == SFIPlaybackBuffering;
    _title.text = p.item.title;
    if (waiting) [_spinner startAnimating]; else [_spinner stopAnimating];
    _play.hidden = waiting || failed;
    _back.hidden = _forward.hidden = failed || p.live;
    _failure.hidden = _retry.hidden = !failed;
    _failure.text = p.failure;
    _scrubber.hidden = failed;
    _scrubber.live = p.live;
    _scrubber.fillColor = [SFITheme named:p.item.theme].seekBar;   // the TV's player bar in the item's app
    if (!_scrubber.scrubbing) [_scrubber setPosition:p.position duration:p.duration running:st == SFIPlaybackPlaying];
    BOOL playing = p.wantsToPlay;
    UIButtonConfiguration *c = _play.configuration;
    c.image = [UIImage systemImageNamed:st == SFIPlaybackEnded ? @"arrow.counterclockwise" : playing ? @"pause.fill" : @"play.fill"];
    _play.configuration = c;
    _play.accessibilityLabel = st == SFIPlaybackEnded ? @"Noch einmal abspielen" : playing ? @"Pause" : @"Abspielen";
    if (!self.autoHides) [self show:NO];   // paused, loading, ended, failed: the controls stay
    else if (!_hide && _shown) [self scheduleHide];
    [self setNeedsLayout];
}

- (void)updatePiP {
    SFIVideoSurface *v = SFIVideoSurface.shared;
    _pip.hidden = !AVPictureInPictureController.isPictureInPictureSupported;
    _pip.enabled = v.pictureInPicturePossible || v.pictureInPictureActive;
    UIButtonConfiguration *c = _pip.configuration;
    c.image = [UIImage systemImageNamed:v.pictureInPictureActive ? @"pip.exit" : @"pip.enter"];
    _pip.configuration = c;
}

- (void)setFullScreen:(BOOL)fullScreen {
    _fullScreen = fullScreen;
    UIButtonConfiguration *c = _full.configuration;
    c.image = [UIImage systemImageNamed:fullScreen ? @"arrow.down.right.and.arrow.up.left" : @"arrow.up.left.and.arrow.down.right"];
    _full.configuration = c;
    _full.accessibilityLabel = fullScreen ? @"Vollbild beenden" : @"Vollbild";
    [self setNeedsLayout];
}

#pragma mark Showing

- (void)show { [self show:YES]; }

- (BOOL)shown { return _shown; }

// they go by themselves while it plays - and while the end cards have the picture (not loading or failed)
- (BOOL)autoHides {
    SFIPlaybackState st = SFIPlayback.shared.state;
    if (st == SFIPlaybackPlaying) return YES;
    return _yieldsToEndCards && st != SFIPlaybackLoading && st != SFIPlaybackFailed && st != SFIPlaybackNone;
}

- (void)setYieldsToEndCards:(BOOL)yields {
    if (_yieldsToEndCards == yields) return;
    _yieldsToEndCards = yields;
    if (yields && _shown && !_hide) [self scheduleHide];
    else if (!yields) [self update];
}

- (void)setShownNow:(BOOL)shown {
    _shown = shown;
    if (self.onShownChanged) self.onShownChanged(shown);
}

// shown now; `later`: hidden after a while if it plays
- (void)show:(BOOL)later {
    [_hide invalidate];
    _hide = nil;
    if (!_shown) {
        [self setShownNow:YES];
        [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{ [self setControlsAlpha:1]; } completion:nil];
    }
    if (later && self.autoHides) [self scheduleHide];
}

- (void)keepShown { [self show:NO]; }

- (void)scheduleHide {
    [_hide invalidate];
    __weak SFIPlayerControls *me = self;
    _hide = [NSTimer scheduledTimerWithTimeInterval:kHideAfter repeats:NO block:^(NSTimer *t) { [me hide]; }];
}

- (void)hide {
    _hide = nil;
    if (!_shown || _scrubber.scrubbing || UIAccessibilityIsVoiceOverRunning() || !self.autoHides) return;
    [self setShownNow:NO];
    [UIView animateWithDuration:0.35 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{ [self setControlsAlpha:0]; } completion:nil];
}

- (void)setControlsAlpha:(CGFloat)a {
    for (UIView *v in self.subviews) if (v != _skipLeft && v != _skipRight) v.alpha = a;
}

// hidden controls take no touches but the taps that bring them back
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return _shown || hit == self ? hit : self;
}

- (void)tap:(UITapGestureRecognizer *)g {
    if (_shown && self.autoHides) [self hide];
    else [self show];
}

- (void)doubleTap:(UITapGestureRecognizer *)g {
    if (SFIPlayback.shared.live || SFIPlayback.shared.state == SFIPlaybackFailed) return;
    BOOL forward = [g locationInView:self].x > self.bounds.size.width / 2;
    [self skip:forward ? kSkip : -kSkip];
    UILabel *l = forward ? _skipRight : _skipLeft;
    l.alpha = 1;
    [UIView animateWithDuration:0.5 delay:0.25 options:UIViewAnimationOptionBeginFromCurrentState animations:^{ l.alpha = 0; } completion:nil];
}

- (void)skip:(double)delta {
    [_tick selectionChanged];
    [SFIPlayback.shared skip:delta];
    if (_shown) [self show];
}

#pragma mark Layout

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    UIEdgeInsets safe = self.safeAreaInsets;
    _scrim.frame = b;
    CGFloat side = MAX(12, MAX(safe.left, safe.right) + 4), top = safe.top + 6, w = b.size.width;
    CGFloat icon = 44;
    _close.frame = CGRectMake(side - 6, top, icon, icon);
    // the right group: [TV] AirPlay PiP full screen
    CGFloat x = w - side + 6;
    for (UIView *v in @[_full, _pip, _route, _tv]) {
        if (v == _tv && !_fullScreen) { v.hidden = YES; continue; }
        if (v == _tv) v.hidden = NO;
        if (v.hidden && v != _route) continue;
        x -= icon;
        v.frame = CGRectMake(x, top, icon, icon);
    }
    _title.hidden = !_fullScreen;
    _title.frame = CGRectMake(CGRectGetMaxX(_close.frame) + 4, top, MAX(0, x - CGRectGetMaxX(_close.frame) - 12), icon);
    CGFloat cy = b.size.height / 2;
    CGFloat big = 72, small = 56, gap = MIN(w / 5, 110);
    _play.frame = CGRectMake(w / 2 - big / 2, cy - big / 2, big, big);
    _back.frame = CGRectMake(w / 2 - gap - small / 2, cy - small / 2, small, small);
    _forward.frame = CGRectMake(w / 2 + gap - small / 2, cy - small / 2, small, small);
    _spinner.center = CGPointMake(w / 2, cy);
    CGFloat fw = MIN(w - 2 * side, 420);
    CGFloat fh = [_failure sizeThatFits:CGSizeMake(fw, 200)].height;
    _failure.frame = CGRectMake((w - fw) / 2, cy - fh - 6, fw, fh);
    [_retry sizeToFit];
    _retry.frame = CGRectMake((w - _retry.bounds.size.width - 28) / 2, cy + 8, _retry.bounds.size.width + 28, 40);
    CGFloat sh = SFIScrubber.height, bottom = MAX(safe.bottom, 4);
    _scrubber.frame = CGRectMake(side + 4, b.size.height - bottom - sh - 2, w - 2 * side - 8, sh);
    CGFloat r = MIN(b.size.height * 0.36, 90);
    _skipLeft.frame = CGRectMake(w * 0.18 - r / 2, cy - r / 2, r, r);
    _skipRight.frame = CGRectMake(w * 0.82 - r / 2, cy - r / 2, r, r);
    _skipLeft.layer.cornerRadius = _skipRight.layer.cornerRadius = r / 2;
}

@end
