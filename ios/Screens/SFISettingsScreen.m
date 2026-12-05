#import "SFISettingsScreen.h"
#import "SFIAccount.h"
#import "SFIStyle.h"

@implementation SFISettingsScreen

- (instancetype)init {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) self.title = @"Einstellungen";
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.backgroundColor = SFIStyle.background;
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
        t.text = [SFIAccount.shared.host componentsSeparatedByString:@"."].firstObject ?: @"–";
        t.secondaryText = SFIAccount.shared.host;
        c.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        t.text = @"Verbindung trennen";
        t.textProperties.color = UIColor.systemRedColor;
    }
    c.contentConfiguration = t;
    return c;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (ip.section != 1) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Verbindung trennen?"
        message:@"Dieses Gerät wird am Fernseher entfernt. Zum erneuten Verbinden brauchst du einen neuen Code." preferredStyle:UIAlertControllerStyleActionSheet];
    [a addAction:[UIAlertAction actionWithTitle:@"Trennen" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) { [SFIAccount.shared forgetTellingSofa:YES]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = [tv cellForRowAtIndexPath:ip];
    [self presentViewController:a animated:YES completion:nil];
}

@end
