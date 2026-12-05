#import "SFIPageScreen.h"
#import "SFIAccount.h"
#import "SFIModel.h"
#import "SFIStyle.h"
#import "SFITileCell.h"
#import "SFIShelfHeader.h"
#import "SFIOpen.h"
#import "SFIStateView.h"

static NSString *const kTile = @"tile", *const kHeader = @"header";

@interface SFIPageScreen () <UICollectionViewDataSource, UICollectionViewDelegate>
@end

@implementation SFIPageScreen {
    NSString *_path;
    NSDictionary *_query;
    SFIPage *_page;
    UICollectionView *_list;
    SFIStateView *_state;
    NSURLSessionDataTask *_loading;
    NSMutableSet *_loadingMore;   // shelf indexes loading more
}

- (instancetype)initWithPath:(NSString *)path query:(NSDictionary *)query title:(NSString *)title {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _path = [path copy];
        _query = [query copy];
        _loadingMore = [NSMutableSet set];
        self.title = title;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SFIStyle.background;
    _list = [[UICollectionView alloc] initWithFrame:self.view.bounds collectionViewLayout:[self layout]];
    _list.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _list.backgroundColor = SFIStyle.background;
    _list.dataSource = self;
    _list.delegate = self;
    [_list registerClass:SFITileCell.class forCellWithReuseIdentifier:kTile];
    [_list registerClass:SFIShelfHeader.class forSupplementaryViewOfKind:UICollectionElementKindSectionHeader withReuseIdentifier:kHeader];
    _list.refreshControl = [UIRefreshControl new];
    [_list.refreshControl addTarget:self action:@selector(reload) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:_list];
    _state = [[SFIStateView alloc] initWithFrame:self.view.bounds];
    _state.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    __weak SFIPageScreen *me = self;
    _state.retry = ^{ [me reload]; };
    [self.view addSubview:_state];
    [self reload];
}

- (void)reload {
    SFIAPI *api = SFIAccount.shared.api;
    if (!api) return;
    [_loading cancel];
    if (!_page) [_state showLoading];
    __weak SFIPageScreen *me = self;
    _loading = [api get:_path query:_query done:^(id json, NSError *error) { [me loaded:json error:error]; }];
}

- (void)loaded:(id)json error:(NSError *)error {
    [_list.refreshControl endRefreshing];
    NSString *code = [SFIAPI codeOf:error];
    if ([code isEqualToString:SFINotPaired]) { [SFIAccount.shared forgetTellingSofa:NO]; return; }
    if ([code isEqualToString:SFIPageGone]) { [self.navigationController popToRootViewControllerAnimated:YES]; return; }
    if (error.code == NSURLErrorCancelled && [error.domain isEqualToString:NSURLErrorDomain]) return;
    SFIPage *page = error ? nil : [SFIPage pageWithJSON:json];
    if (!page) {
        if (!_page) [_state showError:error ? [SFIAPI messageOf:error] : @"Sofa hat eine unlesbare Seite geschickt."];
        return;
    }
    _page = page;
    [_loadingMore removeAllObjects];
    if (!self.title.length) self.title = page.title;
    if (page.shelves.count) [_state hide]; else [_state showEmpty:page.empty ?: @"Hier ist noch nichts."];
    [_list reloadData];
}

// --- layout: one section per shelf; a rail is a sideways-scrolling row, a grid wraps ---

- (UICollectionViewLayout *)layout {
    __weak SFIPageScreen *me = self;
    UICollectionViewCompositionalLayoutConfiguration *conf = [UICollectionViewCompositionalLayoutConfiguration new];
    conf.interSectionSpacing = 22;
    return [[UICollectionViewCompositionalLayout alloc] initWithSectionProvider:^NSCollectionLayoutSection *(NSInteger i, id<NSCollectionLayoutEnvironment> env) {
        return [me sectionFor:i width:env.container.effectiveContentSize.width];
    } configuration:conf];
}

- (NSCollectionLayoutSection *)sectionFor:(NSInteger)i width:(CGFloat)width {
    SFIShelf *shelf = i < (NSInteger)_page.shelves.count ? _page.shelves[i] : nil;
    SFITileStyle style = shelf.style;
    CGSize pic = [SFIStyle tileSize:style width:width];
    BOOL captioned = style != SFITileApp && style != SFITileButton;
    CGFloat h = pic.height + (captioned ? SFITileCell.textHeight : 0);
    CGFloat m = SFIStyle.margin, gap = SFIStyle.gap;
    NSCollectionLayoutSection *s;
    if (shelf.grid) {
        NSInteger columns = MAX(1, (NSInteger)floor((width - 2 * m + gap) / (pic.width + gap)));
        CGFloat w = floor((width - 2 * m - gap * (columns - 1)) / columns);
        CGFloat gh = round(w * pic.height / pic.width) + (captioned ? SFITileCell.textHeight : 0);
        NSCollectionLayoutItem *item = [NSCollectionLayoutItem itemWithLayoutSize:[NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension absoluteDimension:w] heightDimension:[NSCollectionLayoutDimension absoluteDimension:gh]]];
        NSCollectionLayoutGroup *row = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:[NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1] heightDimension:[NSCollectionLayoutDimension absoluteDimension:gh]] repeatingSubitem:item count:columns];
        row.interItemSpacing = [NSCollectionLayoutSpacing fixedSpacing:gap];
        s = [NSCollectionLayoutSection sectionWithGroup:row];
        s.interGroupSpacing = 14;
    } else {
        NSCollectionLayoutItem *item = [NSCollectionLayoutItem itemWithLayoutSize:[NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension absoluteDimension:pic.width] heightDimension:[NSCollectionLayoutDimension absoluteDimension:h]]];
        NSCollectionLayoutGroup *g = [NSCollectionLayoutGroup horizontalGroupWithLayoutSize:item.layoutSize subitems:@[item]];
        s = [NSCollectionLayoutSection sectionWithGroup:g];
        s.orthogonalScrollingBehavior = UICollectionLayoutSectionOrthogonalScrollingBehaviorContinuous;
        s.interGroupSpacing = gap;
        __weak SFIPageScreen *me = self;
        s.visibleItemsInvalidationHandler = ^(NSArray *visible, CGPoint offset, id<NSCollectionLayoutEnvironment> env) {
            NSInteger last = 0;
            for (id<NSCollectionLayoutVisibleItem> v in visible) last = MAX(last, v.indexPath.item);
            [me nearEnd:i last:last];
        };
    }
    s.contentInsets = NSDirectionalEdgeInsetsMake(0, m, 0, m);
    if (shelf.title.length) {
        NSCollectionLayoutBoundarySupplementaryItem *head = [NSCollectionLayoutBoundarySupplementaryItem boundarySupplementaryItemWithLayoutSize:[NSCollectionLayoutSize sizeWithWidthDimension:[NSCollectionLayoutDimension fractionalWidthDimension:1] heightDimension:[NSCollectionLayoutDimension absoluteDimension:34]] elementKind:UICollectionElementKindSectionHeader alignment:NSRectAlignmentTopLeading];
        s.boundarySupplementaryItems = @[head];
    }
    return s;
}

// a rail near its end: append what GET /more/{handle} has (hinten anhängen - nothing jumps)
- (void)nearEnd:(NSInteger)i last:(NSInteger)last {
    if (i >= (NSInteger)_page.shelves.count) return;
    SFIShelf *shelf = _page.shelves[i];
    if (!shelf.more || [_loadingMore containsObject:@(i)] || last < (NSInteger)shelf.items.count - 6) return;
    [_loadingMore addObject:@(i)];
    SFIPage *page = _page;
    __weak SFIPageScreen *me = self;
    [SFIAccount.shared.api get:[@"more/" stringByAppendingString:shelf.more] query:nil done:^(NSDictionary *json, NSError *error) {
        SFIPageScreen *s = me;
        if (!s || s->_page != page) return;
        if (error) { [s->_loadingMore removeObject:@(i)]; return; }
        NSMutableArray *items = [NSMutableArray array];
        for (id x in SFIArr(json[@"items"])) { SFIItem *it = [SFIItem itemWithJSON:x]; if (it) [items addObject:it]; }
        NSInteger from = shelf.items.count;
        [shelf appendItems:items more:SFINum(json[@"more"]).boolValue];
        NSMutableArray *paths = [NSMutableArray array];
        for (NSInteger k = 0; k < (NSInteger)items.count; k++) [paths addObject:[NSIndexPath indexPathForItem:from + k inSection:i]];
        [s->_list insertItemsAtIndexPaths:paths];
        [s->_loadingMore removeObject:@(i)];
    }];
}

// --- data ---

- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)cv { return _page.shelves.count; }
- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)s { return ((SFIShelf *)_page.shelves[s]).items.count; }

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
    SFITileCell *c = [cv dequeueReusableCellWithReuseIdentifier:kTile forIndexPath:ip];
    SFIShelf *shelf = _page.shelves[ip.section];
    [c setItem:shelf.items[ip.item] style:shelf.style];
    return c;
}

- (UICollectionReusableView *)collectionView:(UICollectionView *)cv viewForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)ip {
    SFIShelfHeader *h = [cv dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:kHeader forIndexPath:ip];
    h.text = ((SFIShelf *)_page.shelves[ip.section]).title;
    return h;
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
    SFIItem *item = ((SFIShelf *)_page.shelves[ip.section]).items[ip.item];
    [SFIOpen item:item from:self];
}

@end
