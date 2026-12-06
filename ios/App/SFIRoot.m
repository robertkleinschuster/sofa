#import "SFIRoot.h"
#import "SFIPageScreen.h"
#import "SFISettingsScreen.h"
#import "SFISearchScreen.h"
#import "SFITvScreen.h"
#import "SFIDownloadsScreen.h"
#import "SFIPlayerScreen.h"
#import "SFIPlayerBar.h"
#import "SFIPlayback.h"
#import "SFIVideoSurface.h"
#import "SFIContinuity.h"
#import "SFINavigation.h"
#import "SFITheme+Bars.h"
#import "SFIBrand.h"
#import "SFIInfo.h"

// Newer UIKit than the deployment target (iOS 17) is checked by respondsToSelector: - `@available` needs
// compiler-rt's iOS builtins (__isPlatformVersionAtLeast), which this toolchain has not (docs/ios.md).
#pragma clang diagnostic ignored "-Wunguarded-availability-new"

static NSString *const kTabs[] = {@"start", @"search", @"player", @"tv", @"downloads"};
static const NSUInteger kPlayerTab = 2, kTVTab = 3;

@interface SFIRoot () <UITabBarControllerDelegate>
@end

@implementation SFIRoot {
    SFIPlayerScreen *_player;
    SFIPlayerBar *_bar;
    id _accessory;                 // UITabAccessory (iOS 26), else nil: the bar is an own view
    NSUInteger _previous;          // the tab before the player (closing the player goes back there)
}

- (UIViewController *)tab:(UIViewController *)vc title:(NSString *)title icon:(NSString *)icon selected:(NSString *)selected nav:(BOOL)nav {
    vc.tabBarItem = [[UITabBarItem alloc] initWithTitle:title image:[UIImage systemImageNamed:icon] selectedImage:selected ? [UIImage systemImageNamed:selected] : nil];
    if (!nav) return vc;
    SFINavigation *n = [[SFINavigation alloc] initWithRootViewController:vc];
    n.navigationBar.prefersLargeTitles = YES;   // Sofa's own screens; pages show their brand instead
    n.tabBarItem = vc.tabBarItem;
    __weak SFIRoot *me = self;
    __weak SFINavigation *weakNav = n;
    n.onTheme = ^(SFITheme *theme, id<UIViewControllerTransitionCoordinator> c) {
        SFIRoot *s = me;
        if (s && s.selectedViewController == weakNav) [s showTheme:theme coordinator:c];
    };
    return n;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    UIViewController *home = [[SFIPageScreen alloc] initWithPath:@"home" query:nil title:@"Sofa" theme:@"home"];
    __weak SFIRoot *me = self;
    UIBarButtonItem *gear = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"] menu:nil];
    gear.primaryAction = [UIAction actionWithTitle:@"Einstellungen" image:[UIImage systemImageNamed:@"gearshape"] identifier:nil handler:^(UIAction *a) { [me showSettings]; }];
    gear.accessibilityLabel = @"Einstellungen";
    home.navigationItem.rightBarButtonItem = gear;
    _player = [SFIPlayerScreen new];
    _player.onClose = ^{ SFIRoot *s = me; if (s && s.selectedIndex == kPlayerTab) s.selectedIndex = s->_previous; [s updateBar]; };
    _player.onBrowse = ^(void (^open)(UIViewController *)) { [me browse:open]; };
    self.viewControllers = @[
        [self tab:home title:@"Start" icon:@"house" selected:@"house.fill" nav:YES],
        [self tab:[SFISearchScreen new] title:@"Suche" icon:@"magnifyingglass" selected:nil nav:YES],
        [self tab:_player title:@"Wiedergabe" icon:@"play.rectangle" selected:@"play.rectangle.fill" nav:NO],
        [self tab:[SFITvScreen new] title:@"Fernseher" icon:@"tv" selected:@"tv.fill" nav:YES],
        [self tab:[SFIDownloadsScreen new] title:@"Downloads" icon:@"arrow.down.circle" selected:@"arrow.down.circle.fill" nav:YES],
    ];
    self.delegate = self;
    self.view.backgroundColor = SFITheme.home.background;
    [SFITheme.home styleTabBar:self.tabBar];
    _bar = [SFIPlayerBar new];
    _bar.onOpen = ^{ [me showTab:@"player"]; };
    if ([self respondsToSelector:@selector(setBottomAccessory:animated:)]) _accessory = [[UITabAccessory alloc] initWithContentView:_bar];
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(updateBar) name:SFIPlaybackChanged object:nil];
    [nc addObserver:self selector:@selector(showPlayer) name:SFIPlaybackOpened object:nil];
    [nc addObserver:self selector:@selector(showPlayer) name:SFIPlayerRestore object:nil];
    [nc addObserver:self selector:@selector(showTV) name:SFIContinuedOnTV object:nil];
    [self updateBar];
    // the apps (search, channels) before the first menu; the themes' logos, so a page never waits for its own
    [SFIInfo.shared load:^(NSError *error) {
        for (SFIThemeTokens *t in SFIInfo.shared.themes.allValues) [SFIBrand prepare:[SFITheme named:t.name] done:^{}];
        // Sofa's own screens (built before the themes came) in home's faces
        for (UIViewController *vc in me.viewControllers) {
            UIViewController *root = [vc isKindOfClass:UINavigationController.class] ? ((UINavigationController *)vc).viewControllers.firstObject : nil;
            if (root && ![root conformsToProtocol:@protocol(SFIThemed)]) [SFITheme.home styleNavigationItem:root.navigationItem];
        }
        [me showTheme:me.frontTheme coordinator:nil];
    }];
}

- (void)showTab:(NSString *)name {
    if ([name isEqualToString:@"settings"]) { [self showSettings]; return; }
    for (NSUInteger i = 0; i < sizeof(kTabs) / sizeof(kTabs[0]); i++) if ([kTabs[i] isEqualToString:name]) [self selectTab:i];
}

- (void)showApp:(NSString *)appID {
    [self selectTab:0];
    UINavigationController *nav = (UINavigationController *)self.viewControllers[0];
    [nav popToRootViewControllerAnimated:NO];
    [nav pushViewController:[[SFIPageScreen alloc] initWithPath:[@"app/" stringByAppendingString:appID] query:nil title:nil theme:appID] animated:YES];
}

// a page from the player (an end card's playlist or channel, the channel of the video): on Start, over
// what is there - the playback goes on in the bar above the tabs
- (void)browse:(void (^)(UIViewController *from))open {
    [self selectTab:0];
    UINavigationController *nav = (UINavigationController *)self.viewControllers[0];
    if (open && nav.topViewController) open(nav.topViewController);
}

- (void)showPlayer { [self selectTab:kPlayerTab]; }
- (void)showTV { [self selectTab:kTVTab]; }

- (void)showSettings {
    [self selectTab:0];
    UINavigationController *nav = (UINavigationController *)self.viewControllers[0];
    if (![nav.topViewController isKindOfClass:SFISettingsScreen.class]) [nav pushViewController:[SFISettingsScreen new] animated:YES];
}

- (void)selectTab:(NSUInteger)i {
    if (self.presentedViewController) [self dismissViewControllerAnimated:YES completion:nil];   // a menu or note in the way
    if (i == self.selectedIndex) return;
    if (i == kPlayerTab) _previous = self.selectedIndex;
    self.selectedIndex = i;
    [self selected];
}

- (void)tabBarController:(UITabBarController *)tabs didSelectViewController:(UIViewController *)vc {
    [self selected];
}

- (BOOL)tabBarController:(UITabBarController *)tabs shouldSelectViewController:(UIViewController *)vc {
    if (vc == _player && self.selectedIndex != kPlayerTab) _previous = self.selectedIndex;
    return YES;
}

- (SFITheme *)frontTheme {
    UIViewController *vc = self.selectedViewController;
    return [vc isKindOfClass:SFINavigation.class] ? ((SFINavigation *)vc).theme : [SFINavigation themeOf:vc];
}

// the tab bar and the status bar in the theme of the page in front: along with a page's slide, else crossfaded
- (void)showTheme:(SFITheme *)theme coordinator:(id<UIViewControllerTransitionCoordinator>)c {
    UITabBar *bar = self.tabBar;
    void (^apply)(NSTimeInterval) = ^(NSTimeInterval duration) {
        [UIView transitionWithView:bar duration:duration options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionBeginFromCurrentState
                        animations:^{ [theme styleTabBar:bar]; } completion:nil];
        [UIView animateWithDuration:duration animations:^{ [self setNeedsStatusBarAppearanceUpdate]; }];
    };
    if (c.isAnimated) [c animateAlongsideTransition:^(id<UIViewControllerTransitionCoordinatorContext> ctx) { apply(ctx.transitionDuration); } completion:nil];
    else apply(self.view.window ? 0.25 : 0);
}

- (void)selected {
    [self showTheme:self.frontTheme coordinator:nil];
    [self updateBar];
    [self setNeedsUpdateOfSupportedInterfaceOrientations];
    [self setNeedsStatusBarAppearanceUpdate];
    [self setNeedsUpdateOfHomeIndicatorAutoHidden];
    // leaving the player in landscape: back to portrait (only the player turns on a phone)
    if (self.selectedIndex != kPlayerTab && self.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPhone
        && self.traitCollection.verticalSizeClass == UIUserInterfaceSizeClassCompact) {
        UIWindowSceneGeometryPreferencesIOS *g = [[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:UIInterfaceOrientationMaskPortrait];
        [self.view.window.windowScene requestGeometryUpdateWithPreferences:g errorHandler:nil];
    }
}

#pragma mark The bar above the tabs

// shown while something plays (or waits to) and another tab than the player is chosen
- (void)updateBar {
    BOOL show = SFIPlayback.shared.state != SFIPlaybackNone && self.selectedIndex != kPlayerTab;
    if (_accessory) {
        UITabAccessory *want = show ? _accessory : nil;
        if (self.bottomAccessory != want) [self setBottomAccessory:want animated:self.view.window != nil];
        return;
    }
    // before iOS 26: an own bar on the tab bar, the tabs' content inset by it
    if (show && !_bar.superview) [self.view insertSubview:_bar belowSubview:self.tabBar];
    if (!show) [_bar removeFromSuperview];
    _bar.backgroundColor = SFITheme.home.surface;
    for (UIViewController *vc in self.viewControllers)
        if (vc != _player) vc.additionalSafeAreaInsets = UIEdgeInsetsMake(0, 0, show ? SFIPlayerBar.height : 0, 0);
    [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (_bar.superview == self.view) {
        CGFloat h = SFIPlayerBar.height;
        _bar.frame = CGRectMake(0, CGRectGetMinY(self.tabBar.frame) - h, self.view.bounds.size.width, h);
    }
}

#pragma mark Orientation, status bar

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    if (self.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPad) return UIInterfaceOrientationMaskAll;
    return self.selectedIndex == kPlayerTab ? UIInterfaceOrientationMaskAllButUpsideDown : UIInterfaceOrientationMaskPortrait;
}

- (UIViewController *)childViewControllerForStatusBarHidden { return self.selectedViewController; }
- (UIViewController *)childViewControllerForStatusBarStyle { return self.selectedViewController; }
- (UIViewController *)childViewControllerForHomeIndicatorAutoHidden { return self.selectedViewController; }

@end
