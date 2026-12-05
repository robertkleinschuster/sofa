// SFDevFilmstrip (dev instances) - what the screen shows while it changes. The dev "shot" renders the
// model layer tree: the state an animation ends in, never what was on screen meanwhile - a picture
// blinking away for 0.3 s or a row torn down and rebuilt leaves no trace in it. A filmstrip renders
// the presentation tree (what the render server composites at that moment) `count` times, `stepMs`
// apart, at half size, to PREFIX-00.png, PREFIX-01.png, ... ("dev: filmstrip written PREFIX (n) at ms 0 41 ...").
#import <QuartzCore/QuartzCore.h>

void SFDevFilmstrip(CALayer *root, NSString *prefix, NSUInteger count, NSUInteger stepMs);
