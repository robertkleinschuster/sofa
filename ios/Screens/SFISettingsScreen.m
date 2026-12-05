#import "SFISettingsScreen.h"
#import "SFIConnection.h"
#import "SFITheme+Bars.h"

@implementation SFISettingsScreen

- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) self.title = @"Einstellungen";
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [SFITheme.home styleNavigationItem:self.navigationItem];   // Sofa's own screen: the home theme's bars
    self.tableView.backgroundColor = SFITheme.home.background;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return 2; }
- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return 1; }
- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s { return s == 0 ? @"Verbunden mit" : nil; }
- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s {
    if (s != 1) return nil;
    NSDictionary *i = NSBundle.mainBundle.infoDictionary;
    return [NSString stringWithFormat:@"Sofa für iOS %@ (%@)", i[@"CFBundleShortVersionString"], i[@"CFBundleVersion"]];
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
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
    if (ip.section != 1) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Anderen Mac wählen?"
        message:@"Sofa auf diesem Gerät vergisst diesen Mac. Heruntergeladene Videos bleiben erhalten." preferredStyle:UIAlertControllerStyleActionSheet];
    [a addAction:[UIAlertAction actionWithTitle:@"Anderen Mac wählen" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [SFIConnection.shared forget]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = [tv cellForRowAtIndexPath:ip];
    [self presentViewController:a animated:YES completion:nil];
}

@end
