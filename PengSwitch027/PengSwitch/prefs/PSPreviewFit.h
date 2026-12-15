#pragma once
#include <math.h>
// Pure layout math shared by the actual panel and the host regression.
// Include both states: scrubbing or toggling must not move the preview center.
typedef struct { double scale, height; } PSPreviewFit;
static inline PSPreviewFit PSPreviewFitForTrack(double trackWidth, double nominal,
                                               double builtinDiameter, double onScale,
                                               double offScale, double availableWidth) {
    // An imported image may fail to decode, so reserve the larger of the
    // built-in and custom (27pt) diameters without doing file I/O during layout.
    double thumb=fmax(27.0,builtinDiameter)*fmax(onScale,offScale);
    double span=fmax(trackWidth,trackWidth-31.0+thumb);
    double scale=nominal;
    if (isfinite(availableWidth) && availableWidth>0.0)
        scale=fmin(scale,availableWidth/span);
    PSPreviewFit fit={scale,fmax(136.0,ceil(fmax(31.0,thumb)*scale+16.0))};
    return fit;
}
