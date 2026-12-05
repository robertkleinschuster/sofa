#import "SFIPageScreen.h"
#import "SFIAccount.h"
#import "SFIModel.h"
#import "SFIStyle.h"
#import "SFIShelvesView.h"
#import "SFIOpen.h"
#import "SFIActions.h"
#import "SFIStateView.h"

@implementation SFIPageScreen {
    NSString *_path;
    NSDictionary *_query;
    SFIShelvesView *_shelves;
    SFIStateView *_state;
    NSURLSessionDataTask *_loading;
    BOOL _stale;   // an action changed an item: reload when shown again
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
        return s ? [SFIActions menuFor:item from:s changed:^(SFIItem *now) { [me reload]; }] : nil;
    };
    [self.view addSubview:_shelves];
    _state = [[SFIStateView alloc] initWithFrame:self.view.bounds];
    _state.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _state.retry = ^{ [me reload]; };
    [self.view addSubview:_state];
    [self reload];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // back from a playback or another page: progress and marks may have changed
    if (_shelves.page && _stale) [self reload];
    _stale = YES;
}

- (void)reload {
    SFIAPI *api = SFIAccount.shared.api;
    if (!api) return;
    [_loading cancel];
    if (!_shelves.page) [_state showLoading];
    __weak SFIPageScreen *me = self;
    _loading = [api get:_path query:_query done:^(id json, NSError *error) { [me loaded:json error:error]; }];
}

- (void)loaded:(id)json error:(NSError *)error {
    [_shelves.refreshControl endRefreshing];
    NSString *code = [SFIAPI codeOf:error];
    if ([code isEqualToString:SFINotPaired]) { [SFIAccount.shared forgetTellingSofa:NO]; return; }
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
