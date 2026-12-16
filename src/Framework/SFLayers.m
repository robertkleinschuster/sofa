#import "SFLayers.h"
#import "SFFrameMeter.h"

#pragma mark - SFImageLayer

@interface SFImageLayer (Fade)
- (void)applyFaded:(CGImageRef)img source:(NSString *)want loaded:(NSString *)loaded animated:(BOOL)animated;
@end

@interface SFImageLayer (Adaptive)
- (void)adaptBackgroundTo:(CGImageRef)img source:(NSString *)want animated:(BOOL)animated;
@end

// The backdrop's soft edges (alpha): left 45 % from 0 to 1, bottom 45 % from 1 to 0, the top 18 %
// slightly darker (header/clock readable), smoothstep each. Computed once at a small size (gray =
// alpha) and scaled onto each picture when it is baked (FadedImage).
static CGImageRef EdgeMask(void) {
    static CGImageRef mask;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const size_t w = 512, h = 288;
        CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
        CGContextRef c = CGBitmapContextCreate(NULL, w, h, 8, 0, gray, (CGBitmapInfo)kCGImageAlphaNone);
        CGColorSpaceRelease(gray);
        if (!c) return;
        uint8_t *px = CGBitmapContextGetData(c);
        size_t bpr = CGBitmapContextGetBytesPerRow(c);
        for (size_t y = 0; y < h; y++) {
            double fy = (double)y / h;   // bitmap row 0 = top
            double vy = fy < 0.55 ? 1.0 : MAX(0, 1.0 - (fy - 0.55) / 0.45);
            if (fy < 0.18) vy *= 0.35 + 0.65 * (fy / 0.18);
            for (size_t x = 0; x < w; x++) {
                double fx = (double)x / w;
                double vx = fx > 0.45 ? 1.0 : fx / 0.45;
                px[y * bpr + x] = (uint8_t)(vx * vx * (3 - 2 * vx) * vy * vy * (3 - 2 * vy) * 255);
            }
        }
        mask = CGBitmapContextCreateImage(c);
        CGContextRelease(c);
    });
    return mask;
}

// The picture with its edges faded into transparency, baked once per picture off the main thread.
// Not a layer mask: Core Animation re-renders a masked layer offscreen on every frame anything
// near it moves - with the backdrop masked, Home's shelf changes dropped from 62 to 26-35 fps
// (frame meter, 2026-11-07). A baked picture is a plain texture to the compositor.
static CGImageRef FadedImage(CGImageRef src) CF_RETURNS_RETAINED;
static CGImageRef FadedImage(CGImageRef src) {
    size_t w = CGImageGetWidth(src), h = CGImageGetHeight(src);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, w, h, 8, 0, cs, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
    CGColorSpaceRelease(cs);
    if (!c) return NULL;
    CGContextSetInterpolationQuality(c, kCGInterpolationHigh);   // the small mask scaled up smoothly
    CGContextClipToMask(c, CGRectMake(0, 0, w, h), EdgeMask());
    CGContextDrawImage(c, CGRectMake(0, 0, w, h), src);
    CGImageRef out = CGBitmapContextCreateImage(c);
    CGContextRelease(c);
    return out;
}

@implementation SFImageLayer

- (instancetype)init {
    if ((self = [super init])) {
        self.contentsGravity = kCAGravityResizeAspectFill;
        self.masksToBounds = YES;
        self.minificationFilter = kCAFilterTrilinear;
    }
    return self;
}
- (id<CAAction>)actionForKey:(NSString *)event {
    if ([event isEqualToString:@"contents"]) return nil;
    return [super actionForKey:event];
}

- (void)setPlaceholderColor:(NSColor *)c {
    _placeholderColor = c;
    if (!self.contents) SFNoAnimate(^{ self.backgroundColor = c.CGColor; });
}

- (void)setSource:(NSString *)source {
    if ([_source isEqualToString:source] && (self.contents || !source)) return;
    _source = [source copy];
    // back to the placeholder at once: an implicit colour animation (0.25 s) or the old picture's
    // fade still running would show through the next picture
    SFNoAnimate(^{
        [self removeAnimationForKey:@"fadein"];
        self.contents = nil;
        self.backgroundColor = self.placeholderColor.CGColor;
    });
    if (!source.length) return;
    CGFloat px = MAX(self.bounds.size.width, self.bounds.size.height) * self.contentsScale;
    if (px < 1) px = 512;
    NSString *want = _source, *fallback = [_fallbackSource isEqualToString:source] ? nil : _fallbackSource;
    BOOL blurred = self.blurred;
    __block BOOL inMemory = YES;   // answered within this call: the picture was decoded already
    __weak SFImageLayer *ws = self;
    void (^apply)(CGImageRef, NSString *) = ^(CGImageRef img, NSString *loaded) {
        SFImageLayer *s = ws;
        if (!s || ![s.source isEqualToString:want] || !img) return;
        BOOL animated = !inMemory || s.alwaysFadesIn;
        if (s.fadeEdges) { [s applyFaded:img source:want loaded:loaded animated:animated]; return; }
        if (s.adaptiveBackground) [s adaptBackgroundTo:img source:want animated:animated];
        [s present:(__bridge id)img animated:animated];
    };
    [[SFImageCache shared] imageForSource:source maxPixel:px blurred:blurred completion:^(CGImageRef img) {
        if (img || !fallback.length) { apply(img, want); return; }
        SFImageLayer *s = ws;
        if (!s || ![s.source isEqualToString:want]) return;
        [[SFImageCache shared] imageForSource:fallback maxPixel:px blurred:blurred completion:^(CGImageRef f) { apply(f, fallback); }];
    }];
    inMemory = NO;
}

// Nothing to see: what a picture fades in from when the layer showed none (its placeholder colour).
static id SFClearImage(void) {
    static id clear;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef c = CGBitmapContextCreate(NULL, 1, 1, 8, 0, cs, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
        CGColorSpaceRelease(cs);
        CGContextClearRect(c, CGRectMake(0, 0, 1, 1));
        clear = (__bridge_transfer id)CGBitmapContextCreateImage(c);
        CGContextRelease(c);
    });
    return clear;
}

// Shows `img`: at once when it was in memory - a rebuilt row or a reopened panel shows the same
// pictures again, and fading them in from nothing made every reload flicker (user 2026-11-07);
// otherwise (and always for alwaysFadesIn) the picture fades in over the placeholder.
// Only the picture fades (a crossfade of `contents`), never the layer's opacity: an opacity fade
// from 0 took the placeholder away first (placeholder - nothing - picture: a blink on every tile),
// faded everything drawn on the picture with it (progress bar, scrim and title of a wide tile, an
// end card's title) and ran to 1 on a watched tile that stands at 0.6, then jumped back (2026-12-05).
- (void)present:(id)img animated:(BOOL)animated {
    id before = self.contents;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self removeAnimationForKey:@"fadein"];
    self.contents = img;
    // invisible (a backdrop already left for the next tile): no fade - it would flash the late picture
    BOOL fade = animated && img && self.opacity > 0;
    if (fade) {
        CABasicAnimation *in = [CABasicAnimation animationWithKeyPath:@"contents"];
        in.fromValue = before ?: SFClearImage();
        in.toValue = img;
        in.duration = SFMotionMove;
        in.timingFunction = SFMotionCurve();
        [self addAnimation:in forKey:@"fadein"];
    }
    [CATransaction commit];
    if (fade && self.alwaysFadesIn) SFFrameMeterMeasure(@"fade-in", SFMotionMove);
}
@end

// Analysis of a logo (24x24): brightness of the opaque pixels, coverage, average edge colour
typedef struct { double lum, coverage, er, eg, eb; } SFLogoInfo;
static SFLogoInfo logoInfo(CGImageRef img) {
    SFLogoInfo info = { -1, 0, 0, 0, 0 };
    const int n = 24;
    uint8_t px[n * n * 4];
    memset(px, 0, sizeof px);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px, n, n, 8, n * 4, cs, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);
    if (!c) return info;
    CGContextDrawImage(c, CGRectMake(0, 0, n, n), img);
    CGContextRelease(c);
    double sum = 0, w = 0, er = 0, eg = 0, eb = 0, en = 0;
    for (int y = 0; y < n; y++) for (int x = 0; x < n; x++) {
        int i = y * n + x;
        double a = px[i * 4 + 3] / 255.0;
        if (a >= 0.3) {
            double r = px[i * 4] / 255.0 / a, g = px[i * 4 + 1] / 255.0 / a, b = px[i * 4 + 2] / 255.0 / a;
            sum += (0.2126 * r + 0.7152 * g + 0.0722 * b) * a; w += a;
            if (x == 0 || y == 0 || x == n - 1 || y == n - 1) { er += r; eg += g; eb += b; en++; }
        }
    }
    info.coverage = w / (n * n);
    if (w >= 6) info.lum = sum / w;
    if (en > 0) { info.er = er / en; info.eg = eg / en; info.eb = eb / en; }
    return info;
}

// The background a logo gets on this placeholder, nil = keeps the placeholder.
static NSColor *SFAdaptiveBackground(SFLogoInfo li, NSColor *placeholder) {
    if (li.lum < 0) return nil;
    CGFloat bgLum = 0.5;
    NSColor *pc = [placeholder colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
    if (pc) bgLum = 0.2126 * pc.redComponent + 0.7152 * pc.greenComponent + 0.0722 * pc.blueComponent;
    if (li.coverage > 0.85)   // opaque image: fill the edges in its own edge colour (seamless)
        return [NSColor colorWithCalibratedRed:li.er green:li.eg blue:li.eb alpha:1];
    if (li.lum < 0.4 && bgLum < 0.5) return [NSColor colorWithCalibratedWhite:0.9 alpha:1];    // dark logo on dark -> light
    if (li.lum > 0.7 && bgLum > 0.5) return [NSColor colorWithCalibratedWhite:0.14 alpha:1];   // light logo on light -> dark
    return nil;
}

@implementation SFImageLayer (Adaptive)
// The analysis is kept per picture: a rebuilt tile shows its logo from memory at once, and its
// background must come with it - computed anew, it changed colour a moment after the logo appeared.
- (void)adaptBackgroundTo:(CGImageRef)img source:(NSString *)want animated:(BOOL)animated {
    static NSCache *known;   // source -> NSValue of SFLogoInfo
    static dispatch_once_t once;
    dispatch_once(&once, ^{ known = [NSCache new]; known.countLimit = 500; });
    NSValue *hit = [known objectForKey:want];
    if (hit) {
        SFLogoInfo li; [hit getValue:&li];
        NSColor *bg = SFAdaptiveBackground(li, self.placeholderColor);
        if (bg) SFNoAnimate(^{ self.backgroundColor = bg.CGColor; });
        return;
    }
    CGImageRef keep = CGImageRetain(img);
    __weak SFImageLayer *ws = self;
    SFBackground(^{
        SFLogoInfo li = logoInfo(keep);
        CGImageRelease(keep);
        dispatch_async(dispatch_get_main_queue(), ^{
            [known setObject:[NSValue valueWithBytes:&li objCType:@encode(SFLogoInfo)] forKey:want];
            SFImageLayer *s = ws;
            if (!s || ![s.source isEqualToString:want]) return;
            NSColor *bg = SFAdaptiveBackground(li, s.placeholderColor);
            if (!bg) return;
            if (animated) SFAnimate(SFMotionMove, ^{ s.backgroundColor = bg.CGColor; });   // with the logo's fade-in
            else SFNoAnimate(^{ s.backgroundColor = bg.CGColor; });
        });
    });
}
@end

@implementation SFImageLayer (Fade)
// `want` = the layer's source (still current?), `loaded` = where the pixels came from (the source
// or its fallback) - the faded result is cached by `loaded`.
- (void)applyFaded:(CGImageRef)img source:(NSString *)want loaded:(NSString *)loaded animated:(BOOL)animated {
    static NSCache *cache;
    static dispatch_once_t o;
    dispatch_once(&o, ^{ cache = [NSCache new]; cache.countLimit = 12; });
    id hit = [cache objectForKey:loaded];
    if (hit) { [self present:hit animated:animated]; return; }
    CGImageRef keep = CGImageRetain(img);
    __weak SFImageLayer *ws = self;
    SFBackground(^{
        id obj = (__bridge_transfer id)FadedImage(keep);
        CGImageRelease(keep);
        dispatch_async(dispatch_get_main_queue(), ^{
            SFImageLayer *s = ws;
            if (!obj) return;
            [cache setObject:obj forKey:loaded];
            if (s && [s.source isEqualToString:want]) [s present:obj animated:YES];
        });
    });
}
@end

CALayer *SFGradientBackground(NSColor *top, NSColor *bottom, CGRect frame) {
    CAGradientLayer *g = [CAGradientLayer layer];
    g.frame = frame;
    g.colors = @[(id)top.CGColor, (id)bottom.CGColor];
    g.startPoint = CGPointMake(0.5, 0);   // geometryFlipped root: y=0 at the top
    g.endPoint = CGPointMake(0.5, 0.7);
    return g;
}
