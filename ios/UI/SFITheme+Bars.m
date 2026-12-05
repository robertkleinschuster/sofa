#import "SFITheme+Bars.h"

@implementation SFITheme (Bars)

- (UIColor *)controlTint { return self.focus; }

- (UIBlurEffect *)chrome {
    return [UIBlurEffect effectWithStyle:self.light ? UIBlurEffectStyleSystemChromeMaterialLight : UIBlurEffectStyleSystemChromeMaterialDark];
}

- (UINavigationBarAppearance *)navigationAppearance:(BOOL)overContent {
    UINavigationBarAppearance *a = [UINavigationBarAppearance new];
    if (overContent) {
        [a configureWithDefaultBackground];
        a.backgroundEffect = self.chrome;
        a.backgroundColor = [self.background colorWithAlphaComponent:0.72];
        a.shadowColor = [self.text colorWithAlphaComponent:0.08];
    } else [a configureWithTransparentBackground];
    a.titleTextAttributes = @{NSForegroundColorAttributeName: self.text, NSFontAttributeName: [self font:SFIFaceBold size:17]};
    a.largeTitleTextAttributes = @{NSForegroundColorAttributeName: self.text, NSFontAttributeName: [self font:SFIFaceBold size:32]};
    UIBarButtonItemAppearance *buttons = [[UIBarButtonItemAppearance alloc] initWithStyle:UIBarButtonItemStylePlain];
    buttons.normal.titleTextAttributes = @{NSForegroundColorAttributeName: self.controlTint};
    a.buttonAppearance = buttons;
    a.backButtonAppearance = buttons;
    // the back chevron in the page's colour (the bar's tint is one for all pages; the image is the page's)
    UIImageSymbolConfiguration *c = [UIImageSymbolConfiguration configurationWithPointSize:19 weight:UIImageSymbolWeightSemibold];
    UIImage *back = [[UIImage systemImageNamed:@"chevron.backward" withConfiguration:c] imageWithTintColor:self.controlTint renderingMode:UIImageRenderingModeAlwaysOriginal];
    [a setBackIndicatorImage:back transitionMaskImage:back];
    return a;
}

- (void)styleNavigationItem:(UINavigationItem *)item {
    UINavigationBarAppearance *over = [self navigationAppearance:YES], *edge = [self navigationAppearance:NO];
    item.standardAppearance = over;
    item.compactAppearance = over;
    item.scrollEdgeAppearance = edge;
    item.compactScrollEdgeAppearance = edge;
    item.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;   // the chevron: the brand says where
    for (UIBarButtonItem *b in item.rightBarButtonItems) b.tintColor = self.controlTint;
}

- (void)styleTabBar:(UITabBar *)bar {
    UITabBarAppearance *a = [UITabBarAppearance new];
    [a configureWithDefaultBackground];
    a.backgroundEffect = self.chrome;
    a.backgroundColor = [self.background colorWithAlphaComponent:0.72];
    a.shadowColor = [self.text colorWithAlphaComponent:0.08];
    for (UITabBarItemAppearance *i in @[a.stackedLayoutAppearance, a.inlineLayoutAppearance, a.compactInlineLayoutAppearance]) {
        i.normal.iconColor = self.textDim;
        i.normal.titleTextAttributes = @{NSForegroundColorAttributeName: self.textDim};
        i.selected.iconColor = self.controlTint;
        i.selected.titleTextAttributes = @{NSForegroundColorAttributeName: self.controlTint};
    }
    bar.standardAppearance = a;
    bar.scrollEdgeAppearance = a;
    bar.tintColor = self.controlTint;
    bar.unselectedItemTintColor = self.textDim;
    bar.overrideUserInterfaceStyle = self.interfaceStyle;
}

@end
