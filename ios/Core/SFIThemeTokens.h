// SFIThemeTokens - one of Sofa's themes as /info sends it (api/openapi.yaml `Theme`; the TV's
// src/Framework/SFTheme): colours, the Mac's font names, the tile corner in the TV's design units, light or
// dark, the header's wordmark, logo picture and mark. A token the answer lacks is the base theme's (the
// spec: "absent = the home theme's"); the base of all is `fallback`, the TV's own base tokens, so a theme
// is always complete. Foundation only (Core); UI/SFITheme turns it into UIKit colours and fonts.
#import "SFICompat.h"

NS_ASSUME_NONNULL_BEGIN

// a colour as the API writes it: sRGB components 0...1
typedef struct { double r, g, b, a; } SFIRGBA;

typedef NS_ENUM(NSInteger, SFIThemeColor) {
    SFIColorBackground, SFIColorBackgroundTop, SFIColorSurface, SFIColorText, SFIColorTextDim,
    SFIColorAccent, SFIColorAccentText, SFIColorFocus, SFIColorFocusText, SFIColorProgress,
    SFIColorSeekBar, SFIColorWordmark, SFIColorHeaderMark,
    SFIColorCount
};

// the decoration before the wordmark when a theme has no logo (the TV's SFHeaderMark)
typedef NS_ENUM(NSInteger, SFIHeaderMark) { SFIHeaderMarkNone, SFIHeaderMarkPlayPill, SFIHeaderMarkBar, SFIHeaderMarkDot };

@interface SFIThemeTokens : NSObject
// the TV's base theme (SFTheme +base): what any token falls back to in the end
+ (instancetype)fallback;
// a Theme object of /info; tokens it lacks (or has of the wrong type) are base's. nil only for a non-object.
+ (nullable instancetype)tokensWithJSON:(id)json name:(NSString *)name base:(SFIThemeTokens *)base;

@property (nonatomic, readonly) NSString *name;
- (SFIRGBA)color:(SFIThemeColor)which;
@property (nonatomic, readonly) NSString *fontRegular, *fontMedium, *fontBold, *fontWordmark;   // the Mac's PostScript names
@property (nonatomic, readonly) double corner;             // tile corner radius, design units of a 1920x1080 TV
@property (nonatomic, readonly) BOOL light, uppercaseHeaders;
@property (nonatomic, readonly) NSString *wordmark;
@property (nonatomic, readonly, nullable) NSString *logoImg;   // the logo picture (/img/...), drawn instead of the wordmark
@property (nonatomic, readonly) SFIHeaderMark headerMark;
@end

// "rgba(r,g,b,a)" (0-255, 0-1: the spec's Color) or "#rrggbb" (Item.tint) -> components; NO when unreadable
BOOL SFIParseColor(NSString *_Nullable text, SFIRGBA *out);
// readable text on a colour (the TV's SFTextColorOn): YES = near-black, NO = white (WCAG relative luminance)
BOOL SFIDarkTextOn(SFIRGBA background);

NS_ASSUME_NONNULL_END
