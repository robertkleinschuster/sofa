#import "SFIRoot.h"
#import "SFIPageScreen.h"
#import "SFISettingsScreen.h"
#import "SFISearchScreen.h"
#import "SFITvScreen.h"
#import "SFIDownloadsScreen.h"
#import "SFIStyle.h"
#import "SFIInfo.h"

@implementation SFIRoot

- (void)viewDidLoad {
    [super viewDidLoad];
    UIViewController *home = [[SFIPageScreen alloc] initWithPath:@"home" query:nil title:@"Sofa"];
    home.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"Start" image:[UIImage systemImageNamed:@"house"] selectedImage:[UIImage systemImageNamed:@"house.fill"]];
    UIViewController *search = [SFISearchScreen new];
    search.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"Suche" image:[UIImage systemImageNamed:@"magnifyingglass"] selectedImage:nil];
    UIViewController *tv = [SFITvScreen new];
    tv.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"Fernseher" image:[UIImage systemImageNamed:@"tv"] selectedImage:[UIImage systemImageNamed:@"tv.fill"]];
    UIViewController *downloads = [SFIDownloadsScreen new];
    downloads.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"Downloads" image:[UIImage systemImageNamed:@"arrow.down.circle"] selectedImage:[UIImage systemImageNamed:@"arrow.down.circle.fill"]];
    UIViewController *settings = [SFISettingsScreen new];
    settings.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"Einstellungen" image:[UIImage systemImageNamed:@"gearshape"] selectedImage:[UIImage systemImageNamed:@"gearshape.fill"]];
    NSMutableArray *tabs = [NSMutableArray array];
    for (UIViewController *vc in @[home, search, tv, downloads, settings]) {
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
        nav.navigationBar.prefersLargeTitles = YES;
        nav.tabBarItem = vc.tabBarItem;
        [tabs addObject:nav];
    }
    self.viewControllers = tabs;
    self.view.backgroundColor = SFIStyle.background;
    [SFIInfo.shared load:^(NSError *error) {}];   // the apps (search, channels) before the first menu
}

- (void)showTab:(NSString *)name {
    NSUInteger i = [@[@"start", @"search", @"tv", @"downloads", @"settings"] indexOfObject:name];
    if (i != NSNotFound) self.selectedIndex = i;
}

@end
