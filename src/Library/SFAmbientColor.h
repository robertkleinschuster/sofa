// SFAmbientColor - a reduced video picture as light (docs/api.md "The TV's picture as light"). Pure: no
// state but the filter the caller keeps, tested by tests/units/ambient.m.
//  - SFAmbientMeasure: the picture's defining colour and mean brightness. Black bars - rows and columns
//    from the edges inward that are black all along, at most a third of the picture per side - are
//    left out. The colour is a mean in linear light where each pixel weighs 0.05 + saturation² x value:
//    a vivid area outweighs a grey one about twentyfold, an all-grey picture gives its grey.
//  - SFAmbientFilter: the pictures over time as a light should follow them. Small changes are smoothed
//    (an exponential mean, kTau); a picture far from the smoothed one is passed over unless the far
//    pictures stay alike for kSceneHold - then it is a new scene and taken at once (a cut or flash is not).
#import <Foundation/Foundation.h>

typedef struct {
    BOOL valid;
    double r, g, b;   // sRGB, 0-1
    double luma;      // mean Rec. 709 luma of the sRGB values, 0-1
} SFAmbientPicture;

// rgba: w x h pixels, 4 bytes each (R G B, the fourth ignored), row order irrelevant
SFAmbientPicture SFAmbientMeasure(const uint8_t *rgba, int w, int h);

// How different two pictures look: the largest difference of a channel or of the luma (0-1); 1 when
// only one of them is valid.
double SFAmbientDistance(SFAmbientPicture a, SFAmbientPicture b);

typedef struct {
    SFAmbientPicture value;   // the smoothed picture
    SFAmbientPicture cand;    // pictures far from it, alike among themselves: their mean
    int candCount;
    double candSince, lastT;
} SFAmbientFilter;

void SFAmbientFilterReset(SFAmbientFilter *f);
// One measured picture at time t (seconds, increasing)
void SFAmbientFilterFeed(SFAmbientFilter *f, SFAmbientPicture p, double t);
