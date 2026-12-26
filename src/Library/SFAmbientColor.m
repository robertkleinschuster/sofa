#import "SFAmbientColor.h"
#include <math.h>
#include <string.h>

static const double kBlack = 0.07;       // a bar's row/column: no pixel brighter than this (luma)
static const double kBaseWeight = 0.05;  // a grey pixel's weight; a fully saturated bright one adds 1
static const double kTau = 1.5;          // seconds: the smoothing of small changes
static const double kScene = 0.2;        // a picture this far from the smoothed one may be a new scene
static const double kSceneHold = 0.75;   // ... once such pictures stayed alike this long

static double Linear(double c) { return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4); }
static double Encoded(double l) { l = fmax(0, fmin(1, l)); return l <= 0.0031308 ? l * 12.92 : 1.055 * pow(l, 1 / 2.4) - 0.055; }
static double Luma(const uint8_t *p) { return (0.2126 * p[0] + 0.7152 * p[1] + 0.0722 * p[2]) / 255.0; }

SFAmbientPicture SFAmbientMeasure(const uint8_t *rgba, int w, int h) {
    SFAmbientPicture out = {0};
    if (!rgba || w <= 0 || h <= 0) return out;
    static double lin[256];
    static dispatch_once_t once;
    dispatch_once(&once, ^{ for (int i = 0; i < 256; i++) lin[i] = Linear(i / 255.0); });
    double rowMax[h], colMax[w];
    memset(rowMax, 0, sizeof rowMax); memset(colMax, 0, sizeof colMax);
    for (int y = 0; y < h; y++)
        for (int x = 0; x < w; x++) {
            double l = Luma(rgba + ((size_t)y * w + x) * 4);
            if (l > rowMax[y]) rowMax[y] = l;
            if (l > colMax[x]) colMax[x] = l;
        }
    int top = 0, bottom = h, left = 0, right = w;
    while (top < h / 3 && rowMax[top] < kBlack) top++;
    while (h - bottom < h / 3 && rowMax[bottom - 1] < kBlack) bottom--;
    while (left < w / 3 && colMax[left] < kBlack) left++;
    while (w - right < w / 3 && colMax[right - 1] < kBlack) right--;
    double sw = 0, sr = 0, sg = 0, sb = 0, sl = 0;
    for (int y = top; y < bottom; y++)
        for (int x = left; x < right; x++) {
            const uint8_t *p = rgba + ((size_t)y * w + x) * 4;
            int mx = MAX(p[0], MAX(p[1], p[2])), mn = MIN(p[0], MIN(p[1], p[2]));
            double v = mx / 255.0, s = mx ? (double)(mx - mn) / mx : 0;
            double wt = kBaseWeight + s * s * v;
            sw += wt; sr += wt * lin[p[0]]; sg += wt * lin[p[1]]; sb += wt * lin[p[2]];
            sl += Luma(p);
        }
    int n = (bottom - top) * (right - left);
    if (n <= 0 || sw <= 0) return out;
    out.valid = YES;
    out.r = Encoded(sr / sw); out.g = Encoded(sg / sw); out.b = Encoded(sb / sw);
    out.luma = fmax(0, fmin(1, sl / n));
    return out;
}

double SFAmbientDistance(SFAmbientPicture a, SFAmbientPicture b) {
    if (a.valid != b.valid) return 1;
    if (!a.valid) return 0;
    return fmax(fmax(fabs(a.r - b.r), fabs(a.g - b.g)), fmax(fabs(a.b - b.b), fabs(a.luma - b.luma)));
}

void SFAmbientFilterReset(SFAmbientFilter *f) { memset(f, 0, sizeof *f); }

static void Mix(SFAmbientPicture *into, SFAmbientPicture p, double a) {
    into->r += (p.r - into->r) * a; into->g += (p.g - into->g) * a; into->b += (p.b - into->b) * a;
    into->luma += (p.luma - into->luma) * a;
}

void SFAmbientFilterFeed(SFAmbientFilter *f, SFAmbientPicture p, double t) {
    if (!p.valid) return;
    if (!f->value.valid) { f->value = p; f->lastT = t; f->candCount = 0; return; }
    double dt = fmax(0, fmin(2, t - f->lastT));
    f->lastT = t;
    if (SFAmbientDistance(p, f->value) > kScene) {
        if (f->candCount && SFAmbientDistance(p, f->cand) <= kScene / 2) Mix(&f->cand, p, 1.0 / ++f->candCount);
        else { f->cand = p; f->candCount = 1; f->candSince = t; }
        if (t - f->candSince >= kSceneHold) { f->value = f->cand; f->candCount = 0; }
        return;
    }
    f->candCount = 0;
    Mix(&f->value, p, 1 - exp(-dt / kTau));
}
