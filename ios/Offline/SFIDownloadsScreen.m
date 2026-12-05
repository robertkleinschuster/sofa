#import "SFIDownloadsScreen.h"
#import "SFIOffline.h"
#import "SFIPlayback.h"
#import "SFITheme+Bars.h"
#import "SFIImages.h"
#import "SFIStateView.h"

@implementation SFIDownloadsScreen {
    SFIStateView *_empty;
}

- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStylePlain])) self.title = @"Downloads";
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [SFITheme.home styleNavigationItem:self.navigationItem];   // Sofa's own screen: the home theme's bars
    self.tableView.backgroundColor = SFITheme.home.background;
    self.tableView.rowHeight = 84;
    _empty = [[SFIStateView alloc] initWithFrame:self.view.bounds];
    _empty.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.backgroundView = _empty;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed) name:SFIOfflineChanged object:nil];
    [self changed];
}

- (void)changed {
    if (SFIOffline.shared.videos.count) [_empty hide];
    else [_empty showEmpty:@"Noch nichts auf diesem iPhone. Halte eine Kachel gedrückt und wähle „Aufs iPhone laden“ – dann läuft das Video auch ohne Verbindung."];
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return SFIOffline.shared.videos.count; }

- (NSString *)stateOf:(SFIOfflineVideo *)v {
    switch (v.state) {
        case SFIOfflineOnTV: return @"Wird zuerst auf den Fernseher geladen …";
        case SFIOfflineLoading: return [NSString stringWithFormat:@"Wird geladen … %.0f %%", v.progress * 100];
        case SFIOfflineFailed: return v.failure ?: @"Fehlgeschlagen – zum Wiederholen tippen";
        case SFIOfflineDone: return [NSByteCountFormatter stringFromByteCount:v.bytes countStyle:NSByteCountFormatterCountStyleFile];
    }
    return @"";
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    SFIOfflineVideo *v = SFIOffline.shared.videos[ip.row];
    UIListContentConfiguration *t = [UIListContentConfiguration subtitleCellConfiguration];
    t.text = v.item.title;
    t.secondaryText = [self stateOf:v];
    t.textProperties.color = SFITheme.home.text;
    t.secondaryTextProperties.color = v.state == SFIOfflineFailed ? UIColor.systemRedColor : SFITheme.home.textDim;
    t.imageProperties.maximumSize = CGSizeMake(112, 63);
    t.imageProperties.cornerRadius = 6;
    t.image = [self placeholder];
    c.contentConfiguration = t;
    c.backgroundColor = SFITheme.home.background;
    NSString *img = v.item.img ?: v.item.imgFallback;
    __weak UITableView *weakTv = tv;
    if (img) [[SFIImages shared] load:img size:CGSizeMake(112, 63) done:^(UIImage *i) {
        UITableViewCell *cell = [weakTv cellForRowAtIndexPath:ip];
        UIListContentConfiguration *cc = (UIListContentConfiguration *)cell.contentConfiguration;
        if (!i || ![cc isKindOfClass:UIListContentConfiguration.class] || ![cc.text isEqualToString:v.item.title]) return;
        cc.image = i;
        cell.contentConfiguration = cc;
    }];
    return c;
}

- (UIImage *)placeholder {
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(112, 63)];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) { [SFITheme.home.surface setFill]; UIRectFill(CGRectMake(0, 0, 112, 63)); }];
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    SFIOfflineVideo *v = SFIOffline.shared.videos[ip.row];
    if (v.state == SFIOfflineDone && v.asset) [SFIPlayback.shared playOffline:v.asset item:v.item];
    else if (v.state == SFIOfflineFailed) [SFIOffline.shared add:v.item];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tv trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)ip {
    SFIOfflineVideo *v = SFIOffline.shared.videos[ip.row];
    UIContextualAction *del = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Löschen"
        handler:^(UIContextualAction *a, UIView *view, void (^done)(BOOL)) { [SFIOffline.shared remove:v]; done(YES); }];
    return [UISwipeActionsConfiguration configurationWithActions:@[del]];
}

@end
