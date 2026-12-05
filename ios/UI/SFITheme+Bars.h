// SFITheme (Bars) - the system's bars in a theme: a page's navigation bar (set on its navigation item,
// so UIKit carries it over while pages slide - pushing from Sofa's Start into an app recolours the bar
// with the slide, nothing flashes) and the tab bar (SFINavigation follows the page in front).
// Clear over the page's top, the page's ground (blurred) once content scrolls under it; the controls
// (back, buttons, the chosen tab) in the theme's focus colour - what the TV highlights is what a touch
// reaches here.
#import "SFITheme.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFITheme (Bars)
@property (nonatomic, readonly) UIColor *controlTint;
- (void)styleNavigationItem:(UINavigationItem *)item;
- (void)styleTabBar:(UITabBar *)bar;
@end

NS_ASSUME_NONNULL_END
