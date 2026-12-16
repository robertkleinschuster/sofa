// What reads as flicker in a layer's sampled course (pure; tests/units/motionaudit.m). The samples
// come from SFDevMotionTrace: once per display frame, what the render server shows of one layer -
// its visible opacity (its own times its ancestors'), its frame on screen and its picture.
//   blink - the visible opacity falls by kBlinkDepth or more and comes back within kBlinkWindow
//           (a layer taken away and shown again; a tile's placeholder showing through)
//   flash - the picture changes and changes back within kBlinkWindow (A - B - A, A - none - A)
//   jump  - the frame moves or resizes in one frame by more than kJumpPoints, at more than kJumpRatio
//           times the speed of the frames before and after it: a teleport, or a step out of a motion
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

typedef struct {
    double t;              // seconds since the trace began
    float alpha;           // visible opacity, 0 when hidden or outside the tree
    CGRect frame;          // on screen (root coordinates)
    const void *contents;  // the picture shown (identity only)
    BOOL transition;       // crossfading (a CATransition above it, its picture fading in): the render server blends old and new,
                           // so a change of its opacity, picture or place is not seen as one
} SFMotionSample;

static const float kBlinkDepth = 0.25f;
static const double kBlinkWindow = 0.6;
static const CGFloat kJumpPoints = 20, kJumpRatio = 3;

static inline CGFloat SFMotionStep(SFMotionSample a, SFMotionSample b) {
    CGFloat dx = CGRectGetMidX(b.frame) - CGRectGetMidX(a.frame), dy = CGRectGetMidY(b.frame) - CGRectGetMidY(a.frame);
    CGFloat dw = fabs(b.frame.size.width - a.frame.size.width), dh = fabs(b.frame.size.height - a.frame.size.height);
    return MAX(sqrt(dx * dx + dy * dy), MAX(dw, dh));
}

/** The flicker events in `n` samples of one layer, as "blink 1.00-0.10-1.00 at 120-380 ms" lines. */
static inline NSArray *SFMotionAudit(const SFMotionSample *s, NSUInteger n) {
    NSMutableArray *out = [NSMutableArray new];
    // blink: a peak, a dip of at least kBlinkDepth below it, a recovery of kBlinkDepth - within the window
    NSUInteger peak = 0, low = 0;
    BOOL dipped = NO;
    for (NSUInteger i = 1; i < n; i++) {
        if (s[i].transition) continue;   // the render server crossfades what changes under it
        if (!dipped) {
            if (s[i].alpha >= s[peak].alpha || s[i].t - s[peak].t > kBlinkWindow) { peak = i; continue; }
            if (s[peak].alpha - s[i].alpha >= kBlinkDepth) { dipped = YES; low = i; }
            continue;
        }
        if (s[i].alpha < s[low].alpha) low = i;
        if (s[i].t - s[peak].t > kBlinkWindow) { dipped = NO; peak = i; continue; }
        if (s[i].alpha - s[low].alpha >= kBlinkDepth) {
            [out addObject:[NSString stringWithFormat:@"blink %.2f-%.2f-%.2f at %.0f-%.0f ms", s[peak].alpha, s[low].alpha,
                            s[i].alpha, s[peak].t * 1000, s[i].t * 1000]];
            dipped = NO; peak = i;
        }
    }
    // flash: a picture that comes back within the window after another one (or none) was shown
    for (NSUInteger i = 1; i < n; i++) {
        if (s[i].contents == s[i - 1].contents || s[i].alpha <= 0.05f || s[i].transition) continue;
        for (NSUInteger k = i + 1; k < n && s[k].t - s[i].t <= kBlinkWindow; k++) {
            if (s[k].contents == s[i].contents) continue;
            if (s[k].contents == s[i - 1].contents && s[i - 1].contents && s[k].alpha > 0.05f) {
                [out addObject:[NSString stringWithFormat:@"flash %@ at %.0f-%.0f ms (opacity %.2f, %.2f, %.2f)", s[i].contents ? @"another picture" : @"no picture",
                                s[i].t * 1000, s[k].t * 1000, s[i - 1].alpha, s[i].alpha, s[k].alpha]];
                i = k;
            }
            break;
        }
    }
    // jump: one frame's step far beyond its neighbours' (as speeds: a late sample is no jump), on a visible layer
    for (NSUInteger i = 1; i < n; i++) {
        if (s[i].alpha <= 0.05f || s[i - 1].alpha <= 0.05f || s[i].transition) continue;
        CGFloat d = SFMotionStep(s[i - 1], s[i]);
        if (d <= kJumpPoints) continue;
        double v = d / MAX(1e-3, s[i].t - s[i - 1].t);
        double vb = i >= 2 ? SFMotionStep(s[i - 2], s[i - 1]) / MAX(1e-3, s[i - 1].t - s[i - 2].t) : 0;
        double va = i + 1 < n ? SFMotionStep(s[i], s[i + 1]) / MAX(1e-3, s[i + 1].t - s[i].t) : 0;
        if (v > kJumpRatio * MAX(vb, va))
            [out addObject:[NSString stringWithFormat:@"jump %.0f pt at %.0f ms (%.0f pt/s, around it %.0f and %.0f) from %.0f,%.0f to %.0f,%.0f", d, s[i].t * 1000, v, vb, va,
                            CGRectGetMidX(s[i - 1].frame), CGRectGetMidY(s[i - 1].frame), CGRectGetMidX(s[i].frame), CGRectGetMidY(s[i].frame)]];
    }
    return out;
}
