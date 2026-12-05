#import "SFIThemeTokens.h"
#import "SFIModel.h"

static NSString *const kColorKeys[SFIColorCount] = {
    @"background", @"backgroundTop", @"surface", @"text", @"textDim", @"accent", @"accentText", @"focus", @"focusText",
    @"progress", @"seekBar", @"wordmarkColor", @"headerMarkColor",
};

static SFIRGBA hex(uint32_t v, double a) { return (SFIRGBA){((v >> 16) & 0xff) / 255.0, ((v >> 8) & 0xff) / 255.0, (v & 0xff) / 255.0, a}; }

@implementation SFIThemeTokens {
    SFIRGBA _colors[SFIColorCount];
}

+ (instancetype)fallback {
    static SFIThemeTokens *f;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // src/Framework/SFTheme.m +base, with its derived tokens resolved (a dark theme with a white focus)
        SFIThemeTokens *t = [self new];
        t->_name = @"";
        SFIRGBA *c = t->_colors;
        c[SFIColorBackground] = hex(0x101114, 1); c[SFIColorBackgroundTop] = hex(0x1c1f26, 1); c[SFIColorSurface] = hex(0x24272e, 1);
        c[SFIColorText] = hex(0xf4f5f7, 1); c[SFIColorTextDim] = hex(0xf4f5f7, 0.6);
        c[SFIColorAccent] = hex(0xffffff, 1); c[SFIColorAccentText] = hex(0x111111, 1);
        c[SFIColorFocus] = hex(0xffffff, 1); c[SFIColorFocusText] = hex(0x111111, 1);
        c[SFIColorProgress] = hex(0xffffff, 1); c[SFIColorSeekBar] = hex(0xffffff, 1);
        c[SFIColorWordmark] = hex(0xf4f5f7, 1); c[SFIColorHeaderMark] = hex(0xffffff, 1);
        t->_fontRegular = @"HelveticaNeue"; t->_fontMedium = @"HelveticaNeue-Medium";
        t->_fontBold = @"HelveticaNeue-Bold"; t->_fontWordmark = @"HelveticaNeue-Bold";
        t->_corner = 10;
        t->_wordmark = @"Sofa";
        t->_headerMark = SFIHeaderMarkNone;
        f = t;
    });
    return f;
}

+ (instancetype)tokensWithJSON:(id)json name:(NSString *)name base:(SFIThemeTokens *)base {
    NSDictionary *d = SFIDict(json);
    if (!d) return nil;
    SFIThemeTokens *t = [self new];
    t->_name = [name copy];
    for (NSInteger i = 0; i < SFIColorCount; i++)
        if (!SFIParseColor(SFIStr(d[kColorKeys[i]]), &t->_colors[i])) t->_colors[i] = [base color:i];
    NSDictionary *fonts = SFIDict(d[@"fonts"]);
    NSString *(^font)(NSString *, NSString *) = ^NSString *(NSString *key, NSString *inherited) {
        NSString *f = SFIStr(fonts[key]);
        return f.length ? f : inherited;
    };
    t->_fontRegular = font(@"regular", base.fontRegular);
    t->_fontMedium = font(@"medium", base.fontMedium);
    t->_fontBold = font(@"bold", base.fontBold);
    t->_fontWordmark = font(@"wordmark", base.fontWordmark);
    NSNumber *corner = SFINum(d[@"corner"]);
    t->_corner = corner && corner.doubleValue >= 0 ? corner.doubleValue : base.corner;
    t->_light = SFINum(d[@"light"]) ? [d[@"light"] boolValue] : base.light;
    t->_uppercaseHeaders = SFINum(d[@"uppercaseHeaders"]) ? [d[@"uppercaseHeaders"] boolValue] : base.uppercaseHeaders;
    t->_wordmark = SFIStr(d[@"wordmark"]).length ? d[@"wordmark"] : base.wordmark;
    // the logo belongs to its app: a theme without one shows its wordmark, never the base's logo
    t->_logoImg = SFIStr(d[@"logoImg"]).length ? d[@"logoImg"] : nil;
    NSDictionary *marks = @{@"none": @(SFIHeaderMarkNone), @"playPill": @(SFIHeaderMarkPlayPill), @"bar": @(SFIHeaderMarkBar), @"dot": @(SFIHeaderMarkDot)};
    NSNumber *mark = SFIStr(d[@"headerMark"]) ? marks[d[@"headerMark"]] : nil;
    t->_headerMark = mark ? (SFIHeaderMark)mark.integerValue : base.headerMark;
    return t;
}

- (SFIRGBA)color:(SFIThemeColor)which {
    return which >= 0 && which < SFIColorCount ? _colors[which] : _colors[SFIColorText];
}

@end

BOOL SFIParseColor(NSString *text, SFIRGBA *out) {
    if (!text.length) return NO;
    if ([text hasPrefix:@"#"]) {
        unsigned v = 0;
        NSScanner *s = [NSScanner scannerWithString:[text substringFromIndex:1]];
        if (text.length != 7 || ![s scanHexInt:&v] || !s.isAtEnd) return NO;
        *out = hex(v, 1);
        return YES;
    }
    // rgba(r,g,b,a): the spec's pattern '^rgba\(\d{1,3},\d{1,3},\d{1,3},[0-9.]+\)$'
    if (![text hasPrefix:@"rgba("] || ![text hasSuffix:@")"]) return NO;
    NSArray *parts = [[text substringWithRange:NSMakeRange(5, text.length - 6)] componentsSeparatedByString:@","];
    if (parts.count != 4) return NO;
    double v[4];
    for (NSUInteger i = 0; i < 4; i++) {
        NSScanner *s = [NSScanner scannerWithString:parts[i]];
        if (![s scanDouble:&v[i]] || !s.isAtEnd || v[i] < 0 || v[i] > (i < 3 ? 255 : 1)) return NO;
    }
    *out = (SFIRGBA){v[0] / 255.0, v[1] / 255.0, v[2] / 255.0, v[3]};
    return YES;
}

BOOL SFIDarkTextOn(SFIRGBA c) {
    double (^lin)(double) = ^double(double v) { return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4); };
    double l = 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
    // the luminance where black and white text have equal contrast (WCAG): above it, dark text reads better
    return l > 0.179;
}
