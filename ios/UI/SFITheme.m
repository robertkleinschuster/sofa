#import "SFITheme.h"
#import "SFIInfo.h"

static const CGFloat kMaxTextScale = 1.5;   // Dynamic Type: rails and grids keep their shape up to here

@implementation SFITheme {
    NSMutableDictionary *_fonts;   // "face/points/style" -> UIFont
}

+ (SFITheme *)named:(NSString *)name {
    static NSMutableDictionary *cache;   // name -> SFITheme, as long as SFIInfo's tokens are the same
    if (!cache) cache = [NSMutableDictionary dictionary];
    SFIThemeTokens *tokens = [SFIInfo.shared theme:name];
    NSString *key = name ?: @"";
    SFITheme *t = cache[key];
    if (t.tokens != tokens) cache[key] = t = [[SFITheme alloc] initWithTokens:tokens];
    return t;
}

+ (SFITheme *)home { return [self named:@"home"]; }

- (instancetype)initWithTokens:(SFIThemeTokens *)tokens {
    if ((self = [super init])) {
        _tokens = tokens;
        _fonts = [NSMutableDictionary dictionary];
        UIColor *(^c)(SFIThemeColor) = ^(SFIThemeColor w) { return [SFITheme color:[tokens color:w]]; };
        _background = c(SFIColorBackground); _backgroundTop = c(SFIColorBackgroundTop); _surface = c(SFIColorSurface);
        _text = c(SFIColorText); _textDim = c(SFIColorTextDim);
        _accent = c(SFIColorAccent); _accentText = c(SFIColorAccentText); _focus = c(SFIColorFocus); _focusText = c(SFIColorFocusText);
        _progress = c(SFIColorProgress); _seekBar = c(SFIColorSeekBar); _wordmarkColor = c(SFIColorWordmark); _headerMarkColor = c(SFIColorHeaderMark);
    }
    return self;
}

- (NSString *)name { return _tokens.name; }
- (BOOL)light { return _tokens.light; }
- (NSString *)wordmark { return _tokens.wordmark; }
- (NSString *)logoImg { return _tokens.logoImg; }
- (SFIHeaderMark)headerMark { return _tokens.headerMark; }

- (UIFont *)face:(SFIFace)face size:(CGFloat)points {
    NSString *name = face == SFIFaceRegular ? _tokens.fontRegular : face == SFIFaceMedium ? _tokens.fontMedium
                   : face == SFIFaceBold ? _tokens.fontBold : _tokens.fontWordmark;
    UIFont *f = name.length ? [UIFont fontWithName:name size:points] : nil;
    if (f) return f;
    UIFontWeight w = face == SFIFaceRegular ? UIFontWeightRegular : face == SFIFaceMedium ? UIFontWeightMedium
                   : face == SFIFaceBold ? UIFontWeightBold : UIFontWeightHeavy;
    return [UIFont systemFontOfSize:points weight:w];
}

- (UIFont *)font:(SFIFace)face size:(CGFloat)points {
    NSString *key = [NSString stringWithFormat:@"%ld/%.1f", (long)face, points];
    return _fonts[key] ?: (_fonts[key] = [self face:face size:points]);
}

- (UIFont *)font:(SFIFace)face size:(CGFloat)points style:(UIFontTextStyle)style {
    // keyed by the text size too: the viewer may change it while the app runs
    NSString *key = [NSString stringWithFormat:@"%ld/%.1f/%@/%@", (long)face, points, style, UIApplication.sharedApplication.preferredContentSizeCategory];
    UIFont *f = _fonts[key];
    if (!f) _fonts[key] = f = [[UIFontMetrics metricsForTextStyle:style] scaledFontForFont:[self font:face size:points] maximumPointSize:points * kMaxTextScale];
    return f;
}

- (UIFont *)type:(SFIType)type {
    switch (type) {
        case SFITypeTitle: return [self font:SFIFaceBold size:28 style:UIFontTextStyleTitle1];
        case SFITypeShelf: return [self font:SFIFaceBold size:19 style:UIFontTextStyleTitle3];
        case SFITypeBody: return [self font:SFIFaceRegular size:16 style:UIFontTextStyleBody];
        case SFITypeTileTitle: return [self font:SFIFaceMedium size:14 style:UIFontTextStyleSubheadline];
        case SFITypeTileLine: return [self font:SFIFaceRegular size:12 style:UIFontTextStyleCaption1];
    }
    return [self font:SFIFaceRegular size:16 style:UIFontTextStyleBody];
}

- (NSString *)headerText:(NSString *)title { return _tokens.uppercaseHeaders ? title.uppercaseString : title; }

- (CGFloat)cornerForWidth:(CGFloat)width tvWidth:(CGFloat)tvWidth {
    return tvWidth > 0 ? _tokens.corner * width / tvWidth : 0;
}

- (UIStatusBarStyle)statusBarStyle { return _tokens.light ? UIStatusBarStyleDarkContent : UIStatusBarStyleLightContent; }
- (UIUserInterfaceStyle)interfaceStyle { return _tokens.light ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark; }

+ (UIColor *)color:(SFIRGBA)c { return [UIColor colorWithRed:c.r green:c.g blue:c.b alpha:c.a]; }

+ (UIColor *)textOn:(UIColor *)background {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![background getRed:&r green:&g blue:&b alpha:&a]) return UIColor.whiteColor;
    return SFIDarkTextOn((SFIRGBA){r, g, b, a}) ? [UIColor colorWithWhite:0x11 / 255.0 alpha:1] : UIColor.whiteColor;
}

+ (UIColor *)colorFromHex:(NSString *)hex {
    SFIRGBA c;
    return SFIParseColor(hex, &c) ? [self color:c] : nil;
}

@end
