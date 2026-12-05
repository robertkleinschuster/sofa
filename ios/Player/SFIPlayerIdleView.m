#import "SFIPlayerIdleView.h"
#import "SFIStatus.h"
#import "SFIContinuity.h"
#import "SFIImages.h"
#import "SFITheme.h"
#import "SFIMetrics.h"

@implementation SFIPlayerIdleView {
    UIImageView *_icon;
    UILabel *_headline, *_body;
    UIView *_card;
    UIImageView *_picture;
    UILabel *_onTV, *_tvTitle;
    UIButton *_continue;
    NSString *_shownImg;
}

- (UILabel *)label:(UIFont *)font color:(UIColor *)color lines:(NSInteger)lines {
    UILabel *l = [UILabel new];
    l.font = font; l.textColor = color; l.numberOfLines = lines;
    l.textAlignment = NSTextAlignmentCenter;
    return l;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"play.rectangle"
            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:44 weight:UIImageSymbolWeightLight]]];
        _icon.tintColor = SFITheme.home.textDim;
        _icon.contentMode = UIViewContentModeCenter;
        _headline = [self label:[UIFont systemFontOfSize:20 weight:UIFontWeightSemibold] color:SFITheme.home.text lines:1];
        _headline.text = @"Gerade läuft nichts";
        _body = [self label:[SFITheme.home type:SFITypeBody] color:SFITheme.home.textDim lines:0];
        _body.text = @"Tippe unter Start oder Suche auf ein Video. Es spielt hier und läuft weiter, während du in Sofa stöberst – auch im Hintergrund und als Bild-in-Bild.";
        _card = [UIView new];
        _card.backgroundColor = SFITheme.home.surface;
        _card.layer.cornerRadius = 14;
        _card.clipsToBounds = YES;
        _picture = [UIImageView new];
        _picture.contentMode = UIViewContentModeScaleAspectFill;
        _picture.clipsToBounds = YES;
        _picture.layer.cornerRadius = 8;
        _picture.backgroundColor = SFITheme.home.background;
        _onTV = [self label:[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold] color:SFITheme.home.accent lines:1];
        _onTV.textAlignment = NSTextAlignmentLeft;
        _onTV.text = @"AM FERNSEHER";
        _tvTitle = [self label:[SFITheme.home type:SFITypeTileTitle] color:SFITheme.home.text lines:2];
        _tvTitle.textAlignment = NSTextAlignmentLeft;
        UIButtonConfiguration *c = [UIButtonConfiguration filledButtonConfiguration];
        c.title = @"Auf dem iPhone fortsetzen";
        c.image = [UIImage systemImageNamed:@"iphone"];
        c.imagePadding = 8;
        c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        c.baseBackgroundColor = SFITheme.home.accent;
        c.baseForegroundColor = SFITheme.home.accentText;
        __weak SFIPlayerIdleView *me = self;
        _continue = [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(UIAction *a) {
            SFIPlayerIdleView *s = me;
            if (s.onContinueHere) s.onContinueHere();
        }]];
        for (UIView *v in @[_picture, _onTV, _tvTitle, _continue]) [_card addSubview:v];
        for (UIView *v in @[_icon, _headline, _body, _card]) [self addSubview:v];
        [self update];
    }
    return self;
}

- (void)update {
    SFITvState *tv = SFIStatus.shared.tv;
    BOOL show = tv && [SFIContinuity canContinueOnPhone];
    _card.hidden = !show;
    if (show) {
        _tvTitle.text = tv.item.title;
        _card.accessibilityLabel = [NSString stringWithFormat:@"Am Fernseher läuft %@", tv.item.title ?: @""];
        NSString *img = tv.item.img ?: tv.item.imgFallback;
        if (![img isEqualToString:_shownImg]) {
            _shownImg = img;
            _picture.image = nil;
            __weak UIImageView *pic = _picture;
            [[SFIImages shared] load:img size:CGSizeMake(112, 63) done:^(UIImage *i) { if (i) pic.image = i; }];
        }
    }
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = MIN(self.bounds.size.width - 2 * SFIMetrics.margin - 16, 420), x = (self.bounds.size.width - w) / 2;
    CGFloat bh = [_body sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)].height;
    CGFloat card = _card.hidden ? 0 : 150;
    CGFloat total = 60 + 14 + 26 + 8 + bh + (card ? 32 + card : 0);
    CGFloat y = MAX(24, (self.bounds.size.height - total) / 2 - 20);
    _icon.frame = CGRectMake(x, y, w, 60); y += 74;
    _headline.frame = CGRectMake(x, y, w, 26); y += 34;
    _body.frame = CGRectMake(x, y, w, bh); y += bh + 32;
    if (card) {
        _card.frame = CGRectMake(x, y, w, card);
        CGFloat pw = 112, ph = 63, pad = 14;
        _picture.frame = CGRectMake(pad, pad, pw, ph);
        _onTV.frame = CGRectMake(pad * 2 + pw, pad + 2, w - pw - 3 * pad, 16);
        _tvTitle.frame = CGRectMake(pad * 2 + pw, pad + 20, w - pw - 3 * pad, 42);
        _continue.frame = CGRectMake(pad, pad + ph + 14, w - 2 * pad, 44);
    }
}

@end
