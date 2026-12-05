#import "SFITvScreen.h"
#import "SFITvNowCard.h"
#import "SFIStatus.h"
#import "SFITheme+Bars.h"
#import "SFIMetrics.h"

@implementation SFITvScreen {
    UIScrollView *_scroll;
    SFITvNowCard *_card;
    UILabel *_nothing, *_dlHeader;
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
    self.view.backgroundColor = SFITheme.home.background;
    _scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scroll.alwaysBounceVertical = YES;
    [self.view addSubview:_scroll];
    _card = [[SFITvNowCard alloc] initWithHost:self];
    _nothing = [self label:[SFITheme.home type:SFITypeBody] color:SFITheme.home.textDim lines:0];
    _nothing.text = @"Am Fernseher läuft gerade nichts. Halte eine Kachel gedrückt und wähle „Auf dem Fernseher abspielen“ – oder setze im Player ein Video auf dem Fernseher fort.";
    _dlHeader = [self label:[SFITheme.home type:SFITypeShelf] color:SFITheme.home.text lines:1];
    _dlHeader.text = @"Downloads am Fernseher";
    _dlHeader.accessibilityTraits = UIAccessibilityTraitHeader;
    _downloads = [UIStackView new];
    _downloads.axis = UILayoutConstraintAxisVertical;
    _downloads.spacing = 10;
    for (UIView *v in @[_card, _nothing, _dlHeader, _downloads]) [_scroll addSubview:v];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(update) name:SFIStatusChanged object:nil];
    [self update];
}

- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [SFIStatus.shared addListener:self]; [self update]; }
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; [SFIStatus.shared removeListener:self]; }

- (void)update {
    SFIStatus *status = SFIStatus.shared;
    SFITvState *tv = status.tv;
    _card.hidden = tv == nil;
    _nothing.hidden = tv != nil || !status.known;
    if (tv) [_card showState:tv at:status.tvAt];
    for (UIView *v in _downloads.arrangedSubviews) [v removeFromSuperview];
    for (SFIItem *i in status.downloads) [_downloads addArrangedSubview:[self downloadRow:i]];
    _dlHeader.hidden = status.downloads.count == 0;
    [self.view setNeedsLayout];
}

- (UIView *)downloadRow:(SFIItem *)i {
    UILabel *t = [self label:[SFITheme.home type:SFITypeTileTitle] color:SFITheme.home.text lines:1];
    t.text = i.title;
    UILabel *s = [self label:[SFITheme.home type:SFITypeTileLine] color:SFITheme.home.textDim lines:1];
    NSString *st = i.dl.state;
    s.text = [st isEqualToString:@"running"] ? [NSString stringWithFormat:@"%.0f %%", i.dl.progress * 100]
           : [st isEqualToString:@"queued"] ? @"Wartet" : [st isEqualToString:@"failed"] ? (i.dl.failure ?: @"Fehlgeschlagen") : st;
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[t, s]];
    row.axis = UILayoutConstraintAxisVertical;
    row.spacing = 2;
    return row;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat m = SFIMetrics.margin, w = MIN(self.view.bounds.size.width - 2 * m, 560), x = (self.view.bounds.size.width - w) / 2;
    CGFloat y = 12;
    if (!_card.hidden) {
        CGFloat h = [_card heightForWidth:w];
        _card.frame = CGRectMake(x, y, w, h);
        y += h + 28;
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
