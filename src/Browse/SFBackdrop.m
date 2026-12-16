#import "SFBackdrop.h"

static const NSTimeInterval kLeave = 0.25;       // the picture of the item left fades out
static const NSTimeInterval kRest = 0.37;        // the focus rests: after a row's scroll has mostly run
static const NSTimeInterval kBoxIn = 0.5, kBoxOut = 0.4;   // the whole backdrop comes / goes (no picture at all)

@implementation SFBackdrop {
    CALayer *_box;           // its opacity: the backdrop as a whole (strength, or 0 with no picture)
    SFImageLayer *_image;    // its opacity: this picture (fades out on leaving, in at rest)
    NSUInteger _seq;         // the latest follow: an earlier one's rest does nothing
}

- (instancetype)init {
    if ((self = [super init])) {
        _box = [CALayer layer];
        _box.zPosition = -5;
        _box.opacity = 0;
        _image = [SFImageLayer layer];
        _image.fadeEdges = YES;
        _image.alwaysFadesIn = YES;   // a new picture, never a reload
        [_box addSublayer:_image];
    }
    return self;
}

- (CALayer *)layer { return _box; }

- (void)layoutForSize:(CGSize)size {
    CGFloat w = size.width * 0.62, h = w * 9 / 16;
    SFNoAnimate(^{
        self->_box.frame = CGRectMake(size.width - w, 0, w, h);
        self->_image.frame = self->_box.bounds;
    });
}

- (void)follow:(NSString *)source fallback:(NSString *)fallback {
    NSUInteger seq = ++_seq;
    BOOL same = source.length && [source isEqualToString:_image.source] && _box.opacity > 0;
    if (same) { SFFadeOpacity(_image, 1, SFMotionMove); return; }   // back on the item it left (also mid fade-out)
    if (_image.opacity > 0) SFFadeOpacity(_image, 0, kLeave);
    if (source.length) {   // decoded meanwhile (into the shared cache): at rest it fades in at once, not after a download
        CGFloat px = MAX(_image.bounds.size.width, _image.bounds.size.height) * _image.contentsScale;
        [[SFImageCache shared] imageForSource:source maxPixel:px < 1 ? 512 : px blurred:NO completion:^(CGImageRef img) {}];
    }
    __weak SFBackdrop *ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kRest * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SFBackdrop *s = ws;
        if (s && seq == s->_seq) [s showSource:source fallback:fallback];
    });
}

- (void)showSource:(NSString *)source fallback:(NSString *)fallback {
    if (!source.length) { SFFadeOpacity(_box, 0, kBoxOut); return; }
    _image.fallbackSource = fallback;   // before the source (SFImageLayer)
    SFMotionSet(_image, @"opacity", @1);   // empty until the picture crossfades in over nothing
    _image.source = source;
    SFFadeOpacity(_box, _strength, kBoxIn);
}
@end
