#import "SFMotion.h"
#import <AppKit/AppKit.h>

BOOL SFReducedMotion = NO;

CAMediaTimingFunction *SFMotionCurve(void) {
    static CAMediaTimingFunction *curve;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ curve = [CAMediaTimingFunction functionWithControlPoints:0.25 :0.1 :0.25 :1.0]; });
    return curve;
}

void SFAnimate(CFTimeInterval dur, dispatch_block_t changes) {
    if (SFReducedMotion) { SFNoAnimate(changes); return; }
    [CATransaction begin];
    [CATransaction setAnimationDuration:dur];
    [CATransaction setAnimationTimingFunction:SFMotionCurve()];
    changes();
    [CATransaction commit];
}

void SFNoAnimate(dispatch_block_t changes) {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    changes();
    [CATransaction commit];
}

static void SFEndMoves(CALayer *layer, NSString *keyPath) {
    for (NSString *key in [layer animationKeys] ?: @[]) {
        CAAnimation *a = [layer animationForKey:key];
        if ([a isKindOfClass:[CAPropertyAnimation class]] && !((CAPropertyAnimation *)a).additive
            && [((CAPropertyAnimation *)a).keyPath isEqualToString:keyPath]) [layer removeAnimationForKey:key];
    }
}

void SFMotionFromTo(CALayer *layer, NSString *keyPath, id from, id to, CFTimeInterval dur) {
    SFEndMoves(layer, keyPath);
    SFNoAnimate(^{ [layer setValue:to forKeyPath:keyPath]; });
    if (SFReducedMotion || dur <= 0 || !from || [from isEqual:to]) return;
    CABasicAnimation *move = [CABasicAnimation animationWithKeyPath:keyPath];
    move.fromValue = from; move.toValue = to; move.duration = dur;
    move.timingFunction = SFMotionCurve();
    [layer addAnimation:move forKey:keyPath];
}

void SFMotionTo(CALayer *layer, NSString *keyPath, id value, CFTimeInterval dur) {
    SFMotionFromTo(layer, keyPath, [(layer.presentationLayer ?: layer) valueForKeyPath:keyPath], value, dur);
}

void SFMotionSet(CALayer *layer, NSString *keyPath, id value) { SFMotionFromTo(layer, keyPath, nil, value, 0); }

void SFFadeOpacity(CALayer *layer, float to, CFTimeInterval dur) { SFMotionTo(layer, @"opacity", @(to), dur); }

void SFMoveLayer(CALayer *layer, CGPoint to, CFTimeInterval dur) {
    SFMotionTo(layer, @"position", [NSValue valueWithPoint:NSPointFromCGPoint(to)], dur);
}

void SFFadeInNew(CALayer *layer, CFTimeInterval dur) {
    if (SFReducedMotion || dur <= 0 || layer.opacity <= 0) return;
    CABasicAnimation *in = [CABasicAnimation animationWithKeyPath:@"opacity"];
    in.fromValue = @0; in.toValue = @(layer.opacity); in.duration = dur;
    in.timingFunction = SFMotionCurve();
    [layer addAnimation:in forKey:@"opacity"];
}

void SFBump(CALayer *layer, NSString *keyPath, CGFloat amount) {
    if (SFReducedMotion) return;
    CAKeyframeAnimation *a = [CAKeyframeAnimation animationWithKeyPath:keyPath];
    a.values = @[@0, @(amount), @(-0.4 * amount), @0];
    a.additive = YES;
    a.duration = SFMotionBump;
    [layer addAnimation:a forKey:[@"bump." stringByAppendingString:keyPath]];
}

void SFShadowPathFromBounds(CALayer *layer) {
    CGFloat r = MIN(layer.cornerRadius, MIN(layer.bounds.size.width, layer.bounds.size.height) / 2);
    CGPathRef p = CGPathCreateWithRoundedRect(layer.bounds, r, r, NULL);
    layer.shadowPath = p;
    CGPathRelease(p);
}
