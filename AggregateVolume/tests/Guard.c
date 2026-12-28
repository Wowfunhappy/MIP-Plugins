// Inserted into the host tests with DYLD_INSERT_LIBRARIES. Every image's calls
// that change a property of an audio object, or an AudioServices property,
// come here first, whichever image makes them: the test, the plugin under
// test, a copy of the plugin that MIP injects, or the host image. Only the
// objects the test allows may be changed; everything else is refused.
//
// It can also report a device of the test's as the default output and alert
// device, to everything in the process.

#include <AudioToolbox/AudioServices.h>
#include <CoreAudio/CoreAudio.h>
#include <stdio.h>
#include <string.h>

#define GUARD_MAX_ALLOWED 8
#define GUARD_PROBE 0x7fff0001  // the object the tests check the guard with, which doesn't exist

static AudioObjectID gAllowed[GUARD_MAX_ALLOWED];
static unsigned gAllowedCount;
static AudioObjectID gDefaultOutput;
static unsigned gRefused;

void GuardAllow(AudioObjectID object)
{
    if (object && gAllowedCount < GUARD_MAX_ALLOWED) gAllowed[gAllowedCount++] = object;
}

void GuardSetDefaultOutput(AudioObjectID device)
{
    gDefaultOutput = device;
}

unsigned GuardRefused(void)
{
    return __sync_fetch_and_add(&gRefused, 0);
}

static OSStatus Refuse(const char *what, AudioObjectID object, UInt32 selector)
{
    __sync_fetch_and_add(&gRefused, 1);
    if (object == GUARD_PROBE) return kAudioHardwareIllegalOperationError;
    UInt32 code = CFSwapInt32HostToBig(selector);
    fprintf(stderr, "guard: refused %s '%.4s' of object %u\n", what, (const char *)&code, (unsigned)object);
    return kAudioHardwareIllegalOperationError;
}

static OSStatus GuardSetPropertyData(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                     UInt32 qualifierSize, const void *qualifier, UInt32 size, const void *data)
{
    for (unsigned i = 0; i < gAllowedCount; i++)
        if (object == gAllowed[i]) return AudioObjectSetPropertyData(object, address, qualifierSize, qualifier, size, data);
    return Refuse("a change to", object, address ? address->mSelector : 0);
}

static OSStatus GuardGetPropertyData(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                     UInt32 qualifierSize, const void *qualifier, UInt32 *size, void *data)
{
    if (gDefaultOutput && object == kAudioObjectSystemObject && address && size && data &&
        *size >= sizeof gDefaultOutput &&
        (address->mSelector == kAudioHardwarePropertyDefaultOutputDevice ||
         address->mSelector == kAudioHardwarePropertyDefaultSystemOutputDevice)) {
        memcpy(data, &gDefaultOutput, sizeof gDefaultOutput);
        *size = sizeof gDefaultOutput;
        return noErr;
    }
    return AudioObjectGetPropertyData(object, address, qualifierSize, qualifier, size, data);
}

static OSStatus GuardServicesSetProperty(AudioServicesPropertyID property, UInt32 specifierSize,
                                         const void *specifier, UInt32 size, const void *data)
{
    return Refuse("AudioServices property", 0, property);
}

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
static OSStatus GuardHardwareSetProperty(AudioHardwarePropertyID property, UInt32 size, const void *data)
{
    return Refuse("hardware property", kAudioObjectSystemObject, property);
}

static OSStatus GuardDeviceSetProperty(AudioDeviceID device, const AudioTimeStamp *when, UInt32 channel,
                                       Boolean isInput, AudioDevicePropertyID property, UInt32 size, const void *data)
{
    return Refuse("device property", device, property);
}

__attribute__((used)) static const struct {
    const void *replacement;
    const void *replacee;
} kInterpositions[] __attribute__((section("__DATA,__interpose"))) = {
    {(const void *)GuardSetPropertyData, (const void *)AudioObjectSetPropertyData},
    {(const void *)GuardGetPropertyData, (const void *)AudioObjectGetPropertyData},
    {(const void *)GuardServicesSetProperty, (const void *)AudioServicesSetProperty},
    {(const void *)GuardHardwareSetProperty, (const void *)AudioHardwareSetProperty},
    {(const void *)GuardDeviceSetProperty, (const void *)AudioDeviceSetProperty},
};
#pragma clang diagnostic pop
