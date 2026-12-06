#import "SFITvScreen.h"
#import "SFITvNowCard.h"
#import "SFITvRemoteView.h"
#import "SFITv.h"
#import "SFIStatus.h"
#import "SFIConnection.h"
#import "SFIGlow.h"
#import "SFITheme+Bars.h"
#import "SFIMetrics.h"

// The TV tab: what the TV plays (SFITvNowCard: a remote for its player, over the picture's glow) or, when
// it plays nothing, what to do; the TV's remote (feature tv-remote) - so the tab is never an empty page:
// the TV can always be worked from here; then the TV's downloads on their way.
@implementation SFITvScreen {
    UIScrollView *_scroll;
    SFIGlow *_glow;
    SFITvNowCard *_card;
    UIImageView *_idleMark;
    UILabel *_idleTitle, *_idleText, *_remoteHeader, *_dlHeader;
    SFITvRemoteView *_remote;
    UIStackView *_downloads;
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

- (void)viewDidLoad {
    [super viewDidLoad];
    [SFITheme.home styleNavigationItem:self.navigationItem];   // Sofa's own screen: the home theme's bars
    SFITheme *home = SFITheme.home;
    self.view.backgroundColor = home.background;
    _scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scroll.alwaysBounceVertical = YES;
    [self.view addSubview:_scroll];
    _glow = [SFIGlow new];
    _card = [[SFITvNowCard alloc] initWithHost:self];
    _idleMark = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"tv"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:30 weight:UIImageSymbolWeightRegular]]];
    _idleMark.tintColor = home.textDim;
    _idleMark.contentMode = UIViewContentModeCenter;
    _idleMark.backgroundColor = home.surface;
    _idleMark.layer.cornerRadius = 32;
    _idleTitle = [self label:[UIFont systemFontOfSize:20 weight:UIFontWeightSemibold] color:home.text lines:0];
    _idleTitle.text = @"Am Fernseher läuft gerade nichts";
    _idleText = [self label:[home type:SFITypeBody] color:home.textDim lines:0];
    _idleText.text = @"Such dir mit der Fernbedienung unten etwas aus – oder halte hier eine Kachel gedrückt und wähle „Auf dem Fernseher abspielen“.";
    _remoteHeader = [self label:[home type:SFITypeShelf] color:home.text lines:1];
    _remoteHeader.text = [home headerText:@"Fernbedienung"];
    _remoteHeader.accessibilityTraits = UIAccessibilityTraitHeader;
    _remote = [SFITvRemoteView new];
    __weak SFITvScreen *me = self;
    _remote.onKey = ^(NSString *key) { SFITvScreen *s = me; if (s) [SFITv press:key from:s]; };
    _dlHeader = [self label:[home type:SFITypeShelf] color:home.text lines:1];
    _dlHeader.text = [home headerText:@"Downloads am Fernseher"];
    _dlHeader.accessibilityTraits = UIAccessibilityTraitHeader;
    _downloads = [UIStackView new];
    _downloads.axis = UILayoutConstraintAxisVertical;
    _downloads.spacing = 14;
    for (UIView *v in @[_glow, _card, _idleMark, _idleTitle, _idleText, _remoteHeader, _remote, _dlHeader, _downloads]) [_scroll addSubview:v];
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(update) name:SFIStatusChanged object:nil];
    [nc addObserver:self selector:@selector(update) name:SFIConnectionChanged object:nil];
    [self update];
}

- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [SFIStatus.shared addListener:self]; [self update]; }
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; [SFIStatus.shared removeListener:self]; }

- (void)update {
    SFIStatus *status = SFIStatus.shared;
    SFITvState *tv = status.tv;
    _card.hidden = tv == nil;
    BOOL idle = tv == nil && status.known;
    _idleMark.hidden = _idleTitle.hidden = _idleText.hidden = !idle;
    _remote.hidden = _remoteHeader.hidden = ![SFIConnection.shared offers:@"tv-remote"];
    if (tv) [_card showState:tv at:status.tvAt];
    [_glow showPicture:tv ? (tv.item.img ?: tv.item.imgFallback) : nil];
    for (UIView *v in _downloads.arrangedSubviews) [v removeFromSuperview];
    for (SFIItem *i in status.downloads) [_downloads addArrangedSubview:[self downloadRow:i]];
    _dlHeader.hidden = status.downloads.count == 0;
    [self.view setNeedsLayout];
}

// a download on its way: title, what it is doing, its progress as a bar
- (UIView *)downloadRow:(SFIItem *)i {
    SFITheme *home = SFITheme.home;
    UILabel *t = [self label:[home type:SFITypeTileTitle] color:home.text lines:1];
    t.text = i.title;
    UILabel *s = [self label:[home type:SFITypeTileLine] color:home.textDim lines:1];
    NSString *st = i.dl.state;
    BOOL running = [st isEqualToString:@"running"], failed = [st isEqualToString:@"failed"];
    s.text = running ? [NSString stringWithFormat:@"Wird geladen · %.0f %%", i.dl.progress * 100]
           : [st isEqualToString:@"queued"] ? @"Wartet" : failed ? (i.dl.failure ?: @"Fehlgeschlagen") : st;
    if (failed) s.textColor = UIColor.systemRedColor;
    UIProgressView *bar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    bar.progress = running ? (float)i.dl.progress : 0;
    bar.progressTintColor = [SFITheme named:i.theme].progress;
    bar.trackTintColor = home.surface;
    bar.hidden = failed;
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[t, s, bar]];
    row.axis = UILayoutConstraintAxisVertical;
    row.spacing = 4;
    [row setCustomSpacing:8 afterView:s];
    row.isAccessibilityElement = YES;
    row.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", i.title ?: @"", s.text ?: @""];
    return row;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat W = self.view.bounds.size.width, m = SFIMetrics.margin + 4, w = MIN(W - 2 * m, 560), x = (W - w) / 2;
    CGFloat y = 8;
    if (!_card.hidden) {
        CGFloat h = [_card heightForWidth:w];
        _card.frame = CGRectMake(x, y, w, h);
        _glow.frame = CGRectMake(0, -400, W, 400 + y + h * 0.75);   // the light reaches up under the bar
        y += h + 36;
    }
    _glow.hidden = _card.hidden;
    if (!_idleTitle.hidden) {
        _idleMark.frame = CGRectMake(x, y + 4, 64, 64); y += 84;
        CGFloat th = [_idleTitle sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)].height;
        _idleTitle.frame = CGRectMake(x, y, w, th); y += th + 6;
        CGFloat bh = [_idleText sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)].height;
        _idleText.frame = CGRectMake(x, y, w, bh); y += bh + 34;
    }
    if (!_remote.hidden) {
        _remoteHeader.frame = CGRectMake(x, y, w, 28); y += 28 + 18;
        CGFloat h = [_remote heightForWidth:w];
        _remote.frame = CGRectMake(x, y, w, h); y += h + 36;
    }
    if (!_dlHeader.hidden) {
        _dlHeader.frame = CGRectMake(x, y, w, 28); y += 38;
        CGSize d = [_downloads systemLayoutSizeFittingSize:CGSizeMake(w, 0) withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
        _downloads.frame = CGRectMake(x, y, w, d.height); y += d.height + 20;
    }
    _scroll.contentSize = CGSizeMake(W, y);
}

@end
