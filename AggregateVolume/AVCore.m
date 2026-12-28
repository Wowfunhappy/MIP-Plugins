// Built for garbage collection too (-fobjc-gc): it runs in garbage-collected apps.
// Objects shared with CoreAudio or with dispatch queues are kept alive with
// CFRetain, which roots them under the collector and retains them otherwise.
//
// These functions are called from any thread of any app, CoreAudio's
// notification threads among them, and listeners may call back into them. So
// no lock is held while CoreAudio is called, except the one that orders
// volume changes, and nothing waits for AVQueue().

#import <Foundation/Foundation.h>
#include <AudioToolbox/AudioServices.h>
#include <Block.h>
#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include "AVCore.h"

#ifndef AV_PREFS_DOMAIN
#define AV_PREFS_DOMAIN "Wowfunhappy.AggregateVolume"
#endif

#define AV_MAX_SUBDEVICES 32
#define AV_MAX_WATCHED 64

// How far a subdevice's volume may be from the one this plugin last read back
// from it before the difference counts as a change made elsewhere.
#define AV_APPLIED_TOLERANCE 1e-4

#pragma clang diagnostic ignored "-Wdeprecated-declarations"

// One of CoreAudio's sets of property functions: properties this plugin
// doesn't provide are passed on to them.
typedef struct {
    Boolean (*has)(AudioObjectID, const AudioObjectPropertyAddress *);
    OSStatus (*settable)(AudioObjectID, const AudioObjectPropertyAddress *, Boolean *);
    OSStatus (*size)(AudioObjectID, const AudioObjectPropertyAddress *, UInt32, const void *, UInt32 *);
    OSStatus (*get)(AudioObjectID, const AudioObjectPropertyAddress *, UInt32, const void *, UInt32 *, void *);
    OSStatus (*set)(AudioObjectID, const AudioObjectPropertyAddress *, UInt32, const void *, UInt32, const void *);
    OSStatus (*addListener)(AudioObjectID, const AudioObjectPropertyAddress *, AudioObjectPropertyListenerProc, void *);
    OSStatus (*removeListener)(AudioObjectID, const AudioObjectPropertyAddress *, AudioObjectPropertyListenerProc,
                               void *);
} AVAPI;

static const AVAPI kAVObjectAPI = {
    AudioObjectHasProperty, AudioObjectIsPropertySettable, AudioObjectGetPropertyDataSize,
    AudioObjectGetPropertyData, AudioObjectSetPropertyData,
    AudioObjectAddPropertyListener, AudioObjectRemovePropertyListener,
};

static const AVAPI kAVServiceAPI = {
    AudioHardwareServiceHasProperty, AudioHardwareServiceIsPropertySettable,
    AudioHardwareServiceGetPropertyDataSize, AudioHardwareServiceGetPropertyData,
    AudioHardwareServiceSetPropertyData,
    AudioHardwareServiceAddPropertyListener, AudioHardwareServiceRemovePropertyListener,
};

typedef enum { AVNone, AVVolume, AVDecibels, AVDecibelRange, AVScalarToDecibels, AVDecibelsToScalar, AVMute } AVKind;

static AVKind AVKindOfSelector(AudioObjectPropertySelector selector)
{
    switch (selector) {
    case kAVVirtualMasterVolume:
    case kAudioDevicePropertyVolumeScalar:
        return AVVolume;
    case kAudioDevicePropertyVolumeDecibels:
        return AVDecibels;
    case kAudioDevicePropertyVolumeRangeDecibels:
        return AVDecibelRange;
    case kAudioDevicePropertyVolumeScalarToDecibels:
        return AVScalarToDecibels;
    case kAudioDevicePropertyVolumeDecibelsToScalar:
        return AVDecibelsToScalar;
    case kAudioDevicePropertyMute:
        return AVMute;
    }
    return AVNone;
}

static const AudioObjectPropertyAddress kAVSubdevicesAddress = {
    kAudioAggregateDevicePropertyActiveSubDeviceList, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMaster
};

static AudioObjectPropertyAddress AVOutputAddress(AudioObjectPropertySelector selector)
{
    AudioObjectPropertyAddress address = {selector, kAudioDevicePropertyScopeOutput, kAudioObjectPropertyElementMaster};
    return address;
}

#pragma mark Devices

static BOOL AVIsAggregate(AudioObjectID device)
{
    AudioObjectPropertyAddress address = {kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal,
                                          kAudioObjectPropertyElementMaster};
    UInt32 transport = 0, size = sizeof transport;
    if (AudioObjectGetPropertyData(device, &address, 0, NULL, &size, &transport) != noErr || size != sizeof transport)
        return NO;
    return transport == kAudioDeviceTransportTypeAggregate || transport == kAudioDeviceTransportTypeAutoAggregate;
}

// The aggregate's active subdevices, at most AV_MAX_SUBDEVICES of them.
static UInt32 AVSubdevices(AudioObjectID aggregate, AudioObjectID subdevices[AV_MAX_SUBDEVICES])
{
    UInt32 size = 0;
    if (AudioObjectGetPropertyDataSize(aggregate, &kAVSubdevicesAddress, 0, NULL, &size) != noErr || size == 0)
        return 0;
    AudioObjectID *all = malloc(size);
    if (!all) return 0;
    UInt32 count = 0;
    if (AudioObjectGetPropertyData(aggregate, &kAVSubdevicesAddress, 0, NULL, &size, all) == noErr) {
        count = size / sizeof(AudioObjectID);
        if (count > AV_MAX_SUBDEVICES) count = AV_MAX_SUBDEVICES;
        memcpy(subdevices, all, count * sizeof(AudioObjectID));
    }
    free(all);
    return count;
}

static UInt32 AVOutputChannels(AudioObjectID device)
{
    AudioObjectPropertyAddress address = AVOutputAddress(kAudioDevicePropertyStreamConfiguration);
    UInt32 size = 0, channels = 0;
    if (AudioObjectGetPropertyDataSize(device, &address, 0, NULL, &size) != noErr ||
        size < offsetof(AudioBufferList, mBuffers)) return 0;
    AudioBufferList *list = malloc(size);
    if (!list) return 0;
    if (AudioObjectGetPropertyData(device, &address, 0, NULL, &size, list) == noErr &&
        size >= offsetof(AudioBufferList, mBuffers)) {
        UInt32 buffers = (size - offsetof(AudioBufferList, mBuffers)) / sizeof(AudioBuffer);
        if (list->mNumberBuffers < buffers) buffers = list->mNumberBuffers;
        for (UInt32 i = 0; i < buffers; i++) channels += list->mBuffers[i].mNumberChannels;
    }
    free(list);
    return channels;
}

static BOOL AVCanSet(AudioObjectID device, AudioObjectPropertySelector selector)
{
    AudioObjectPropertyAddress address = AVOutputAddress(selector);
    Boolean settable = false;
    return AudioObjectHasProperty(device, &address) &&
        AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable;
}

// The aggregate's active subdevices whose output `selector` can be set.
static UInt32 AVControllableSubdevices(AudioObjectID aggregate, AudioObjectPropertySelector selector,
                                       AudioObjectID subdevices[AV_MAX_SUBDEVICES])
{
    AudioObjectID all[AV_MAX_SUBDEVICES];
    UInt32 total = AVSubdevices(aggregate, all), count = 0;
    for (UInt32 i = 0; i < total; i++)
        if (AVCanSet(all[i], selector)) subdevices[count++] = all[i];
    return count;
}

static BOOL AVRead(AudioObjectID device, AudioObjectPropertySelector selector, void *value)
{
    AudioObjectPropertyAddress address = AVOutputAddress(selector);
    UInt32 size = 4;
    return AudioObjectGetPropertyData(device, &address, 0, NULL, &size, value) == noErr && size == 4;
}

static OSStatus AVWrite(AudioObjectID device, AudioObjectPropertySelector selector, const void *value)
{
    AudioObjectPropertyAddress address = AVOutputAddress(selector);
    return AudioObjectSetPropertyData(device, &address, 0, NULL, 4, value);
}

static CFStringRef AVCopyUID(AudioObjectID device)
{
    AudioObjectPropertyAddress address = {kAudioDevicePropertyDeviceUID, kAudioObjectPropertyScopeGlobal,
                                          kAudioObjectPropertyElementMaster};
    CFStringRef uid = NULL;
    UInt32 size = sizeof uid;
    if (AudioObjectGetPropertyData(device, &address, 0, NULL, &size, &uid) != noErr || size != sizeof uid || !uid)
        return NULL;
    if (CFGetTypeID(uid) != CFStringGetTypeID()) {
        CFRelease(uid);
        return NULL;
    }
    return uid;
}

// A volume control that converts to and from decibels: the loudest of the
// aggregate's subdevices that have a volume control, and its master element
// or else the first of its preferred stereo channels that converts.
typedef struct {
    AudioObjectID device;
    AudioObjectPropertyElement element;
} AVDecibelControl;

static BOOL AVHasOutput(AudioObjectID device, AudioObjectPropertySelector selector, AudioObjectPropertyElement element)
{
    AudioObjectPropertyAddress address = {selector, kAudioDevicePropertyScopeOutput, element};
    return AudioObjectHasProperty(device, &address);
}

static BOOL AVFindDecibelControl(AudioObjectID aggregate, AVDecibelControl *control)
{
    AudioObjectID subdevices[AV_MAX_SUBDEVICES];
    UInt32 count = AVControllableSubdevices(aggregate, kAVVirtualMasterVolume, subdevices);
    AudioObjectID lead = 0;
    Float32 loudest = -1;
    for (UInt32 i = 0; i < count; i++) {
        Float32 volume;
        if (AVRead(subdevices[i], kAVVirtualMasterVolume, &volume) && volume > loudest) {
            loudest = volume;
            lead = subdevices[i];
        }
    }
    if (!lead) return NO;

    AudioObjectPropertyElement elements[3] = {kAudioObjectPropertyElementMaster, 0, 0};
    UInt32 stereo[2], size = sizeof stereo, candidates = 1;
    AudioObjectPropertyAddress address = AVOutputAddress(kAudioDevicePropertyPreferredChannelsForStereo);
    if (AudioObjectGetPropertyData(lead, &address, 0, NULL, &size, stereo) == noErr && size == sizeof stereo) {
        elements[1] = stereo[0];
        elements[2] = stereo[1];
        candidates = 3;
    }
    for (UInt32 i = 0; i < candidates; i++) {
        if (!AVHasOutput(lead, kAudioDevicePropertyVolumeScalarToDecibels, elements[i]) ||
            !AVHasOutput(lead, kAudioDevicePropertyVolumeDecibelsToScalar, elements[i]) ||
            !AVHasOutput(lead, kAudioDevicePropertyVolumeRangeDecibels, elements[i])) continue;
        control->device = lead;
        control->element = elements[i];
        return YES;
    }
    return NO;
}

// Converts `value` in place, with kAudioDevicePropertyVolumeScalarToDecibels
// or kAudioDevicePropertyVolumeDecibelsToScalar.
static BOOL AVConvert(const AVDecibelControl *control, AudioObjectPropertySelector conversion, Float32 *value)
{
    AudioObjectPropertyAddress address = {conversion, kAudioDevicePropertyScopeOutput, control->element};
    UInt32 size = 4;
    return AudioObjectGetPropertyData(control->device, &address, 0, NULL, &size, value) == noErr && size == 4;
}

static BOOL AVDecibelRangeOf(const AVDecibelControl *control, AudioValueRange *range)
{
    AudioObjectPropertyAddress address = {kAudioDevicePropertyVolumeRangeDecibels, kAudioDevicePropertyScopeOutput,
                                          control->element};
    UInt32 size = sizeof *range;
    return AudioObjectGetPropertyData(control->device, &address, 0, NULL, &size, range) == noErr &&
        size == sizeof *range;
}

// Whether `address` is one this plugin provides on `object`, which it does
// when `api` doesn't.
static AVKind AVVirtualKind(const AVAPI *api, AudioObjectID object, const AudioObjectPropertyAddress *address)
{
    if (!address || address->mScope != kAudioDevicePropertyScopeOutput) return AVNone;
    AVKind kind = AVKindOfSelector(address->mSelector);
    if (kind == AVNone ||
        (address->mSelector == kAVVirtualMasterVolume && address->mElement != kAudioObjectPropertyElementMaster) ||
        api->has(object, address) || !AVIsAggregate(object)) return AVNone;
    if (address->mElement != kAudioObjectPropertyElementMaster && address->mElement > AVOutputChannels(object))
        return AVNone;
    AudioObjectID subdevices[AV_MAX_SUBDEVICES];
    if (kind == AVVolume) return AVControllableSubdevices(object, kAVVirtualMasterVolume, subdevices) ? kind : AVNone;
    if (kind == AVMute) return AVControllableSubdevices(object, kAudioDevicePropertyMute, subdevices) ? kind : AVNone;
    AVDecibelControl control;
    return AVFindDecibelControl(object, &control) ? kind : AVNone;
}

static UInt32 AVSizeOfKind(AVKind kind)
{
    return kind == AVDecibelRange ? sizeof(AudioValueRange) : 4;
}

static BOOL AVSettableKind(AVKind kind)
{
    return kind == AVVolume || kind == AVDecibels || kind == AVMute;
}

#pragma mark Mix

// The preferences hold, under each aggregate's UID, a dictionary with
//   Balance: subdevice UID -> its level relative to the loudest (0...1)
//   Applied: subdevice UID -> the volume read back after this plugin set it
static CFStringRef const kAVBalanceKey = CFSTR("Balance");
static CFStringRef const kAVAppliedKey = CFSTR("Applied");

static CFMutableDictionaryRef AVCopyMutableEntry(CFDictionaryRef record, CFStringRef key)
{
    CFDictionaryRef entry = record ? CFDictionaryGetValue(record, key) : NULL;
    if (entry && CFGetTypeID(entry) == CFDictionaryGetTypeID())
        return CFDictionaryCreateMutableCopy(kCFAllocatorDefault, 0, entry);
    return CFDictionaryCreateMutable(kCFAllocatorDefault, 0, &kCFTypeDictionaryKeyCallBacks,
                                     &kCFTypeDictionaryValueCallBacks);
}

static BOOL AVGetLevel(CFDictionaryRef dictionary, CFStringRef key, Float64 *value)
{
    CFNumberRef number = CFDictionaryGetValue(dictionary, key);
    return number && CFGetTypeID(number) == CFNumberGetTypeID() &&
        CFNumberGetValue(number, kCFNumberFloat64Type, value) && isfinite(*value);
}

static void AVSetLevel(CFMutableDictionaryRef dictionary, CFStringRef key, Float64 value)
{
    CFNumberRef number = CFNumberCreate(kCFAllocatorDefault, kCFNumberFloat64Type, &value);
    if (!number) return;
    CFDictionarySetValue(dictionary, key, number);
    CFRelease(number);
}

static CFDictionaryRef AVCopyRecord(CFStringRef aggregateUID)
{
    CFStringRef domain = CFSTR(AV_PREFS_DOMAIN);
    CFPreferencesAppSynchronize(domain);
    CFPropertyListRef record = CFPreferencesCopyAppValue(aggregateUID, domain);
    if (record && CFGetTypeID(record) != CFDictionaryGetTypeID()) {
        CFRelease(record);
        record = NULL;
    }
    return record;
}

static void AVStoreRecord(CFStringRef aggregateUID, CFDictionaryRef balance, CFDictionaryRef applied)
{
    const void *keys[] = {kAVBalanceKey, kAVAppliedKey};
    const void *values[] = {balance, applied};
    CFDictionaryRef record = CFDictionaryCreate(kCFAllocatorDefault, keys, values, 2,
                                                &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    if (!record) return;
    CFStringRef domain = CFSTR(AV_PREFS_DOMAIN);
    CFPreferencesSetAppValue(aggregateUID, record, domain);
    CFPreferencesAppSynchronize(domain);
    CFRelease(record);
}

static Float32 AVClamp(Float32 value)
{
    return value > 0 ? (value < 1 ? value : 1) : 0;  // NaN becomes 0
}

static Float32 AVReadVolume(AudioObjectID aggregate)
{
    AudioObjectID subdevices[AV_MAX_SUBDEVICES];
    UInt32 count = AVControllableSubdevices(aggregate, kAVVirtualMasterVolume, subdevices);
    Float32 loudest = 0;
    for (UInt32 i = 0; i < count; i++) {
        Float32 volume;
        if (AVRead(subdevices[i], kAVVirtualMasterVolume, &volume) && volume > loudest) loudest = volume;
    }
    return AVClamp(loudest);
}

static pthread_mutex_t gAVVolumeLock = PTHREAD_MUTEX_INITIALIZER;

static OSStatus AVWriteVolume(AudioObjectID aggregate, Float32 value)
{
    value = AVClamp(value);
    pthread_mutex_lock(&gAVVolumeLock);

    AudioObjectID devices[AV_MAX_SUBDEVICES];
    CFStringRef uids[AV_MAX_SUBDEVICES];
    Float32 volumes[AV_MAX_SUBDEVICES];
    UInt32 controllable = AVControllableSubdevices(aggregate, kAVVirtualMasterVolume, devices), count = 0;
    for (UInt32 i = 0; i < controllable; i++) {
        CFStringRef uid = AVCopyUID(devices[i]);
        if (!uid) continue;
        if (!AVRead(devices[i], kAVVirtualMasterVolume, &volumes[count])) {
            CFRelease(uid);
            continue;
        }
        devices[count] = devices[i];
        uids[count++] = uid;
    }
    if (!count) {
        pthread_mutex_unlock(&gAVVolumeLock);
        return kAudioHardwareUnknownPropertyError;
    }

    CFStringRef aggregateUID = AVCopyUID(aggregate);
    CFDictionaryRef record = aggregateUID ? AVCopyRecord(aggregateUID) : NULL;
    CFMutableDictionaryRef balance = AVCopyMutableEntry(record, kAVBalanceKey);
    CFMutableDictionaryRef applied = AVCopyMutableEntry(record, kAVAppliedKey);
    if (record) CFRelease(record);

    // When a subdevice isn't at the volume this plugin left it at, it was set
    // elsewhere: its present level, relative to the loudest, is the new mix.
    // Subdevices that aren't present keep theirs for when they come back.
    // When every subdevice is silent, the stored mix stays as it is.
    BOOL changedElsewhere = NO;
    Float32 loudest = 0;
    for (UInt32 i = 0; i < count; i++) {
        Float64 last;
        if (!AVGetLevel(applied, uids[i], &last) || fabs(last - volumes[i]) > AV_APPLIED_TOLERANCE)
            changedElsewhere = YES;
        if (volumes[i] > loudest) loudest = volumes[i];
    }
    if (changedElsewhere && loudest > 0)
        for (UInt32 i = 0; i < count; i++) AVSetLevel(balance, uids[i], AVClamp(volumes[i]) / loudest);

    // The loudest subdevice present takes the new volume; the others follow in
    // proportion. A subdevice with no stored level is a loudest one.
    Float64 levels[AV_MAX_SUBDEVICES], lead = 0;
    for (UInt32 i = 0; i < count; i++) {
        if (!AVGetLevel(balance, uids[i], &levels[i])) {
            levels[i] = 1;
            AVSetLevel(balance, uids[i], 1);
        }
        levels[i] = levels[i] > 0 ? (levels[i] < 1 ? levels[i] : 1) : 0;
        if (levels[i] > lead) lead = levels[i];
    }

    OSStatus result = kAudioHardwareUnspecifiedError;
    BOOL anySet = NO;
    for (UInt32 i = 0; i < count; i++) {
        Float32 target = AVClamp(lead > 0 ? (Float32)(value * levels[i] / lead) : value);
        OSStatus status = AVWrite(devices[i], kAVVirtualMasterVolume, &target);
        if (status == noErr) anySet = YES;
        else result = status;
        Float32 actual;
        if (AVRead(devices[i], kAVVirtualMasterVolume, &actual)) AVSetLevel(applied, uids[i], actual);
        else CFDictionaryRemoveValue(applied, uids[i]);
    }

    if (aggregateUID) {
        AVStoreRecord(aggregateUID, balance, applied);
        CFRelease(aggregateUID);
    }
    CFRelease(balance);
    CFRelease(applied);
    for (UInt32 i = 0; i < count; i++) CFRelease(uids[i]);
    pthread_mutex_unlock(&gAVVolumeLock);
    return anySet ? noErr : result;
}

// Muted when every subdevice with a mute control is muted.
static UInt32 AVReadMute(AudioObjectID aggregate)
{
    AudioObjectID subdevices[AV_MAX_SUBDEVICES];
    UInt32 count = AVControllableSubdevices(aggregate, kAudioDevicePropertyMute, subdevices), read = 0;
    for (UInt32 i = 0; i < count; i++) {
        UInt32 muted;
        if (!AVRead(subdevices[i], kAudioDevicePropertyMute, &muted)) continue;
        if (!muted) return 0;
        read++;
    }
    return read > 0;
}

static OSStatus AVWriteMute(AudioObjectID aggregate, UInt32 muted)
{
    muted = muted ? 1 : 0;
    AudioObjectID subdevices[AV_MAX_SUBDEVICES];
    UInt32 count = AVControllableSubdevices(aggregate, kAudioDevicePropertyMute, subdevices);
    OSStatus result = kAudioHardwareUnknownPropertyError;
    BOOL anySet = NO;
    for (UInt32 i = 0; i < count; i++) {
        OSStatus status = AVWrite(subdevices[i], kAudioDevicePropertyMute, &muted);
        if (status == noErr) anySet = YES;
        else result = status;
    }
    return anySet ? noErr : result;
}

#pragma mark Properties

// Gets a property AVVirtualKind() found the aggregate to have. Conversions
// read their input from outData.
static OSStatus AVGetVirtual(AudioObjectID aggregate, AVKind kind, UInt32 *ioDataSize, void *outData)
{
    UInt32 size = AVSizeOfKind(kind);
    if (!ioDataSize || !outData) return kAudioHardwareIllegalOperationError;
    if (*ioDataSize < size) return kAudioHardwareBadPropertySizeError;
    if (kind == AVVolume) {
        Float32 volume = AVReadVolume(aggregate);
        memcpy(outData, &volume, 4);
    }
    else if (kind == AVMute) {
        UInt32 muted = AVReadMute(aggregate);
        memcpy(outData, &muted, 4);
    }
    else {
        AVDecibelControl control;
        if (!AVFindDecibelControl(aggregate, &control)) return kAudioHardwareUnspecifiedError;
        if (kind == AVDecibelRange) {
            AudioValueRange range;
            if (!AVDecibelRangeOf(&control, &range)) return kAudioHardwareUnspecifiedError;
            memcpy(outData, &range, sizeof range);
        }
        else {
            Float32 value;
            if (kind == AVDecibels) value = AVReadVolume(aggregate);
            else memcpy(&value, outData, 4);
            AudioObjectPropertySelector conversion = kind == AVDecibelsToScalar ?
                kAudioDevicePropertyVolumeDecibelsToScalar : kAudioDevicePropertyVolumeScalarToDecibels;
            if (!AVConvert(&control, conversion, &value)) return kAudioHardwareUnspecifiedError;
            memcpy(outData, &value, 4);
        }
    }
    *ioDataSize = size;
    return noErr;
}

static OSStatus AVSetVirtual(AudioObjectID aggregate, AVKind kind, UInt32 dataSize, const void *data)
{
    if (!AVSettableKind(kind)) return kAudioHardwareIllegalOperationError;
    if (!data || dataSize < 4) return kAudioHardwareBadPropertySizeError;
    if (kind == AVMute) {
        UInt32 muted;
        memcpy(&muted, data, 4);
        return AVWriteMute(aggregate, muted);
    }
    Float32 value;
    memcpy(&value, data, 4);
    if (kind == AVDecibels) {
        AVDecibelControl control;
        if (!AVFindDecibelControl(aggregate, &control) ||
            !AVConvert(&control, kAudioDevicePropertyVolumeDecibelsToScalar, &value))
            return kAudioHardwareUnspecifiedError;
    }
    return AVWriteVolume(aggregate, value);
}

static Boolean AVHas(const AVAPI *api, AudioObjectID object, const AudioObjectPropertyAddress *address)
{
    return api->has(object, address) || AVVirtualKind(api, object, address) != AVNone;
}

static OSStatus AVSettable(const AVAPI *api, AudioObjectID object, const AudioObjectPropertyAddress *address,
                           Boolean *outIsSettable)
{
    AVKind kind = AVVirtualKind(api, object, address);
    if (kind == AVNone) return api->settable(object, address, outIsSettable);
    if (!outIsSettable) return kAudioHardwareIllegalOperationError;
    *outIsSettable = AVSettableKind(kind);
    return noErr;
}

static OSStatus AVSize(const AVAPI *api, AudioObjectID object, const AudioObjectPropertyAddress *address,
                       UInt32 qualifierSize, const void *qualifier, UInt32 *outDataSize)
{
    AVKind kind = AVVirtualKind(api, object, address);
    if (kind == AVNone) return api->size(object, address, qualifierSize, qualifier, outDataSize);
    if (!outDataSize) return kAudioHardwareIllegalOperationError;
    *outDataSize = AVSizeOfKind(kind);
    return noErr;
}

static OSStatus AVGet(const AVAPI *api, AudioObjectID object, const AudioObjectPropertyAddress *address,
                      UInt32 qualifierSize, const void *qualifier, UInt32 *ioDataSize, void *outData)
{
    AVKind kind = AVVirtualKind(api, object, address);
    if (kind == AVNone) return api->get(object, address, qualifierSize, qualifier, ioDataSize, outData);
    return AVGetVirtual(object, kind, ioDataSize, outData);
}

static OSStatus AVSet(const AVAPI *api, AudioObjectID object, const AudioObjectPropertyAddress *address,
                      UInt32 qualifierSize, const void *qualifier, UInt32 dataSize, const void *data)
{
    AVKind kind = AVVirtualKind(api, object, address);
    if (kind == AVNone) return api->set(object, address, qualifierSize, qualifier, dataSize, data);
    return AVSetVirtual(object, kind, dataSize, data);
}

#pragma mark Listeners

// A listener for one of an aggregate's provided properties. Its relay (a
// block, or AVRelayProc() with the listener as its data) is added to each of
// the aggregate's subdevices, for their volume or mute, and calls the
// listener with the address it was added for. A listener is never freed:
// once removed it is inactive, so that a relay CoreAudio is still calling
// finds it. Blocks are kept with CFRetain, which roots them under garbage
// collection as well. (Plain C rather than an Objective-C class, so that two
// builds of the plugin in one process can't share a class.)
typedef struct AVListener {
    struct AVListener *next;
    AudioObjectID aggregate;
    AudioObjectPropertyAddress address;     // as the listener was added
    AudioObjectPropertyAddress delivered;   // as the listener is told of a change
    AudioObjectPropertyAddress watched;     // on each subdevice
    dispatch_queue_t queue;                 // retained
    AudioObjectPropertyListenerBlock block; // copied and retained
    AudioObjectPropertyListenerBlock relay; // copied and retained
    const void *original;                   // the block as its owner passed it, to match its removal
    AudioObjectPropertyListenerProc proc;
    void *clientData;
    AudioObjectID subdevices[AV_MAX_SUBDEVICES];  // that the relay was added to
    UInt32 count;
    volatile int active;
} AVListener;

static pthread_mutex_t gAVListenersLock = PTHREAD_MUTEX_INITIALIZER;  // guards everything below
static AVListener *gAVListeners;  // active
static AVListener *gAVRetired;    // removed
static AudioObjectID gAVWatched[AV_MAX_WATCHED];  // aggregates whose subdevice list is observed
static UInt32 gAVWatchedCount;

dispatch_queue_t AVQueue(void)
{
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("Wowfunhappy.AggregateVolume", DISPATCH_QUEUE_SERIAL);
    });
    return queue;
}

static BOOL AVContains(const AudioObjectID *list, UInt32 count, AudioObjectID object)
{
    for (UInt32 i = 0; i < count; i++)
        if (list[i] == object) return YES;
    return NO;
}

static BOOL AVSameAddress(const AudioObjectPropertyAddress *a, const AudioObjectPropertyAddress *b)
{
    return a->mSelector == b->mSelector && a->mScope == b->mScope && a->mElement == b->mElement;
}

static void AVRelay(AVListener *listener)
{
    if (!listener->active) return;
    AudioObjectPropertyAddress address = listener->delivered;
    if (listener->block) listener->block(1, &address);
    else listener->proc(listener->aggregate, 1, &address, listener->clientData);
}

static OSStatus AVRelayProc(AudioObjectID object, UInt32 count, const AudioObjectPropertyAddress *addresses,
                            void *context)
{
    AVRelay(context);
    return noErr;
}

static OSStatus AVAddRelay(AVListener *listener, AudioObjectID subdevice)
{
    if (listener->block)
        return AudioObjectAddPropertyListenerBlock(subdevice, &listener->watched, listener->queue, listener->relay);
    return AudioObjectAddPropertyListener(subdevice, &listener->watched, AVRelayProc, listener);
}

static void AVRemoveRelay(AVListener *listener, AudioObjectID subdevice)
{
    if (listener->block)
        AudioObjectRemovePropertyListenerBlock(subdevice, &listener->watched, listener->queue, listener->relay);
    else
        AudioObjectRemovePropertyListener(subdevice, &listener->watched, AVRelayProc, listener);
}

static void AVDeliver(void *context)
{
    AVRelay(context);
}

// Calls the listener once, as CoreAudio would: on its queue, or for a function
// on another thread.
static void AVNotify(AVListener *listener)
{
    dispatch_queue_t queue = listener->queue ? listener->queue :
        dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0);
    dispatch_async_f(queue, listener, AVDeliver);
}

// Moves the listener's relay to the aggregate's present subdevices.
static void AVFollowSubdevices(AVListener *listener)
{
    AudioObjectID current[AV_MAX_SUBDEVICES], before[AV_MAX_SUBDEVICES], added[AV_MAX_SUBDEVICES];
    UInt32 count = AVSubdevices(listener->aggregate, current), beforeCount, addedCount = 0;

    pthread_mutex_lock(&gAVListenersLock);
    beforeCount = listener->count;
    memcpy(before, listener->subdevices, beforeCount * sizeof(AudioObjectID));
    pthread_mutex_unlock(&gAVListenersLock);

    for (UInt32 i = 0; i < count; i++)
        if (!AVContains(before, beforeCount, current[i]) && AVAddRelay(listener, current[i]) == noErr)
            added[addedCount++] = current[i];
    for (UInt32 i = 0; i < beforeCount; i++)
        if (!AVContains(current, count, before[i])) AVRemoveRelay(listener, before[i]);

    pthread_mutex_lock(&gAVListenersLock);
    int active = listener->active;
    if (active) {
        UInt32 kept = 0;
        for (UInt32 i = 0; i < count; i++)
            if (AVContains(before, beforeCount, current[i]) || AVContains(added, addedCount, current[i]))
                listener->subdevices[kept++] = current[i];
        listener->count = kept;
    }
    pthread_mutex_unlock(&gAVListenersLock);
    // Removed meanwhile: its removal didn't know of these.
    if (!active)
        for (UInt32 i = 0; i < addedCount; i++) AVRemoveRelay(listener, added[i]);
}

static void AVSubdevicesDidChange(void *context)
{
    AudioObjectID aggregate = (AudioObjectID)(uintptr_t)context;
    pthread_mutex_lock(&gAVListenersLock);
    size_t count = 0;
    for (AVListener *listener = gAVListeners; listener; listener = listener->next)
        if (listener->aggregate == aggregate) count++;
    AVListener **affected = count ? malloc(count * sizeof *affected) : NULL;
    count = 0;
    for (AVListener *listener = gAVListeners; listener && affected; listener = listener->next)
        if (listener->aggregate == aggregate) affected[count++] = listener;
    pthread_mutex_unlock(&gAVListenersLock);
    for (size_t i = 0; i < count; i++) {
        AVFollowSubdevices(affected[i]);
        AVNotify(affected[i]);
    }
    free(affected);
}

static OSStatus AVSubdevicesChanged(AudioObjectID object, UInt32 count,
                                    const AudioObjectPropertyAddress *addresses, void *context)
{
    dispatch_async_f(AVQueue(), (void *)(uintptr_t)object, AVSubdevicesDidChange);
    return noErr;
}

static void AVWatchSubdevices(AudioObjectID aggregate)
{
    pthread_mutex_lock(&gAVListenersLock);
    BOOL watch = !AVContains(gAVWatched, gAVWatchedCount, aggregate) && gAVWatchedCount < AV_MAX_WATCHED;
    if (watch) gAVWatched[gAVWatchedCount++] = aggregate;
    pthread_mutex_unlock(&gAVListenersLock);
    if (watch) AudioObjectAddPropertyListener(aggregate, &kAVSubdevicesAddress, AVSubdevicesChanged, NULL);
}

// Whether a listener for `address` on `object` is relayed from its subdevices.
static BOOL AVRelaysListener(const AVAPI *api, AudioObjectID object, const AudioObjectPropertyAddress *address)
{
    if (!address || (address->mScope != kAudioDevicePropertyScopeOutput &&
                     address->mScope != kAudioObjectPropertyScopeWildcard)) return NO;
    AVKind kind = AVKindOfSelector(address->mSelector);
    if (kind == AVNone || kind == AVScalarToDecibels || kind == AVDecibelsToScalar) return NO;
    AudioObjectPropertyAddress master = AVOutputAddress(address->mSelector);
    return !api->has(object, &master) && AVIsAggregate(object);
}

static void AVAddListener(AudioObjectID aggregate, const AudioObjectPropertyAddress *address,
                          dispatch_queue_t queue, AudioObjectPropertyListenerBlock block,
                          AudioObjectPropertyListenerProc proc, void *clientData)
{
    AVListener *listener = calloc(1, sizeof *listener);
    if (!listener) return;
    listener->aggregate = aggregate;
    listener->address = *address;
    listener->delivered.mSelector = address->mSelector;
    listener->delivered.mScope = kAudioDevicePropertyScopeOutput;
    listener->delivered.mElement = address->mElement == kAudioObjectPropertyElementWildcard ?
        kAudioObjectPropertyElementMaster : address->mElement;
    listener->watched.mSelector = AVKindOfSelector(address->mSelector) == AVMute ?
        kAudioDevicePropertyMute : kAVVirtualMasterVolume;
    listener->watched.mScope = kAudioDevicePropertyScopeOutput;
    listener->watched.mElement = kAudioObjectPropertyElementWildcard;
    listener->active = 1;
    if (block) {
        listener->queue = queue;
        if (queue) dispatch_retain(queue);
        listener->block = Block_copy(block);
        CFRetain(listener->block);
        listener->original = block;
        listener->relay = Block_copy(^(UInt32 count, const AudioObjectPropertyAddress *addresses) {
            AVRelay(listener);
        });
        CFRetain(listener->relay);
    }
    else {
        listener->proc = proc;
        listener->clientData = clientData;
    }
    pthread_mutex_lock(&gAVListenersLock);
    listener->next = gAVListeners;
    gAVListeners = listener;
    pthread_mutex_unlock(&gAVListenersLock);
    AVFollowSubdevices(listener);
    AVWatchSubdevices(aggregate);
}

// Removes the matching listener, if there is one.
static BOOL AVRemoveListener(AudioObjectID aggregate, const AudioObjectPropertyAddress *address,
                             dispatch_queue_t queue, const void *block,
                             AudioObjectPropertyListenerProc proc, void *clientData)
{
    AVListener *removed = NULL;
    AudioObjectID subdevices[AV_MAX_SUBDEVICES];
    UInt32 count = 0;
    pthread_mutex_lock(&gAVListenersLock);
    for (AVListener **link = &gAVListeners; *link; link = &(*link)->next) {
        AVListener *listener = *link;
        if (listener->aggregate != aggregate || !AVSameAddress(&listener->address, address)) continue;
        if (block ? (listener->original != block || listener->queue != queue)
                  : (listener->block || listener->proc != proc || listener->clientData != clientData)) continue;
        removed = listener;
        removed->active = 0;
        count = removed->count;
        memcpy(subdevices, removed->subdevices, count * sizeof(AudioObjectID));
        removed->count = 0;
        *link = removed->next;
        removed->next = gAVRetired;
        gAVRetired = removed;
        break;
    }
    pthread_mutex_unlock(&gAVListenersLock);
    for (UInt32 i = 0; i < count; i++) AVRemoveRelay(removed, subdevices[i]);
    return removed != NULL;
}

static OSStatus AVAddProcListener(const AVAPI *api, AudioObjectID object, const AudioObjectPropertyAddress *address,
                                  AudioObjectPropertyListenerProc listener, void *clientData)
{
    OSStatus result = api->addListener(object, address, listener, clientData);
    if (!listener || !AVRelaysListener(api, object, address)) return result;
    AVAddListener(object, address, NULL, NULL, listener, clientData);
    return noErr;
}

static OSStatus AVRemoveProcListener(const AVAPI *api, AudioObjectID object,
                                     const AudioObjectPropertyAddress *address,
                                     AudioObjectPropertyListenerProc listener, void *clientData)
{
    OSStatus result = api->removeListener(object, address, listener, clientData);
    if (!listener || !address || AVKindOfSelector(address->mSelector) == AVNone) return result;
    return AVRemoveListener(object, address, NULL, NULL, listener, clientData) ? noErr : result;
}

#pragma mark AudioObject

Boolean AVHasProperty(AudioObjectID object, const AudioObjectPropertyAddress *address)
{
    return AVHas(&kAVObjectAPI, object, address);
}

OSStatus AVIsPropertySettable(AudioObjectID object, const AudioObjectPropertyAddress *address,
                              Boolean *outIsSettable)
{
    return AVSettable(&kAVObjectAPI, object, address, outIsSettable);
}

OSStatus AVGetPropertyDataSize(AudioObjectID object, const AudioObjectPropertyAddress *address,
                               UInt32 qualifierSize, const void *qualifier, UInt32 *outDataSize)
{
    return AVSize(&kAVObjectAPI, object, address, qualifierSize, qualifier, outDataSize);
}

OSStatus AVGetPropertyData(AudioObjectID object, const AudioObjectPropertyAddress *address,
                           UInt32 qualifierSize, const void *qualifier,
                           UInt32 *ioDataSize, void *outData)
{
    return AVGet(&kAVObjectAPI, object, address, qualifierSize, qualifier, ioDataSize, outData);
}

OSStatus AVSetPropertyData(AudioObjectID object, const AudioObjectPropertyAddress *address,
                           UInt32 qualifierSize, const void *qualifier,
                           UInt32 dataSize, const void *data)
{
    return AVSet(&kAVObjectAPI, object, address, qualifierSize, qualifier, dataSize, data);
}

OSStatus AVAddPropertyListener(AudioObjectID object, const AudioObjectPropertyAddress *address,
                               AudioObjectPropertyListenerProc listener, void *clientData)
{
    return AVAddProcListener(&kAVObjectAPI, object, address, listener, clientData);
}

OSStatus AVRemovePropertyListener(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                  AudioObjectPropertyListenerProc listener, void *clientData)
{
    return AVRemoveProcListener(&kAVObjectAPI, object, address, listener, clientData);
}

OSStatus AVAddPropertyListenerBlock(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                    dispatch_queue_t queue, AudioObjectPropertyListenerBlock listener)
{
    OSStatus result = AudioObjectAddPropertyListenerBlock(object, address, queue, listener);
    if (!listener || !AVRelaysListener(&kAVObjectAPI, object, address)) return result;
    AVAddListener(object, address, queue, listener, NULL, NULL);
    return noErr;
}

OSStatus AVRemovePropertyListenerBlock(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                       dispatch_queue_t queue, AudioObjectPropertyListenerBlock listener)
{
    OSStatus result = AudioObjectRemovePropertyListenerBlock(object, address, queue, listener);
    if (!listener || !address || AVKindOfSelector(address->mSelector) == AVNone) return result;
    return AVRemoveListener(object, address, queue, listener, NULL, NULL) ? noErr : result;
}

#pragma mark AudioHardwareService

Boolean AVServiceHasProperty(AudioObjectID object, const AudioObjectPropertyAddress *address)
{
    return AVHas(&kAVServiceAPI, object, address);
}

OSStatus AVServiceIsPropertySettable(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                     Boolean *outIsSettable)
{
    return AVSettable(&kAVServiceAPI, object, address, outIsSettable);
}

OSStatus AVServiceGetPropertyDataSize(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                      UInt32 qualifierSize, const void *qualifier, UInt32 *outDataSize)
{
    return AVSize(&kAVServiceAPI, object, address, qualifierSize, qualifier, outDataSize);
}

OSStatus AVServiceGetPropertyData(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                  UInt32 qualifierSize, const void *qualifier,
                                  UInt32 *ioDataSize, void *outData)
{
    return AVGet(&kAVServiceAPI, object, address, qualifierSize, qualifier, ioDataSize, outData);
}

OSStatus AVServiceSetPropertyData(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                  UInt32 qualifierSize, const void *qualifier,
                                  UInt32 dataSize, const void *data)
{
    return AVSet(&kAVServiceAPI, object, address, qualifierSize, qualifier, dataSize, data);
}

OSStatus AVServiceAddPropertyListener(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                      AudioObjectPropertyListenerProc listener, void *clientData)
{
    return AVAddProcListener(&kAVServiceAPI, object, address, listener, clientData);
}

OSStatus AVServiceRemovePropertyListener(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                         AudioObjectPropertyListenerProc listener, void *clientData)
{
    return AVRemoveProcListener(&kAVServiceAPI, object, address, listener, clientData);
}

#pragma mark AudioDevice

static AudioObjectPropertyAddress AVDeviceAddress(UInt32 channel, Boolean isInput, AudioDevicePropertyID property)
{
    AudioObjectPropertyAddress address = {
        property, isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput, channel
    };
    return address;
}

OSStatus AVDeviceGetPropertyInfo(AudioDeviceID device, UInt32 channel, Boolean isInput,
                                 AudioDevicePropertyID property, UInt32 *outSize, Boolean *outWritable)
{
    AudioObjectPropertyAddress address = AVDeviceAddress(channel, isInput, property);
    AVKind kind = AVVirtualKind(&kAVObjectAPI, device, &address);
    if (kind == AVNone) return AudioDeviceGetPropertyInfo(device, channel, isInput, property, outSize, outWritable);
    if (outSize) *outSize = AVSizeOfKind(kind);
    if (outWritable) *outWritable = AVSettableKind(kind);
    return noErr;
}

OSStatus AVDeviceGetProperty(AudioDeviceID device, UInt32 channel, Boolean isInput,
                             AudioDevicePropertyID property, UInt32 *ioPropertyDataSize, void *outPropertyData)
{
    AudioObjectPropertyAddress address = AVDeviceAddress(channel, isInput, property);
    AVKind kind = AVVirtualKind(&kAVObjectAPI, device, &address);
    if (kind == AVNone)
        return AudioDeviceGetProperty(device, channel, isInput, property, ioPropertyDataSize, outPropertyData);
    return AVGetVirtual(device, kind, ioPropertyDataSize, outPropertyData);
}

OSStatus AVDeviceSetProperty(AudioDeviceID device, const AudioTimeStamp *when, UInt32 channel, Boolean isInput,
                             AudioDevicePropertyID property, UInt32 propertyDataSize, const void *propertyData)
{
    AudioObjectPropertyAddress address = AVDeviceAddress(channel, isInput, property);
    AVKind kind = AVVirtualKind(&kAVObjectAPI, device, &address);
    if (kind == AVNone)
        return AudioDeviceSetProperty(device, when, channel, isInput, property, propertyDataSize, propertyData);
    return AVSetVirtual(device, kind, propertyDataSize, propertyData);
}
