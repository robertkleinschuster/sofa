// SFINavigation - a tab's stack of pages, each in its theme. The navigation bar is each page's own
// (SFITheme+Bars on its navigation item: UIKit carries it over while pages slide); what lies outside the
// pages - the status bar's colour and, through `onTheme`, the tab bar - follows the page in front, along
// with the slide, and back when a swipe back is let go.
#import <UIKit/UIKit.h>
#import "SFITheme.h"

NS_ASSUME_NONNULL_BEGIN

// a page with a theme of its own (one without: home)
@protocol SFIThemed <NSObject>
@property (nonatomic, readonly) SFITheme *theme;
@end

@interface SFINavigation : UINavigationController
// the theme of a page (home for one that has none)
+ (SFITheme *)themeOf:(nullable UIViewController *)page;
// the theme of the page in front
@property (nonatomic, readonly) SFITheme *theme;
// a page comes to the front (coordinator: its transition, nil when there is none) or changed its theme
@property (nonatomic, copy, nullable) void (^onTheme)(SFITheme *theme, id<UIViewControllerTransitionCoordinator> _Nullable coordinator);
// a page's theme turned out another (its answer named it): the bars follow when it is in front
- (void)pageChangedTheme:(UIViewController *)page;
@end

NS_ASSUME_NONNULL_END
