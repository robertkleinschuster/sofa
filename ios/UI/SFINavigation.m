#import "SFINavigation.h"

@interface SFINavigation () <UINavigationControllerDelegate>
@end

@implementation SFINavigation

+ (SFITheme *)themeOf:(UIViewController *)page {
    return [page conformsToProtocol:@protocol(SFIThemed)] ? ((id<SFIThemed>)page).theme : SFITheme.home;
}

- (instancetype)initWithRootViewController:(UIViewController *)root {
    if ((self = [super initWithRootViewController:root])) self.delegate = self;
    return self;
}

- (SFITheme *)theme { return [SFINavigation themeOf:self.topViewController]; }

- (UIViewController *)childViewControllerForStatusBarStyle { return self.topViewController; }

- (void)navigationController:(UINavigationController *)nav willShowViewController:(UIViewController *)vc animated:(BOOL)animated {
    SFITheme *theme = [SFINavigation themeOf:vc];
    id<UIViewControllerTransitionCoordinator> c = animated ? self.transitionCoordinator : nil;
    self.navigationBar.overrideUserInterfaceStyle = theme.interfaceStyle;
    if (self.onTheme) self.onTheme(theme, c);
    if (!c) return;
    // a swipe back let go: the page that stays brings its theme back
    __weak SFINavigation *me = self;
    [c animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> ctx) {
        SFINavigation *n = me;
        if (!ctx.isCancelled || !n) return;
        SFITheme *back = n.theme;
        n.navigationBar.overrideUserInterfaceStyle = back.interfaceStyle;
        if (n.onTheme) n.onTheme(back, nil);
    }];
}

- (void)pageChangedTheme:(UIViewController *)page {
    if (page != self.topViewController) return;
    self.navigationBar.overrideUserInterfaceStyle = self.theme.interfaceStyle;
    if (self.onTheme) self.onTheme(self.theme, nil);
}

@end
