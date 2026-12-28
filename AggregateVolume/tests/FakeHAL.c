#include "FakeHAL.h"

#include <Block.h>
#include <math.h>
#include <pthread.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>

#define FAKE_MAX_DEVICES 64
#define FAKE_MAX_LISTENERS 256

typedef struct {
    AudioObjectID object;
    AudioObjectPropertyAddress address;
    dispatch_queue_t queue;                  // block listeners
    AudioObjectPropertyListenerBlock block;  // copied
    const void *original;
    AudioObjectPropertyListenerProc proc;    // function listeners
    void *context;
} FakeListener;

static FakeDevice gDevices[FAKE_MAX_DEVICES];
static FakeListener gListeners[FAKE_MAX_LISTENERS];
static unsigned gListenerCount;
static pthread_mutex_t gLock = PTHREAD_MUTEX_INITIALIZER;

void FakeLock(void) { pthread_mutex_lock(&gLock); }
void FakeUnlock(void) { pthread_mutex_unlock(&gLock); }

void FakeReset(void)
{
    FakeLock();
    memset(gDevices, 0, sizeof gDevices);
    gListenerCount = 0;
    FakeUnlock();
}

FakeDevice *FakeDeviceCreate(AudioObjectID object, const char *uid, UInt32 transport)
{
    FakeDevice *device = &gDevices[object];
    memset(device, 0, sizeof *device);
    device->exists = true;
    device->uid = uid;
    device->transport = transport;
    device->decibelElement = FAKE_NO_ELEMENT;
    return device;
}

FakeDevice *FakeDeviceGet(AudioObjectID object)
{
    return object < FAKE_MAX_DEVICES && gDevices[object].exists ? &gDevices[object] : NULL;
}

static bool IsAggregate(const FakeDevice *device)
{
    return device->transport == kAudioDeviceTransportTypeAggregate;
}

static bool IsMaster(const AudioObjectPropertyAddress *address)
{
    return address->mScope == kAudioDevicePropertyScopeOutput && address->mElement == kAudioObjectPropertyElementMaster;
}

static bool IsDecibelElement(const FakeDevice *device, const AudioObjectPropertyAddress *address)
{
    return device->hasVolume && address->mScope == kAudioDevicePropertyScopeOutput &&
        address->mElement == device->decibelElement;
}

static bool Has(const FakeDevice *device, const AudioObjectPropertyAddress *address)
{
    switch (address->mSelector) {
    case kAudioDevicePropertyTransportType:
    case kAudioDevicePropertyDeviceUID:
        return true;
    case kAudioAggregateDevicePropertyActiveSubDeviceList:
        return IsAggregate(device);
    case kAudioDevicePropertyStreamConfiguration:
        return address->mScope == kAudioDevicePropertyScopeOutput;
    case kAudioDevicePropertyPreferredChannelsForStereo:
        return address->mScope == kAudioDevicePropertyScopeOutput && device->stereo[0];
    case 'vmvc':
        return device->hasVolume && IsMaster(address);
    case kAudioDevicePropertyVolumeDecibels:
    case kAudioDevicePropertyVolumeRangeDecibels:
    case kAudioDevicePropertyVolumeScalarToDecibels:
    case kAudioDevicePropertyVolumeDecibelsToScalar:
        return IsDecibelElement(device, address);
    case kAudioDevicePropertyMute:
        return device->hasMute && IsMaster(address);
    }
    return false;
}

static OSStatus Check(AudioObjectID object, const AudioObjectPropertyAddress *address, FakeDevice **device)
{
    *device = FakeDeviceGet(object);
    return !*device ? kAudioHardwareBadObjectError : !Has(*device, address) ? kAudioHardwareUnknownPropertyError : noErr;
}

static UInt32 SizeOf(const FakeDevice *device, AudioObjectPropertySelector selector)
{
    switch (selector) {
    case kAudioAggregateDevicePropertyActiveSubDeviceList:
        return device->subdeviceCount * sizeof(AudioObjectID);
    case kAudioDevicePropertyDeviceUID:
        return sizeof(CFStringRef);
    case kAudioDevicePropertyStreamConfiguration:
        return offsetof(AudioBufferList, mBuffers) + sizeof(AudioBuffer);
    case kAudioDevicePropertyPreferredChannelsForStereo:
        return 2 * sizeof(UInt32);
    case kAudioDevicePropertyVolumeRangeDecibels:
        return sizeof(AudioValueRange);
    }
    return 4;
}

Boolean FakeHasProperty(AudioObjectID object, const AudioObjectPropertyAddress *address)
{
    FakeDevice *device;
    FakeLock();
    Boolean has = Check(object, address, &device) == noErr;
    FakeUnlock();
    return has;
}

OSStatus FakeIsPropertySettable(AudioObjectID object, const AudioObjectPropertyAddress *address, Boolean *settable)
{
    FakeDevice *device;
    FakeLock();
    OSStatus status = Check(object, address, &device);
    if (status == noErr)
        *settable = address->mSelector == kAudioDevicePropertyMute ||
            ((address->mSelector == 'vmvc' || address->mSelector == kAudioDevicePropertyVolumeDecibels) &&
             device->volumeSettable);
    FakeUnlock();
    return status;
}

OSStatus FakeGetPropertyDataSize(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                 UInt32 qualifierSize, const void *qualifier, UInt32 *size)
{
    FakeDevice *device;
    FakeLock();
    OSStatus status = Check(object, address, &device);
    if (status == noErr) *size = SizeOf(device, address->mSelector);
    FakeUnlock();
    return status;
}

OSStatus FakeGetPropertyData(AudioObjectID object, const AudioObjectPropertyAddress *address,
                             UInt32 qualifierSize, const void *qualifier, UInt32 *size, void *data)
{
    FakeDevice *device;
    FakeLock();
    OSStatus status = Check(object, address, &device);
    if (status == noErr && address->mSelector != kAudioAggregateDevicePropertyActiveSubDeviceList &&
        *size < SizeOf(device, address->mSelector)) status = kAudioHardwareBadPropertySizeError;
    if (status == noErr) {
        UInt32 written = SizeOf(device, address->mSelector);
        switch (address->mSelector) {
        case kAudioDevicePropertyTransportType:
            *(UInt32 *)data = device->transport;
            break;
        case kAudioDevicePropertyDeviceUID:
            *(CFStringRef *)data = CFStringCreateWithCString(NULL, device->uid, kCFStringEncodingUTF8);
            break;
        case kAudioAggregateDevicePropertyActiveSubDeviceList: {
            UInt32 count = *size / sizeof(AudioObjectID);
            if (count > device->subdeviceCount) count = device->subdeviceCount;
            memcpy(data, device->subdevices, count * sizeof(AudioObjectID));
            written = count * sizeof(AudioObjectID);
            break;
        }
        case kAudioDevicePropertyStreamConfiguration: {
            AudioBufferList *list = data;
            list->mNumberBuffers = 1;
            list->mBuffers[0].mNumberChannels = device->outputChannels;
            list->mBuffers[0].mDataByteSize = 0;
            list->mBuffers[0].mData = NULL;
            break;
        }
        case kAudioDevicePropertyPreferredChannelsForStereo:
            memcpy(data, device->stereo, sizeof device->stereo);
            break;
        case 'vmvc':
            *(Float32 *)data = device->volume;
            break;
        case kAudioDevicePropertyVolumeDecibels:
            *(Float32 *)data = -60 + 60 * device->volume;
            break;
        case kAudioDevicePropertyVolumeRangeDecibels: {
            AudioValueRange range = {-60, 0};
            memcpy(data, &range, sizeof range);
            break;
        }
        case kAudioDevicePropertyVolumeScalarToDecibels:
            *(Float32 *)data = -60 + 60 * *(Float32 *)data;
            break;
        case kAudioDevicePropertyVolumeDecibelsToScalar:
            *(Float32 *)data = (*(Float32 *)data + 60) / 60;
            break;
        case kAudioDevicePropertyMute:
            *(UInt32 *)data = device->mute;
            break;
        }
        *size = written;
    }
    FakeUnlock();
    return status;
}

OSStatus FakeSetPropertyData(AudioObjectID object, const AudioObjectPropertyAddress *address,
                             UInt32 qualifierSize, const void *qualifier, UInt32 size, const void *data)
{
    FakeDevice *device;
    FakeLock();
    OSStatus status = Check(object, address, &device);
    if (status == noErr && size != 4) status = kAudioHardwareBadPropertySizeError;
    if (status == noErr && (address->mSelector == 'vmvc' || address->mSelector == kAudioDevicePropertyVolumeDecibels)) {
        if (!device->volumeSettable) status = kAudioHardwareIllegalOperationError;
        else {
            Float32 volume = *(const Float32 *)data;
            if (address->mSelector == kAudioDevicePropertyVolumeDecibels) volume = (volume + 60) / 60;
            if (device->step > 0) volume = roundf(volume / device->step) * device->step;
            device->volume = volume < 0 ? 0 : volume > 1 ? 1 : volume;
        }
    }
    else if (status == noErr && address->mSelector == kAudioDevicePropertyMute)
        device->mute = *(const UInt32 *)data ? 1 : 0;
    else if (status == noErr)
        status = kAudioHardwareIllegalOperationError;
    FakeUnlock();
    return status;
}

static OSStatus AddListener(const FakeListener *listener)
{
    FakeLock();
    OSStatus status = !FakeDeviceGet(listener->object) ? kAudioHardwareBadObjectError :
        gListenerCount == FAKE_MAX_LISTENERS ? kAudioHardwareUnspecifiedError : noErr;
    if (status == noErr) gListeners[gListenerCount++] = *listener;
    FakeUnlock();
    return status;
}

static OSStatus RemoveListener(const FakeListener *match)
{
    OSStatus status = kAudioHardwareIllegalOperationError;
    AudioObjectPropertyListenerBlock block = NULL;
    FakeLock();
    for (unsigned i = 0; i < gListenerCount; i++) {
        FakeListener *listener = &gListeners[i];
        if (listener->object != match->object || listener->queue != match->queue ||
            listener->original != match->original || listener->proc != match->proc ||
            listener->context != match->context ||
            memcmp(&listener->address, &match->address, sizeof match->address) != 0) continue;
        block = listener->block;
        memmove(listener, listener + 1, (gListenerCount - i - 1) * sizeof *listener);
        gListenerCount--;
        status = noErr;
        break;
    }
    FakeUnlock();
    if (block) Block_release(block);
    return status;
}

OSStatus FakeAddPropertyListener(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                 AudioObjectPropertyListenerProc proc, void *context)
{
    FakeListener listener = {object, *address, NULL, NULL, NULL, proc, context};
    return AddListener(&listener);
}

OSStatus FakeRemovePropertyListener(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                    AudioObjectPropertyListenerProc proc, void *context)
{
    FakeListener listener = {object, *address, NULL, NULL, NULL, proc, context};
    return RemoveListener(&listener);
}

OSStatus FakeAddPropertyListenerBlock(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                      dispatch_queue_t queue, AudioObjectPropertyListenerBlock block)
{
    FakeListener listener = {object, *address, queue, Block_copy(block), block, NULL, NULL};
    OSStatus status = AddListener(&listener);
    if (status != noErr) Block_release(listener.block);
    return status;
}

OSStatus FakeRemovePropertyListenerBlock(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                         dispatch_queue_t queue, AudioObjectPropertyListenerBlock block)
{
    FakeListener listener = {object, *address, queue, NULL, block, NULL, NULL};
    return RemoveListener(&listener);
}

unsigned FakeListenerCount(AudioObjectID object, AudioObjectPropertySelector selector)
{
    unsigned count = 0;
    FakeLock();
    for (unsigned i = 0; i < gListenerCount; i++)
        if (gListeners[i].object == object && gListeners[i].address.mSelector == selector) count++;
    FakeUnlock();
    return count;
}

unsigned FakeAllListenerCount(void)
{
    FakeLock();
    unsigned count = gListenerCount;
    FakeUnlock();
    return count;
}

void FakeFire(AudioObjectID object, AudioObjectPropertySelector selector)
{
    FakeListener matched[FAKE_MAX_LISTENERS];
    unsigned count = 0;
    FakeLock();
    for (unsigned i = 0; i < gListenerCount; i++) {
        if (gListeners[i].object != object || (gListeners[i].address.mSelector != selector &&
                                               gListeners[i].address.mSelector != kAudioObjectPropertySelectorWildcard))
            continue;
        matched[count] = gListeners[i];
        if (matched[count].block) matched[count].block = Block_copy(matched[count].block);
        count++;
    }
    FakeUnlock();
    AudioObjectPropertyAddress address = {selector, kAudioDevicePropertyScopeOutput, kAudioObjectPropertyElementMaster};
    for (unsigned i = 0; i < count; i++) {
        if (matched[i].proc) {
            matched[i].proc(object, 1, &address, matched[i].context);
            continue;
        }
        AudioObjectPropertyListenerBlock block = matched[i].block;
        dispatch_async(matched[i].queue ? matched[i].queue : dispatch_get_global_queue(0, 0), ^{
            block(1, &address);
            Block_release(block);
        });
    }
}

static AudioObjectPropertyAddress DeviceAddress(UInt32 channel, Boolean isInput, AudioDevicePropertyID property)
{
    AudioObjectPropertyAddress address = {
        property, isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput, channel
    };
    return address;
}

OSStatus FakeDeviceGetPropertyInfo(AudioDeviceID device, UInt32 channel, Boolean isInput,
                                   AudioDevicePropertyID property, UInt32 *size, Boolean *writable)
{
    AudioObjectPropertyAddress address = DeviceAddress(channel, isInput, property);
    OSStatus status = FakeGetPropertyDataSize(device, &address, 0, NULL, size);
    if (status == noErr && writable) status = FakeIsPropertySettable(device, &address, writable);
    return status;
}

OSStatus FakeDeviceGetProperty(AudioDeviceID device, UInt32 channel, Boolean isInput,
                               AudioDevicePropertyID property, UInt32 *size, void *data)
{
    AudioObjectPropertyAddress address = DeviceAddress(channel, isInput, property);
    return FakeGetPropertyData(device, &address, 0, NULL, size, data);
}

OSStatus FakeDeviceSetProperty(AudioDeviceID device, const AudioTimeStamp *when, UInt32 channel, Boolean isInput,
                               AudioDevicePropertyID property, UInt32 size, const void *data)
{
    AudioObjectPropertyAddress address = DeviceAddress(channel, isInput, property);
    return FakeSetPropertyData(device, &address, 0, NULL, size, data);
}
