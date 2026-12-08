#ifndef NEMODICTATION_METER_H
#define NEMODICTATION_METER_H
#include <math.h>
#include <stddef.h>

// Apple's SOMicrophoneView consumes dBFS, as AudioQueue's average-power meter
// does. Zero is full scale; silence must be negative, never a normalized 0..1.
static const float NDSilentMeterLevel = -100.0f;

static inline float NDMeterPower(const float *samples, size_t count)
{
    if (!samples || !count) return NDSilentMeterLevel;
    double energy=0;
    for (size_t i=0;i<count;i++) energy+=(double)samples[i]*samples[i];
    return (float)fmin(0.0,10.0*log10(fmax(energy/count,1e-10)));
}
#endif
