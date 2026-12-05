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
    UILabel *_state, *_title, *_sub;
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
    c.baseBackgroundColor = filled ? SFITheme.home.accent : [UIColor colorWithWhite:1 alpha:0.1];
    c.baseForegroundColor = filled ? SFITheme.home.accentText : UIColor.whiteColor;
    UIButton *b = [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(UIAction *a) { action(); }]];
    [self addSubview:b];
    return b;
}

- (instancetype)initWithHost:(UIViewController *)host {
    if ((self = [super initWithFrame:CGRectZero])) {
        _host = host;
        _tick = [UISelectionFeedbackGenerator new];
        self.backgroundColor = SFITheme.home.surface;
        self.layer.cornerRadius = 16;
        self.clipsToBounds = YES;
        _picture = [UIImageView new];
        _picture.contentMode = UIViewContentModeScaleAspectFill;
        _picture.clipsToBounds = YES;
        _picture.backgroundColor = SFITheme.home.background;
        [self addSubview:_picture];
        _state = [self label:[UIFont systemFontOfSize:12 weight:UIFontWeightBold] color:SFITheme.home.accent lines:1];
        _title = [self label:[UIFont systemFontOfSize:20 weight:UIFontWeightSemibold] color:SFITheme.home.text lines:2];
        _sub = [self label:[SFITheme.home type:SFITypeTileLine] color:SFITheme.home.textDim lines:1];
        _scrubber = [SFIScrubber new];
        __weak SFITvNowCard *me = self;
        _scrubber.onSeek = ^(double t) { [me seek:t]; };
        [self addSubview:_scrubber];
        _back = [self icon:@"gobackward.10" size:26 label:@"10 Sekunden zurück" action:^{ [me skip:-kSkip]; }];
        _play = [self icon:@"pause.circle.fill" size:52 label:@"Pause" action:^{ [me togglePlay]; }];
        _forward = [self icon:@"goforward.10" size:26 label:@"10 Sekunden vor" action:^{ [me skip:kSkip]; }];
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
    NSDictionary *names = @{@"playing": @"LÄUFT AM FERNSEHER", @"paused": @"PAUSIERT", @"buffering": @"LÄDT …", @"ended": @"ZU ENDE", @"failed": @"FEHLER"};
    _state.text = names[tv.state] ?: tv.state.uppercaseString;
    _title.text = tv.item.title;
    _sub.text = tv.item.channel ?: tv.item.sub;
    _scrubber.live = tv.live;
    _scrubber.fillColor = [SFITheme named:tv.item.theme].seekBar;
    if (!_scrubber.scrubbing) [_scrubber setPosition:[clock positionAt:self.now] duration:tv.duration running:clock.running];
    _back.hidden = _forward.hidden = tv.live || tv.duration <= 0;
    BOOL playing = [tv.state isEqualToString:@"playing"] || [tv.state isEqualToString:@"buffering"];
    UIButtonConfiguration *c = _play.configuration;
    c.image = [UIImage systemImageNamed:playing ? @"pause.circle.fill" : @"play.circle.fill"];
    _play.configuration = c;
    _play.accessibilityLabel = playing ? @"Pause" : @"Abspielen";
    _here.hidden = ![SFIContinuity canContinueOnPhone];
    NSString *img = tv.item.img ?: tv.item.imgFallback;
    if (![img isEqualToString:_shownImg]) {
        _shownImg = img;
        _picture.image = nil;
        __weak UIImageView *pic = _picture;
        [[SFIImages shared] load:img size:CGSizeMake(560, 315) done:^(UIImage *i) { if (i) pic.image = i; }];
    }
    [self setNeedsLayout];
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
    CGFloat cw = w - 32;
    CGFloat th = [_title sizeThatFits:CGSizeMake(cw, 60)].height;
    return round(w * 9 / 16) + 14 + 22 + th + 2 + 26 + SFIScrubber.height + 8 + 64 + 16 + (_here.hidden ? 0 : 56) + 46 + 18;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, cw = w - 32;
    CGFloat ph = round(w * 9 / 16);
    _picture.frame = CGRectMake(0, 0, w, ph);
    CGFloat y = ph + 14;
    _state.frame = CGRectMake(16, y, cw, 16); y += 22;
    CGFloat th = [_title sizeThatFits:CGSizeMake(cw, 60)].height;
    _title.frame = CGRectMake(16, y, cw, th); y += th + 2;
    _sub.frame = CGRectMake(16, y, cw, 18); y += 26;
    _scrubber.frame = CGRectMake(16, y, cw, SFIScrubber.height); y += SFIScrubber.height + 8;
    CGFloat mid = w / 2;
    _play.frame = CGRectMake(mid - 32, y, 64, 64);
    _back.frame = CGRectMake(mid - 32 - 24 - 56, y + 4, 56, 56);
    _forward.frame = CGRectMake(mid + 32 + 24, y + 4, 56, 56);
    y += 64 + 16;
    if (!_here.hidden) { _here.frame = CGRectMake(16, y, cw, 46); y += 56; }
    _stop.frame = CGRectMake(16, y, cw, 46);
}

@end
