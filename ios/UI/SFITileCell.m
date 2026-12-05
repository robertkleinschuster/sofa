#import "SFITileCell.h"
#import "SFIStyle.h"
#import "SFIImages.h"

@implementation SFITileCell {
    UIView *_frame;          // the picture's box (rounded, clips)
    UIImageView *_image;
    UILabel *_placeholder;   // the title on the tint while there is no picture (apps, folders)
    UIView *_progress, *_progressTrack;
    UILabel *_badge;
    UILabel *_title, *_sub;
    id _loading;
    SFITileStyle _style;
}

+ (CGFloat)textHeight { return 44; }

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _frame = [UIView new];
        _frame.clipsToBounds = YES;
        _frame.backgroundColor = SFIStyle.surface;
        _image = [UIImageView new];
        _image.contentMode = UIViewContentModeScaleAspectFill;
        _placeholder = [UILabel new];
        _placeholder.textColor = SFIStyle.text;
        _placeholder.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        _placeholder.numberOfLines = 2;
        _placeholder.textAlignment = NSTextAlignmentCenter;
        _progressTrack = [UIView new];
        _progressTrack.backgroundColor = [UIColor colorWithWhite:0 alpha:0.5];
        _progress = [UIView new];
        _progress.backgroundColor = SFIStyle.progress;
        _badge = [UILabel new];
        _badge.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
        _badge.textColor = UIColor.whiteColor;
        _badge.backgroundColor = [UIColor colorWithWhite:0 alpha:0.65];
        _badge.textAlignment = NSTextAlignmentCenter;
        _badge.layer.cornerRadius = 4;
        _badge.clipsToBounds = YES;
        _title = [UILabel new];
        _title.font = SFIStyle.tileTitleFont;
        _title.textColor = SFIStyle.text;
        _sub = [UILabel new];
        _sub.font = SFIStyle.tileSubFont;
        _sub.textColor = SFIStyle.textDim;
        for (UIView *v in @[_image, _placeholder, _progressTrack, _progress, _badge]) [_frame addSubview:v];
        for (UIView *v in @[_frame, _title, _sub]) [self.contentView addSubview:v];
    }
    return self;
}

- (void)setItem:(SFIItem *)item style:(SFITileStyle)style {
    _item = item;
    _style = item.hasStyle ? item.style : style;
    [[SFIImages shared] cancel:_loading];
    _image.image = nil;
    UIColor *tint = [SFIStyle colorFromHex:item.tint];
    _frame.backgroundColor = tint ?: SFIStyle.surface;
    _placeholder.text = item.title;
    _placeholder.hidden = NO;
    _title.text = item.title;
    _sub.text = item.sub;
    BOOL captioned = _style != SFITileApp && _style != SFITileButton;
    _title.hidden = _sub.hidden = !captioned;
    _placeholder.hidden = captioned && (item.img || item.imgFallback);
    _progressTrack.hidden = _progress.hidden = !(item.progress > 0.01 && item.progress < 0.99);
    BOOL drm = item.kind == SFIItemVideo && item.drm;   // can't play: dimmed, said so (as the TV's tile)
    _image.alpha = drm ? 0.45 : 1;
    _badge.text = drm ? @"Kopiergeschützt" : item.chip ?: (item.kind == SFIItemLive ? @"LIVE" : item.duration > 0 ? [self.class clock:item.duration] : nil);
    _badge.hidden = _badge.text.length == 0 || _style == SFITileApp || _style == SFITileButton || _style == SFITileCircle;
    self.accessibilityLabel = [@[item.title ?: @"", item.sub ?: @""] componentsJoinedByString:@", "];
    self.isAccessibilityElement = YES;
    [self setNeedsLayout];
    [self layoutIfNeeded];
    NSString *path = item.img ?: item.imgFallback;
    if (path && _style != SFITileButton) {
        __weak SFITileCell *me = self;
        SFIItem *asked = item;
        _loading = [[SFIImages shared] load:path size:_frame.bounds.size done:^(UIImage *img) {
            SFITileCell *cell = me;
            if (!cell || cell.item != asked || !img) return;
            cell->_image.image = img;
            cell->_placeholder.hidden = YES;
        }];
    }
}

+ (NSString *)clock:(double)s {
    long t = lround(s);
    return t >= 3600 ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", t / 3600, t / 60 % 60, t % 60]
                     : [NSString stringWithFormat:@"%ld:%02ld", t / 60, t % 60];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    BOOL captioned = !_title.hidden;
    CGFloat h = self.contentView.bounds.size.height - (captioned ? self.class.textHeight : 0);
    _frame.frame = CGRectMake(0, 0, w, h);
    _frame.layer.cornerRadius = _style == SFITileCircle ? MIN(w, h) / 2 : _style == SFITileButton ? h / 2 : SFIStyle.corner;
    _image.frame = _frame.bounds;
    _placeholder.frame = CGRectInset(_frame.bounds, 10, 6);
    _progressTrack.frame = CGRectMake(0, h - 4, w, 4);
    _progress.frame = CGRectMake(0, h - 4, w * _item.progress, 4);
    CGSize b = [_badge sizeThatFits:CGSizeMake(w, 20)];
    _badge.frame = CGRectMake(w - b.width - 14, h - b.height - 12, b.width + 8, b.height + 4);
    _title.frame = CGRectMake(0, h + 6, w, 18);
    _sub.frame = CGRectMake(0, h + 24, w, 16);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [UIView animateWithDuration:0.15 animations:^{ self.contentView.alpha = highlighted ? 0.6 : 1; }];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [[SFIImages shared] cancel:_loading];
    _loading = nil;
    _item = nil;
}

@end
