#import "SFIStyle.h"

@implementation SFIStyle

+ (UIColor *)background { return [UIColor colorWithRed:0.07 green:0.08 blue:0.10 alpha:1]; }
+ (UIColor *)surface { return [UIColor colorWithRed:0.13 green:0.14 blue:0.17 alpha:1]; }
+ (UIColor *)text { return [UIColor colorWithWhite:0.96 alpha:1]; }
+ (UIColor *)textDim { return [UIColor colorWithWhite:0.96 alpha:0.6]; }
+ (UIColor *)accent { return [UIColor colorWithRed:0.30 green:0.56 blue:1.00 alpha:1]; }
+ (UIColor *)progress { return [UIColor colorWithRed:0.95 green:0.26 blue:0.26 alpha:1]; }

+ (UIFont *)titleFont { return [UIFont systemFontOfSize:28 weight:UIFontWeightBold]; }
+ (UIFont *)shelfFont { return [UIFont systemFontOfSize:19 weight:UIFontWeightSemibold]; }
+ (UIFont *)tileTitleFont { return [UIFont systemFontOfSize:14 weight:UIFontWeightMedium]; }
+ (UIFont *)tileSubFont { return [UIFont systemFontOfSize:12 weight:UIFontWeightRegular]; }
+ (UIFont *)bodyFont { return [UIFont systemFontOfSize:16 weight:UIFontWeightRegular]; }

+ (CGFloat)margin { return 16; }
+ (CGFloat)gap { return 10; }
+ (CGFloat)corner { return 8; }

+ (CGSize)tileSize:(SFITileStyle)style width:(CGFloat)width {
    // on a phone a rail shows a little more than two landscape tiles; wider screens more, not bigger
    CGFloat base = MIN(MAX((width - 2 * self.margin - self.gap) / 2.2, 140), 260);
    switch (style) {
        case SFITilePoster: return CGSizeMake(round(base * 0.62), round(base * 0.62 * 1.5));
        case SFITileCircle: return CGSizeMake(round(base * 0.55), round(base * 0.55));
        case SFITileApp: return CGSizeMake(round(base * 0.8), round(base * 0.8 * 9 / 16));
        case SFITileWide: return CGSizeMake(round(base * 1.6), round(base * 1.6 * 9 / 21));
        case SFITileButton: return CGSizeMake(round(base * 0.8), 44);
        case SFITileLandscape: default: return CGSizeMake(round(base), round(base * 9 / 16));
    }
}

+ (UIColor *)colorFromHex:(NSString *)hex {
    if (hex.length != 7 || ![hex hasPrefix:@"#"]) return nil;
    unsigned v = 0;
    if (![[NSScanner scannerWithString:[hex substringFromIndex:1]] scanHexInt:&v]) return nil;
    return [UIColor colorWithRed:((v >> 16) & 0xff) / 255.0 green:((v >> 8) & 0xff) / 255.0 blue:(v & 0xff) / 255.0 alpha:1];
}

@end
