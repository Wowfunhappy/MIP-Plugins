// A stand-in for the CoreAudio HAL. Compiling AVCore.m with -include FakeHAL.h
// sends its CoreAudio calls here.
//
// A device's volume is its virtual master volume. One element of a device
// (decibelElement) converts it to and from decibels, linearly from -60 dB at
// 0 to 0 dB at 1. AudioHardwareService and AudioDevice calls act on the same
// properties as AudioObject calls.

#ifndef FAKEHAL_H
#define FAKEHAL_H

#include <AudioToolbox/AudioServices.h>
#include <CoreAudio/CoreAudio.h>
#include <dispatch/dispatch.h>
#include <stdbool.h>

#define FAKE_MAX_SUBDEVICES 8
#define FAKE_NO_ELEMENT 0xffffffffu

typedef struct {
    bool exists;
    const char *uid;
    UInt32 transport;
    bool hasVolume, volumeSettable;  // 'vmvc', output scope
    Float32 volume;
    Float32 step;                    // volumes are rounded to multiples of step, when nonzero
    bool hasMute;
    UInt32 mute;
    UInt32 decibelElement;           // FAKE_NO_ELEMENT for none
    UInt32 stereo[2];                // preferred stereo channels, when nonzero
    UInt32 outputChannels;
    AudioObjectID subdevices[FAKE_MAX_SUBDEVICES];  // of an aggregate
    UInt32 subdeviceCount;
} FakeDevice;

void FakeReset(void);
FakeDevice *FakeDeviceCreate(AudioObjectID object, const char *uid, UInt32 transport);
FakeDevice *FakeDeviceGet(AudioObjectID object);
void FakeLock(void);
void FakeUnlock(void);

// Listeners added to `object` for `selector`, of either kind, and not removed.
unsigned FakeListenerCount(AudioObjectID object, AudioObjectPropertySelector selector);
unsigned FakeAllListenerCount(void);

// Tells the listeners added to `object` for `selector` (or for any
// selector) of a change, as CoreAudio does: blocks on their queue, functions
// right away.
void FakeFire(AudioObjectID object, AudioObjectPropertySelector selector);

Boolean FakeHasProperty(AudioObjectID, const AudioObjectPropertyAddress *);
OSStatus FakeIsPropertySettable(AudioObjectID, const AudioObjectPropertyAddress *, Boolean *);
OSStatus FakeGetPropertyDataSize(AudioObjectID, const AudioObjectPropertyAddress *, UInt32, const void *, UInt32 *);
OSStatus FakeGetPropertyData(AudioObjectID, const AudioObjectPropertyAddress *, UInt32, const void *, UInt32 *, void *);
OSStatus FakeSetPropertyData(AudioObjectID, const AudioObjectPropertyAddress *, UInt32, const void *, UInt32, const void *);
OSStatus FakeAddPropertyListener(AudioObjectID, const AudioObjectPropertyAddress *, AudioObjectPropertyListenerProc,
                                 void *);
OSStatus FakeRemovePropertyListener(AudioObjectID, const AudioObjectPropertyAddress *, AudioObjectPropertyListenerProc,
                                    void *);
OSStatus FakeAddPropertyListenerBlock(AudioObjectID, const AudioObjectPropertyAddress *, dispatch_queue_t,
                                      AudioObjectPropertyListenerBlock);
OSStatus FakeRemovePropertyListenerBlock(AudioObjectID, const AudioObjectPropertyAddress *, dispatch_queue_t,
                                         AudioObjectPropertyListenerBlock);
OSStatus FakeDeviceGetPropertyInfo(AudioDeviceID, UInt32, Boolean, AudioDevicePropertyID, UInt32 *, Boolean *);
OSStatus FakeDeviceGetProperty(AudioDeviceID, UInt32, Boolean, AudioDevicePropertyID, UInt32 *, void *);
OSStatus FakeDeviceSetProperty(AudioDeviceID, const AudioTimeStamp *, UInt32, Boolean, AudioDevicePropertyID, UInt32,
                               const void *);

#define AudioObjectHasProperty FakeHasProperty
#define AudioObjectIsPropertySettable FakeIsPropertySettable
#define AudioObjectGetPropertyDataSize FakeGetPropertyDataSize
#define AudioObjectGetPropertyData FakeGetPropertyData
#define AudioObjectSetPropertyData FakeSetPropertyData
#define AudioObjectAddPropertyListener FakeAddPropertyListener
#define AudioObjectRemovePropertyListener FakeRemovePropertyListener
#define AudioObjectAddPropertyListenerBlock FakeAddPropertyListenerBlock
#define AudioObjectRemovePropertyListenerBlock FakeRemovePropertyListenerBlock
#define AudioHardwareServiceHasProperty FakeHasProperty
#define AudioHardwareServiceIsPropertySettable FakeIsPropertySettable
#define AudioHardwareServiceGetPropertyDataSize FakeGetPropertyDataSize
#define AudioHardwareServiceGetPropertyData FakeGetPropertyData
#define AudioHardwareServiceSetPropertyData FakeSetPropertyData
#define AudioHardwareServiceAddPropertyListener FakeAddPropertyListener
#define AudioHardwareServiceRemovePropertyListener FakeRemovePropertyListener
#define AudioDeviceGetPropertyInfo FakeDeviceGetPropertyInfo
#define AudioDeviceGetProperty FakeDeviceGetProperty
#define AudioDeviceSetProperty FakeDeviceSetProperty

#endif
