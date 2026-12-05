// SFIBrand - a theme's mark at the top of its pages, as the TV's header draws it (src/Browse/
// SFBrowseScreen+Header.m): the app's logo picture (logoImg), else the header mark (play pill, bar, dot)
// and the wordmark in the theme's wordmark face and colour. Sized from the TV's design units at half a
// point each (a 46-unit wordmark is 23 pt): it sits in the navigation bar, at the TV's place (top left).
//
// The logo's size follows its shape (a wide one lower, as on the TV), so it must be known before the
// brand is shown: `prepare:` loads it once (pages wait for it, with a deadline); a brand made before
// that, or for a logo that failed, shows the wordmark - it never changes its size once shown.
#import <UIKit/UIKit.h>
#import "SFITheme.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFIBrand : UIView
- (instancetype)initWithTheme:(SFITheme *)theme;
// the theme's logo loaded (or found failing); done on the main queue, at once when known
+ (void)prepare:(SFITheme *)theme done:(void (^)(void))done;
@end

NS_ASSUME_NONNULL_END
