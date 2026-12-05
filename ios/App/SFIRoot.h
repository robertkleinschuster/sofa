// SFIRoot - Sofa once paired: the tabs (Start, Suche, Fernseher, Downloads, Einstellungen), each with its own navigation stack.
#import <UIKit/UIKit.h>

@interface SFIRoot : UITabBarController
// start, search, tv, downloads or settings (tools/test-ios: -SofaTab)
- (void)showTab:(NSString *)name;
@end
