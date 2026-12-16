#import "SFTile.h"
#import "SFLogo.h"

SFTileMetrics SFMetricsForStyle(SFTileStyle st) {
    switch (st) {
        case SFTileStyleCircle:   return (SFTileMetrics){200, 200, 64, 52};
        case SFTileStylePoster:   return (SFTileMetrics){240, 360, 64, 36};
        case SFTileStyleApp:      return (SFTileMetrics){320, 192, 0, 40};
        case SFTileStyleWide:     return (SFTileMetrics){560, 315, 0, 40};
        case SFTileStyleButton:   return (SFTileMetrics){340, 76, 0, 24};
        case SFTileStyleLandscape:
        default:                  return (SFTileMetrics){384, 216, 112, 36};
    }
}

CGFloat SFButtonTileWidth(SFItem *item, SFTheme *theme, CGFloat minWidth) {
    CGFloat tw = item.title.length ? ceil([item.title sizeWithAttributes:@{NSFontAttributeName: [theme bold:26]}].width) : 0;
    if (minWidth <= 0) minWidth = U(SFMetricsForStyle(SFTileStyleButton).width);
    return MIN(U(760), MAX(minWidth, tw + U(36) + U(48)));
}

static id<SFTileStatusSource> gStatus;

@implementation SFTileLayer {
    SFTileStyle _style;
    SFTheme *_theme;
    CALayer *_holder;        // carries the shadow; the picture is masked inside it
    SFImageLayer *_image;
    CALayer *_ring;
    CALayer *_progressBg, *_progress;
    CALayer *_dlChip; SFLabel *_dlLabel;   // download status bottom left
    CALayer *_durationPill;
    SFLabel *_duration;
    CALayer *_badgeBg;
    SFLabel *_badge;
    SFLabel *_title, *_subtitle;
    SFImageLayer *_avatar;   // round avatar before the subtitle: the channel's picture or a mark
    NSString *_avatarSource; // the channel's picture, loaded with the tile's own
    CAGradientLayer *_scrim;
    BOOL _imageRequested;
}
+ (void)setStatusSource:(id<SFTileStatusSource>)source { gStatus = source; }

- (instancetype)initWithItem:(SFItem *)item style:(SFTileStyle)st theme:(SFTheme *)theme {
    return [self initWithItem:item style:st theme:theme width:0];
}

- (instancetype)initWithItem:(SFItem *)item style:(SFTileStyle)st theme:(SFTheme *)theme width:(CGFloat)width {
    if ((self = [super init])) {
        _item = item; _style = st; _theme = theme;
        SFTileMetrics m = SFMetricsForStyle(st);
        CGFloat w = width > 0 ? width : U(m.width), ih = U(m.imageHeight), th = U(m.textHeight);
        self.anchorPoint = CGPointMake(0.5, 0);    // scales from top centre
        self.bounds = CGRectMake(0, 0, w, ih + (th ? U(14) + th : 0));
        CGFloat corner = (st == SFTileStyleCircle || st == SFTileStyleButton) ? ih / 2 : U(theme.corner);

        // shadow carrier (without masksToBounds), the masked image inside it
        CALayer *holder = _holder = [CALayer layer];
        holder.frame = CGRectMake(0, 0, w, ih);
        holder.cornerRadius = corner;
        holder.shadowColor = CGColorGetConstantColor(kCGColorBlack);
        holder.shadowOpacity = 0;
        holder.shadowRadius = U(24);
        holder.shadowOffset = CGSizeMake(0, U(14));
        CGPathRef sp = CGPathCreateWithRoundedRect(holder.bounds, corner, corner, NULL);
        holder.shadowPath = sp;
        CGPathRelease(sp);
        [self addSublayer:holder];

        _image = [SFImageLayer layer];
        _image.frame = holder.bounds;
        _image.cornerRadius = corner;
        _image.placeholderColor = item.tint ?: theme.surface;
        if (st == SFTileStyleApp || st == SFTileStyleWide) {
            // text in the image (app tiles, sections)
            if (item.image.length && st == SFTileStyleWide) {
                _scrim = [CAGradientLayer layer];
                _scrim.frame = _image.bounds;
                _scrim.colors = @[(id)[NSColor colorWithDeviceWhite:0 alpha:0].CGColor,
                                  (id)[NSColor colorWithDeviceWhite:0 alpha:0.78].CGColor];
                _scrim.startPoint = CGPointMake(0.5, 0.35);
                _scrim.endPoint = CGPointMake(0.5, 1);
                [_image addSublayer:_scrim];
            }
        }
        if (item.imageFit) {   // logos: fitted, background matching the logo's brightness
            _image.contentsGravity = kCAGravityResizeAspect;
            _image.placeholderColor = theme.surface; _image.backgroundColor = theme.surface.CGColor;
            _image.adaptiveBackground = YES;
        }
        [holder addSublayer:_image];

        CGImageRef logoImg = (st == SFTileStyleApp && item.logo) ? SFLogoImage(item.logo, item.logoVariant) : NULL;
        if (logoImg) {
            CALayer *lg = [CALayer layer];
            lg.contents = (__bridge id)logoImg;
            lg.contentsGravity = kCAGravityResizeAspect;
            lg.frame = CGRectInset(CGRectMake(0, 0, w, ih), w * 0.14, ih * 0.27);
            [_image addSublayer:lg];
        } else if (st == SFTileStyleApp) {
            SFTheme *t = [SFTheme themeNamed:item.themeName ?: @"home"];
            SFLabel *wm = [SFLabel labelWithFont:[t wordmarkFont:item.title.length > 9 ? 40 : 54]
                                           color:item.tint ? SFTextColorOn(item.tint) : t.text];
            if (t.light && !item.tint) wm.color = t.accent;
            wm.text = item.title;
            wm.alignment = NSCenterTextAlignment;
            wm.shadow = YES;
            CGFloat h = [wm sizeToFitWidth:w - U(24)];
            wm.position = CGPointMake(U(12), (ih - h) / 2);
            [_image addSublayer:wm];
            if (item.subtitle.length) {
                SFLabel *sub = [SFLabel labelWithFont:[t medium:20] color:[NSColor colorWithDeviceWhite:1 alpha:0.85]];
                sub.text = item.subtitle; sub.alignment = NSCenterTextAlignment;
                CGFloat sh = [sub sizeToFitWidth:w - U(24)];
                sub.position = CGPointMake(U(12), ih - sh - U(16));
                [_image addSublayer:sub];
            }
        } else if (st == SFTileStyleButton) {
            // action pill: title centred; active actions (tint) coloured, otherwise a neutral surface
            SFLabel *bt = [SFLabel labelWithFont:[theme bold:26] color:item.tint ? SFTextColorOn(item.tint) : theme.text];
            bt.text = item.title; bt.alignment = NSCenterTextAlignment; bt.maxLines = 1;
            CGFloat h = [bt sizeToFitWidth:w - U(36)];
            bt.position = CGPointMake(U(18), (ih - h) / 2);
            [_image addSublayer:bt];
        } else if (st == SFTileStyleWide) {
            // with image: white + shadow over the image. Without image: theme colour on the tile surface
            // (white on light grey was hardly readable in the light ORF theme)
            BOOL plain = !item.image.length && !item.tint;
            NSColor *tc = item.image.length ? [NSColor whiteColor] : item.tint ? SFTextColorOn(item.tint) : theme.text;   // over a picture: white + shadow
            SFLabel *wt = [SFLabel labelWithFont:[theme bold:34] color:tc];
            wt.text = item.title; wt.maxLines = 2; wt.shadow = !plain;
            CGFloat h = [wt sizeToFitWidth:w - U(48)];
            wt.position = CGPointMake(U(24), ih - h - U(20));
            [_image addSublayer:wt];
        }

        // badge (LIVE / NEU / LOKAL)
        if (item.badge.length) {
            _badge = [SFLabel labelWithFont:[theme bold:18] color:theme.accentText];
            _badge.text = item.badge;
            [_badge sizeToFitWidth:U(200)];
            NSSize ts = [item.badge sizeWithAttributes:@{NSFontAttributeName: [theme bold:18]}];
            _badge.bounds = CGRectMake(0, 0, ceil(ts.width) + 2, _badge.bounds.size.height);
            _badgeBg = [CALayer layer];
            _badgeBg.backgroundColor = ([item.badge isEqualToString:@"LIVE"] ? SFHex(0xe5162a) : theme.accent).CGColor;
            _badgeBg.cornerRadius = U(5);
            _badgeBg.frame = CGRectMake(U(12), U(12), _badge.bounds.size.width + U(16), _badge.bounds.size.height + U(6));
            _badge.position = CGPointMake(U(8), U(3));
            [_badgeBg addSublayer:_badge];
            [holder addSublayer:_badgeBg];
        }

        // duration bottom right
        if (item.duration > 0 && (st == SFTileStyleLandscape)) {
            _duration = [SFLabel labelWithFont:[theme medium:19] color:[NSColor whiteColor]];
            _duration.text = SFFormatDuration(item.duration);
            NSSize ts = [_duration.text sizeWithAttributes:@{NSFontAttributeName: _duration.font}];
            [_duration sizeToFitWidth:ceil(ts.width) + 2];
            _durationPill = [CALayer layer];
            _durationPill.backgroundColor = [NSColor colorWithDeviceWhite:0 alpha:0.78].CGColor;
            _durationPill.cornerRadius = U(5);
            CGFloat pw = _duration.bounds.size.width + U(14), ph = _duration.bounds.size.height + U(4);
            _durationPill.frame = CGRectMake(w - pw - U(10), ih - ph - U(12), pw, ph);
            _duration.position = CGPointMake(U(7), U(2));
            [_durationPill addSublayer:_duration];
            [holder addSublayer:_durationPill];
        }

        // download status (offline layer): chip bottom left, videos only
        if (st == SFTileStyleLandscape && item.kind == SFItemVideo) {
            _dlChip = [CALayer layer];
            _dlChip.backgroundColor = [NSColor colorWithDeviceWhite:0 alpha:0.78].CGColor;
            _dlChip.cornerRadius = U(5);
            _dlChip.hidden = YES;
            _dlLabel = [SFLabel labelWithFont:[theme medium:19] color:[NSColor whiteColor]];
            [_dlChip addSublayer:_dlLabel];
            [holder addSublayer:_dlChip];
        }

        // progress
        if (st == SFTileStyleLandscape || st == SFTileStylePoster) {
            _progressBg = [CALayer layer];
            _progressBg.backgroundColor = [NSColor colorWithDeviceWhite:1 alpha:0.35].CGColor;
            _progressBg.frame = CGRectMake(0, ih - U(6), w, U(6));
            _progress = [CALayer layer];
            _progress.backgroundColor = theme.progressColor.CGColor;
            _progress.anchorPoint = CGPointZero;
            _progress.frame = CGRectMake(0, 0, 0, U(6));
            [_progressBg addSublayer:_progress];
            _progressBg.hidden = YES;
            [_image addSublayer:_progressBg];
        }

        // focus frame
        _ring = [CALayer layer];
        CGFloat pad = U(5);
        _ring.frame = CGRectInset(holder.frame, -pad, -pad);
        _ring.cornerRadius = corner + pad;
        _ring.borderWidth = U(4);
        _ring.borderColor = theme.focus.CGColor;
        _ring.opacity = 0;
        [self addSublayer:_ring];

        // texts
        if (th > 0) {
            BOOL center = st == SFTileStyleCircle || st == SFTileStylePoster;
            _title = [SFLabel labelWithFont:[theme medium:center ? 23 : 25] color:theme.text];
            _title.text = item.title;
            _title.maxLines = 2;
            _title.alignment = center ? NSCenterTextAlignment : NSLeftTextAlignment;
            CGFloat tth = [_title sizeToFitWidth:w];
            _title.position = CGPointMake(0, ih + U(14));
            [self addSublayer:_title];
            // live channel with a programme: what runs now instead of the static subtitle
            SFBroadcast *now = item.kind == SFItemLive ? [item broadcastAt:[NSDate date]] : nil;
            NSString *sub = now ? SFDotJoin(now.title, [@"bis " stringByAppendingString:SFFormatClock(now.end)]) : item.subtitle;
            // one round avatar before the line, never the same logo twice (user 2026-11-09): the
            // channel's own picture where the line starts with its name; else the mark of the
            // station that broadcast a video; else, in a row mixed from several apps, the app's
            // symbol - where it comes from, also on a tile without a line. A live channel has
            // none: its title and picture name the station already, and the app that streams it
            // is not its broadcaster (ARD's mark before 3sat's programme read wrong, 2026-11-10)
            NSString *picture = item.kind == SFItemVideo && item.channelImage.length && item.channel.length && [sub hasPrefix:item.channel] ? item.channelImage : nil;
            CGImageRef mark = !picture && item.kind == SFItemVideo ? SFLogoMark(item.station) : NULL;
            if (!picture && !mark && item.showsSourceMark && item.kind != SFItemLive) mark = SFLogoMark(item.source);
            BOOL avatar = (picture || mark) && !center;
            CGFloat d = U(34), x = avatar ? d + U(10) : 0, y = ih + U(18) + tth;
            if ((sub.length || avatar) && !center) {
                _subtitle = [SFLabel labelWithFont:[theme regular:21] color:theme.textDim];
                CGFloat lh = [_subtitle heightForText:@"Ag" maxLines:1 width:w];   // one line: what the avatar is centred on
                if (sub.length) {
                    _subtitle.text = sub;
                    [_subtitle sizeToFitWidth:w - x];
                    _subtitle.position = CGPointMake(x, y);
                    [self addSublayer:_subtitle];
                } else _subtitle = nil;
                if (avatar) {
                    _avatar = [SFImageLayer layer];
                    _avatar.frame = CGRectMake(0, y + lh / 2 - d / 2 + U(2), d, d);   // centred on the line (its glyphs sit low in it)
                    _avatar.cornerRadius = d / 2;
                    _avatar.masksToBounds = YES;
                    _avatar.placeholderColor = theme.surface;
                    if (mark) {   // marks are made for light ground (a dark ARD or WDR mark vanishes on the dark UI): a white plate
                        _avatar.backgroundColor = CGColorGetConstantColor(kCGColorWhite);
                        _avatar.contents = (__bridge id)mark; _avatar.contentsGravity = kCAGravityResizeAspectFill;
                    } else _avatarSource = picture;   // loaded with the tile's picture (loadImage)
                    [self addSublayer:_avatar];
                }
            }
        }
        [self refreshProgress];
    }
    return self;
}

- (id<CAAction>)actionForKey:(NSString *)event {
    if ([event isEqualToString:@"position"] || [event isEqualToString:@"bounds"]) return nil;
    return [super actionForKey:event];
}

NSString *SFTileLookKey(SFItem *i) {
    // a live channel's line is what runs now (initWithItem:): a new programme is a new look
    NSString *now = i.kind == SFItemLive ? [i broadcastAt:[NSDate date]].title : nil;
    return [NSString stringWithFormat:@"%@~%d~%@~%@~%@~%@~%@~%@~%@~%.0f~%@~%@~%d~%@~%@~%d~%d~%@~%@",
            i.identifier ?: @"", (int)i.kind, i.title ?: @"", i.subtitle ?: @"", now ?: @"", i.badge ?: @"",
            i.image ?: @"", i.imageFallback ?: @"", i.tint.description ?: @"", i.duration,
            i.channel ?: @"", i.channelImage ?: @"", i.showsSourceMark, i.station ?: @"", i.source ?: @"",   // what decides the avatar
            (int)i.imageFit, (int)i.logoVariant, i.logo ?: @"", i.themeName ?: @""];
}

- (void)adoptItem:(SFItem *)item {
    if (item == _item) return;
    _item = item;
    [self refreshProgress];
}

- (void)loadImage {
    if (_imageRequested) return;
    _imageRequested = YES;
    _image.fallbackSource = self.item.imageFallback;   // before the source (SFImageLayer)
    _image.source = self.item.image;
    if (_avatarSource) _avatar.source = _avatarSource;
}

- (void)refreshDownload {
    if (!_dlChip) return;
    NSString *t = [gStatus chipTextForItem:self.item];
    if ((t == nil) == self->_dlChip.hidden && (!t || [t isEqualToString:self->_dlLabel.text])) return;   // unchanged: no text layout
    SFNoAnimate(^{
        self->_dlChip.hidden = (t == nil);
        if (!t) return;
        self->_dlLabel.text = t;
        NSSize ts = [t sizeWithAttributes:@{NSFontAttributeName: self->_dlLabel.font}];
        [self->_dlLabel sizeToFitWidth:ceil(ts.width) + 2];
        CGFloat pw = self->_dlLabel.bounds.size.width + U(14), ph = self->_dlLabel.bounds.size.height + U(4);
        CGFloat ih = self->_dlChip.superlayer.bounds.size.height;
        self->_dlChip.frame = CGRectMake(U(10), ih - ph - U(12), pw, ph);
        self->_dlLabel.position = CGPointMake(U(7), U(2));
    });
}

- (void)refreshProgress {
    [self refreshDownload];
    if (!_progressBg) return;
    // video: watched fraction; live channel: how far the current programme has run
    double p = self.item.kind == SFItemVideo ? [gStatus progressForItem:self.item]
             : MIN(0.999, [[self.item broadcastAt:[NSDate date]] progressAt:[NSDate date]]);
    BOOL watched = p >= 1;
    SFNoAnimate(^{
        self->_progressBg.hidden = (p <= 0.01);
        CGFloat w = self->_progressBg.bounds.size.width;
        self->_progress.frame = CGRectMake(0, 0, watched ? w : w * p, U(6));
        self->_image.opacity = watched ? 0.6 : 1.0;
    });
}

// The focused tile zooms from its top centre, its ring and shadow come in (SFMotionFocus); it is on
// top of its neighbours at once, the one that lost the focus below them at once (SFMotion rule 4).
- (void)setFocused:(BOOL)f {
    if (_focused == f) return;
    _focused = f;
    CGFloat s = (_style == SFTileStyleApp || _style == SFTileStyleCircle) ? 1.12 : 1.08;
    SFNoAnimate(^{ self.zPosition = f ? 10 : 0; });
    SFAnimate(SFMotionFocus, ^{
        self.transform = f ? CATransform3DMakeScale(s, s, 1) : CATransform3DIdentity;
        self->_holder.shadowOpacity = f ? 0.55 : 0;
        self->_ring.opacity = f ? 1 : 0;
    });
}
@end
