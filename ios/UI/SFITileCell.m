#import "SFITileCell.h"
#import "SFITimeline.h"
#import "SFIMetrics.h"
#import "SFIImages.h"

static const CGFloat kCaptionTop = 6, kLineGap = 2;

@implementation SFITileCell {
    SFITheme *_theme;
    SFITileStyle _style;
    UIView *_ring;              // the TV's focus frame, shown while touched
    UIView *_holder;            // the picture's box (rounded, clips)
    UIImageView *_image;        // the picture (filling the box)
    UIImageView *_logo;         // an app tile's logo (fitted)
    CAGradientLayer *_scrim;    // under a wide tile's title on its picture
    UILabel *_inner, *_innerSub;   // text in the box: an app's wordmark and line, a wide tile's or a button's title
    UILabel *_badge, *_duration, *_chip;
    UIView *_progressTrack, *_progress;
    UILabel *_title, *_sub;
    double _shownProgress;
    CGFloat _imageAlpha;        // 0.6 for a watched video (the TV's), else 1
    id _loading, _logoLoading;
}

+ (BOOL)captioned:(SFITileStyle)s { return s == SFITileLandscape || s == SFITilePoster || s == SFITileCircle; }

+ (UIFont *)titleFont:(SFITheme *)t { return [t type:SFITypeTileTitle]; }
+ (UIFont *)subFont:(SFITheme *)t { return [t type:SFITypeTileLine]; }

+ (CGFloat)captionHeight:(SFITileStyle)style theme:(SFITheme *)theme {
    if (![self captioned:style]) return 0;
    // two lines of title (as the TV); a landscape tile's line below it
    CGFloat h = kCaptionTop + 2 * ceil([self titleFont:theme].lineHeight);
    if (style == SFITileLandscape) h += kLineGap + ceil([self subFont:theme].lineHeight);
    return h + 4;
}

static UILabel *pill(void) {
    UILabel *l = [UILabel new];
    l.textAlignment = NSTextAlignmentCenter;
    l.layer.cornerRadius = 3;
    l.clipsToBounds = YES;
    return l;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _ring = [UIView new];
        _ring.alpha = 0;
        _ring.userInteractionEnabled = NO;
        _holder = [UIView new];
        _holder.clipsToBounds = YES;
        _image = [UIImageView new];
        _image.contentMode = UIViewContentModeScaleAspectFill;
        _logo = [UIImageView new];
        _logo.contentMode = UIViewContentModeScaleAspectFit;
        _scrim = [CAGradientLayer layer];
        _scrim.colors = @[(id)[UIColor colorWithWhite:0 alpha:0].CGColor, (id)[UIColor colorWithWhite:0 alpha:0.78].CGColor];
        _scrim.startPoint = CGPointMake(0.5, 0.35);
        _scrim.endPoint = CGPointMake(0.5, 1);
        _inner = [UILabel new];
        _innerSub = [UILabel new];
        _innerSub.textAlignment = NSTextAlignmentCenter;
        _badge = pill(); _duration = pill(); _chip = pill();
        _duration.backgroundColor = _chip.backgroundColor = [UIColor colorWithWhite:0 alpha:0.78];
        _duration.textColor = _chip.textColor = UIColor.whiteColor;
        _progressTrack = [UIView new];
        _progressTrack.backgroundColor = [UIColor colorWithWhite:1 alpha:0.35];
        _progress = [UIView new];
        _title = [UILabel new];
        _sub = [UILabel new];
        [_holder addSubview:_image];
        [_holder.layer addSublayer:_scrim];
        for (UIView *v in @[_logo, _inner, _innerSub, _badge, _duration, _chip, _progressTrack, _progress]) [_holder addSubview:v];
        for (UIView *v in @[_ring, _holder, _title, _sub]) [self.contentView addSubview:v];
        self.isAccessibilityElement = YES;
    }
    return self;
}

- (void)setItem:(SFIItem *)item style:(SFITileStyle)style theme:(SFITheme *)theme {
    [[SFIImages shared] cancel:_loading]; [[SFIImages shared] cancel:_logoLoading];
    _loading = _logoLoading = nil;
    _item = item; _theme = theme;
    _style = item.hasStyle ? item.style : style;
    UIColor *tint = [SFITheme colorFromHex:item.tint];
    BOOL captioned = [SFITileCell captioned:_style];
    BOOL hasPicture = (item.img || item.imgFallback) && _style != SFITileButton && _style != SFITileApp;

    _holder.backgroundColor = tint ?: theme.surface;
    _ring.layer.borderColor = theme.focus.CGColor;
    _image.image = nil;
    _image.hidden = !hasPicture;
    _logo.image = nil;
    _logo.hidden = YES;
    _scrim.hidden = !(_style == SFITileWide && hasPicture);

    // text inside the box
    _inner.hidden = _innerSub.hidden = YES;
    if (_style == SFITileApp) [self appText:item tint:tint];
    else if (_style == SFITileWide || _style == SFITileButton) [self innerTitle:item tint:tint picture:hasPicture];

    // on the picture (the TV's places)
    BOOL live = item.kind == SFIItemLive;
    _badge.text = item.badge;
    _badge.hidden = !item.badge.length;
    UIColor *badgeBg = [item.badge isEqualToString:@"LIVE"] ? [UIColor colorWithRed:0xe5 / 255.0 green:0x16 / 255.0 blue:0x2a / 255.0 alpha:1] : theme.accent;
    _badge.backgroundColor = badgeBg;
    _badge.textColor = badgeBg == theme.accent ? theme.accentText : [SFITheme textOn:badgeBg];
    _badge.font = [theme font:SFIFaceBold size:11];
    _duration.text = item.duration > 0 && _style == SFITileLandscape ? SFIClockText(round(item.duration)) : nil;
    _duration.hidden = !_duration.text;
    _duration.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightSemibold];
    _chip.text = _style == SFITileLandscape && item.kind == SFIItemVideo ? item.chip : nil;
    _chip.hidden = !_chip.text.length;
    _chip.font = [theme font:SFIFaceMedium size:11];

    // progress: the watched part; a live channel's programme so far; watched = full and the picture dimmed
    _progress.backgroundColor = theme.progress;
    BOOL progressing = _style == SFITileLandscape || _style == SFITilePoster;
    double p = live ? [self broadcastProgress:item.now] : item.watched ? 1 : item.progress;
    _shownProgress = progressing ? MIN(1, MAX(0, p)) : 0;
    _progressTrack.hidden = _progress.hidden = _shownProgress <= 0.01;
    _imageAlpha = progressing && !live && _shownProgress >= 0.99 ? 0.6 : 1;
    _image.alpha = _imageAlpha;

    // the caption
    _title.hidden = _sub.hidden = !captioned;
    BOOL centred = _style == SFITilePoster || _style == SFITileCircle;
    _title.font = [SFITileCell titleFont:theme]; _title.textColor = theme.text;
    _title.numberOfLines = 2;
    _title.textAlignment = centred ? NSTextAlignmentCenter : NSTextAlignmentNatural;
    _title.text = item.title;
    _sub.font = [SFITileCell subFont:theme]; _sub.textColor = theme.textDim;
    // a live channel's line is what runs now (as the TV's tile)
    _sub.text = _style == SFITileLandscape ? (live && item.now ? [NSString stringWithFormat:@"%@ · bis %@", item.now.title, [self clock:item.now.end]] : item.sub) : nil;

    self.accessibilityLabel = [@[item.title ?: @"", _sub.text ?: item.sub ?: @"", item.badge ?: @""] componentsJoinedByString:@", "];
    [self setNeedsLayout];
    [self layoutIfNeeded];
    [self loadPictures:item picture:hasPicture];
}

- (double)broadcastProgress:(SFIBroadcast *)b {
    if (!b) return 0;
    double len = [b.end timeIntervalSinceDate:b.start];
    return len > 0 ? MIN(0.999, [[NSDate date] timeIntervalSinceDate:b.start] / len) : 0;
}

- (NSString *)clock:(NSDate *)d {
    static NSDateFormatter *f;
    if (!f) { f = [NSDateFormatter new]; f.dateFormat = @"HH:mm"; }
    return [f stringFromDate:d];
}

// an app tile: its logo on the tint (loadPictures; the tint alone while it loads), without one - or when it
// fails - its wordmark in its own theme
- (void)appText:(SFIItem *)item tint:(UIColor *)tint {
    SFITheme *own = [SFITheme named:item.theme];
    _inner.hidden = item.logoImg != nil;
    _inner.numberOfLines = 1;
    _inner.adjustsFontSizeToFitWidth = YES;
    _inner.minimumScaleFactor = 0.6;
    _inner.textAlignment = NSTextAlignmentCenter;
    _inner.text = item.title;
    _inner.textColor = tint ? [SFITheme textOn:tint] : own.light ? own.accent : own.text;
    _innerSub.hidden = _inner.hidden || !item.sub.length;
    _innerSub.text = item.sub;
    _innerSub.textColor = [UIColor colorWithWhite:1 alpha:0.85];
    if (tint && ![[SFITheme textOn:tint] isEqual:UIColor.whiteColor]) _innerSub.textColor = [[SFITheme textOn:tint] colorWithAlphaComponent:0.75];
    [self shadow:_inner on:YES];
}

- (void)innerTitle:(SFIItem *)item tint:(UIColor *)tint picture:(BOOL)picture {
    SFITheme *t = _theme;
    _inner.hidden = NO;
    _inner.text = item.title;
    _inner.adjustsFontSizeToFitWidth = NO;
    if (_style == SFITileButton) {
        _inner.numberOfLines = 1;
        _inner.textAlignment = NSTextAlignmentCenter;
        _inner.font = [t font:SFIFaceBold size:15];
        _inner.textColor = tint ? [SFITheme textOn:tint] : t.text;
        [self shadow:_inner on:NO];
    } else {   // wide: over its picture white with a shadow; else the theme's (or the tint's) text
        _inner.numberOfLines = 2;
        _inner.textAlignment = NSTextAlignmentNatural;
        _inner.textColor = picture ? UIColor.whiteColor : tint ? [SFITheme textOn:tint] : t.text;
        [self shadow:_inner on:picture || tint];
    }
}

- (void)shadow:(UILabel *)l on:(BOOL)on {
    l.layer.shadowColor = UIColor.blackColor.CGColor;
    l.layer.shadowOpacity = on ? 0.45 : 0;
    l.layer.shadowRadius = 3;
    l.layer.shadowOffset = CGSizeMake(0, 1);
}

- (void)loadPictures:(SFIItem *)item picture:(BOOL)picture {
    __weak SFITileCell *me = self;
    SFIImages *images = SFIImages.shared;
    if (picture) {
        NSString *path = item.img ?: item.imgFallback;
        CGSize size = _image.bounds.size;
        UIImage *hit = [images cached:path size:size fit:NO];
        if (hit) _image.image = hit;
        else _loading = [images load:path size:size done:^(UIImage *img) { [me show:img in:@"image" for:item]; }];
    }
    if (_style == SFITileApp && item.logoImg) {
        CGSize size = _logo.bounds.size;
        UIImage *hit = [images cached:item.logoImg size:size fit:YES];
        if (hit) [self showLogo:hit];
        else _logoLoading = [images load:item.logoImg size:size fit:YES done:^(UIImage *img) { [me show:img in:@"logo" for:item]; }];
    }
}

// a picture that arrives fades in (one that was in memory is simply there)
- (void)show:(UIImage *)img in:(NSString *)which for:(SFIItem *)asked {
    BOOL logo = [which isEqualToString:@"logo"];
    if (_item != asked) return;
    if (!img && logo) {   // no logo after all: the wordmark
        _inner.alpha = _innerSub.alpha = 0;
        _inner.hidden = NO; _innerSub.hidden = !asked.sub.length;
        [UIView animateWithDuration:0.2 animations:^{ self->_inner.alpha = self->_innerSub.alpha = 1; }];
        return;
    }
    if (!img) return;
    UIView *v = logo ? _logo : _image;
    v.alpha = 0;
    if (logo) [self showLogo:img]; else _image.image = img;
    CGFloat to = logo ? 1 : _imageAlpha;
    [UIView animateWithDuration:0.2 animations:^{ v.alpha = to; }];
}

- (void)showLogo:(UIImage *)img {
    _logo.image = img;
    _logo.hidden = NO;
    _inner.hidden = _innerSub.hidden = YES;   // the logo names the app (the TV draws no line under it)
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    CGFloat ch = [SFITileCell captionHeight:_style theme:_theme ?: SFITheme.home];
    CGFloat h = self.contentView.bounds.size.height - ch;
    CGFloat s = w / [SFIMetrics tvWidth:_style];   // points per TV unit on this tile
    _holder.frame = CGRectMake(0, 0, w, h);
    CGFloat corner = _style == SFITileCircle || _style == SFITileButton ? MIN(w, h) / 2 : [_theme cornerForWidth:w tvWidth:[SFIMetrics tvWidth:_style]];
    _holder.layer.cornerRadius = corner;
    CGFloat pad = MAX(2, 5 * s), border = MAX(2, 4 * s);
    _ring.frame = CGRectInset(_holder.frame, -pad - border / 2, -pad - border / 2);
    _ring.layer.cornerRadius = corner + pad + border / 2;
    _ring.layer.borderWidth = border;
    _image.frame = _holder.bounds;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _scrim.frame = _holder.bounds;
    [CATransaction commit];
    _logo.frame = CGRectInset(_holder.bounds, round(w * 0.14), round(h * 0.27));   // the TV's inset
    if (_style == SFITileApp) {
        _inner.font = [[SFITheme named:_item.theme] font:SFIFaceWordmark size:(_item.title.length > 9 ? 40 : 54) * s];
        _innerSub.font = [[SFITheme named:_item.theme] font:SFIFaceMedium size:MAX(10, 20 * s)];
        CGFloat ih = ceil(_inner.font.lineHeight);
        _inner.frame = CGRectMake(12 * s, round((h - ih) / 2), w - 24 * s, ih);
        CGFloat sh = ceil(_innerSub.font.lineHeight);
        _innerSub.frame = CGRectMake(12 * s, h - sh - 16 * s, w - 24 * s, sh);
    } else if (_style == SFITileButton) {
        _inner.frame = CGRectInset(_holder.bounds, 12, 0);
    } else if (_style == SFITileWide) {
        _inner.font = [_theme font:SFIFaceBold size:MAX(13, 34 * s)];
        CGFloat ih = ceil([_inner sizeThatFits:CGSizeMake(w - 48 * s, CGFLOAT_MAX)].height);
        ih = MIN(ih, ceil(_inner.font.lineHeight * 2));
        _inner.frame = CGRectMake(24 * s, h - ih - 20 * s, w - 48 * s, ih);
    }
    // pills: the badge top left, the duration bottom right, the download chip bottom left
    CGFloat inset = MAX(5, 12 * s);
    [self pill:_badge at:CGPointMake(inset, inset) right:NO bottom:NO];
    [self pill:_duration at:CGPointMake(w - MAX(5, 10 * s), h - inset) right:YES bottom:YES];
    [self pill:_chip at:CGPointMake(MAX(5, 10 * s), h - inset) right:NO bottom:YES];
    CGFloat ph = MAX(3, 6 * s);
    _progressTrack.frame = CGRectMake(0, h - ph, w, ph);
    _progress.frame = CGRectMake(0, h - ph, round(w * _shownProgress), ph);
    // the caption
    CGFloat y = h + kCaptionTop;
    CGFloat th = MIN(ceil([_title sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)].height), ceil(_title.font.lineHeight * 2));
    _title.frame = CGRectMake(0, y, w, th);
    _sub.frame = CGRectMake(0, y + th + kLineGap, w, ceil(_sub.font.lineHeight));
}

- (void)pill:(UILabel *)l at:(CGPoint)p right:(BOOL)right bottom:(BOOL)bottom {
    if (l.hidden) return;
    CGSize t = [l sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)];
    CGSize s = CGSizeMake(ceil(t.width) + 10, ceil(t.height) + 3);
    l.frame = CGRectMake(right ? p.x - s.width : p.x, bottom ? p.y - s.height : p.y, s.width, s.height);
}

// a touch: the TV's focus frame in the theme's colour, the tile giving way a little
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [UIView animateWithDuration:highlighted ? 0.12 : 0.25 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        self->_ring.alpha = highlighted ? 1 : 0;
        self.contentView.transform = highlighted ? CGAffineTransformMakeScale(0.97, 0.97) : CGAffineTransformIdentity;
    } completion:nil];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [[SFIImages shared] cancel:_loading]; [[SFIImages shared] cancel:_logoLoading];
    _loading = _logoLoading = nil;
    _item = nil;
    _logo.alpha = _inner.alpha = _innerSub.alpha = 1;
    _ring.alpha = 0;
    self.contentView.transform = CGAffineTransformIdentity;
}

@end
