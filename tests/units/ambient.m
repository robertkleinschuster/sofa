// sources: src/Library/SFAmbientColor.m
// flags: -Isrc/Library
// SFAmbientColor: the picture's colour (vivid areas weigh more, black bars left out), its luma, and the
// filter's pace - small changes smoothed, a flash passed over, a held new scene taken at once.
#import <Foundation/Foundation.h>
#import "SFAmbientColor.h"
BOOL SFDevMode = NO;

enum { W = 64, H = 36 };
static uint8_t px[W * H * 4];
static int bad;
#define CHECK(c, ...) do { if (!(c)) { fprintf(stderr, "FAIL %s: ", #c); fprintf(stderr, __VA_ARGS__); fprintf(stderr, "\n"); bad++; } } while (0)

static void Fill(int x0, int y0, int x1, int y1, uint8_t r, uint8_t g, uint8_t b) {
    for (int y = y0; y < y1; y++) for (int x = x0; x < x1; x++) { uint8_t *p = px + (y * W + x) * 4; p[0] = r; p[1] = g; p[2] = b; p[3] = 255; }
}
static SFAmbientPicture Pic(double r, double g, double b, double luma) { return (SFAmbientPicture){YES, r, g, b, luma}; }

int main(void) { @autoreleasepool {
    // all grey: its grey, its luma
    Fill(0, 0, W, H, 128, 128, 128);
    SFAmbientPicture m = SFAmbientMeasure(px, W, H);
    CHECK(m.valid && fabs(m.r - 128 / 255.0) < 0.01 && fabs(m.g - m.r) < 1e-9 && fabs(m.luma - 128 / 255.0) < 0.01, "grey %.3f %.3f %.3f l %.3f", m.r, m.g, m.b, m.luma);

    // a red coat (a tenth of the picture) in a grey street: red wins
    Fill(28, 12, 36, 24, 220, 30, 30);
    m = SFAmbientMeasure(px, W, H);
    CHECK(m.r > 0.6 && m.g < 0.45 && m.r - m.g > 0.25, "red coat %.3f %.3f %.3f", m.r, m.g, m.b);

    // letterbox (a sixth top and bottom) and pillarbox bars of black: left out of colour and luma
    Fill(0, 0, W, H, 0, 0, 0);
    Fill(8, 6, W - 8, H - 6, 40, 90, 200);
    m = SFAmbientMeasure(px, W, H);
    double l = (0.2126 * 40 + 0.7152 * 90 + 0.0722 * 200) / 255;
    CHECK(fabs(m.luma - l) < 0.005 && fabs(m.b - 200 / 255.0) < 0.01, "bars: luma %.3f want %.3f, b %.3f", m.luma, l, m.b);

    // an all-black picture: valid, black (bars stop at a third of each side)
    Fill(0, 0, W, H, 0, 0, 0);
    m = SFAmbientMeasure(px, W, H);
    CHECK(m.valid && m.luma == 0 && m.r == 0, "black l %.3f", m.luma);

    // the filter: the first picture is taken as it is
    SFAmbientFilter f; SFAmbientFilterReset(&f);
    SFAmbientPicture blue = Pic(0.1, 0.2, 0.8, 0.25), red = Pic(0.9, 0.1, 0.1, 0.3);
    double t = 0;
    SFAmbientFilterFeed(&f, blue, t);
    CHECK(SFAmbientDistance(f.value, blue) < 1e-9, "first picture");
    // a flash of half a second (samples every 0.25 s): passed over
    for (int i = 0; i < 2; i++) SFAmbientFilterFeed(&f, red, t += 0.25);
    SFAmbientFilterFeed(&f, blue, t += 0.25);
    CHECK(SFAmbientDistance(f.value, blue) < 1e-9, "flash passed over (%.3f)", SFAmbientDistance(f.value, blue));
    // a new scene held: taken once held 0.75 s, at once, not faded
    int samples = 0;
    while (SFAmbientDistance(f.value, red) > 1e-9 && samples < 20) { SFAmbientFilterFeed(&f, red, t += 0.25); samples++; }
    CHECK(samples == 4, "scene taken after %d samples (want 4: 0.75 s held)", samples);
    // a small drift is smoothed: half way after about a second (tau 1.5 s)
    SFAmbientPicture redder = Pic(0.98, 0.1, 0.1, 0.3);
    for (int i = 0; i < 4; i++) SFAmbientFilterFeed(&f, redder, t += 0.25);
    CHECK(f.value.r > 0.92 && f.value.r < 0.96, "drift smoothed: r %.3f", f.value.r);
    CHECK(SFAmbientDistance(Pic(0, 0, 0, 0), (SFAmbientPicture){0}) == 1, "valid vs none: 1");
    return bad ? 1 : 0;
} }
