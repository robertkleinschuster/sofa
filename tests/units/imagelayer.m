// sources: src/Framework/SFLayers.m src/Framework/SFMotion.m src/Framework/SFImageCache.m src/Framework/SFImageDiskLRU.m src/Core/SFHostFetch.m src/Framework/SFWebP.m
// flags: -I/opt/local/include -L/opt/local/lib -lwebp
// SFImageLayer (incident 2026-12-05, tiles blinking as their pictures arrived): a picture that
// arrives fades in over the placeholder by a crossfade of the layer's contents - never by its
// opacity: that took the placeholder away first (placeholder - nothing - picture), faded what is
// drawn on the picture with it (progress bar, scrim, titles) and ran a watched tile (0.6) up to 1
// before it jumped back. A picture already in memory shows at once (a rebuilt row), and a new source
// goes back to the placeholder without an implicit colour animation.
#import "SFCore.h"
#import "SFLayers.h"
#import <ImageIO/ImageIO.h>

BOOL SFDevMode = YES;
id<NSURLSessionDelegate> SFTrustAllSessionDelegate(void) { return nil; }   // SFNet.m's (the cache's native session is never used here)
static int bad = 0;
static void expect(BOOL c, const char *what) { printf("%s %s\n", c ? "ok  " : "FAIL", what); if (!c) bad++; }

static BOOL writePNG(NSString *path) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, 64, 36, 8, 0, cs, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
    CGColorSpaceRelease(cs);
    CGContextSetRGBFillColor(c, 0.2, 0.6, 0.9, 1);
    CGContextFillRect(c, CGRectMake(0, 0, 64, 36));
    CGImageRef img = CGBitmapContextCreateImage(c);
    CGContextRelease(c);
    CGImageDestinationRef d = CGImageDestinationCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], CFSTR("public.png"), 1, NULL);
    CGImageDestinationAddImage(d, img, NULL);
    BOOL ok = CGImageDestinationFinalize(d);
    CFRelease(d); CGImageRelease(img);
    return ok;
}

static NSArray *animationsOn(CALayer *l, NSString *keyPath) {
    NSMutableArray *out = [NSMutableArray new];
    for (NSString *k in [l animationKeys] ?: @[]) {
        CAAnimation *a = [l animationForKey:k];
        if ([a isKindOfClass:[CAPropertyAnimation class]] && [((CAPropertyAnimation *)a).keyPath isEqualToString:keyPath]) [out addObject:a];
    }
    return out;
}

static SFImageLayer *tileImage(void) {
    SFImageLayer *l = [SFImageLayer layer];
    l.frame = CGRectMake(0, 0, 192, 108);
    l.placeholderColor = [NSColor colorWithDeviceRed:1 green:0 blue:0 alpha:1];
    return l;
}

int main(void) { @autoreleasepool {
    char dir[] = "/tmp/sofa-imagelayer.XXXXXX";
    if (!mkdtemp(dir)) return 1;
    setenv("SOFA_DATA_DIR", dir, 1);   // the cache lives in a throwaway dev instance, never the real one
    SFSetDevInstance(@"unit");
    NSString *png = [@(dir) stringByAppendingPathComponent:@"picture.png"];
    expect(writePNG(png), "test picture written");

    // a watched tile's picture (opacity 0.6) with a progress bar drawn on it, picture not in memory
    SFImageLayer *a = tileImage();
    a.opacity = 0.6f;
    CALayer *bar = [CALayer layer];
    [a addSublayer:bar];
    // on screen as a tile is (an offscreen window): a layer outside a window drops its animations at commit
    [NSApplication sharedApplication];
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(-4000, -4000, 400, 300) styleMask:NSBorderlessWindowMask backing:NSBackingStoreBuffered defer:NO];
    CALayer *host = [CALayer layer];
    NSView *v = w.contentView;
    v.layer = host; v.wantsLayer = YES;
    [w orderFrontRegardless];
    [host addSublayer:a];
    a.source = png;
    expect(a.contents == nil, "not in memory: the placeholder until the picture is decoded");
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5];
    while (!a.contents && [limit timeIntervalSinceNow] > 0) [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    expect(a.contents != nil, "the picture arrives");
    CABasicAnimation *in = (CABasicAnimation *)[a animationForKey:@"fadein"];
    expect([in isKindOfClass:[CABasicAnimation class]] && [in.keyPath isEqualToString:@"contents"], "it fades in as a crossfade of the contents");
    expect(in.fromValue != nil && in.toValue == a.contents, "from nothing (a clear picture) to the picture");
    expect(animationsOn(a, @"opacity").count == 0, "the layer's opacity is not animated");
    expect(a.opacity == 0.6f, "the watched tile stays at 0.6");
    expect(animationsOn(bar, @"opacity").count == 0 && bar.opacity == 1, "what is drawn on the picture is left alone");
    expect(CGColorEqualToColor(a.backgroundColor, a.placeholderColor.CGColor), "the placeholder stays under the fading picture");

    // the same picture on a tile of a rebuilt row: from memory, at once
    SFImageLayer *b = tileImage();
    b.source = png;
    expect(b.contents != nil, "in memory: shown within the call");
    expect([b animationForKey:@"fadein"] == nil, "in memory: no fade");

    // the layer gets another source (a tile reused for another picture): placeholder at once
    [CATransaction begin];   // one transaction, as inside a key press: an implicit action would be added here
    a.source = [@(dir) stringByAppendingPathComponent:@"missing.png"];
    expect(a.contents == nil, "a new source: the old picture goes");
    expect([a animationForKey:@"fadein"] == nil, "the old picture's fade goes with it");
    expect(animationsOn(a, @"backgroundColor").count == 0, "back to the placeholder without a colour animation");
    [CATransaction commit];

    [[NSFileManager defaultManager] removeItemAtPath:@(dir) error:nil];
    return bad ? 1 : 0;
} }
