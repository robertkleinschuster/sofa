// Newer UIKit than the deployment target is checked by respondsToSelector: (docs/ios.md "Toolchain")
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
#import "SFIPageScreen.h"
#import "SFIConnection.h"
#import "SFIModel.h"
#import "SFIInfo.h"
#import "SFITheme+Bars.h"
#import "SFIBrand.h"
#import "SFISearchScreen.h"
#import "SFIShelvesView.h"
#import "SFIOpen.h"
#import "SFIActions.h"
#import "SFIStateView.h"
#import "SFIStatus.h"
#import "SFIBackoff.h"

@implementation SFIPageScreen {
    NSString *_path;
    NSDictionary *_query;
    SFIShelvesView *_shelves;
    SFIStateView *_state;
    NSURLSessionDataTask *_loading;
    BOOL _stale;   // an action changed an item: reload when shown again
    NSDictionary *_downloads;   // id -> the TV's downloads on their way, as the status listed them
    SFIBackoff *_again;         // Sofa can't decide about this device yet (not_ready): asked again
    NSString *_themeName;       // the page's theme (the opener's word, then the page's own)
    SFITheme *_shown;           // the theme the screen is drawn in
    BOOL _branded;              // the brand is in the bar (once: it never changes while shown)
    UIBarButtonItem *_searchItem;
}

static const NSTimeInterval kBrandDeadline = 3;   // a logo slower than this: the page comes with the wordmark

- (instancetype)initWithPath:(NSString *)path query:(NSDictionary *)query title:(NSString *)title theme:(NSString *)theme {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _path = [path copy];
        _query = [query copy];
        _themeName = [theme copy] ?: @"home";
        self.title = title;
        self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
        // the brand (top left) names the page's app and the page header its title: no second title in
        // the bar (the title stays the page's name for the back menu and VoiceOver)
        self.navigationItem.titleView = [UIView new];
        // the bars take the theme now: the push that brings this page slides them over to it
        [self.theme styleNavigationItem:self.navigationItem];
    }
    return self;
}

- (SFITheme *)theme { return [SFITheme named:_themeName]; }

- (UIStatusBarStyle)preferredStatusBarStyle { return (_shown ?: self.theme).statusBarStyle; }

// the start page and an app's start: the brand says what it is; below them the page's title
- (BOOL)titled { return ![_path isEqualToString:@"home"] && ![_path hasPrefix:@"app/"]; }

// the app whose pages these are (its theme is named by its id): its search, as the TV's "Suche"
- (SFIApp *)app { return [SFIInfo.shared app:_themeName]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    _shelves = [[SFIShelvesView alloc] initWithFrame:self.view.bounds];
    _shelves.showsTitle = self.titled;
    _shelves.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _shelves.refreshControl = [UIRefreshControl new];
    [_shelves.refreshControl addTarget:self action:@selector(reload) forControlEvents:UIControlEventValueChanged];
    __weak SFIPageScreen *me = self;
    _shelves.select = ^(SFIItem *item, UIView *tile) { SFIPageScreen *s = me; if (s) [SFIOpen item:item from:s]; };
    _shelves.menu = ^UIMenu *(SFIItem *item) {
        SFIPageScreen *s = me;
        return s ? [SFIActions menuFor:item here:[s->_path isEqualToString:@"show"] ? s->_query[@"ref"] : nil from:s changed:^(SFIItem *now) { SFIPageScreen *t = me; if (t && now) [t->_shelves updateItems:@[now]]; }] : nil;
    };
    [self.view addSubview:_shelves];
    _state = [[SFIStateView alloc] initWithFrame:self.view.bounds];
    _state.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _state.retry = ^{ [me reload]; };
    [self.view addSubview:_state];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(statusChanged) name:SFIStatusChanged object:nil];
    [self applyTheme:NO];
    [self reload];
}

// the screen in its theme: the ground, the tiles, the bars (the navigation item's, the tab bar through
// SFINavigation), the status bar, the system's controls (light or dark)
- (void)applyTheme:(BOOL)animated {
    SFITheme *t = self.theme;
    if (t == _shown) return;
    _shown = t;
    void (^apply)(void) = ^{
        self.view.backgroundColor = t.background;
        self.overrideUserInterfaceStyle = t.interfaceStyle;
        self->_shelves.theme = t;
        self->_state.theme = t;
        self->_shelves.refreshControl.tintColor = t.textDim;
        [t styleNavigationItem:self.navigationItem];
        [self setNeedsStatusBarAppearanceUpdate];
    };
    if (animated && self.view.window) [UIView transitionWithView:self.view duration:0.25 options:UIViewAnimationOptionTransitionCrossDissolve animations:apply completion:nil];
    else apply();
    if ([self.navigationController isKindOfClass:SFINavigation.class]) [(SFINavigation *)self.navigationController pageChangedTheme:self];
}

// the brand (top left, after the back chevron) and "Suche" for an app that searches
- (void)showBrand {
    if (_branded) return;
    _branded = YES;
    SFITheme *t = self.theme;
    UIBarButtonItem *brand = [[UIBarButtonItem alloc] initWithCustomView:[[SFIBrand alloc] initWithTheme:t]];
    if ([brand respondsToSelector:@selector(setHidesSharedBackground:)]) brand.hidesSharedBackground = YES;   // iOS 26: no glass behind a logo
    self.navigationItem.leftItemsSupplementBackButton = YES;
    self.navigationItem.leftBarButtonItem = brand;
    NSMutableArray *right = [self.navigationItem.rightBarButtonItems ?: @[] mutableCopy];
    if (_searchItem) [right removeObject:_searchItem];
    _searchItem = nil;
    SFIApp *app = self.app;
    if (app.search) {
        __weak SFIPageScreen *me = self;
        UIBarButtonItem *search = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"magnifyingglass"] menu:nil];
        search.primaryAction = [UIAction actionWithTitle:@"Suche" image:[UIImage systemImageNamed:@"magnifyingglass"] identifier:nil handler:^(UIAction *a) {
            SFIPageScreen *s = me;
            if (!s) return;
            SFISearchScreen *sc = [SFISearchScreen new];
            sc.appID = app.appID;
            [s.navigationController pushViewController:sc animated:YES];
        }];
        search.accessibilityLabel = [NSString stringWithFormat:@"In %@ suchen", app.name];
        [right addObject:search];
        _searchItem = search;
    }
    self.navigationItem.rightBarButtonItems = right;
    [t styleNavigationItem:self.navigationItem];
}

// the TV's downloads: their tiles follow the progress ("↓ 42 %"); one that left the list (done, failed,
// cancelled on the TV) is asked for once (POST /mark without a change) and shows its final state
- (void)statusChanged {
    NSMutableDictionary *now = [NSMutableDictionary dictionary];
    for (SFIItem *i in SFIStatus.shared.downloads) if (i.itemID) now[i.itemID] = i;
    [_shelves updateItems:now.allValues];
    __weak SFIPageScreen *me = self;
    [_downloads enumerateKeysAndObjectsUsingBlock:^(NSString *key, SFIItem *old, BOOL *stop) {
        if (now[key] || !old.stored) return;
        [SFIConnection.shared.api post:@"state" body:@{@"item": old.stored} done:^(NSDictionary *json, NSError *error) {
            SFIItem *final = error ? nil : [SFIItem itemWithJSON:json[@"item"]];
            SFIPageScreen *s = me;
            if (s && final) [s->_shelves updateItems:@[final]];
        }];
    }];
    _downloads = now;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // back from a playback or another page: progress and marks may have changed
    if (_shelves.page && _stale) [self reload];
    _stale = YES;
    [SFIStatus.shared addListener:self];   // the TV's downloads, while shown
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [SFIStatus.shared removeListener:self];
}

// the page, the themes and the brand's logo asked at once; the page is shown when all are there
- (void)reload {
    SFIAPI *api = SFIConnection.shared.api;
    if (!api) return;
    [_loading cancel];
    [_again cancel];
    if (!_shelves.page) [_state showLoading];
    __weak SFIPageScreen *me = self;
    __block id answer = nil; __block NSError *failure = nil;
    __block BOOL paged = NO, themed = NO;
    void (^ready)(void) = ^{ if (paged && themed) [me loaded:answer error:failure]; };
    _loading = [api get:_path query:_query done:^(id json, NSError *error) { answer = json; failure = error; paged = YES; ready(); }];
    [SFIInfo.shared load:^(NSError *error) {
        SFIPageScreen *s = me;
        if (!s) return;
        [s applyTheme:s->_shelves.page != nil];
        __block BOOL done = NO;
        void (^branded)(void) = ^{ if (done) return; done = YES; [me showBrand]; themed = YES; ready(); };
        [SFIBrand prepare:s.theme done:branded];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kBrandDeadline * NSEC_PER_SEC)), dispatch_get_main_queue(), branded);
    }];
}

- (void)loaded:(id)json error:(NSError *)error {
    [_shelves.refreshControl endRefreshing];
    NSString *code = [SFIAPI codeOf:error];
    if ([SFIConnection.shared noteRefusal:error]) return;
    if ([code isEqualToString:SFINotReady]) {   // not a failure: the page comes once Sofa knows this device
        if (!_again) _again = [SFIBackoff new];
        __weak SFIPageScreen *me = self;
        [_again after:^{ [me reload]; }];
        return;
    }
    if (!error) [_again reset];
    if ([code isEqualToString:SFIPageGone]) { [self.navigationController popToRootViewControllerAnimated:YES]; return; }
    if ([error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorCancelled) return;
    SFIPage *page = error ? nil : [SFIPage pageWithJSON:json];
    if (!page) {
        if (!_shelves.page) [_state showError:error ? [SFIAPI messageOf:error] : @"Sofa hat eine unlesbare Seite geschickt."];
        return;
    }
    if (!self.title.length) self.title = page.title;
    // the page names its theme: another than the opener said (rare) crossfades to it
    if (page.theme.length && ![page.theme isEqualToString:_themeName]) {
        _themeName = page.theme;
        [self applyTheme:YES];
        _branded = NO;
        [SFIBrand prepare:self.theme done:^{ [self showBrand]; }];
    }
    if (page.shelves.count) [_state hide]; else [_state showEmpty:page.empty ?: @"Hier ist noch nichts."];
    _shelves.page = page;
}

@end
