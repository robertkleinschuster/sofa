#import "SFISearchScreen.h"
#import "SFIConnection.h"
#import "SFIInfo.h"
#import "SFITheme+Bars.h"
#import "SFIShelvesView.h"
#import "SFIStateView.h"
#import "SFIOpen.h"
#import "SFIActions.h"

static const NSTimeInterval kSuggestDelay = 0.25;   // typing pauses this long before suggestions are asked

@interface SFISearchScreen () <UISearchBarDelegate, UISearchResultsUpdating, UITableViewDataSource, UITableViewDelegate>
@end

@implementation SFISearchScreen {
    UISearchController *_search;
    UITableView *_words;          // the recent searches, or suggestions while typing
    NSArray *_wordList;
    BOOL _suggesting;
    SFIShelvesView *_results;
    SFIStateView *_state;
    SFIApp *_app;
    NSURLSessionDataTask *_asking, *_suggest;
    NSUInteger _typed;
    SFITheme *_shown;
}

- (SFITheme *)theme { return [SFITheme named:_app.appID ?: self.appID]; }
- (UIStatusBarStyle)preferredStatusBarStyle { return self.theme.statusBarStyle; }

// the screen in the searched app's theme (crossfaded when the viewer picks another app)
- (void)applyTheme:(BOOL)animated {
    SFITheme *t = self.theme;
    if (t == _shown) return;
    _shown = t;
    void (^apply)(void) = ^{
        self.view.backgroundColor = t.background;
        self.overrideUserInterfaceStyle = t.interfaceStyle;
        self->_results.theme = t;
        self->_state.theme = t;
        self->_words.backgroundColor = t.background;
        self->_words.separatorColor = [t.text colorWithAlphaComponent:0.12];
        [self->_words reloadData];
        self->_search.searchBar.tintColor = t.focus;
        [self setNeedsStatusBarAppearanceUpdate];
    };
    [t styleNavigationItem:self.navigationItem];   // the bar's own change (outside the view's crossfade)
    if (animated && self.view.window) [UIView transitionWithView:self.view duration:0.25 options:UIViewAnimationOptionTransitionCrossDissolve animations:apply completion:nil];
    else apply();
    if ([self.navigationController isKindOfClass:SFINavigation.class]) [(SFINavigation *)self.navigationController pageChangedTheme:self];
}

- (instancetype)init {
    if ((self = [super initWithNibName:nil bundle:nil])) self.title = @"Suche";
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _search = [[UISearchController alloc] initWithSearchResultsController:nil];
    _search.obscuresBackgroundDuringPresentation = NO;
    _search.searchResultsUpdater = self;
    _search.searchBar.delegate = self;
    self.navigationItem.searchController = _search;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;

    _results = [[SFIShelvesView alloc] initWithFrame:self.view.bounds];
    _results.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _results.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    __weak SFISearchScreen *me = self;
    _results.select = ^(SFIItem *item, UIView *tile) { SFISearchScreen *s = me; if (s) [SFIOpen item:item from:s]; };
    _results.menu = ^UIMenu *(SFIItem *item) { SFISearchScreen *s = me; return s ? [SFIActions menuFor:item here:nil from:s changed:^(SFIItem *now) {}] : nil; };
    [self.view addSubview:_results];

    _words = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    _words.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _words.dataSource = self;
    _words.delegate = self;
    _words.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.view addSubview:_words];

    _state = [[SFIStateView alloc] initWithFrame:self.view.bounds];
    _state.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _state.retry = ^{ [me start]; };
    [self.view addSubview:_state];
    [self applyTheme:NO];
    [self start];
}

// the apps with a search; the first is chosen until the viewer picks another
- (void)start {
    [_state showLoading];
    [SFIInfo.shared load:^(NSError *error) {
        if (error) { [self->_state showError:[SFIAPI messageOf:error]]; return; }
        NSArray *apps = [SFIInfo.shared.apps filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"search == YES"]];
        if (!apps.count) { [self->_state showEmpty:@"Keine App kann suchen."]; return; }
        [self->_state hide];
        SFIApp *first = apps.firstObject;
        for (SFIApp *a in apps) if ([a.appID isEqualToString:self.appID]) first = a;
        [self choose:first];
        [self appMenu:apps];
    }];
}

- (void)appMenu:(NSArray *)apps {
    if (apps.count < 2) return;
    NSMutableArray *items = [NSMutableArray array];
    for (SFIApp *a in apps) {
        UIAction *x = [UIAction actionWithTitle:a.name image:nil identifier:nil handler:^(UIAction *y) { [self choose:a]; [self appMenu:apps]; }];
        x.state = a == _app ? UIMenuElementStateOn : UIMenuElementStateOff;
        [items addObject:x];
    }
    UIBarButtonItem *b = [[UIBarButtonItem alloc] initWithTitle:_app.name menu:[UIMenu menuWithTitle:@"Suchen in" children:items]];
    b.tintColor = self.theme.controlTint;
    self.navigationItem.rightBarButtonItem = b;
}

- (void)choose:(SFIApp *)app {
    _app = app;
    _search.searchBar.placeholder = app.searchPlaceholder ?: [NSString stringWithFormat:@"In %@ suchen", app.name];
    [self applyTheme:YES];
    NSString *q = _search.searchBar.text;
    if (q.length) [self searchFor:q]; else [self showRecent];
}

// --- before typing: the household's recent searches (shared with the TV's keyboard) ---

- (void)showRecent {
    _suggesting = NO;
    _words.hidden = NO;
    [_asking cancel];
    _asking = [SFIConnection.shared.api get:@"search" query:@{@"app": _app.appID} done:^(NSDictionary *json, NSError *error) {
        self->_wordList = SFIArr(json[@"recent"]) ?: @[];
        [self->_words reloadData];
    }];
}

// --- while typing: suggestions, a moment after the last key ---

- (void)updateSearchResultsForSearchController:(UISearchController *)sc {
    NSString *q = sc.searchBar.text;
    NSUInteger typed = ++_typed;
    if (!q.length) { [self showRecent]; return; }
    if (!_results.hidden && _results.page && !sc.searchBar.isFirstResponder) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kSuggestDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (typed != self->_typed) return;
        [self->_suggest cancel];
        self->_suggest = [SFIConnection.shared.api get:@"suggest" query:@{@"app": self->_app.appID, @"q": q} done:^(NSDictionary *json, NSError *error) {
            if (typed != self->_typed || error) return;
            self->_suggesting = YES;
            self->_wordList = SFIArr(json[@"list"]) ?: @[];
            self->_words.hidden = NO;
            [self->_words reloadData];
        }];
    });
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)bar { [self searchFor:bar.text]; }
- (void)searchBarCancelButtonClicked:(UISearchBar *)bar { [self showRecent]; }

// --- the results: a page ---

- (void)searchFor:(NSString *)q {
    if (!q.length || !_app) return;
    _typed++;
    [_search.searchBar resignFirstResponder];
    _search.searchBar.text = q;
    _words.hidden = YES;
    _results.page = nil;
    [_state showLoading];
    [_asking cancel];
    _asking = [SFIConnection.shared.api get:@"search" query:@{@"app": _app.appID, @"q": q} done:^(id json, NSError *error) {
        if ([error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorCancelled) return;
        SFIPage *page = error ? nil : [SFIPage pageWithJSON:json];
        if (!page) { [self->_state showError:error ? [SFIAPI messageOf:error] : @"Die Suche hat nicht geklappt."]; return; }
        if (page.shelves.count) [self->_state hide];
        else [self->_state showEmpty:page.empty ?: [NSString stringWithFormat:@"Nichts gefunden für „%@“.", q]];
        self->_results.page = page;
    }];
}

// --- the word list ---

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return _wordList.count; }
- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    return !_suggesting && _wordList.count ? @"Zuletzt gesucht" : nil;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [tv dequeueReusableCellWithIdentifier:@"w"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"w"];
    UIListContentConfiguration *t = c.defaultContentConfiguration;
    t.text = SFIStr(_wordList[ip.row]);
    t.image = [UIImage systemImageNamed:_suggesting ? @"magnifyingglass" : @"clock.arrow.circlepath"];
    t.imageProperties.tintColor = self.theme.textDim;
    t.textProperties.color = self.theme.text;
    t.textProperties.font = [self.theme type:SFITypeBody];
    c.contentConfiguration = t;
    c.backgroundColor = UIColor.clearColor;
    return c;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    NSString *q = SFIStr(_wordList[ip.row]);
    if (q) [self searchFor:q];
}

@end
