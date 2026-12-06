#import "SFIPlayerInfoView.h"
#import "SFIPlayback.h"
#import "SFITimeline.h"
#import "SFIInfo.h"
#import "SFIImages.h"
#import "SFITheme.h"
#import "SFIMetrics.h"

static const CGFloat kAvatar = 36;

@implementation SFIPlayerInfoView {
    UIControl *_channel;          // avatar + name: a tap opens the channel
    UIImageView *_avatar, *_chevron;
    UILabel *_initial, *_channelName, *_title, *_meta, *_plot;
    UIButton *_tv, *_show, *_more;
    NSString *_avatarFor;
    SFIItem *_item;
}

- (UILabel *)label:(UIFont *)font color:(UIColor *)color lines:(NSInteger)lines {
    UILabel *l = [UILabel new];
    l.font = font; l.textColor = color; l.numberOfLines = lines;
    l.adjustsFontForContentSizeCategory = YES;
    return l;
}

// an action as Apple's TV app shows them: the sign above its word, on a quiet rounded field
- (UIButton *)action:(NSString *)symbol title:(NSString *)title label:(NSString *)label handler:(nullable void (^)(void))handler {
    UIButtonConfiguration *c = [UIButtonConfiguration filledButtonConfiguration];
    c.image = [UIImage systemImageNamed:symbol];
    c.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightMedium];
    c.imagePlacement = NSDirectionalRectEdgeTop;
    c.imagePadding = 6;
    c.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]}];
    c.titleLineBreakMode = NSLineBreakByTruncatingTail;
    c.baseBackgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
    c.baseForegroundColor = SFITheme.home.text;
    c.background.cornerRadius = 12;
    c.contentInsets = NSDirectionalEdgeInsetsMake(10, 4, 8, 4);
    UIButton *b = [UIButton buttonWithConfiguration:c primaryAction:handler ? [UIAction actionWithHandler:^(UIAction *a) { handler(); }] : nil];
    b.accessibilityLabel = label;
    b.pointerInteractionEnabled = YES;
    [self addSubview:b];
    return b;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        SFITheme *home = SFITheme.home;
        self.alwaysBounceVertical = YES;
        self.backgroundColor = UIColor.clearColor;
        __weak SFIPlayerInfoView *me = self;
        _channel = [UIControl new];
        [_channel addAction:[UIAction actionWithHandler:^(UIAction *a) { [me openShow]; }] forControlEvents:UIControlEventTouchUpInside];
        _channel.isAccessibilityElement = YES;
        _channel.accessibilityTraits = UIAccessibilityTraitButton;
        _avatar = [UIImageView new];
        _avatar.contentMode = UIViewContentModeScaleAspectFill;
        _avatar.clipsToBounds = YES;
        _avatar.layer.cornerRadius = kAvatar / 2;
        _initial = [self label:[UIFont systemFontOfSize:16 weight:UIFontWeightSemibold] color:home.text lines:1];   // until (or without) its picture
        _initial.textAlignment = NSTextAlignmentCenter;
        _initial.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
        _initial.layer.cornerRadius = kAvatar / 2;
        _initial.clipsToBounds = YES;
        _channelName = [self label:[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold] color:home.text lines:1];
        _chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"
            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold]]];
        _chevron.tintColor = home.textDim;
        for (UIView *v in @[_initial, _avatar, _channelName, _chevron]) { v.userInteractionEnabled = NO; [_channel addSubview:v]; }
        [self addSubview:_channel];
        _title = [self label:[home font:SFIFaceBold size:22 style:UIFontTextStyleTitle2] color:home.text lines:3];
        _title.accessibilityTraits = UIAccessibilityTraitHeader;
        _meta = [self label:[home type:SFITypeTileLine] color:home.textDim lines:2];
        _plot = [self label:[home type:SFITypeBody] color:home.textDim lines:0];
        for (UIView *v in @[_title, _meta, _plot]) [self addSubview:v];
        _tv = [self action:@"tv" title:@"Fernseher" label:@"Auf dem Fernseher fortsetzen" handler:^{ SFIPlayerInfoView *s = me; if (s.onToTV) s.onToTV(); }];
        _show = [self action:@"rectangle.stack" title:@"Kanal" label:@"Zum Kanal" handler:^{ [me openShow]; }];
        _more = [self action:@"ellipsis" title:@"Mehr" label:@"Mehr" handler:nil];
        _more.showsMenuAsPrimaryAction = YES;
    }
    return self;
}

- (void)openShow { if (_item.showRef && self.onShow) self.onShow(_item); }

- (void)update {
    SFIItem *item = SFIPlayback.shared.item;
    _item = item;
    BOOL channels = [SFIInfo.shared app:item.source].channels;
    NSString *who = item.channel ?: item.sub;
    _channelName.text = who;
    _channel.hidden = !who.length;
    _chevron.hidden = !item.showRef;
    _channel.enabled = item.showRef != nil;
    _channel.accessibilityLabel = who;
    _channel.accessibilityHint = item.showRef ? (channels ? @"Öffnet den Kanal." : @"Öffnet die Sendung.") : nil;
    NSString *pic = item.channelImg;
    _initial.text = who.length ? [who substringToIndex:[who rangeOfComposedCharacterSequenceAtIndex:0].length].uppercaseString : nil;
    if (![pic isEqualToString:_avatarFor]) {
        _avatarFor = pic;
        _avatar.image = [[SFIImages shared] cached:pic size:CGSizeMake(kAvatar, kAvatar) fit:NO];
        __weak UIImageView *av = _avatar;
        if (pic && !_avatar.image) [[SFIImages shared] load:pic size:CGSizeMake(kAvatar, kAvatar) done:^(UIImage *i) { if (i) av.image = i; }];
    }
    _title.text = item.title;
    _plot.text = item.plot;
    _tv.hidden = !item.stored;
    _show.hidden = !item.showRef;
    UIButtonConfiguration *c = _show.configuration;
    c.attributedTitle = [[NSAttributedString alloc] initWithString:channels ? @"Kanal" : @"Sendung"
                                                        attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]}];
    _show.configuration = c;
    _show.accessibilityLabel = channels ? @"Zum Kanal" : @"Zur Sendung";
    _more.menu = item && self.menu ? self.menu(item) : nil;
    _more.hidden = _more.menu == nil;
    [self updateMeta];
    [self setNeedsLayout];
}

// when it ends if it played on from now, or Live; a video kept on this iPhone says so
- (void)updateMeta {
    SFIPlayback *p = SFIPlayback.shared;
    NSMutableArray *parts = [NSMutableArray array];
    if (p.live) [parts addObject:@"Live"];
    else if (p.duration > 0 && p.state != SFIPlaybackEnded && p.state != SFIPlaybackFailed)
        [parts addObject:SFIEndsAtText(p.duration - p.position, NSDate.date)];
    if (p.offline) [parts addObject:@"Auf dem iPhone"];
    NSString *text = [parts componentsJoinedByString:@" · "];
    if ([text isEqualToString:_meta.text ?: @""]) return;
    _meta.text = text;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, m = SFIMetrics.margin + 4, w = MIN(W - 2 * m, 640), x = (W - w) / 2, y = 18;
    if (!_channel.hidden) {
        CGFloat ax = kAvatar + 10;
        CGFloat nw = MIN([_channelName sizeThatFits:CGSizeMake(w, 20)].width, w - ax - 24);
        _channel.frame = CGRectMake(x, y, ax + nw + (_chevron.hidden ? 0 : 18), kAvatar);
        _avatar.frame = _initial.frame = CGRectMake(0, 0, kAvatar, kAvatar);
        _channelName.frame = CGRectMake(ax, 0, nw, kAvatar);
        _chevron.center = CGPointMake(ax + nw + 10, kAvatar / 2);
        y += kAvatar + 12;
    }
    CGFloat th = [_title sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)].height;
    _title.frame = CGRectMake(x, y, w, th); y += th + 4;
    CGFloat mh = _meta.text.length ? [_meta sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)].height : 0;
    _meta.frame = CGRectMake(x, y, w, mh); y += mh + 18;
    NSMutableArray *actions = [NSMutableArray array];
    for (UIButton *b in @[_tv, _show, _more]) if (!b.hidden) [actions addObject:b];
    if (actions.count) {
        CGFloat gap = 10, bw = (w - gap * (actions.count - 1)) / actions.count;
        for (NSUInteger i = 0; i < actions.count; i++) [actions[i] setFrame:CGRectMake(x + i * (bw + gap), y, bw, 64)];
        y += 64 + 22;
    }
    CGFloat ph = _plot.text.length ? [_plot sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)].height : 0;
    _plot.frame = CGRectMake(x, y, w, ph); y += ph + 24;
    self.contentSize = CGSizeMake(W, y);
}

@end
