// SFBackdrop - the picture of the focused item behind a page: top right, its edges faded into the
// page. It follows the focus in two steps (user 2026-11-07): leaving an item fades its picture out at
// once; once the focus rests on the next one, that one's picture fades in. They never overlap, and
// fast navigation does not flicker through pictures. Every fade starts where the picture is on
// screen (SFMotion): moving on mid fade-in, or back mid fade-out, turns it around instead of
// jumping; a picture that arrives after the focus left stays hidden (SFImageLayer fades nothing
// invisible).
#import "SFLayers.h"

@interface SFBackdrop : NSObject
@property (nonatomic, readonly) CALayer *layer;   // goes behind the page's content
@property (nonatomic) float strength;             // its opacity at rest
- (void)layoutForSize:(CGSize)size;
// The focus moved to an item whose picture is `source` (nil: none); `fallback` stands in when the
// source fails to load (YouTube: old videos have no TV-sized picture).
- (void)follow:(NSString *)source fallback:(NSString *)fallback;
@end
