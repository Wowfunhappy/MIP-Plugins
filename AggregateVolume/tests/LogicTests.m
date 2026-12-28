// Tests AVCore against FakeHAL: which properties it provides, in which forms
// and through which functions, how it spreads a volume over the subdevices
// and keeps their mix, mute, and how listeners hear of changes. Built and run
// with and without garbage collection.

#import <Foundation/Foundation.h>
#include <math.h>
#include <unistd.h>
#include "FakeHAL.h"
#include "../AVCore.h"

static int gFailures;

#define CHECK(condition, ...) do { \
    if (!(condition)) { gFailures++; printf("FAIL %s:%d: ", __FILE__, __LINE__); printf(__VA_ARGS__); printf("\n"); } \
} while (0)

enum { kA = 10, kB = 11, kC = 12, kE = 13, kNotSettable = 14, kAggregate = 20, kSilentAggregate = 21,
       kNativeAggregate = 22, kUnsettableAggregate = 23, kPlain = 30 };

static const Float32 kStep = 1.0f / 64;

static Float32 Q(Float32 value) { return roundf(value / kStep) * kStep; }

static AudioObjectPropertyAddress Output(AudioObjectPropertySelector selector)
{
    AudioObjectPropertyAddress address = {selector, kAudioDevicePropertyScopeOutput, kAudioObjectPropertyElementMaster};
    return address;
}

static Float32 Volume(AudioObjectID device)
{
    FakeLock();
    Float32 volume = FakeDeviceGet(device)->volume;
    FakeUnlock();
    return volume;
}

static void SetVolumeElsewhere(AudioObjectID device, Float32 volume)
{
    FakeLock();
    FakeDeviceGet(device)->volume = volume;
    FakeUnlock();
}

static void SetSubdevices(AudioObjectID aggregate, const AudioObjectID *subdevices, UInt32 count)
{
    FakeLock();
    FakeDevice *device = FakeDeviceGet(aggregate);
    memcpy(device->subdevices, subdevices, count * sizeof *subdevices);
    device->subdeviceCount = count;
    FakeUnlock();
}

static Float32 GetAggregateVolume(AudioObjectID aggregate)
{
    AudioObjectPropertyAddress address = Output('vmvc');
    Float32 volume = -1;
    UInt32 size = 4;
    OSStatus status = AVGetPropertyData(aggregate, &address, 0, NULL, &size, &volume);
    CHECK(status == noErr && size == 4, "get volume: status %d size %u", (int)status, (unsigned)size);
    return volume;
}

static void SetAggregateVolume(AudioObjectID aggregate, Float32 volume)
{
    AudioObjectPropertyAddress address = Output('vmvc');
    OSStatus status = AVSetPropertyData(aggregate, &address, 0, NULL, 4, &volume);
    CHECK(status == noErr, "set volume %g: status %d", volume, (int)status);
}

static void ClearPreferences(void)
{
    CFStringRef domain = CFSTR(AV_PREFS_DOMAIN);
    CFArrayRef keys = CFPreferencesCopyKeyList(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (keys) {
        CFPreferencesSetMultiple(NULL, keys, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        CFRelease(keys);
    }
    CFPreferencesAppSynchronize(domain);
}

static void SetUpDevices(void)
{
    FakeReset();
    FakeDevice *a = FakeDeviceCreate(kA, "A", kAudioDeviceTransportTypeUSB);
    a->hasVolume = a->volumeSettable = a->hasMute = true;
    a->volume = 0.8f;
    a->step = kStep;
    a->decibelElement = 1;  // like many USB devices: a volume control on each channel
    a->stereo[0] = 1;
    a->stereo[1] = 2;
    a->outputChannels = 2;
    FakeDevice *b = FakeDeviceCreate(kB, "B", kAudioDeviceTransportTypeUSB);
    b->hasVolume = b->volumeSettable = b->hasMute = true;
    b->volume = 0.4f;
    b->step = kStep;
    b->decibelElement = kAudioObjectPropertyElementMaster;
    b->outputChannels = 2;
    FakeDeviceCreate(kC, "C", kAudioDeviceTransportTypeHDMI);  // no volume, no mute
    FakeDevice *e = FakeDeviceCreate(kE, "E", kAudioDeviceTransportTypeUSB);
    e->hasVolume = e->volumeSettable = true;
    e->volume = 0.3f;
    e->step = kStep;
    FakeDevice *fixed = FakeDeviceCreate(kNotSettable, "F", kAudioDeviceTransportTypeUSB);
    fixed->hasVolume = true;
    fixed->volume = 0.5f;

    FakeDevice *aggregate = FakeDeviceCreate(kAggregate, "AGG", kAudioDeviceTransportTypeAggregate);
    AudioObjectID subdevices[] = {kA, kB, kC};
    memcpy(aggregate->subdevices, subdevices, sizeof subdevices);
    aggregate->subdeviceCount = 3;
    aggregate->outputChannels = 6;
    FakeDevice *silent = FakeDeviceCreate(kSilentAggregate, "SILENT", kAudioDeviceTransportTypeAggregate);
    silent->subdevices[0] = kC;
    silent->subdeviceCount = 1;
    FakeDevice *native = FakeDeviceCreate(kNativeAggregate, "NATIVE", kAudioDeviceTransportTypeAggregate);
    native->hasVolume = native->volumeSettable = true;
    native->volume = 0.3f;
    native->subdevices[0] = kA;
    native->subdeviceCount = 1;
    FakeDevice *unsettable = FakeDeviceCreate(kUnsettableAggregate, "UNSETTABLE", kAudioDeviceTransportTypeAggregate);
    unsettable->subdevices[0] = kNotSettable;
    unsettable->subdeviceCount = 1;
    FakeDevice *plain = FakeDeviceCreate(kPlain, "PLAIN", kAudioDeviceTransportTypeBuiltIn);
    plain->hasVolume = plain->volumeSettable = plain->hasMute = true;
    plain->volume = 0.25f;
}

static void TestProperties(void)
{
    AudioObjectPropertyAddress volume = Output('vmvc'), mute = Output(kAudioDevicePropertyMute);
    CHECK(AVHasProperty(kAggregate, &volume), "aggregate has volume");
    CHECK(AVHasProperty(kAggregate, &mute), "aggregate has mute");
    Boolean settable = false;
    CHECK(AVIsPropertySettable(kAggregate, &volume, &settable) == noErr && settable, "volume settable");
    UInt32 size = 0;
    CHECK(AVGetPropertyDataSize(kAggregate, &volume, 0, NULL, &size) == noErr && size == 4, "volume size %u", (unsigned)size);
    CHECK(GetAggregateVolume(kAggregate) == 0.8f, "aggregate volume is the loudest subdevice's");

    UInt32 muted = 7;
    size = 4;
    CHECK(AVGetPropertyData(kAggregate, &mute, 0, NULL, &size, &muted) == noErr && muted == 0, "unmuted");

    Float32 value;
    size = 2;
    CHECK(AVGetPropertyData(kAggregate, &volume, 0, NULL, &size, &value) == kAudioHardwareBadPropertySizeError,
          "short buffer refused");
    CHECK(AVSetPropertyData(kAggregate, &volume, 0, NULL, 2, &value) == kAudioHardwareBadPropertySizeError,
          "short data refused");

    AudioObjectPropertyAddress input = {'vmvc', kAudioDevicePropertyScopeInput, kAudioObjectPropertyElementMaster};
    AudioObjectPropertyAddress channelVirtual = {'vmvc', kAudioDevicePropertyScopeOutput, 1};
    CHECK(!AVHasProperty(kAggregate, &input), "no input volume");
    CHECK(!AVHasProperty(kAggregate, &channelVirtual), "the virtual master volume is on the master element only");
    AudioObjectPropertyAddress transport = {kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal, 0};
    CHECK(AVHasProperty(kAggregate, &transport), "other properties pass through");

    CHECK(!AVHasProperty(kSilentAggregate, &volume), "no volume without a subdevice volume control");
    CHECK(!AVHasProperty(kSilentAggregate, &mute), "no mute without a subdevice mute control");
    CHECK(!AVHasProperty(kUnsettableAggregate, &volume), "no volume when no subdevice volume can be set");

    // Every form of the volume, on the master element and each of the
    // aggregate's 6 output channels, is the one volume.
    for (UInt32 element = 0; element <= 7; element++) {
        BOOL present = element <= 6;
        AudioObjectPropertySelector selectors[] = {kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyVolumeDecibels,
                                                   kAudioDevicePropertyVolumeRangeDecibels,
                                                   kAudioDevicePropertyVolumeScalarToDecibels,
                                                   kAudioDevicePropertyVolumeDecibelsToScalar, kAudioDevicePropertyMute};
        for (unsigned s = 0; s < sizeof selectors / sizeof *selectors; s++) {
            AudioObjectPropertyAddress address = {selectors[s], kAudioDevicePropertyScopeOutput, element};
            CHECK(AVHasProperty(kAggregate, &address) == present, "'%.4s' element %u %s", (const char *)
                  &(UInt32){CFSwapInt32HostToBig(selectors[s])}, (unsigned)element, present ? "missing" : "present");
        }
        if (!present) continue;
        AudioObjectPropertyAddress scalar = {kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput, element};
        AudioObjectPropertyAddress decibels = {kAudioDevicePropertyVolumeDecibels, kAudioDevicePropertyScopeOutput,
                                               element};
        AudioObjectPropertyAddress range = {kAudioDevicePropertyVolumeRangeDecibels, kAudioDevicePropertyScopeOutput,
                                            element};
        AudioObjectPropertyAddress toDecibels = {kAudioDevicePropertyVolumeScalarToDecibels,
                                                 kAudioDevicePropertyScopeOutput, element};
        AudioObjectPropertyAddress toScalar = {kAudioDevicePropertyVolumeDecibelsToScalar,
                                               kAudioDevicePropertyScopeOutput, element};
        AudioObjectPropertyAddress channelMute = {kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput, element};
        Boolean canSet = false;
        value = -1;
        size = 4;
        CHECK(AVGetPropertyData(kAggregate, &scalar, 0, NULL, &size, &value) == noErr && value == 0.8f,
              "VolumeScalar %u: %g", (unsigned)element, value);
        CHECK(AVIsPropertySettable(kAggregate, &scalar, &canSet) == noErr && canSet, "VolumeScalar settable");
        // Decibels by the loudest subdevice's own scale: A's, -60 to 0 dB.
        size = 4;
        CHECK(AVGetPropertyData(kAggregate, &decibels, 0, NULL, &size, &value) == noErr && fabsf(value + 12) < 1e-4,
              "VolumeDecibels %u: %g", (unsigned)element, value);
        CHECK(AVIsPropertySettable(kAggregate, &decibels, &canSet) == noErr && canSet, "VolumeDecibels settable");
        AudioValueRange decibelRange = {0, 0};
        size = sizeof decibelRange;
        CHECK(AVGetPropertyDataSize(kAggregate, &range, 0, NULL, &size) == noErr && size == sizeof decibelRange &&
              AVGetPropertyData(kAggregate, &range, 0, NULL, &size, &decibelRange) == noErr &&
              decibelRange.mMinimum == -60 && decibelRange.mMaximum == 0, "VolumeRangeDecibels");
        CHECK(AVIsPropertySettable(kAggregate, &range, &canSet) == noErr && !canSet, "range not settable");
        value = 0.5f;
        size = 4;
        CHECK(AVGetPropertyData(kAggregate, &toDecibels, 0, NULL, &size, &value) == noErr && value == -30,
              "ScalarToDecibels: %g", value);
        size = 4;
        CHECK(AVGetPropertyData(kAggregate, &toScalar, 0, NULL, &size, &value) == noErr && value == 0.5f,
              "DecibelsToScalar: %g", value);
        muted = 7;
        size = 4;
        CHECK(AVGetPropertyData(kAggregate, &channelMute, 0, NULL, &size, &muted) == noErr && muted == 0,
              "Mute %u", (unsigned)element);
    }

    // The same through AudioHardwareService and the AudioDevice functions.
    CHECK(AVServiceHasProperty(kAggregate, &volume), "AudioHardwareService: has the virtual master volume");
    value = -1;
    size = 4;
    CHECK(AVServiceGetPropertyData(kAggregate, &volume, 0, NULL, &size, &value) == noErr && value == 0.8f,
          "AudioHardwareService: %g", value);
    Boolean writable = false;
    size = 0;
    CHECK(AVDeviceGetPropertyInfo(kAggregate, 2, false, kAudioDevicePropertyVolumeScalar, &size, &writable) == noErr &&
          size == 4 && writable, "AudioDeviceGetPropertyInfo");
    value = -1;
    size = 4;
    CHECK(AVDeviceGetProperty(kAggregate, 0, false, kAudioDevicePropertyVolumeScalar, &size, &value) == noErr &&
          value == 0.8f, "AudioDeviceGetProperty: %g", value);
    CHECK(AVDeviceGetProperty(kAggregate, 0, true, kAudioDevicePropertyVolumeScalar, &size, &value) != noErr,
          "AudioDeviceGetProperty: no input volume");

    AudioObjectPropertyAddress scalar = Output(kAudioDevicePropertyVolumeScalar);
    CHECK(!AVHasProperty(kSilentAggregate, &scalar), "no VolumeScalar without a subdevice volume control");
    CHECK(!AVHasProperty(kPlain, &scalar), "a plain device's VolumeScalar is its own");

    // A device's own volume, aggregate or not, is left alone.
    CHECK(GetAggregateVolume(kPlain) == 0.25f, "plain device's volume");
    SetAggregateVolume(kPlain, 0.5f);
    CHECK(Volume(kPlain) == 0.5f, "plain device set directly");
    CHECK(GetAggregateVolume(kNativeAggregate) == 0.3f, "native aggregate volume");
    SetAggregateVolume(kNativeAggregate, 0.1f);
    CHECK(Volume(kNativeAggregate) == 0.1f && Volume(kA) == 0.8f, "native aggregate set directly");
}

static void TestMix(void)
{
    // The mix is learned from the subdevices: B at half of A.
    SetAggregateVolume(kAggregate, 0.4f);
    CHECK(Volume(kA) == Q(0.4f) && Volume(kB) == Q(0.2f), "0.4: A %g B %g", Volume(kA), Volume(kB));
    CHECK(GetAggregateVolume(kAggregate) == Q(0.4f), "reads back");

    // Down to silence and back, the way the volume keys go, again and again:
    // the mix neither drifts nor is lost at zero.
    for (int cycle = 0; cycle < 40; cycle++) {
        for (int step = 0; step < 20; step++) {
            Float32 level = GetAggregateVolume(kAggregate) - 1.0f / 16;
            SetAggregateVolume(kAggregate, level < 0 ? 0 : level);
        }
        CHECK(Volume(kA) == 0 && Volume(kB) == 0, "silent: A %g B %g", Volume(kA), Volume(kB));
        for (int step = 0; step < 12; step++) SetAggregateVolume(kAggregate, GetAggregateVolume(kAggregate) + 1.0f / 16);
    }
    SetAggregateVolume(kAggregate, 0.8f);
    CHECK(Volume(kA) == Q(0.8f) && Volume(kB) == Q(0.4f), "after cycles: A %g B %g", Volume(kA), Volume(kB));
    SetAggregateVolume(kAggregate, 0);
    SetAggregateVolume(kAggregate, 0.6f);
    CHECK(Volume(kA) == Q(0.6f) && Volume(kB) == Q(0.3f), "from zero: A %g B %g", Volume(kA), Volume(kB));
    SetVolumeElsewhere(kA, 0);
    SetVolumeElsewhere(kB, 0);
    SetAggregateVolume(kAggregate, 0.6f);
    CHECK(Volume(kA) == Q(0.6f) && Volume(kB) == Q(0.3f), "from zero set elsewhere: A %g B %g", Volume(kA), Volume(kB));

    // B raised elsewhere, as in Audio MIDI Setup: the next change keeps the new mix.
    SetAggregateVolume(kAggregate, 0.8f);
    Float32 a = Volume(kA);
    SetVolumeElsewhere(kB, 0.6f);
    CHECK(GetAggregateVolume(kAggregate) == a, "reads the loudest");
    SetAggregateVolume(kAggregate, 0.5f);
    CHECK(Volume(kA) == Q(0.5f) && Volume(kB) == Q(0.5f * 0.6f / a), "new mix: A %g B %g", Volume(kA), Volume(kB));

    // B made the loudest elsewhere: it takes the aggregate's volume.
    SetVolumeElsewhere(kB, 0.75f);
    SetVolumeElsewhere(kA, 0.25f);
    SetAggregateVolume(kAggregate, 0.5f);
    CHECK(Volume(kB) == Q(0.5f) && Volume(kA) == Q(0.5f * 0.25f / 0.75f), "B leads: A %g B %g", Volume(kA), Volume(kB));
    SetVolumeElsewhere(kA, 0.8f);
    SetVolumeElsewhere(kB, 0.4f);
    SetAggregateVolume(kAggregate, 0.5f);
    CHECK(Volume(kA) == Q(0.5f) && Volume(kB) == Q(0.25f), "A leads again: A %g B %g", Volume(kA), Volume(kB));

    // A unplugged: B, the loudest left, takes the volume. A comes back with
    // the volume it left with, and the mix is as before.
    AudioObjectID withoutA[] = {kB, kC};
    SetSubdevices(kAggregate, withoutA, 2);
    SetAggregateVolume(kAggregate, 0.6f);
    CHECK(Volume(kB) == Q(0.6f), "B alone: %g", Volume(kB));
    CHECK(GetAggregateVolume(kAggregate) == Q(0.6f), "B alone reads back");
    AudioObjectID all[] = {kA, kB, kC};
    SetSubdevices(kAggregate, all, 3);
    SetAggregateVolume(kAggregate, 0.5f);
    CHECK(Volume(kA) == Q(0.5f) && Volume(kB) == Q(0.25f), "A back: A %g B %g", Volume(kA), Volume(kB));

    // A new subdevice brings its present volume into the mix.
    AudioObjectID withE[] = {kA, kB, kC, kE};
    SetSubdevices(kAggregate, withE, 4);
    SetAggregateVolume(kAggregate, 0.4f);
    CHECK(Volume(kA) == Q(0.4f) && Volume(kB) == Q(0.2f) && Volume(kE) == Q(0.4f * 0.3f / 0.5f),
          "E joins: A %g B %g E %g", Volume(kA), Volume(kB), Volume(kE));
    SetSubdevices(kAggregate, all, 3);

    // Out-of-range volumes are clamped.
    SetAggregateVolume(kAggregate, 7);
    CHECK(Volume(kA) == 1 && Volume(kB) == 0.5f, "clamped high: A %g B %g", Volume(kA), Volume(kB));
    SetAggregateVolume(kAggregate, NAN);
    CHECK(Volume(kA) == 0 && Volume(kB) == 0, "NaN is silence");
    SetAggregateVolume(kAggregate, 0.5f);
    CHECK(Volume(kA) == 0.5f && Volume(kB) == 0.25f, "after NaN: A %g B %g", Volume(kA), Volume(kB));

    // Set as AppleScript does, through the master element's VolumeScalar.
    AudioObjectPropertyAddress scalar = Output(kAudioDevicePropertyVolumeScalar);
    Float32 volume = 0.6f;
    CHECK(AVSetPropertyData(kAggregate, &scalar, 0, NULL, 4, &volume) == noErr, "set VolumeScalar");
    CHECK(Volume(kA) == Q(0.6f) && Volume(kB) == Q(0.3f), "VolumeScalar keeps the mix: A %g B %g",
          Volume(kA), Volume(kB));

    // In decibels, on the loudest subdevice's scale (A's: -30 dB is 0.5).
    AudioObjectPropertyAddress decibels = Output(kAudioDevicePropertyVolumeDecibels);
    volume = -30;
    CHECK(AVSetPropertyData(kAggregate, &decibels, 0, NULL, 4, &volume) == noErr, "set VolumeDecibels");
    CHECK(Volume(kA) == Q(0.5f) && Volume(kB) == Q(0.25f), "VolumeDecibels keeps the mix: A %g B %g",
          Volume(kA), Volume(kB));

    // Through one channel, as code that sets each preferred stereo channel does.
    AudioObjectPropertyAddress right = {kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput, 2};
    volume = 0.4f;
    CHECK(AVSetPropertyData(kAggregate, &right, 0, NULL, 4, &volume) == noErr, "set channel 2");
    CHECK(Volume(kA) == Q(0.4f) && Volume(kB) == Q(0.2f), "a channel keeps the mix: A %g B %g",
          Volume(kA), Volume(kB));

    AudioObjectPropertyAddress virtualMaster = Output('vmvc');
    volume = 0.6f;
    CHECK(AVServiceSetPropertyData(kAggregate, &virtualMaster, 0, NULL, 4, &volume) == noErr,
          "set through AudioHardwareService");
    CHECK(Volume(kA) == Q(0.6f) && Volume(kB) == Q(0.3f), "AudioHardwareService keeps the mix: A %g B %g",
          Volume(kA), Volume(kB));
    volume = 0.5f;
    CHECK(AVDeviceSetProperty(kAggregate, NULL, 1, false, kAudioDevicePropertyVolumeScalar, 4, &volume) == noErr,
          "set through AudioDeviceSetProperty");
    CHECK(Volume(kA) == Q(0.5f) && Volume(kB) == Q(0.25f), "AudioDeviceSetProperty keeps the mix: A %g B %g",
          Volume(kA), Volume(kB));

    // Ranges and conversions can't be set.
    AudioObjectPropertyAddress range = Output(kAudioDevicePropertyVolumeRangeDecibels);
    CHECK(AVSetPropertyData(kAggregate, &range, 0, NULL, 4, &volume) == kAudioHardwareIllegalOperationError,
          "range refused");
}

static void TestMute(void)
{
    AudioObjectPropertyAddress mute = Output(kAudioDevicePropertyMute);
    UInt32 on = 1, off = 0, muted = 0, size = 4;
    CHECK(AVSetPropertyData(kAggregate, &mute, 0, NULL, 4, &on) == noErr, "mute");
    CHECK(FakeDeviceGet(kA)->mute && FakeDeviceGet(kB)->mute, "subdevices muted");
    CHECK(AVGetPropertyData(kAggregate, &mute, 0, NULL, &size, &muted) == noErr && muted == 1, "reads muted");
    FakeDeviceGet(kA)->mute = 0;
    size = 4;
    CHECK(AVGetPropertyData(kAggregate, &mute, 0, NULL, &size, &muted) == noErr && muted == 0,
          "not muted while a subdevice plays");
    CHECK(AVSetPropertyData(kAggregate, &mute, 0, NULL, 4, &off) == noErr, "unmute");
    CHECK(!FakeDeviceGet(kA)->mute && !FakeDeviceGet(kB)->mute, "subdevices unmuted");
}

static void TestConcurrency(void)
{
    dispatch_apply(8, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^(size_t worker) {
        for (int i = 0; i < 200; i++) {
            Float32 volume = (Float32)((worker * 37 + i * 11) % 65) / 64;
            AudioObjectPropertyAddress address = {'vmvc', kAudioDevicePropertyScopeOutput, 0};
            AVSetPropertyData(kAggregate, &address, 0, NULL, 4, &volume);
            UInt32 size = 4;
            AVGetPropertyData(kAggregate, &address, 0, NULL, &size, &volume);
        }
    });
    SetAggregateVolume(kAggregate, 0.75f);
    CHECK(Volume(kA) == Q(0.75f) && Volume(kB) == Q(0.375f), "mix after concurrent use: A %g B %g",
          Volume(kA), Volume(kB));
}

static __strong AudioObjectPropertyListenerBlock gClientBlock;  // a client keeps its listener block
static volatile int gBlockCalls, gProcCalls;
static AudioObjectPropertyAddress gBlockAddress, gProcAddress;
static AudioObjectID gProcObject;

static OSStatus ClientProc(AudioObjectID object, UInt32 count, const AudioObjectPropertyAddress *addresses,
                           void *context)
{
    gProcObject = object;
    gProcAddress = addresses[0];
    __sync_fetch_and_add(&gProcCalls, 1);
    return noErr;
}

// Waits for what AVQueue() delivers, on the client's queue and the others.
static void Settle(dispatch_queue_t queue)
{
    dispatch_sync(AVQueue(), ^{});
    usleep(50000);
    dispatch_sync(queue, ^{});
}

static BOOL Is(AudioObjectPropertyAddress address, AudioObjectPropertySelector selector, UInt32 element)
{
    return address.mSelector == selector && address.mScope == kAudioDevicePropertyScopeOutput &&
        address.mElement == element;
}

static void TestListeners(void)
{
    dispatch_queue_t queue = dispatch_queue_create("client", DISPATCH_QUEUE_SERIAL);
    gClientBlock = [^(UInt32 count, const AudioObjectPropertyAddress *addresses) {
        gBlockCalls++;
        gBlockAddress = addresses[0];
    } copy];
    unsigned before = FakeAllListenerCount();

    // A block for the VolumeScalar of any element, a function for channel 1's
    // mute, and an AudioHardwareService function for the virtual master volume.
    AudioObjectPropertyAddress scalar = {kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput,
                                         kAudioObjectPropertyElementWildcard};
    AudioObjectPropertyAddress mute = {kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput, 1};
    AudioObjectPropertyAddress virtualMaster = Output('vmvc');
    CHECK(AVAddPropertyListenerBlock(kAggregate, &scalar, queue, gClientBlock) == noErr, "add a block");
    CHECK(AVAddPropertyListener(kAggregate, &mute, ClientProc, (void *)1) == noErr, "add a function");
    CHECK(AVServiceAddPropertyListener(kAggregate, &virtualMaster, ClientProc, (void *)2) == noErr,
          "add an AudioHardwareService function");
    CHECK(FakeListenerCount(kA, 'vmvc') == 2 && FakeListenerCount(kB, 'vmvc') == 2 &&
          FakeListenerCount(kC, 'vmvc') == 2, "volume relays on each subdevice");
    CHECK(FakeListenerCount(kA, kAudioDevicePropertyMute) == 1 && FakeListenerCount(kB, kAudioDevicePropertyMute) == 1,
          "mute relays on each subdevice");
    CHECK(FakeListenerCount(kAggregate, kAudioAggregateDevicePropertyActiveSubDeviceList) == 1, "subdevices observed");

    // Other properties, and other devices, are left to CoreAudio.
    unsigned added = FakeAllListenerCount();
    AudioObjectPropertyAddress layout = {'slay', kAudioDevicePropertyScopeOutput, kAudioObjectPropertyElementWildcard};
    AVAddPropertyListenerBlock(kAggregate, &layout, queue, gClientBlock);
    AVAddPropertyListenerBlock(kPlain, &scalar, queue, gClientBlock);
    CHECK(FakeAllListenerCount() == added + 2, "only passed on: %u", FakeAllListenerCount() - added);
    AVRemovePropertyListenerBlock(kAggregate, &layout, queue, gClientBlock);
    AVRemovePropertyListenerBlock(kPlain, &scalar, queue, gClientBlock);

#ifdef __OBJC_GC__
    [[NSGarbageCollector defaultCollector] collectExhaustively];
#endif

    // A's volume changes: the block and the virtual master volume's function
    // hear of it, each with its own address and the aggregate.
    FakeFire(kA, 'vmvc');
    Settle(queue);
    CHECK(gBlockCalls == 1 && Is(gBlockAddress, kAudioDevicePropertyVolumeScalar, 0), "block: %d calls", gBlockCalls);
    CHECK(gProcCalls == 1 && gProcObject == kAggregate && Is(gProcAddress, 'vmvc', 0), "function: %d calls",
          gProcCalls);
    // B's mute changes: the mute function hears of it.
    FakeFire(kB, kAudioDevicePropertyMute);
    Settle(queue);
    CHECK(gBlockCalls == 1 && gProcCalls == 2 && gProcObject == kAggregate && Is(gProcAddress, kAudioDevicePropertyMute, 1),
          "mute function: %d calls", gProcCalls);

    // C unplugged and E plugged in: the relays move, and each listener is
    // told once.
    AudioObjectID changed[] = {kA, kB, kE};
    SetSubdevices(kAggregate, changed, 3);
    FakeFire(kAggregate, kAudioAggregateDevicePropertyActiveSubDeviceList);
    Settle(queue);
    CHECK(FakeListenerCount(kC, 'vmvc') == 0 && FakeListenerCount(kE, 'vmvc') == 2, "relays follow the subdevices");
    CHECK(gBlockCalls == 2 && gProcCalls == 4, "each told of the change: %d %d", gBlockCalls, gProcCalls);
    FakeFire(kE, 'vmvc');
    Settle(queue);
    CHECK(gBlockCalls == 3 && gProcCalls == 5, "heard from E: %d %d", gBlockCalls, gProcCalls);

    // Removed: no relays are left, and nothing is called.
    CHECK(AVRemovePropertyListenerBlock(kAggregate, &scalar, queue, gClientBlock) == noErr, "remove the block");
    CHECK(AVRemovePropertyListener(kAggregate, &mute, ClientProc, (void *)1) == noErr, "remove the function");
    CHECK(AVServiceRemovePropertyListener(kAggregate, &virtualMaster, ClientProc, (void *)2) == noErr,
          "remove the AudioHardwareService function");
    CHECK(FakeAllListenerCount() == before + 1, "only the subdevice observer is left: %u",
          FakeAllListenerCount() - before);
    FakeFire(kA, 'vmvc');
    FakeFire(kB, kAudioDevicePropertyMute);
    FakeFire(kAggregate, kAudioAggregateDevicePropertyActiveSubDeviceList);
    Settle(queue);
    CHECK(gBlockCalls == 3 && gProcCalls == 5, "not called once removed: %d %d", gBlockCalls, gProcCalls);
    SetSubdevices(kAggregate, (AudioObjectID[]){kA, kB, kC}, 3);
    dispatch_release(queue);
}

int main(void)
{
    @autoreleasepool {
        ClearPreferences();
        SetUpDevices();
        TestProperties();
        TestMix();
        TestMute();
        TestConcurrency();
        TestListeners();
        ClearPreferences();
    }
    printf("%s: %s\n", getprogname(), gFailures ? "FAILED" : "passed");
    return gFailures != 0;
}
