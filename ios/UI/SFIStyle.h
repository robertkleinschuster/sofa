// SFIStyle - the design system's tokens for iOS: colors, type, spacing, tile sizes. The TV's themes
// (/api/v1/info) refine the colors per app later; these are the home theme's values.
#import <UIKit/UIKit.h>
#import "SFIModel.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFIStyle : NSObject
+ (UIColor *)background;
+ (UIColor *)surface;
+ (UIColor *)text;
+ (UIColor *)textDim;
+ (UIColor *)accent;
+ (UIColor *)progress;

+ (UIFont *)titleFont;      // page titles
+ (UIFont *)shelfFont;      // shelf headers
+ (UIFont *)tileTitleFont;
+ (UIFont *)tileSubFont;
+ (UIFont *)bodyFont;

+ (CGFloat)margin;          // the page's side margin
+ (CGFloat)gap;             // between tiles
+ (CGFloat)corner;          // a tile's corner radius
// a tile's picture size for a style, for a container width (rails show ~2.2 landscape tiles on a phone)
+ (CGSize)tileSize:(SFITileStyle)style width:(CGFloat)width;

// "#rrggbb" (Item.tint) -> a color
+ (nullable UIColor *)colorFromHex:(nullable NSString *)hex;
@end

NS_ASSUME_NONNULL_END
