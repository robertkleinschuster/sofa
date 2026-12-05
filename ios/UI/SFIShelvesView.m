#import "SFIShelvesView.h"
#import "SFIItemPreview.h"
#import "SFIConnection.h"
#import "SFIMetrics.h"
#import "SFITileCell.h"
#import "SFIShelfHeader.h"
#import "SFIPageHeader.h"
#import "SFIPageBackground.h"

static NSString *const kTile = @"tile", *const kHeader = @"header", *const kPageHeader = @"page";

@interface SFIShelvesView () <UICollectionViewDataSource, UICollectionViewDelegate>
@end

@implementation SFIShelvesView {
    NSMutableSet *_loadingMore;   // shelves (index) asking for more
    SFIPageBackground *_ground;
}

- (instancetype)initWithFrame:(CGRect)frame {
    __block __weak SFIShelvesView *weakSelf;
    UICollectionViewCompositionalLayout *layout = [[UICollectionViewCompositionalLayout alloc] initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger i, id<NSCollectionLayoutEnvironment> env) {
        return [weakSelf sectionFor:i width:env.container.effectiveContentSize.width];
    } configuration:[UICollectionViewCompositionalLayoutConfiguration new]];
    if ((self = [super initWithFrame:frame collectionViewLayout:layout])) {
        weakSelf = self;
        _loadingMore = [NSMutableSet set];
        _ground = [[SFIPageBackground alloc] initWithFrame:self.bounds];
        self.backgroundView = _ground;
        self.theme = SFITheme.home;
        self.dataSource = self;
        self.delegate = self;
        self.contentInset = UIEdgeInsetsMake(8, 0, 28, 0);
        [self registerClass:SFITileCell.class forCellWithReuseIdentifier:kTile];
        [self registerClass:SFIShelfHeader.class forSupplementaryViewOfKind:UICollectionElementKindSectionHeader withReuseIdentifier:kHeader];
        [self registerClass:SFIPageHeader.class forSupplementaryViewOfKind:kPageHeader withReuseIdentifier:kPageHeader];
        [self configure];
        // Dynamic Type: captions and headers change their height
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(textSizeChanged) name:UIContentSizeCategoryDidChangeNotification object:nil];
    }
    return self;
}

- (void)textSizeChanged {
    [self configure];
    [self reloadData];
}

- (void)setTheme:(SFITheme *)theme {
    _theme = theme;
    _ground.theme = theme;
    self.indicatorStyle = theme.light ? UIScrollViewIndicatorStyleBlack : UIScrollViewIndicatorStyleWhite;
}

- (void)setPage:(SFIPage *)page {
    _page = page;
    [_loadingMore removeAllObjects];
    [self configure];
    [self reloadData];
}

- (void)setShowsTitle:(BOOL)showsTitle {
    _showsTitle = showsTitle;
    [self configure];
}

// the page's head (a global header, its height known in advance) and the space between shelves
- (void)configure {
    UICollectionViewCompositionalLayoutConfiguration *conf = [UICollectionViewCompositionalLayoutConfiguration new];
    conf.interSectionSpacing = 16;   // the captions keep their two lines' room below a rail already
    if (self.hasPageHeader) {
        CGFloat w = self.bounds.size.width > 0 ? self.bounds.size.width : UIScreen.mainScreen.bounds.size.width;
        CGFloat h = [SFIPageHeader heightForTitle:_page.title subtitle:_page.subtitle backdrop:_page.backdrop theme:_theme width:w];
        conf.boundarySupplementaryItems = @[[NSCollectionLayoutBoundarySupplementaryItem boundarySupplementaryItemWithLayoutSize:
            [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1] heightDimension:[NSCollectionLayoutDimension absoluteDimension:h]]
            elementKind:kPageHeader alignment:NSRectAlignmentTop]];
    }
    ((UICollectionViewCompositionalLayout *)self.collectionViewLayout).configuration = conf;
}

- (BOOL)hasPageHeader { return _showsTitle && (_page.title.length || _page.backdrop.length); }

// a new width (turning an iPad): the page's head measures its text again
- (void)setBounds:(CGRect)bounds {
    BOOL wider = bounds.size.width != self.bounds.size.width;
    [super setBounds:bounds];
    if (wider && self.hasPageHeader) [self configure];
}

- (NSCollectionLayoutSection *)sectionFor:(NSInteger)i width:(CGFloat)width {
    SFIShelf *shelf = i < (NSInteger)_page.shelves.count ? _page.shelves[i] : nil;
    SFITileStyle style = shelf.style;
    CGSize pic = [SFIMetrics tileSize:style width:width];
    CGFloat text = [SFITileCell captionHeight:style theme:_theme], m = SFIMetrics.margin, gap = [SFIMetrics gap:style width:width];
    NSCollectionLayoutDimension *(^abs)(CGFloat) = ^(CGFloat v) { return [NSCollectionLayoutDimension absoluteDimension:v]; };
    NSCollectionLayoutSection *s;
    if (shelf.grid) {
        NSInteger columns = MAX(1, (NSInteger)floor((width - 2 * m + gap) / (pic.width + gap)));
        CGFloat w = floor((width - 2 * m - gap * (columns - 1)) / columns);
        CGFloat h = round(w * pic.height / pic.width) + text;
        NSCollectionLayoutItem *item = [NSCollectionLayoutItem itemWithLayoutSize:[NSCollectionLayoutSize sizeWithWidthDimension:abs(w) heightDimension:abs(h)]];
        NSCollectionLayoutGroup *row = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:[NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1] heightDimension:abs(h)] repeatingSubitem:item count:columns];
        row.interItemSpacing = [NSCollectionLayoutSpacing fixedSpacing:gap];
        s = [NSCollectionLayoutSection sectionWithGroup:row];
        s.interGroupSpacing = gap;
    } else {
        NSCollectionLayoutItem *item = [NSCollectionLayoutItem itemWithLayoutSize:[NSCollectionLayoutSize sizeWithWidthDimension:abs(pic.width) heightDimension:abs(pic.height + text)]];
        NSCollectionLayoutGroup *g = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:item.layoutSize subitems:@[item]];
        s = [NSCollectionLayoutSection sectionWithGroup:g];
        s.orthogonalScrollingBehavior = UICollectionLayoutSectionOrthogonalScrollingBehaviorContinuous;
        s.interGroupSpacing = gap;
        __weak SFIShelvesView *me = self;
        s.visibleItemsInvalidationHandler = ^(NSArray *visible, CGPoint offset, id<NSCollectionLayoutEnvironment> env) {
            NSInteger last = 0;
            for (id<NSCollectionLayoutVisibleItem> v in visible) last = MAX(last, v.indexPath.item);
            [me nearEnd:i last:last];
        };
    }
    s.contentInsets = NSDirectionalEdgeInsetsMake(0, m, 0, m);
    if (shelf.title.length) {
        s.boundarySupplementaryItems = @[[NSCollectionLayoutBoundarySupplementaryItem boundarySupplementaryItemWithLayoutSize:
            [NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1] heightDimension:abs([SFIShelfHeader heightFor:_theme])]
            elementKind:UICollectionElementKindSectionHeader alignment:NSRectAlignmentTopLeading]];
    }
    return s;
}

- (void)nearEnd:(NSInteger)i last:(NSInteger)last {
    if (i >= (NSInteger)_page.shelves.count) return;
    SFIShelf *shelf = _page.shelves[i];
    if (!shelf.more || [_loadingMore containsObject:@(i)] || last < (NSInteger)shelf.items.count - 6) return;
    [_loadingMore addObject:@(i)];
    SFIPage *page = _page;
    __weak SFIShelvesView *me = self;
    [SFIConnection.shared.api get:[@"more/" stringByAppendingString:shelf.more] query:nil done:^(NSDictionary *json, NSError *error) {
        SFIShelvesView *v = me;
        if (!v || v->_page != page) return;
        if (error) {
            // a gone page (410) has no more; an error of the network may ask again later
            if ([[SFIAPI codeOf:error] isEqualToString:SFIPageGone]) [shelf appendItems:@[] more:NO];
            [v->_loadingMore removeObject:@(i)];
            return;
        }
        NSMutableArray *items = [NSMutableArray array];
        for (id x in SFIArr(json[@"items"])) { SFIItem *it = [SFIItem itemWithJSON:x]; if (it) [items addObject:it]; }
        NSInteger from = shelf.items.count;
        [shelf appendItems:items more:SFINum(json[@"more"]).boolValue];
        NSMutableArray *paths = [NSMutableArray array];
        for (NSInteger k = 0; k < (NSInteger)items.count; k++) [paths addObject:[NSIndexPath indexPathForItem:from + k inSection:i]];
        if (paths.count) [v insertItemsAtIndexPaths:paths];
        [v->_loadingMore removeObject:@(i)];
    }];
}

- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)cv { return _page.shelves.count; }
- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)s { return ((SFIShelf *)_page.shelves[s]).items.count; }

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
    SFITileCell *c = [cv dequeueReusableCellWithReuseIdentifier:kTile forIndexPath:ip];
    SFIShelf *shelf = _page.shelves[ip.section];
    [c setItem:shelf.items[ip.item] style:shelf.style theme:_theme];
    return c;
}

- (UICollectionReusableView *)collectionView:(UICollectionView *)cv viewForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)ip {
    if ([kind isEqualToString:kPageHeader]) {
        SFIPageHeader *p = [cv dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:kPageHeader forIndexPath:ip];
        [p setTitle:_page.title subtitle:_page.subtitle backdrop:_page.backdrop theme:_theme];
        return p;
    }
    SFIShelfHeader *h = [cv dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:kHeader forIndexPath:ip];
    [h setText:((SFIShelf *)_page.shelves[ip.section]).title theme:_theme];
    return h;
}

- (void)updateItems:(NSArray *)items {
    NSMutableArray *paths = [NSMutableArray array];
    [_page.shelves enumerateObjectsUsingBlock:^(SFIShelf *shelf, NSUInteger section, BOOL *stop) {
        for (SFIItem *item in items)
            [[shelf replaceItem:item] enumerateIndexesUsingBlock:^(NSUInteger n, BOOL *s) { [paths addObject:[NSIndexPath indexPathForItem:n inSection:section]]; }];
    }];
    if (paths.count) [self reconfigureItemsAtIndexPaths:paths];
}

- (SFIItem *)itemAt:(NSIndexPath *)ip { return ((SFIShelf *)_page.shelves[ip.section]).items[ip.item]; }

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
    if (self.select) self.select([self itemAt:ip], [cv cellForItemAtIndexPath:ip]);
}

- (UIContextMenuConfiguration *)collectionView:(UICollectionView *)cv contextMenuConfigurationForItemsAtIndexPaths:(NSArray *)paths point:(CGPoint)point {
    if (paths.count != 1 || !self.menu) return nil;
    SFIItem *item = [self itemAt:paths.firstObject];
    UIMenu *menu = self.menu(item);
    if (!menu) return nil;
    // the item's head (picture, text) for what plays or opens; apps and buttons keep their own tile
    UIViewController *(^preview)(void) = item.kind == SFIItemAction ? nil : ^UIViewController *{ return [[SFIItemPreview alloc] initWithItem:item]; };
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:preview actionProvider:^UIMenu *(NSArray *suggested) { return menu; }];
}

@end
