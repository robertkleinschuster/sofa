// sources:
// flags: -Isrc/Shell
// SFMotionAudit (the dev motion trace's verdict, 2026-12-16): what reads as flicker in a layer's
// sampled course - a blink (taken away and shown again), a flash (A - B - A), a jump (a step far
// beyond the frames around it) - and what does not: a fade in or out, a smooth slide, a slow late
// sample, a crossfade under a CATransition.
#import "SFMotionAudit.h"

BOOL SFDevMode = NO;   // main.m's, for SFCore.m

static int fails = 0;
#define CHECK(c, msg) do { if (!(c)) { fprintf(stderr, "FAIL %s (%s:%d)\n", msg, __FILE__, __LINE__); fails++; } } while (0)

static SFMotionSample at(double t, float a, CGFloat x, const void *pic) { return (SFMotionSample){ t, a, CGRectMake(x, 0, 100, 60), pic, NO }; }
static NSArray *events(SFMotionSample *s, NSUInteger n) { return SFMotionAudit(s, n); }
static BOOL has(NSArray *ev, NSString *kind) { for (NSString *e in ev) if ([e hasPrefix:kind]) return YES; return NO; }

int main(void) {
    @autoreleasepool {
        int A = 1, B = 2;
        const double f = 1.0 / 60;
        SFMotionSample s[60];
        // blink: 1 -> 0.1 -> 1 within a third of a second
        for (int i = 0; i < 30; i++) s[i] = at(i * f, i < 5 ? 1 : i < 12 ? 0.1f : 1, 0, &A);
        CHECK(has(events(s, 30), @"blink"), "a dip and back is a blink");
        for (int i = 0; i < 30; i++) { s[i] = at(i * f, i < 5 ? 1 : i < 12 ? 0 : 1, 0, &A); s[i].transition = i >= 4 && i < 20; }
        CHECK(events(s, 30).count == 0, "hidden and shown again under a CATransition: a crossfade, no blink");
        // a fade out (no way back) and a fade in are none
        for (int i = 0; i < 30; i++) s[i] = at(i * f, MAX(0, 1 - i / 18.0f), 0, &A);
        CHECK(events(s, 30).count == 0, "a fade out is no blink");
        for (int i = 0; i < 30; i++) s[i] = at(i * f, MIN(1, i / 18.0f), 0, &A);
        CHECK(events(s, 30).count == 0, "a fade in is no blink");
        // back up only after a second: two separate fades
        for (int i = 0; i < 60; i++) s[i] = at(i * 0.05, i < 5 ? 1 : i < 40 ? 0 : 1, 0, &A);
        CHECK(!has(events(s, 60), @"blink"), "out and, much later, in again is no blink");

        // flash: picture A, B for a few frames, A again
        for (int i = 0; i < 30; i++) s[i] = at(i * f, 1, 0, i >= 8 && i < 14 ? (const void *)&B : &A);
        CHECK(has(events(s, 30), @"flash"), "A - B - A is a flash");
        for (int i = 0; i < 30; i++) s[i] = at(i * f, 1, 0, i >= 8 && i < 14 ? NULL : &A);
        CHECK(has(events(s, 30), @"flash"), "A - none - A is a flash");
        for (int i = 0; i < 30; i++) s[i] = at(i * f, 1, 0, i < 8 ? NULL : &A);
        CHECK(events(s, 30).count == 0, "none - A (a picture arriving) is no flash");
        for (int i = 0; i < 30; i++) { s[i] = at(i * f, 1, 0, i >= 8 && i < 14 ? (const void *)&B : &A); s[i].transition = i >= 6; }
        CHECK(events(s, 30).count == 0, "under a CATransition the render server crossfades: no flash");

        // jump: one frame of 400 pt in a still course; a smooth slide is none
        for (int i = 0; i < 30; i++) s[i] = at(i * f, 1, i < 10 ? 0 : 400, &A);
        CHECK(has(events(s, 30), @"jump"), "a teleport is a jump");
        for (int i = 0; i < 30; i++) { double p = MIN(1.0, i / 18.0); s[i] = at(i * f, 1, 420 * (1 - (1 - p) * (1 - p)), &A); }
        CHECK(events(s, 30).count == 0, "an ease-out slide is no jump (its first steps are its fastest)");
        for (int i = 0; i < 30; i++) s[i] = at(i * f + (i >= 10 ? 0.08 : 0), 1, 21.0 * i, &A);   // one sample 80 ms late
        CHECK(events(s, 30).count == 0, "a late sample of a steady move is no jump");
        for (int i = 0; i < 30; i++) s[i] = at(i * f, i == 10 ? 0 : 1, i < 10 ? 0 : 400, &A);
        s[10].alpha = 0;
        CHECK(!has(events(s, 30), @"jump"), "a move while invisible is no jump");
    }
    if (fails) { fprintf(stderr, "%d failure(s)\n", fails); return 1; }
    printf("motionaudit ok\n");
    return 0;
}
