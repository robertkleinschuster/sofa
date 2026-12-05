#import "SFIMetrics.h"

typedef struct { CGFloat width, height, gap; } SFITvTile;

// the TV's tiles (design units of 1920x1080): picture width, height, the gap to the next one
static SFITvTile tv(SFITileStyle style) {
    switch (style) {
        case SFITileCircle: return (SFITvTile){200, 200, 52};
        case SFITilePoster: return (SFITvTile){240, 360, 36};
        case SFITileApp: return (SFITvTile){320, 192, 40};
        case SFITileWide: return (SFITvTile){560, 315, 40};
        case SFITileButton: return (SFITvTile){340, 76, 24};
        case SFITileLandscape: default: return (SFITvTile){384, 216, 36};
    }
}

@implementation SFIMetrics

+ (CGFloat)margin { return 20; }

// phone points per TV design unit: a landscape tile is a little less than half the page (two and a bit
// in a rail), at most 260 pt wide on wide screens (more tiles, not bigger ones)
+ (CGFloat)scale:(CGFloat)width {
    CGFloat landscape = MIN(MAX((width - 2 * self.margin - 14) / 2.2, 140), 260);
    return landscape / tv(SFITileLandscape).width;
}

+ (CGSize)tileSize:(SFITileStyle)style width:(CGFloat)width {
    CGFloat s = [self scale:width];
    SFITvTile t = tv(style);
    CGSize size = CGSizeMake(round(t.width * s), round(t.height * s));
    if (style == SFITileButton) size.height = MAX(size.height, 44);   // a touch target
    return size;
}

+ (CGFloat)gap:(SFITileStyle)style width:(CGFloat)width { return round(tv(style).gap * [self scale:width]); }

+ (CGFloat)tvWidth:(SFITileStyle)style { return tv(style).width; }

@end
