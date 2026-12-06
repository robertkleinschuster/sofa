#import "SFIPlayerIdleView.h"
#import "SFIStatus.h"
#import "SFIContinuity.h"
#import "SFIImages.h"
#import "SFITheme.h"
#import "SFIMetrics.h"

@implementation SFIPlayerIdleView {
    // nothing anywhere: what the tab is for, the way to something to watch
    UIImageView *_icon;
    UILabel *_headline, *_body;
    UIButton *_browse;
    // the TV plays something: that video, big, to take over
    UIView *_tv;
    UIImageView *_picture;
    UILabel *_onTV, *_tvTitle, *_tvSub;
    UIButton *_continue;
    NSString *_shownImg;
}

- (UILabel *)label:(UIFont *)font color:(UIColor *)color lines:(NSInteger)lines {
    UILabel *l = [UILabel new];
    l.font = font; l.textColor = color; l.numberOfLines = lines;
    l.textAlignment = NSTextAlignmentCenter;
    return l;
}

- (UIButton *)button:(NSString *)title symbol:(NSString *)symbol filled:(BOOL)filled action:(void (^)(void))action {
    SFITheme *home = SFITheme.home;
    UIButtonConfiguration *c = [UIButtonConfiguration filledButtonConfiguration];
    c.title = title;
    c.image = [UIImage systemImageNamed:symbol];
    c.imagePadding = 8;
    c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    c.baseBackgroundColor = filled ? home.accent : [UIColor colorWithWhite:1 alpha:0.12];
    c.baseForegroundColor = filled ? home.accentText : home.text;
    return [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(UIAction *a) { action(); }]];
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        SFITheme *home = SFITheme.home;
        __weak SFIPlayerIdleView *me = self;
        _icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"play.rectangle.fill"
            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:34 weight:UIImageSymbolWeightRegular]]];
        _icon.tintColor = home.textDim;
        _icon.contentMode = UIViewContentModeCenter;
        _icon.backgroundColor = home.surface;
        _icon.layer.cornerRadius = 40;
        _headline = [self label:[UIFont systemFontOfSize:22 weight:UIFontWeightBold] color:home.text lines:0];
        _headline.text = @"Gerade läuft nichts";
        _body = [self label:[home type:SFITypeBody] color:home.textDim lines:0];
        _body.text = @"Tippe unter Start oder Suche auf ein Video. Es spielt hier und läuft weiter, während du in Sofa stöberst – auch im Hintergrund und als Bild-in-Bild.";
        _browse = [self button:@"Videos entdecken" symbol:@"house" filled:YES action:^{ SFIPlayerIdleView *s = me; if (s.onBrowse) s.onBrowse(); }];
        _tv = [UIView new];
        _picture = [UIImageView new];
        _picture.contentMode = UIViewContentModeScaleAspectFill;
        _picture.clipsToBounds = YES;
        _picture.layer.cornerRadius = 14;
        _picture.layer.cornerCurve = kCACornerCurveContinuous;
        _picture.backgroundColor = home.surface;
        _onTV = [self label:[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold] color:home.accent lines:1];
        _onTV.text = @"Läuft am Fernseher";
        _tvTitle = [self label:[UIFont systemFontOfSize:22 weight:UIFontWeightBold] color:home.text lines:2];
        _tvSub = [self label:[home type:SFITypeTileLine] color:home.textDim lines:1];
        _continue = [self button:@"Auf dem iPhone fortsetzen" symbol:@"iphone" filled:YES action:^{ SFIPlayerIdleView *s = me; if (s.onContinueHere) s.onContinueHere(); }];
        for (UIView *v in @[_picture, _onTV, _tvTitle, _tvSub, _continue]) [_tv addSubview:v];
        for (UIView *v in @[_icon, _headline, _body, _browse, _tv]) [self addSubview:v];
        [self update];
    }
    return self;
}

- (void)update {
    SFITvState *tv = SFIStatus.shared.tv;
    BOOL onTV = tv && [SFIContinuity canContinueOnPhone];
    _tv.hidden = !onTV;
    for (UIView *v in @[_icon, _headline, _body, _browse]) v.hidden = onTV;
    if (onTV) {
        _tvTitle.text = tv.item.title;
        _tvSub.text = tv.item.channel ?: tv.item.sub;
        _onTV.text = [tv.state isEqualToString:@"paused"] ? @"Pausiert am Fernseher" : @"Läuft am Fernseher";
        _tv.accessibilityLabel = [NSString stringWithFormat:@"Am Fernseher läuft %@", tv.item.title ?: @""];
        NSString *img = tv.item.img ?: tv.item.imgFallback;
        if (![img isEqualToString:_shownImg]) {
            _shownImg = img;
            CGSize size = CGSizeMake(420, 236);
            _picture.image = [[SFIImages shared] cached:img size:size fit:NO];
            __weak UIImageView *pic = _picture;
            if (!_picture.image) [[SFIImages shared] load:img size:size done:^(UIImage *i) {
                if (i) [UIView transitionWithView:pic duration:0.25 options:UIViewAnimationOptionTransitionCrossDissolve animations:^{ pic.image = i; } completion:nil];
            }];
        }
    }
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    CGFloat w = MIN(W - 2 * SFIMetrics.margin - 8, 440), x = (W - w) / 2;
    if (!_tv.hidden) {
        CGFloat ph = round(w * 9 / 16), th = [_tvTitle sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)].height;
        CGFloat total = ph + 20 + 18 + 6 + th + 4 + 20 + 24 + 50;
        _tv.frame = CGRectMake(x, MAX(16, (H - total) / 2 - 10), w, total);
        CGFloat y = 0;
        _picture.frame = CGRectMake(0, y, w, ph); y += ph + 20;
        _onTV.frame = CGRectMake(0, y, w, 18); y += 18 + 6;
        _tvTitle.frame = CGRectMake(0, y, w, th); y += th + 4;
        _tvSub.frame = CGRectMake(0, y, w, 20); y += 20 + 24;
        _continue.frame = CGRectMake(0, y, w, 50);
        return;
    }
    CGFloat bh = [_body sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)].height;
    CGFloat hh = [_headline sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)].height;
    CGFloat total = 80 + 22 + hh + 8 + bh + 28 + 50;
    CGFloat y = MAX(24, (H - total) / 2 - 20);
    _icon.frame = CGRectMake((W - 80) / 2, y, 80, 80); y += 80 + 22;
    _headline.frame = CGRectMake(x, y, w, hh); y += hh + 8;
    _body.frame = CGRectMake(x, y, w, bh); y += bh + 28;
    CGSize bs = [_browse sizeThatFits:CGSizeMake(w, 50)];
    CGFloat bw = MIN(w, bs.width + 40);
    _browse.frame = CGRectMake((W - bw) / 2, y, bw, 50);
}

@end
