// SFIMetrics - the page's geometry on a phone, in the TV's proportions (src/Framework/SFTile.m
// SFMetricsForStyle): a landscape tile is sized for the phone (a rail shows a little more than two),
// every other style keeps its TV size relative to it, and so do the gaps between tiles. Colours and fonts
// are the theme's (SFITheme).
#import <UIKit/UIKit.h>
#import "SFIModel.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFIMetrics : NSObject
+ (CGFloat)margin;                                   // the page's side margin (the TV's 96 of 1920, about 5 %)
// a tile's picture for a style, for a container width
+ (CGSize)tileSize:(SFITileStyle)style width:(CGFloat)width;
// the gap between a style's tiles, for a container width
+ (CGFloat)gap:(SFITileStyle)style width:(CGFloat)width;
// the TV's tile width of a style (design units): what the theme's corner is measured against
+ (CGFloat)tvWidth:(SFITileStyle)style;
@end

NS_ASSUME_NONNULL_END
