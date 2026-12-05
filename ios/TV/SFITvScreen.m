#import "SFITvScreen.h"
#import "SFIStatus.h"
#import "SFIStyle.h"
#import "SFIImages.h"
#import "SFITv.h"
#import "SFITileCell.h"

@implementation SFITvScreen {
    UIScrollView *_scroll;
    UIView *_card;
    UIImageView *_picture;
    UILabel *_title, *_sub, *_state, *_time, *_nothing, *_dlHeader;
    UIProgressView *_bar;
    UIButton *_playPause, *_stop;
    UIStackView *_downloads;
    NSString *_shownImg;
}

- (instancetype)init {
    if ((self = [super initWithNibName:nil bundle:nil])) self.title = @"Fernseher";
    return self;
}

- (UILabel *)label:(UIFont *)font color:(UIColor *)color lines:(NSInteger)lines {
    UILabel *l = [UILabel new];
    l.font = font; l.textColor = color; l.numberOfLines = lines;
    return l;
}

- (UIButton *)button:(NSString *)icon title:(NSString *)title action:(void (^)(void))action {
    UIButtonConfiguration *c = [UIButtonConfiguration filledButtonConfiguration];
    c.image = [UIImage systemImageNamed:icon];
    c.imagePadding = 8;
    c.title = title;
    c.baseBackgroundColor = SFIStyle.surface;
    c.baseForegroundColor = SFIStyle.text;
    c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    return [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(UIAction *a) { action(); }]];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SFIStyle.background;
    _scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scroll.alwaysBounceVertical = YES;
    [self.view addSubview:_scroll];
    _card = [UIView new];
    _card.backgroundColor = SFIStyle.surface;
    _card.layer.cornerRadius = 14;
    _card.clipsToBounds = YES;
    _picture = [UIImageView new];
    _picture.contentMode = UIViewContentModeScaleAspectFill;
    _picture.clipsToBounds = YES;
    _picture.backgroundColor = SFIStyle.background;
    _title = [self label:[UIFont systemFontOfSize:20 weight:UIFontWeightSemibold] color:SFIStyle.text lines:2];
    _sub = [self label:SFIStyle.tileSubFont color:SFIStyle.textDim lines:1];
    _state = [self label:[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold] color:SFIStyle.accent lines:1];
    _time = [self label:[UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular] color:SFIStyle.textDim lines:1];
    _bar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    _bar.progressTintColor = SFIStyle.progress;
    __weak SFITvScreen *me = self;
    _playPause = [self button:@"pause.fill" title:@"Pause" action:^{
        SFITvScreen *s = me;
        if (s) [SFITv control:[SFIStatus.shared.tv.state isEqualToString:@"playing"] ? @"pause" : @"play" from:s];
    }];
    _stop = [self button:@"stop.fill" title:@"Beenden" action:^{ SFITvScreen *s = me; if (s) [SFITv control:@"stop" from:s]; }];
    for (UIView *v in @[_picture, _title, _sub, _state, _time, _bar, _playPause, _stop]) [_card addSubview:v];
    _nothing = [self label:SFIStyle.bodyFont color:SFIStyle.textDim lines:0];
    _nothing.text = @"Am Fernseher läuft gerade nichts. Halte eine Kachel gedrückt und wähle „Auf dem Fernseher abspielen“.";
    _dlHeader = [self label:SFIStyle.shelfFont color:SFIStyle.text lines:1];
    _dlHeader.text = @"Downloads am Fernseher";
    _downloads = [UIStackView new];
    _downloads.axis = UILayoutConstraintAxisVertical;
    _downloads.spacing = 10;
    for (UIView *v in @[_card, _nothing, _dlHeader, _downloads]) [_scroll addSubview:v];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(update) name:SFIStatusChanged object:nil];
    [self update];
}

- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [SFIStatus.shared addListener:self]; }
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; [SFIStatus.shared removeListener:self]; }

- (void)update {
    SFITvState *tv = SFIStatus.shared.tv;
    _card.hidden = tv == nil;
    _nothing.hidden = tv != nil || !SFIStatus.shared.known;
    if (tv) {
        _title.text = tv.item.title;
        _sub.text = tv.item.sub;
        NSDictionary *names = @{@"playing": @"LÄUFT", @"paused": @"PAUSIERT", @"buffering": @"LÄDT …", @"ended": @"ZU ENDE", @"failed": @"FEHLER"};
        _state.text = names[tv.state] ?: tv.state.uppercaseString;
        _bar.hidden = tv.live || tv.duration <= 0;
        _bar.progress = tv.duration > 0 ? (float)(tv.position / tv.duration) : 0;
        _time.text = tv.live ? @"Live" : tv.duration > 0 ? [NSString stringWithFormat:@"%@ / %@", [self clock:tv.position], [self clock:tv.duration]] : nil;
        BOOL playing = [tv.state isEqualToString:@"playing"] || [tv.state isEqualToString:@"buffering"];
        UIButtonConfiguration *c = _playPause.configuration;
        c.image = [UIImage systemImageNamed:playing ? @"pause.fill" : @"play.fill"];
        c.title = playing ? @"Pause" : @"Abspielen";
        _playPause.configuration = c;
        NSString *img = tv.item.img ?: tv.item.imgFallback;
        if (![img isEqualToString:_shownImg]) {
            _shownImg = img;
            _picture.image = nil;
            [[SFIImages shared] load:img size:CGSizeMake(400, 225) done:^(UIImage *i) { if (i) self->_picture.image = i; }];
        }
    }
    for (UIView *v in _downloads.arrangedSubviews) [v removeFromSuperview];
    for (SFIItem *i in SFIStatus.shared.downloads) [_downloads addArrangedSubview:[self downloadRow:i]];
    _dlHeader.hidden = SFIStatus.shared.downloads.count == 0;
    [self.view setNeedsLayout];
}

- (UIView *)downloadRow:(SFIItem *)i {
    UILabel *t = [self label:SFIStyle.tileTitleFont color:SFIStyle.text lines:1];
    t.text = i.title;
    UILabel *s = [self label:SFIStyle.tileSubFont color:SFIStyle.textDim lines:1];
    NSString *st = i.dl.state;
    s.text = [st isEqualToString:@"running"] ? [NSString stringWithFormat:@"%.0f %%", i.dl.progress * 100]
           : [st isEqualToString:@"queued"] ? @"Wartet" : [st isEqualToString:@"failed"] ? (i.dl.failure ?: @"Fehlgeschlagen") : st;
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[t, s]];
    row.axis = UILayoutConstraintAxisVertical;
    row.spacing = 2;
    return row;
}

- (NSString *)clock:(double)s { return [SFITileCell clock:s]; }

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat m = SFIStyle.margin, w = MIN(self.view.bounds.size.width - 2 * m, 560), x = (self.view.bounds.size.width - w) / 2;
    CGFloat y = 12;
    if (!_card.hidden) {
        CGFloat ph = round(w * 9 / 16), cw = w - 32;
        _picture.frame = CGRectMake(0, 0, w, ph);
        CGFloat cy = ph + 14;
        _state.frame = CGRectMake(16, cy, cw, 16); cy += 22;
        CGFloat th = [_title sizeThatFits:CGSizeMake(cw, 60)].height;
        _title.frame = CGRectMake(16, cy, cw, th); cy += th + 2;
        _sub.frame = CGRectMake(16, cy, cw, 18); cy += 26;
        _bar.frame = CGRectMake(16, cy, cw, 4); cy += _bar.hidden ? 0 : 10;
        _time.frame = CGRectMake(16, cy, cw, 18); cy += 30;
        CGFloat bw = (cw - 12) / 2;
        _playPause.frame = CGRectMake(16, cy, bw, 46);
        _stop.frame = CGRectMake(16 + bw + 12, cy, bw, 46); cy += 46 + 16;
        _card.frame = CGRectMake(x, y, w, cy);
        y += cy + 28;
    }
    if (!_nothing.hidden) {
        CGFloat h = [_nothing sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)].height;
        _nothing.frame = CGRectMake(x, y + 20, w, h);
        y += h + 48;
    }
    if (!_dlHeader.hidden) {
        _dlHeader.frame = CGRectMake(x, y, w, 28); y += 36;
        CGSize d = [_downloads systemLayoutSizeFittingSize:CGSizeMake(w, 0) withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
        _downloads.frame = CGRectMake(x, y, w, d.height); y += d.height + 20;
    }
    _scroll.contentSize = CGSizeMake(self.view.bounds.size.width, y);
}

@end
