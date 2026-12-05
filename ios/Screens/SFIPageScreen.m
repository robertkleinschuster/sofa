#import "SFIPageScreen.h"
#import "SFIConnection.h"
#import "SFIModel.h"
#import "SFIStyle.h"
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
}

- (instancetype)initWithPath:(NSString *)path query:(NSDictionary *)query title:(NSString *)title {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _path = [path copy];
        _query = [query copy];
        self.title = title;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SFIStyle.background;
    _shelves = [[SFIShelvesView alloc] initWithFrame:self.view.bounds];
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
    [self reload];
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
        [SFIConnection.shared.api post:@"mark" body:@{@"item": old.stored} done:^(NSDictionary *json, NSError *error) {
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

- (void)reload {
    SFIAPI *api = SFIConnection.shared.api;
    if (!api) return;
    [_loading cancel];
    [_again cancel];
    if (!_shelves.page) [_state showLoading];
    __weak SFIPageScreen *me = self;
    _loading = [api get:_path query:_query done:^(id json, NSError *error) { [me loaded:json error:error]; }];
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
    if (page.shelves.count) [_state hide]; else [_state showEmpty:page.empty ?: @"Hier ist noch nichts."];
    _shelves.page = page;
}

@end
