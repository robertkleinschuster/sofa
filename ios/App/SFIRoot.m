#import "SFIRoot.h"
#import "SFIPageScreen.h"
#import "SFISettingsScreen.h"
#import "SFIStyle.h"

@implementation SFIRoot

- (void)viewDidLoad {
    [super viewDidLoad];
    UIViewController *home = [[SFIPageScreen alloc] initWithPath:@"home" query:nil title:@"Sofa"];
    home.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"Start" image:[UIImage systemImageNamed:@"house"] selectedImage:[UIImage systemImageNamed:@"house.fill"]];
    UIViewController *settings = [SFISettingsScreen new];
    settings.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"Einstellungen" image:[UIImage systemImageNamed:@"gearshape"] selectedImage:[UIImage systemImageNamed:@"gearshape.fill"]];
    NSMutableArray *tabs = [NSMutableArray array];
    for (UIViewController *vc in @[home, settings]) {
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
        nav.navigationBar.prefersLargeTitles = YES;
        nav.tabBarItem = vc.tabBarItem;
        [tabs addObject:nav];
    }
    self.viewControllers = tabs;
    self.view.backgroundColor = SFIStyle.background;
}

@end
