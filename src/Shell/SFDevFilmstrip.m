#import "SFDevFilmstrip.h"
#import "SFCore.h"
#import <ImageIO/ImageIO.h>

static CGImageRef SFRenderPresentation(CALayer *root, CGFloat scale) CF_RETURNS_RETAINED;
static CGImageRef SFRenderPresentation(CALayer *root, CGFloat scale) {
    CALayer *shown = root.presentationLayer ?: root;
    CGSize sz = root.bounds.size;
    size_t w = (size_t)(sz.width * scale), h = (size_t)(sz.height * scale);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, 0, cs, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
    CGColorSpaceRelease(cs);
    if (!ctx) return NULL;
    CGContextTranslateCTM(ctx, 0, h);
    CGContextScaleCTM(ctx, scale, -scale);
    [shown renderInContext:ctx];
    CGImageRef img = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return img;
}

static void SFWritePNG(CGImageRef img, NSString *path) {
    CGImageDestinationRef d = CGImageDestinationCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], CFSTR("public.png"), 1, NULL);
    if (!d) return;
    CGImageDestinationAddImage(d, img, NULL);
    CGImageDestinationFinalize(d);
    CFRelease(d);
}

void SFDevFilmstrip(CALayer *root, NSString *prefix, NSUInteger count, NSUInteger stepMs) {
    count = MIN(MAX(count, (NSUInteger)1), (NSUInteger)100);
    dispatch_group_t written = dispatch_group_create();
    __block NSUInteger i = 0;
    NSMutableArray *at = [NSMutableArray new];   // when each frame was taken (ms after the first)
    NSTimeInterval t0 = [NSDate timeIntervalSinceReferenceDate];
    __block void (^frame)(void);
    void (^tick)(void) = ^{
        [at addObject:@(lround(([NSDate timeIntervalSinceReferenceDate] - t0) * 1000))];
        CGImageRef img = SFRenderPresentation(root, 0.5);   // main thread: the presentation tree is read here
        NSString *path = [NSString stringWithFormat:@"%@-%02lu.png", prefix, (unsigned long)i];
        if (img) dispatch_group_async(written, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{ SFWritePNG(img, path); CGImageRelease(img); });
        if (++i < count) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(stepMs * NSEC_PER_MSEC)), dispatch_get_main_queue(), frame);
        else dispatch_group_notify(written, dispatch_get_main_queue(), ^{ SFLog(@"dev: filmstrip written %@ (%lu) at ms %@", prefix, (unsigned long)count, [at componentsJoinedByString:@" "]); frame = nil; });
    };
    frame = tick;
    tick();
}
