#import "SFITvNowCard.h"
#import "SFITimeline.h"
#import "SFIScrubber.h"
#import "SFIContinuity.h"
#import "SFIImages.h"
#import "SFITheme.h"
#import "SFITv.h"

static const double kSkip = 10;

@implementation SFITvNowCard {
    __weak UIViewController *_host;
    UIImageView *_picture;
    UIView *_shadow, *_dot;
    UILabel *_state, *_title, *_sub;
    NSTimer *_minute;
    SFIScrubber *_scrubber;
    UIButton *_back, *_play, *_forward, *_here, *_stop;
    SFITvClock *_clock;
    NSUInteger _seeks;            // seeks on their way: their target rules until the TV answers
    SFITvState *_latest;          // the status's last word on the TV (a failed seek goes back to it)
    NSTimeInterval _latestAt;
    NSString *_shownImg;
    UISelectionFeedbackGenerator *_tick;
}

- (UILabel *)label:(UIFont *)font color:(UIColor *)color lines:(NSInteger)lines {
    UILabel *l = [UILabel new];
    l.font = font; l.textColor = color; l.numberOfLines = lines;
    [self addSubview:l];
    return l;
}

- (UIButton *)icon:(NSString *)symbol size:(CGFloat)size label:(NSString *)label action:(void (^)(void))action {
    UIButtonConfiguration *c = [UIButtonConfiguration plainButtonConfiguration];
    c.image = [UIImage systemImageNamed:symbol];
    c.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightSemibold];
    c.baseForegroundColor = SFITheme.home.text;
    c.contentInsets = NSDirectionalEdgeInsetsZero;
    UIButton *b = [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(UIAction *a) { action(); }]];
    b.accessibilityLabel = label;
    [self addSubview:b];
    return b;
}

- (UIButton *)wide:(NSString *)symbol title:(NSString *)title filled:(BOOL)filled action:(void (^)(void))action {
    UIButtonConfiguration *c = [UIButtonConfiguration filledButtonConfiguration];
    c.image = [UIImage systemImageNamed:symbol];
    c.imagePadding = 8;
    c.title = title;
    c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    c.baseBackgroundColor = filled ? SFITheme.home.accent : [UIColor colorWithWhite:1 alpha:0.12];
    c.baseForegroundColor = filled ? SFITheme.home.accentText : UIColor.whiteColor;
    UIButton *b = [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(UIAction *a) { action(); }]];
    [self addSubview:b];
    return b;
}

- (instancetype)initWithHost:(UIViewController *)host {
    if ((self = [super initWithFrame:CGRectZero])) {
        _host = host;
        _tick = [UISelectionFeedbackGenerator new];
        _shadow = [UIView new];   // the picture's shadow (the picture itself clips its corners)
        _shadow.layer.shadowColor = UIColor.blackColor.CGColor;
        _shadow.layer.shadowOpacity = 0.45;
        _shadow.layer.shadowRadius = 18;
        _shadow.layer.shadowOffset = CGSizeMake(0, 10);
        [self addSubview:_shadow];
        _picture = [UIImageView new];
        _picture.contentMode = UIViewContentModeScaleAspectFill;
        _picture.clipsToBounds = YES;
        _picture.layer.cornerRadius = 14;
        _picture.layer.cornerCurve = kCACornerCurveContinuous;
        _picture.backgroundColor = SFITheme.home.surface;
        [self addSubview:_picture];
        _dot = [UIView new];
        _dot.layer.cornerRadius = 4;
        [self addSubview:_dot];
        _state = [self label:[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold] color:SFITheme.home.textDim lines:1];
        _title = [self label:[UIFont systemFontOfSize:24 weight:UIFontWeightBold] color:SFITheme.home.text lines:2];
        _title.accessibilityTraits = UIAccessibilityTraitHeader;
        _sub = [self label:[SFITheme.home type:SFITypeTileLine] color:SFITheme.home.textDim lines:1];
        _scrubber = [SFIScrubber new];
        __weak SFITvNowCard *me = self;
        _scrubber.onSeek = ^(double t) { [me seek:t]; };
        [self addSubview:_scrubber];
        _back = [self icon:@"gobackward.10" size:28 label:@"10 Sekunden zurück" action:^{ [me skip:-kSkip]; }];
        _forward = [self icon:@"goforward.10" size:28 label:@"10 Sekunden vor" action:^{ [me skip:kSkip]; }];
        UIButtonConfiguration *pc = [UIButtonConfiguration filledButtonConfiguration];   // the big round play/pause, as Music's
        pc.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        pc.baseBackgroundColor = SFITheme.home.text;
        pc.baseForegroundColor = SFITheme.home.background;
        pc.image = [UIImage systemImageNamed:@"pause.fill"];
        pc.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:28 weight:UIImageSymbolWeightBold];
        pc.contentInsets = NSDirectionalEdgeInsetsZero;
        _play = [UIButton buttonWithConfiguration:pc primaryAction:[UIAction actionWithHandler:^(UIAction *a) { [me togglePlay]; }]];
        _play.accessibilityLabel = @"Pause";
        [self addSubview:_play];
        _here = [self wide:@"iphone" title:@"Auf dem iPhone fortsetzen" filled:YES action:^{
            SFITvNowCard *s = me;
            UIViewController *h = s ? s->_host : nil;
            if (h) [SFIContinuity toPhoneFrom:h];
        }];
        _stop = [self wide:@"stop.fill" title:@"Beenden" filled:NO action:^{
            SFITvNowCard *s = me;
            UIViewController *h = s ? s->_host : nil;
            if (h) [SFITv control:@"stop" from:h];
        }];
        _stop.accessibilityLabel = @"Wiedergabe am Fernseher beenden";
    }
    return self;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [_minute invalidate];
    _minute = nil;
    if (!self.window) return;
    __weak SFITvNowCard *me = self;   // "Endet um" moves on while paused
    _minute = [NSTimer scheduledTimerWithTimeInterval:30 repeats:YES block:^(NSTimer *t) { [me updateSub]; }];
    _minute.tolerance = 5;
}

#pragma mark State

- (NSTimeInterval)now { return NSProcessInfo.processInfo.systemUptime; }

- (void)showState:(SFITvState *)tv at:(NSTimeInterval)uptime {
    _latest = tv;
    _latestAt = uptime;
    if (_seeks > 0) return;   // the seek's answer brings the state after it
    [self apply:[SFITvClock clockWithState:tv at:uptime]];
}

- (void)apply:(SFITvClock *)clock {
    SFITvState *tv = clock.state;
    _clock = clock;
    NSDictionary *names = @{@"playing": @"Läuft am Fernseher", @"paused": @"Pausiert am Fernseher", @"buffering": @"Lädt am Fernseher …",
                            @"ended": @"Zu Ende", @"failed": @"Fehler am Fernseher"};
    _state.text = names[tv.state] ?: tv.state;
    BOOL playing = [tv.state isEqualToString:@"playing"] || [tv.state isEqualToString:@"buffering"];
    _dot.backgroundColor = [tv.state isEqualToString:@"failed"] ? UIColor.systemRedColor : playing ? SFITheme.home.accent : SFITheme.home.textDim;
    _state.textColor = playing ? SFITheme.home.text : SFITheme.home.textDim;
    _title.text = tv.item.title;
    [self updateSub];
    _scrubber.live = tv.live;
    _scrubber.fillColor = [SFITheme named:tv.item.theme].seekBar;
    if (!_scrubber.scrubbing) [_scrubber setPosition:[clock positionAt:self.now] duration:tv.duration running:clock.running];
    _back.hidden = _forward.hidden = tv.live || tv.duration <= 0;
    UIButtonConfiguration *c = _play.configuration;
    c.image = [UIImage systemImageNamed:playing ? @"pause.fill" : @"play.fill"];
    _play.configuration = c;
    _play.accessibilityLabel = playing ? @"Pause" : @"Abspielen";
    _here.hidden = ![SFIContinuity canContinueOnPhone];
    NSString *img = tv.item.img ?: tv.item.imgFallback;
    if (![img isEqualToString:_shownImg]) {
        _shownImg = img;
        UIImage *now = [[SFIImages shared] cached:img size:CGSizeMake(560, 315) fit:NO];
        _picture.image = now;
        __weak UIImageView *pic = _picture;
        if (!now) [[SFIImages shared] load:img size:CGSizeMake(560, 315) done:^(UIImage *i) {
            if (i) [UIView transitionWithView:pic duration:0.25 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{ pic.image = i; } completion:nil];
        }];
    }
    [self setNeedsLayout];
}

// the channel, and when it ends if it plays on from now (the player's "Endet um")
- (void)updateSub {
    SFITvState *tv = _clock.state;
    if (!tv) return;
    NSMutableArray *parts = [NSMutableArray array];
    NSString *who = tv.item.channel ?: tv.item.sub;
    if (who.length) [parts addObject:who];
    if (tv.live) [parts addObject:@"Live"];
    else if (tv.duration > 0 && ![tv.state isEqualToString:@"ended"] && ![tv.state isEqualToString:@"failed"])
        [parts addObject:SFIEndsAtText(tv.duration - [_clock positionAt:self.now], NSDate.date)];
    _sub.text = [parts componentsJoinedByString:@" · "];
}

#pragma mark Remote

- (void)togglePlay {
    UIViewController *h = _host;
    if (!h || !_clock) return;
    [_tick selectionChanged];
    NSString *st = _clock.state.state;
    [SFITv control:[st isEqualToString:@"playing"] || [st isEqualToString:@"buffering"] ? @"pause" : @"play" from:h];
}

- (void)skip:(double)delta {
    if (!_clock) return;
    [_tick selectionChanged];
    [self seek:SFISeekTarget([_clock positionAt:self.now], delta, _clock.state.duration)];
}

// shown at the target now; the TV's answer (its state right after the seek) takes over. A refused seek
// (409 not_seekable, 503 not_ready: the TV's player can't seek yet, a network error - told by SFITv)
// goes back to what the status said last
- (void)seek:(double)target {
    UIViewController *h = _host;
    if (!h || !_clock) return;
    double to = SFISeekTarget(target, 0, _clock.state.duration);
    [self apply:[_clock clockAtPosition:to at:self.now]];
    _seeks++;
    __weak SFITvNowCard *me = self;
    [SFITv seek:to from:h done:^(SFITvState *now) {
        SFITvNowCard *s = me;
        if (!s) return;
        s->_seeks--;
        if (s->_seeks > 0) return;   // a later seek's answer rules
        if (now) [s apply:[SFITvClock clockWithState:now at:s.now]];
        else if (s->_latest) [s apply:[SFITvClock clockWithState:s->_latest at:s->_latestAt]];
    }];
}

#pragma mark Layout

- (CGFloat)heightForWidth:(CGFloat)w {
    CGFloat th = [_title sizeThatFits:CGSizeMake(w, 80)].height;
    return round(w * 9 / 16) + 22 + 18 + 6 + th + 4 + 20 + 14 + SFIScrubber.height + 14 + 72 + 24 + (_here.hidden ? 0 : 60) + 50;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat ph = round(w * 9 / 16);
    _picture.frame = CGRectMake(0, 0, w, ph);
    _shadow.frame = CGRectInset(_picture.frame, 10, 10);
    _shadow.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:_shadow.bounds cornerRadius:14].CGPath;
    CGFloat y = ph + 22;
    _dot.frame = CGRectMake(0, y + 5, 8, 8);
    _state.frame = CGRectMake(14, y, w - 14, 18); y += 18 + 6;
    CGFloat th = [_title sizeThatFits:CGSizeMake(w, 80)].height;
    _title.frame = CGRectMake(0, y, w, th); y += th + 4;
    _sub.frame = CGRectMake(0, y, w, 20); y += 20 + 14;
    _scrubber.frame = CGRectMake(0, y, w, SFIScrubber.height); y += SFIScrubber.height + 14;
    CGFloat mid = w / 2, big = 72, small = 56, gap = 34;
    _play.frame = CGRectMake(mid - big / 2, y, big, big);
    _back.frame = CGRectMake(mid - big / 2 - gap - small, y + (big - small) / 2, small, small);
    _forward.frame = CGRectMake(mid + big / 2 + gap, y + (big - small) / 2, small, small);
    y += big + 24;
    // „Auf dem iPhone fortsetzen“ first, Beenden below it (quieter)
    if (!_here.hidden) { _here.frame = CGRectMake(0, y, w, 50); y += 50 + 10; }
    _stop.frame = CGRectMake(0, y, w, 50);
}

@end
