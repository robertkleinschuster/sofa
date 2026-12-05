// SFIPageHeader - the head of a page below an app's start (a show, a folder): its title in the theme's
// bold face and its line, as the TV's header names the page next to the app's mark; over the page's
// backdrop when it has one (the TV's picture top right, faded into the page), loaded at the size shown.
#import <UIKit/UIKit.h>
#import "SFITheme.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFIPageHeader : UICollectionReusableView
- (void)setTitle:(nullable NSString *)title subtitle:(nullable NSString *)subtitle backdrop:(nullable NSString *)backdrop theme:(SFITheme *)theme;
// its height for that page at a width (layout: known before it is drawn - nothing moves after)
+ (CGFloat)heightForTitle:(nullable NSString *)title subtitle:(nullable NSString *)subtitle backdrop:(nullable NSString *)backdrop
                    theme:(SFITheme *)theme width:(CGFloat)width;
@end

NS_ASSUME_NONNULL_END
