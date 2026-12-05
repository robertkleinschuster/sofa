#import "SFIPageHeader.h"
#import "SFIMetrics.h"
#import "SFIImages.h"

static const CGFloat kTitleLines = 3, kGap = 4, kBottom = 6;

@implementation SFIPageHeader {
    UIImageView *_backdrop;
    CAGradientLayer *_fade;
    UILabel *_title, *_subtitle;
    NSString *_source;
    id _loading;
}

+ (UIFont *)titleFont:(SFITheme *)t { return [t type:SFITypeTitle]; }
+ (UIFont *)subtitleFont:(SFITheme *)t { return [t font:SFIFaceRegular size:15 style:UIFontTextStyleSubheadline]; }

// the backdrop's height: 16:9 of the width, at most 280 pt (an iPad's)
+ (CGFloat)backdropHeight:(CGFloat)width { return MIN(round(width * 9 / 16), 280); }

+ (CGFloat)textHeight:(NSString *)text font:(UIFont *)font lines:(CGFloat)lines width:(CGFloat)width {
    if (!text.length) return 0;
    CGRect r = [text boundingRectWithSize:CGSizeMake(width, CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin
                               attributes:@{NSFontAttributeName: font} context:nil];
    return MIN(ceil(r.size.height), ceil(font.lineHeight * lines));
}

+ (CGFloat)heightForTitle:(NSString *)title subtitle:(NSString *)subtitle backdrop:(NSString *)backdrop theme:(SFITheme *)theme width:(CGFloat)width {
    CGFloat w = width - 2 * SFIMetrics.margin;
    CGFloat text = [self textHeight:title font:[self titleFont:theme] lines:kTitleLines width:w];
    CGFloat sub = [self textHeight:subtitle font:[self subtitleFont:theme] lines:2 width:w];
    CGFloat h = text + (sub ? kGap + sub : 0) + kBottom;
    // over a backdrop the text sits on its faded lower part
    return backdrop.length ? MAX(h, [self backdropHeight:width] * 0.55 + h) : h;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _backdrop = [UIImageView new];
        _backdrop.contentMode = UIViewContentModeScaleAspectFill;
        _backdrop.clipsToBounds = YES;
        _fade = [CAGradientLayer layer];   // the picture fades out downwards into the page
        _fade.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor];
        _fade.locations = @[@0, @0.45, @1];
        _backdrop.layer.mask = _fade;
        _title = [UILabel new];
        _title.numberOfLines = kTitleLines;
        _title.accessibilityTraits = UIAccessibilityTraitHeader;
        _subtitle = [UILabel new];
        _subtitle.numberOfLines = 2;
        for (UIView *v in @[_backdrop, _title, _subtitle]) [self addSubview:v];
    }
    return self;
}

- (void)setTitle:(NSString *)title subtitle:(NSString *)subtitle backdrop:(NSString *)backdrop theme:(SFITheme *)theme {
    _title.text = title; _title.font = [SFIPageHeader titleFont:theme]; _title.textColor = theme.text;
    _subtitle.text = subtitle; _subtitle.font = [SFIPageHeader subtitleFont:theme]; _subtitle.textColor = theme.textDim;
    _backdrop.hidden = !backdrop.length;
    _backdrop.alpha = theme.light ? 0.45 : 0.75;   // more restrained on a light theme (the TV's 0.6 factor)
    if (![backdrop isEqualToString:_source]) {
        [SFIImages.shared cancel:_loading];
        _backdrop.image = nil;
        _source = backdrop;
    }
    [self setNeedsLayout];
    [self layoutIfNeeded];
    if (backdrop.length && !_backdrop.image) {
        CGSize size = _backdrop.bounds.size;
        UIImage *hit = [SFIImages.shared cached:backdrop size:size fit:NO];
        if (hit) { _backdrop.image = hit; return; }
        __weak SFIPageHeader *me = self;
        CGFloat to = _backdrop.alpha;
        _backdrop.alpha = 0;
        _loading = [SFIImages.shared load:backdrop size:size done:^(UIImage *img) {
            SFIPageHeader *h = me;
            if (!h || ![h->_source isEqualToString:backdrop] || !img) return;
            h->_backdrop.image = img;
            [UIView animateWithDuration:0.3 animations:^{ h->_backdrop.alpha = to; }];
        }];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, m = SFIMetrics.margin, w = W - 2 * m;
    // the picture reaches up under the bars (the TV's picture starts at the screen's top)
    CGFloat over = self.window ? self.window.safeAreaInsets.top + 44 : 0;
    CGFloat bh = [SFIPageHeader backdropHeight:W];
    _backdrop.frame = CGRectMake(0, -over, W, bh + over);
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _fade.frame = _backdrop.bounds;
    [CATransaction commit];
    CGFloat sub = [SFIPageHeader textHeight:_subtitle.text font:_subtitle.font lines:2 width:w];
    CGFloat th = [SFIPageHeader textHeight:_title.text font:_title.font lines:kTitleLines width:w];
    CGFloat y = self.bounds.size.height - kBottom - (sub ? sub + kGap : 0) - th;
    _title.frame = CGRectMake(m, y, w, th);
    _subtitle.frame = CGRectMake(m, CGRectGetMaxY(_title.frame) + kGap, w, sub);
}

@end
