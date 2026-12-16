// sources: src/Framework/SFMotion.m
// SFMotion (docs/architecture.md "Motion"): a move starts from what is shown and replaces any move
// still running on that property (a fade-in, an earlier fade: never stacked on or jumped over); "at
// once" ends a running move too (SFMotionSet - it would land on its old target after, 2026-12-16);
// a nudge is added on top (additive: a tile mid-move keeps its course); SFReducedMotion is at once.
#import "SFMotion.h"
#import <AppKit/AppKit.h>

BOOL SFDevMode = NO;   // main.m's, for SFCore.m

static int fails = 0;
#define CHECK(c, msg) do { if (!(c)) { fprintf(stderr, "FAIL %s (%s:%d)\n", msg, __FILE__, __LINE__); fails++; } } while (0)

static NSArray *movesOn(CALayer *l, NSString *keyPath) {
    NSMutableArray *out = [NSMutableArray new];
    for (NSString *k in [l animationKeys] ?: @[]) {
        CAAnimation *a = [l animationForKey:k];
        if ([a isKindOfClass:[CAPropertyAnimation class]] && [((CAPropertyAnimation *)a).keyPath isEqualToString:keyPath]) [out addObject:a];
    }
    return out;
}

int main(void) {
    @autoreleasepool {
        CALayer *l = [CALayer layer];
        CABasicAnimation *in = [CABasicAnimation animationWithKeyPath:@"opacity"];
        in.fromValue = @0; in.toValue = @1; in.duration = 0.3;
        [l addAnimation:in forKey:@"fadein"];   // a fade-in still running (an earlier fade)
        SFFadeOpacity(l, 0, 0.25);               // the focus moves on mid fade-in
        NSArray *moves = movesOn(l, @"opacity");
        CHECK(l.opacity == 0, "target is the model value");
        CHECK(moves.count == 1, "the fade-in is replaced, not stacked on");
        CABasicAnimation *f = moves.firstObject;
        CHECK([f.fromValue floatValue] == 1 && [f.toValue floatValue] == 0, "fades from what is shown (no presentation: the model)");
        CHECK(f.timingFunction == SFMotionCurve(), "with the one curve");
        SFFadeOpacity(l, 1, 0.3);                // back on the tile mid fade-out
        CHECK(movesOn(l, @"opacity").count == 1 && l.opacity == 1, "turned around: one fade, target 1");
        SFFadeOpacity(l, 0.5, 0);
        CHECK(movesOn(l, @"opacity").count == 0 && l.opacity == 0.5f, "dur 0: at once, the running fade ended");
        SFFadeOpacity(l, 0.5, 0.3);
        CHECK(movesOn(l, @"opacity").count == 0, "already there: nothing to animate");

        // at once ends a running move (a strip mid-scroll placed by a rebuild)
        CALayer *strip = [CALayer layer];
        SFMoveLayer(strip, CGPointMake(-420, 0), 0.3);
        CHECK(movesOn(strip, @"position").count == 1, "a scroll runs");
        SFMotionSet(strip, @"position", [NSValue valueWithPoint:NSMakePoint(-840, 0)]);
        CHECK(movesOn(strip, @"position").count == 0 && strip.position.x == -840, "SFMotionSet: there at once, the scroll ended");

        // from a given place (what a carrier's new coordinates make of where a tile was on screen)
        CALayer *tile = [CALayer layer];
        SFMotionFromTo(tile, @"position", [NSValue valueWithPoint:NSMakePoint(800, 0)], [NSValue valueWithPoint:NSMakePoint(380, 0)], 0.3);
        CABasicAnimation *m = movesOn(tile, @"position").firstObject;
        CHECK(m && [m.fromValue pointValue].x == 800 && tile.position.x == 380, "from where it was shown to its new place");

        // a nudge on top of what runs
        SFBump(tile, @"position.x", 10);
        CHECK(movesOn(tile, @"position").count == 1, "the move keeps running");
        CAPropertyAnimation *b = movesOn(tile, @"position.x").firstObject;
        CHECK(b.additive && [[(CAKeyframeAnimation *)b values].lastObject doubleValue] == 0, "the nudge is additive and ends where it began");
        SFMoveLayer(tile, CGPointMake(0, 0), 0.3);
        CHECK(movesOn(tile, @"position.x").count == 1, "a new move leaves the nudge alone (additive)");

        // a layer coming into view
        CALayer *n = [CALayer layer];
        n.opacity = 0.6f;
        SFFadeInNew(n, 0.3);
        CABasicAnimation *fi = movesOn(n, @"opacity").firstObject;
        CHECK(fi && [fi.fromValue floatValue] == 0 && [fi.toValue floatValue] == 0.6f, "fades in to its own opacity (a watched tile: 0.6)");
        SFFadeOpacity(n, 0, 0.2);
        CHECK(movesOn(n, @"opacity").count == 1, "a fade replaces the fade-in");

        // warm Mac: everything at once
        SFReducedMotion = YES;
        CALayer *r = [CALayer layer];
        SFFadeOpacity(r, 0, 0.3); SFMoveLayer(r, CGPointMake(5, 5), 0.3); SFFadeInNew(r, 0.3); SFBump(r, @"position.x", 10);
        CHECK(r.animationKeys.count == 0 && r.opacity == 0 && r.position.x == 5, "SFReducedMotion: at once, nothing animates");
        SFReducedMotion = NO;

        // SFShadowPathFromBounds: the shadow takes the rounded bounds (no per-frame alpha pass)
        CALayer *p = [CALayer layer];
        p.bounds = CGRectMake(0, 0, 120, 40); p.cornerRadius = 30;   // more than half the height
        SFShadowPathFromBounds(p);
        CHECK(p.shadowPath && CGRectEqualToRect(CGPathGetBoundingBox(p.shadowPath), p.bounds), "shadow path = the bounds");
        CHECK(CGPathContainsPoint(p.shadowPath, NULL, CGPointMake(60, 20), false) && !CGPathContainsPoint(p.shadowPath, NULL, CGPointMake(1, 1), false),
              "rounded: corners outside, radius clamped to a pill");
    }
    if (fails) { fprintf(stderr, "%d failure(s)\n", fails); return 1; }
    printf("motion ok\n");
    return 0;
}
