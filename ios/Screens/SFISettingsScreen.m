#import "SFISettingsScreen.h"
#import "SFIConnection.h"
#import "SFITheme+Bars.h"
#import "SFIAppSection.h"
#import "SFIUpdates.h"

static const NSInteger kAppSection = 2;   // the app's version and updates (SFIAppSection)

@implementation SFISettingsScreen {
    SFIAppSection *_app;
}

- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        self.title = @"Einstellungen";
        _app = [SFIAppSection new];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updatesChanged) name:SFIUpdatesChanged object:nil];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [SFITheme.home styleNavigationItem:self.navigationItem];   // Sofa's own screen: the home theme's bars
    self.tableView.backgroundColor = SFITheme.home.background;
}

- (void)updatesChanged {
    if (self.isViewLoaded) [self.tableView reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [SFIUpdates.shared.check check];   // the newest word on updates while one looks
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return 3; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return s == kAppSection ? [_app rows] : 1; }
- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    return s == 0 ? @"Verbunden mit" : s == kAppSection ? [_app header] : nil;
}
- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s { return s == kAppSection ? [_app footer] : nil; }

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    if (ip.section == kAppSection) return [_app cellAt:ip.row];
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *t = c.defaultContentConfiguration;
    if (ip.section == 0) {
        t.text = [SFIConnection.shared.host componentsSeparatedByString:@"."].firstObject ?: @"–";
        t.secondaryText = SFIConnection.shared.host;
        c.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        t.text = @"Anderen Mac wählen";
        t.textProperties.color = SFITheme.home.accent;
    }
    c.contentConfiguration = t;
    return c;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == kAppSection) { [_app select:ip.row from:self]; return; }
    if (ip.section != 1) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Anderen Mac wählen?"
        message:@"Sofa auf diesem Gerät vergisst diesen Mac. Heruntergeladene Videos bleiben erhalten." preferredStyle:UIAlertControllerStyleActionSheet];
    [a addAction:[UIAlertAction actionWithTitle:@"Anderen Mac wählen" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [SFIConnection.shared forget]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = [tv cellForRowAtIndexPath:ip];
    [self presentViewController:a animated:YES completion:nil];
}

@end
