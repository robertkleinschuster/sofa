// SFDevMotionTrace (dev instances) - flicker found by numbers. The filmstrip renders pictures, too
// slowly for a 0.2 s transition (~90 ms a frame). A motion trace reads what the render server shows
// (the presentation tree) once per display frame for `seconds`: per layer that draws something its
// visible opacity, its frame on screen and its picture; then SFMotionAudit names every blink, flash and jump with the
// layer it happened to ("motion: blink 1.00-0.20-1.00 at 120-380 ms - tile 'Tagesschau' > SFImageLayer")
// and sums up: "motion: LABEL - 54 frames, 412 layers, 0 blink, 0 flash, 0 jump".
#import <QuartzCore/QuartzCore.h>

void SFDevMotionTrace(CALayer *root, NSString *label, NSTimeInterval seconds);
// A key sent while a trace runs: listed with its time in the summary ("keys right@102 left@180").
void SFDevMotionTraceNoteKey(NSString *key);
