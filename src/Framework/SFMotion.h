// SFMotion - how things on screen change. The one place for durations, the curve and the moves;
// the rules (docs/architecture.md "Motion"):
//   1. A change happens at once or moves from what is on screen now - never from an earlier
//      target. Core Animation's implicit animations (SFAnimate) start where the layer is shown;
//      every explicit one here reads the presentation value. "At once" also ends a move that
//      still runs on that property (SFMotionSet) - it would land on its old target after.
//   2. One curve, a few durations (below). Under SFReducedMotion everything is at once.
//   3. A container that changes its own coordinates (a rail's strip after a rebuild) changes
//      them at once; what it carries moves on screen from where it is (SFMotionFromTo).
//   4. What has the focus is on top at once: a layer's order (zPosition) never animates - two
//      tiles trading places halfway through would swap which one is drawn over the other.
//   5. Nothing appears or vanishes in one frame while it is in view: it fades (SFFadeInNew,
//      SFFadeOpacity), a picture crossfades over its placeholder (SFImageLayer).
// The dev motion trace (Shell/SFDevMotionTrace.h) finds what breaks them: blinks, flashes, jumps.
#import <QuartzCore/QuartzCore.h>

static const CFTimeInterval SFMotionQuick = 0.16;     // a small control's look (the search pill)
static const CFTimeInterval SFMotionFocus = 0.22;     // focus: a tile's zoom, ring and shadow
static const CFTimeInterval SFMotionMove = 0.3;       // a rail scrolling, tiles sliding, a picture fading in
static const CFTimeInterval SFMotionScroll = 0.34;    // the page scrolling to another row (a longer way)
static const CFTimeInterval SFMotionBump = 0.25;      // the nudge at an end
static const CFTimeInterval SFMotionScreenIn = 0.32;  // a screen fading in over the one below
static const CFTimeInterval SFMotionScreenOut = 0.28; // a closing screen fading out
static const CFTimeInterval SFMotionAway = 0.4;       // what leaves on its own, no key asked (a toast, the volume, the controls)
static const CFTimeInterval SFMotionSettle = 0.03;    // after a move: a frame or two before what faded out leaves the tree

// Set by the shell while the Mac runs warm (SFRest): every change at once - fewer frames to render.
extern BOOL SFReducedMotion;

// The curve of every move (ease out: quick start, soft landing).
CAMediaTimingFunction *SFMotionCurve(void);

// All changes in the block animate with the curve (implicit animations, from what is shown).
void SFAnimate(CFTimeInterval dur, dispatch_block_t changes);
// All changes in the block happen at once (no implicit animation starts).
void SFNoAnimate(dispatch_block_t changes);

// `keyPath` of `layer` to `value`, from what is on screen now: any move still running on it is
// replaced, never stacked on or jumped over - a move interrupted halfway turns around where it
// is. dur <= 0 (or SFReducedMotion): at once.
void SFMotionTo(CALayer *layer, NSString *keyPath, id value, CFTimeInterval dur);
// At once, ending any move still running on that property.
void SFMotionSet(CALayer *layer, NSString *keyPath, id value);
// From `from` to `to` (rule 3: a carrier's coordinates changed under the layer).
void SFMotionFromTo(CALayer *layer, NSString *keyPath, id from, id to, CFTimeInterval dur);

// The usual ones: opacity and position.
void SFFadeOpacity(CALayer *layer, float to, CFTimeInterval dur);
void SFMoveLayer(CALayer *layer, CGPoint to, CFTimeInterval dur);
// A layer that comes into view: its opacity from 0 to its model value (rule 5).
void SFFadeInNew(CALayer *layer, CFTimeInterval dur);
// A short nudge of `keyPath` by `amount` and back (the end of a row, a key that goes nowhere).
// Added on top of what runs (additive): a layer still moving or zooming keeps its course.
void SFBump(CALayer *layer, NSString *keyPath, CGFloat amount);

// The layer's shadow shape as its rounded bounds (call after sizing it). Without a shadowPath Core
// Animation derives every shadow from the layer's alpha, offscreen, on every frame it composites.
void SFShadowPathFromBounds(CALayer *layer);
