// Runs the built plugin as its hosts do. Built with the bundle identifier of
// loginwindow (HOST_BEZEL), of System Preferences (HOST_SOUND), or of neither
// (HOST_SCRIPT and HOST_API, as any app), this loads the plugin, which then
// redirects the CoreAudio calls of every image that makes them, among them
// BezelServices, Sound preferences or StandardAdditions when loaded in turn.
// It then drives that image's own volume code (SSAudioMonitor,
// AppleSound_AudioDeviceMgr's devices, or AppleScript's volume commands), or
// for HOST_API calls CoreAudio itself in each way an app can, on a private
// aggregate of two built-in outputs, which only this process sees. For
// StandardAdditions, that aggregate stands in for the default output device;
// the default output itself isn't changed.
//
// Only those two outputs may be changed: every change any image in this
// process makes to an audio device goes through Guard.dylib, which tests/run.sh
// inserts and which refuses all others, and the test makes sure of that before
// it changes anything. Their volumes and mutes are put back at the end.
//
//   HostTests <plugin executable>
//   HostTests <plugin executable> --child-set <volume>       (used by the above)
//   HostTests <plugin executable> --child-store-mix <share>  (likewise)
//   HostTests <plugin executable> --check-guard              (changes nothing)

#import <AppKit/AppKit.h>
#include <AudioToolbox/AudioServices.h>
#include <CoreAudio/CoreAudio.h>
#include <crt_externs.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <math.h>
#include <spawn.h>
#include <sys/wait.h>
#include "../AVCore.h"
#include "../AVRebind.h"

// The image whose calls are checked, and how many of the functions the plugin
// redirects it calls at least.
#if defined(HOST_BEZEL)
static const char *const kHostImage = "/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/MacOS/BezelServices";
static const unsigned kHostImports = 7;
#elif defined(HOST_SOUND)
static const char *const kHostImage = "/System/Library/PreferencePanes/Sound.prefPane/Contents/MacOS/Sound";
static const unsigned kHostImports = 9;
#elif defined(HOST_SCRIPT)
static const char *const kHostImage =
    "/System/Library/ScriptingAdditions/StandardAdditions.osax/Contents/MacOS/StandardAdditions";
static const unsigned kHostImports = 3;
#elif defined(HOST_API)
static const char *const kHostImage = "/System/Library/Frameworks/AudioToolbox.framework/Versions/A/AudioToolbox";
static const unsigned kHostImports = 2;
#else
#error Define HOST_BEZEL, HOST_SOUND, HOST_SCRIPT or HOST_API
#endif

#define TEST_UID "Wowfunhappy.AggregateVolume.Test"
#define TOLERANCE 0.03f  // the built-in outputs' volumes come in steps

static int gFailures;
#define CHECK(condition, ...) do { \
    if (!(condition)) { gFailures++; printf("FAIL %s:%d: ", __FILE__, __LINE__); printf(__VA_ARGS__); printf("\n"); } \
} while (0)

@protocol AggregateVolumeHost
// SSAudioMonitor (BezelServices)
- (void)monitorDevice:(unsigned int)device;
- (unsigned int)outputDevice;
- (BOOL)hasLevel;
- (BOOL)canSetLevel;
- (float)level;
- (void)setLevel:(float)level;
- (BOOL)hasMute;
- (BOOL)isMuted;
- (void)setMute:(BOOL)mute;
- (void)stopAllMonitoring;
+ (id)sharedSoundSettings;  // AppleSoundSettings, whose monitor the volume keys use
- (id)audioMonitor;
// AppleSound_AudioDeviceMgr and AppleSound_OutputDevice (Sound preferences)
+ (id)sharedAudioDeviceManager;
- (id)outputDeviceWithDeviceID:(unsigned int)device;
- (unsigned int)audioDeviceID;
- (BOOL)supportsLevel;
- (BOOL)supportsMute;
- (void)setNeedsUpdate;
@end

#pragma mark Devices

static AudioObjectPropertyAddress Address(AudioObjectPropertySelector selector, AudioObjectPropertyScope scope)
{
    AudioObjectPropertyAddress address = {selector, scope, kAudioObjectPropertyElementMaster};
    return address;
}

static Float32 Volume(AudioObjectID device)
{
    AudioObjectPropertyAddress address = Address(kAVVirtualMasterVolume, kAudioDevicePropertyScopeOutput);
    Float32 volume = -1;
    UInt32 size = 4;
    AudioObjectGetPropertyData(device, &address, 0, NULL, &size, &volume);
    return volume;
}

static void SetVolume(AudioObjectID device, Float32 volume)
{
    AudioObjectPropertyAddress address = Address(kAVVirtualMasterVolume, kAudioDevicePropertyScopeOutput);
    AudioObjectSetPropertyData(device, &address, 0, NULL, 4, &volume);
}

static UInt32 Mute(AudioObjectID device)
{
    AudioObjectPropertyAddress address = Address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput);
    UInt32 mute = 7, size = 4;
    AudioObjectGetPropertyData(device, &address, 0, NULL, &size, &mute);
    return mute;
}

static void SetMute(AudioObjectID device, UInt32 mute)
{
    AudioObjectPropertyAddress address = Address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput);
    AudioObjectSetPropertyData(device, &address, 0, NULL, 4, &mute);
}

static AudioObjectID SystemDevice(AudioObjectPropertySelector selector)
{
    AudioObjectPropertyAddress address = Address(selector, kAudioObjectPropertyScopeGlobal);
    AudioObjectID device = 0;
    UInt32 size = sizeof device;
    AudioObjectGetPropertyData(kAudioObjectSystemObject, &address, 0, NULL, &size, &device);
    return device;
}

static BOOL CanSet(AudioObjectID device, AudioObjectPropertySelector selector)
{
    AudioObjectPropertyAddress address = Address(selector, kAudioDevicePropertyScopeOutput);
    Boolean settable = false;
    return AudioObjectHasProperty(device, &address) &&
        AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable;
}

// Two built-in outputs with a volume and a mute control, neither of them the
// default output or the alert output.
static UInt32 FindTestOutputs(AudioObjectID outputs[2])
{
    AudioObjectID busy[] = {SystemDevice(kAudioHardwarePropertyDefaultOutputDevice),
                            SystemDevice(kAudioHardwarePropertyDefaultSystemOutputDevice)};
    AudioObjectPropertyAddress address = Address(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal);
    AudioObjectID devices[64];
    UInt32 size = sizeof devices, found = 0;
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &address, 0, NULL, &size, devices) != noErr) return 0;
    for (UInt32 i = 0; i < size / sizeof *devices && found < 2; i++) {
        UInt32 transport = 0, transportSize = 4;
        AudioObjectPropertyAddress transportAddress = Address(kAudioDevicePropertyTransportType,
                                                              kAudioObjectPropertyScopeGlobal);
        AudioObjectGetPropertyData(devices[i], &transportAddress, 0, NULL, &transportSize, &transport);
        if (transport != kAudioDeviceTransportTypeBuiltIn || devices[i] == busy[0] || devices[i] == busy[1] ||
            !CanSet(devices[i], kAVVirtualMasterVolume) || !CanSet(devices[i], kAudioDevicePropertyMute)) continue;
        outputs[found++] = devices[i];
    }
    return found;
}

static NSString *UID(AudioObjectID device)
{
    AudioObjectPropertyAddress address = Address(kAudioDevicePropertyDeviceUID, kAudioObjectPropertyScopeGlobal);
    CFStringRef uid = NULL;
    UInt32 size = sizeof uid;
    if (AudioObjectGetPropertyData(device, &address, 0, NULL, &size, &uid) != noErr || !uid) return nil;
    return [NSMakeCollectable(uid) autorelease];
}

static UInt32 SubdeviceCount(AudioObjectID aggregate)
{
    AudioObjectPropertyAddress address = Address(kAudioAggregateDevicePropertyActiveSubDeviceList,
                                                  kAudioObjectPropertyScopeGlobal);
    UInt32 size = 0;
    return AudioObjectGetPropertyDataSize(aggregate, &address, 0, NULL, &size) == noErr ? size / 4 : 0;
}

static void Wait(NSTimeInterval seconds)
{
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, seconds, false);
}

// CoreAudio's own plug-in makes and destroys aggregate devices.
static AudioObjectID AudioPlugIn(void)
{
    AudioObjectPropertyAddress address = Address(kAudioHardwarePropertyPlugInForBundleID,
                                                 kAudioObjectPropertyScopeGlobal);
    CFStringRef bundleID = CFSTR("com.apple.audio.CoreAudio");
    AudioObjectID plugIn = 0;
    AudioValueTranslation translation = {&bundleID, sizeof bundleID, &plugIn, sizeof plugIn};
    UInt32 size = sizeof translation;
    AudioObjectGetPropertyData(kAudioObjectSystemObject, &address, 0, NULL, &size, &translation);
    return plugIn;
}

static void DestroyAggregate(AudioObjectID aggregate)
{
    AudioObjectPropertyAddress address = Address(kAudioPlugInDestroyAggregateDevice, kAudioObjectPropertyScopeGlobal);
    UInt32 size = sizeof aggregate;
    AudioObjectGetPropertyData(AudioPlugIn(), &address, 0, NULL, &size, &aggregate);
}

static AudioObjectID CreateAggregate(AudioObjectID a, AudioObjectID b)
{
    NSDictionary *description = @{
        @kAudioAggregateDeviceNameKey: @"AggregateVolume Test",
        @kAudioAggregateDeviceUIDKey: @TEST_UID,
        @kAudioAggregateDeviceIsPrivateKey: @1,
        @kAudioAggregateDeviceSubDeviceListKey: @[@{@kAudioSubDeviceUIDKey: UID(a)}, @{@kAudioSubDeviceUIDKey: UID(b)}],
    };
    AudioObjectPropertyAddress address = Address(kAudioPlugInCreateAggregateDevice, kAudioObjectPropertyScopeGlobal);
    CFDictionaryRef qualifier = (CFDictionaryRef)description;
    AudioObjectID aggregate = 0;
    UInt32 size = sizeof aggregate;
    if (AudioObjectGetPropertyData(AudioPlugIn(), &address, sizeof qualifier, &qualifier, &size, &aggregate) != noErr)
        return 0;
    for (int i = 0; i < 50 && SubdeviceCount(aggregate) < 2; i++) Wait(0.1);
    return SubdeviceCount(aggregate) == 2 ? aggregate : 0;
}

#pragma mark Guard

// Guard.dylib, inserted by tests/run.sh.
static void (*GuardAllow)(AudioObjectID);
static void (*GuardSetDefaultOutput)(AudioObjectID);
static unsigned (*GuardRefused)(void);

typedef OSStatus (*SetFunction)(AudioObjectID, const AudioObjectPropertyAddress *, UInt32, const void *, UInt32,
                                const void *);

// An object that doesn't exist: a change to it that the guard sees is refused.
static const AudioObjectID kNoObject = 0x7fff0001;

// Whether a change made through `set` reaches the guard.
static BOOL Guarded(SetFunction set)
{
    AudioObjectPropertyAddress address = Address(kAVVirtualMasterVolume, kAudioDevicePropertyScopeOutput);
    Float32 volume = 0;
    unsigned before = GuardRefused();
    set(kNoObject, &address, 0, NULL, 4, &volume);
    return GuardRefused() == before + 1;
}

// Makes sure that nothing in this process can change a device the test
// hasn't allowed, before it changes any: neither this test, nor the plugin
// under test, nor any copy of the plugin that MIP has injected. Exits if not.
static void RequireGuard(void *plugin)
{
    GuardAllow = (void (*)(AudioObjectID))dlsym(RTLD_DEFAULT, "GuardAllow");
    GuardSetDefaultOutput = (void (*)(AudioObjectID))dlsym(RTLD_DEFAULT, "GuardSetDefaultOutput");
    GuardRefused = (unsigned (*)(void))dlsym(RTLD_DEFAULT, "GuardRefused");
    if (!GuardAllow || !GuardSetDefaultOutput || !GuardRefused) {
        printf("FAIL: Guard.dylib isn't inserted; run tests/run.sh\n");
        exit(1);
    }
    BOOL guarded = Guarded(AudioObjectSetPropertyData);
    SetFunction set = (SetFunction)dlsym(plugin, "AVSetPropertyData");
    guarded = guarded && set && Guarded(set);
    unsigned copies = 0;
    for (uint32_t i = 0; i < _dyld_image_count() && guarded; i++) {
        const char *name = _dyld_get_image_name(i);
        if (!strstr(name, "AggregateVolume.bundle/")) continue;
        void *copy = dlopen(name, RTLD_NOW | RTLD_NOLOAD);
        SetFunction copySet = copy ? (SetFunction)dlsym(copy, "AVSetPropertyData") : NULL;
        guarded = copySet && Guarded(copySet);
        copies++;
    }
    if (!guarded) {
        printf("FAIL: a change could get past the guard; stopping before any device is changed\n");
        exit(1);
    }
    if (copies > 1) printf("note: %u copies of the plugin loaded (MIP injects the installed one), all guarded\n", copies);
}

static const struct mach_header *LoadedImage(const char *path, intptr_t *slide)
{
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        if (strcmp(_dyld_get_image_name(i), path) != 0) continue;
        *slide = _dyld_get_image_vmaddr_slide(i);
        return _dyld_get_image_header(i);
    }
    return NULL;
}

typedef struct {
    void *plugin;
    unsigned checked, redirected;
} SlotCheck;

// The plugin's replacement for each CoreAudio function it redirects.
static const char *const kReplacements[][2] = {
    {"_AudioObjectHasProperty", "AVHasProperty"},
    {"_AudioObjectIsPropertySettable", "AVIsPropertySettable"},
    {"_AudioObjectGetPropertyDataSize", "AVGetPropertyDataSize"},
    {"_AudioObjectGetPropertyData", "AVGetPropertyData"},
    {"_AudioObjectSetPropertyData", "AVSetPropertyData"},
    {"_AudioObjectAddPropertyListener", "AVAddPropertyListener"},
    {"_AudioObjectRemovePropertyListener", "AVRemovePropertyListener"},
    {"_AudioObjectAddPropertyListenerBlock", "AVAddPropertyListenerBlock"},
    {"_AudioObjectRemovePropertyListenerBlock", "AVRemovePropertyListenerBlock"},
    {"_AudioHardwareServiceHasProperty", "AVServiceHasProperty"},
    {"_AudioHardwareServiceIsPropertySettable", "AVServiceIsPropertySettable"},
    {"_AudioHardwareServiceGetPropertyDataSize", "AVServiceGetPropertyDataSize"},
    {"_AudioHardwareServiceGetPropertyData", "AVServiceGetPropertyData"},
    {"_AudioHardwareServiceSetPropertyData", "AVServiceSetPropertyData"},
    {"_AudioHardwareServiceAddPropertyListener", "AVServiceAddPropertyListener"},
    {"_AudioHardwareServiceRemovePropertyListener", "AVServiceRemovePropertyListener"},
    {"_AudioDeviceGetPropertyInfo", "AVDeviceGetPropertyInfo"},
    {"_AudioDeviceGetProperty", "AVDeviceGetProperty"},
    {"_AudioDeviceSetProperty", "AVDeviceSetProperty"},
};

static void CheckSlot(const char *symbol, void **slot, void *context)
{
    SlotCheck *check = context;
    for (unsigned i = 0; i < sizeof kReplacements / sizeof *kReplacements; i++) {
        if (strcmp(symbol, kReplacements[i][0]) != 0) continue;
        void *replacement = dlsym(check->plugin, kReplacements[i][1]);
        check->checked++;
        if (replacement && *slot == replacement) check->redirected++;
        else printf("FAIL: %s isn't redirected to %s\n", symbol, kReplacements[i][1]);
        return;
    }
}

// Loads the plugin under test, once MIP has injected whatever it injects into
// an app (it does so as the app checks in with LaunchServices, which
// NSApplication does). The plugin under test then rebinds images after any
// injected copy of it, so its rebinding is the one in effect.
//
// HOST_BEZEL_LATE never checks in, so that the plugin under test is the first
// to reach BezelServices.
static void *LoadPlugin(const char *path)
{
#if !defined(HOST_BEZEL_LATE)
    [NSApplication sharedApplication];
    Wait(1);
#endif
    void *plugin = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (!plugin) {
        printf("FAIL: can't load %s: %s\n", path, dlerror());
        exit(1);
    }
    RequireGuard(plugin);
    return plugin;
}

#pragma mark Tests

static BOOL Near(Float32 a, Float32 b) { return fabsf(a - b) <= TOLERANCE; }

static void SetThroughPlugin(void *plugin, AudioObjectID aggregate, Float32 volume)
{
    SetFunction set = (SetFunction)dlsym(plugin, "AVSetPropertyData");
    AudioObjectPropertyAddress address = Address(kAVVirtualMasterVolume, kAudioDevicePropertyScopeOutput);
    OSStatus status = set ? set(aggregate, &address, 0, NULL, 4, &volume) : -1;
    CHECK(status == noErr, "set %g through the plugin: %d", volume, (int)status);
}

#if defined(HOST_BEZEL)
#if defined(HOST_BEZEL_LATE)
// As in a loginwindow that MIP injects into once it is running: the monitor
// the volume keys use watches the aggregate before the plugin loads.
static id<AggregateVolumeHost> gLateMonitor;

static void WatchBeforePlugin(AudioObjectID aggregate)
{
    if (!dlopen(kHostImage, RTLD_NOW | RTLD_LOCAL)) printf("FAIL: can't load %s: %s\n", kHostImage, dlerror());
    id<AggregateVolumeHost> settings = [(id<AggregateVolumeHost>)NSClassFromString(@"AppleSoundSettings") sharedSoundSettings];
    gLateMonitor = [settings audioMonitor];
    Wait(0.5);
    [gLateMonitor monitorDevice:aggregate];
    Wait(0.3);
    CHECK([gLateMonitor outputDevice] == aggregate, "monitors the aggregate");
    CHECK(![gLateMonitor hasLevel], "no volume before the plugin loads (a copy of it is loaded already?)");
}
#endif

static void TestHost(void *plugin, const struct mach_header *host, intptr_t slide,
                     AudioObjectID aggregate, AudioObjectID a, AudioObjectID b)
{
#if defined(HOST_BEZEL_LATE)
    id<AggregateVolumeHost> monitor = [(id)gLateMonitor retain];
    Wait(0.5);
#else
    id<AggregateVolumeHost> monitor = [[NSClassFromString(@"SSAudioMonitor") alloc] init];
    CHECK(monitor != nil, "SSAudioMonitor");
    Wait(0.5);
    [monitor monitorDevice:aggregate];
    Wait(0.3);
#endif
    CHECK([monitor outputDevice] == aggregate, "monitors the aggregate");
    CHECK([monitor hasLevel] && [monitor canSetLevel], "volume keys can change the aggregate's volume");
    CHECK(Near([monitor level], 0.5f), "level %g", [monitor level]);
    CHECK([monitor hasMute], "mute key can mute it");

    if ([monitor outputDevice] == aggregate) [monitor setLevel:0.3f];
    CHECK(Near(Volume(a), 0.3f) && Near(Volume(b), 0.15f), "setLevel: A %g B %g", Volume(a), Volume(b));
    if ([monitor outputDevice] == aggregate) [monitor setMute:YES];
    Wait(0.3);
    CHECK(Mute(a) == 1 && Mute(b) == 1 && [monitor isMuted], "setMute:YES: %u %u", (unsigned)Mute(a), (unsigned)Mute(b));
    if ([monitor outputDevice] == aggregate) [monitor setMute:NO];
    Wait(0.3);
    CHECK(Mute(a) == 0 && Mute(b) == 0 && ![monitor isMuted], "setMute:NO: %u %u", (unsigned)Mute(a), (unsigned)Mute(b));

    // A changed elsewhere: the monitor hears of it through the listener the
    // plugin added to A, and reads the aggregate's new volume.
    SetVolume(a, 0.4f);
    for (int i = 0; i < 30 && !Near([monitor level], 0.4f); i++) Wait(0.1);
    CHECK(Near([monitor level], 0.4f), "level follows a subdevice: %g", [monitor level]);

    [monitor stopAllMonitoring];
    [(id)monitor release];
}
#elif defined(HOST_SOUND)
static void TestHost(void *plugin, const struct mach_header *host, intptr_t slide,
                     AudioObjectID aggregate, AudioObjectID a, AudioObjectID b)
{
    id<AggregateVolumeHost> manager = [(id<AggregateVolumeHost>)NSClassFromString(@"AppleSound_AudioDeviceMgr")
                                          sharedAudioDeviceManager];
    Wait(0.5);
    id<AggregateVolumeHost> device = [manager outputDeviceWithDeviceID:aggregate];
    CHECK(device != nil, "Sound preferences lists the aggregate");
    CHECK([device supportsLevel], "its Output volume slider is enabled");
    CHECK(Near([device level], 0.5f), "level %g", [device level]);
    CHECK([device supportsMute], "its Mute checkbox is enabled");

    if ([device audioDeviceID] == aggregate) [device setLevel:0.3f];
    CHECK(Near(Volume(a), 0.3f) && Near(Volume(b), 0.15f), "setLevel: A %g B %g", Volume(a), Volume(b));
    if ([device audioDeviceID] == aggregate) [device setMute:YES];
    CHECK(Mute(a) == 1 && Mute(b) == 1 && [device isMuted], "setMute:YES: %u %u", (unsigned)Mute(a), (unsigned)Mute(b));
    if ([device audioDeviceID] == aggregate) [device setMute:NO];
    CHECK(Mute(a) == 0 && Mute(b) == 0 && ![device isMuted], "setMute:NO: %u %u", (unsigned)Mute(a), (unsigned)Mute(b));

    // A changed elsewhere: the manager hears of it through the listener the
    // plugin added to A, and posts its notification. For the default output
    // device it then has the device read its level again, which this does
    // for the aggregate; the slider shows the aggregate's new volume.
    __block int notified = 0;
    id observer = [[NSNotificationCenter defaultCenter] addObserverForName:nil object:nil queue:nil
                                                               usingBlock:^(NSNotification *note) {
        if ([[note name] isEqualToString:@"com.apple.sound.outputVolumeChanged"]) notified++;
    }];
    SetVolume(a, 0.4f);
    for (int i = 0; i < 30 && !notified; i++) Wait(0.1);
    [device setNeedsUpdate];
    CHECK(notified && Near([device level], 0.4f), "level follows a subdevice: %g, %d notifications",
          [device level], notified);
    [[NSNotificationCenter defaultCenter] removeObserver:observer];
}
#elif defined(HOST_SCRIPT)
static NSAppleEventDescriptor *Run(NSString *source)
{
    NSDictionary *error = nil;
    NSAppleScript *script = [[[NSAppleScript alloc] initWithSource:source] autorelease];
    NSAppleEventDescriptor *result = [script executeAndReturnError:&error];
    if (!result) {
        gFailures++;
        printf("FAIL: %s: %s\n", [source UTF8String], [[error description] UTF8String]);
    }
    return result;
}

static void TestHost(void *plugin, const struct mach_header *host, intptr_t slide,
                     AudioObjectID aggregate, AudioObjectID a, AudioObjectID b)
{
    // StandardAdditions works on the default output device, and on the alert
    // sounds' device as well when that is another. For this process, both
    // are the test's aggregate, as with sound effects played through the
    // selected output device.
    GuardSetDefaultOutput(aggregate);

    int volume = [Run(@"output volume of (get volume settings)") int32Value];
    CHECK(abs(volume - (int)lroundf(Volume(a) * 100)) <= 1, "output volume of (get volume settings): %d, A %g",
          volume, Volume(a));
    Run(@"set volume output volume 30");
    CHECK(Near(Volume(a), 0.3f) && Near(Volume(b), 0.15f), "set volume output volume 30: A %g B %g",
          Volume(a), Volume(b));
    volume = [Run(@"output volume of (get volume settings)") int32Value];
    CHECK(abs(volume - 30) <= 1, "reads back %d", volume);

    Run(@"set volume output muted true");
    CHECK(Mute(a) == 1 && Mute(b) == 1, "set volume output muted true: %u %u", (unsigned)Mute(a), (unsigned)Mute(b));
    CHECK([Run(@"output muted of (get volume settings)") booleanValue], "output muted reads true");
    Run(@"set volume output muted false");
    CHECK(Mute(a) == 0 && Mute(b) == 0, "set volume output muted false: %u %u", (unsigned)Mute(a), (unsigned)Mute(b));
    CHECK(![Run(@"output muted of (get volume settings)") booleanValue], "output muted reads false");

    Run(@"set volume 3.5");  // the older form, from 0 to 7
    CHECK(Near(Volume(a), 0.5f) && Near(Volume(b), 0.25f), "set volume 3.5: A %g B %g", Volume(a), Volume(b));
    GuardSetDefaultOutput(0);
}
#elif defined(HOST_API)
static volatile int gObjectCalls, gServiceCalls, gBlockCalls;
static AudioObjectPropertyAddress gObjectAddress, gServiceAddress, gBlockAddress;
static AudioObjectID gObjectFrom, gServiceFrom;

static OSStatus ObjectListener(AudioObjectID object, UInt32 count, const AudioObjectPropertyAddress *addresses,
                               void *context)
{
    gObjectFrom = object;
    gObjectAddress = addresses[0];
    __sync_fetch_and_add(&gObjectCalls, 1);
    return noErr;
}

static OSStatus ServiceListener(AudioObjectID object, UInt32 count, const AudioObjectPropertyAddress *addresses,
                                void *context)
{
    gServiceFrom = object;
    gServiceAddress = addresses[0];
    __sync_fetch_and_add(&gServiceCalls, 1);
    return noErr;
}

static Float32 Get(AudioObjectID device, AudioObjectPropertySelector selector, AudioObjectPropertyElement element)
{
    AudioObjectPropertyAddress address = {selector, kAudioDevicePropertyScopeOutput, element};
    Float32 value = NAN;
    UInt32 size = 4;
    OSStatus status = AudioObjectGetPropertyData(device, &address, 0, NULL, &size, &value);
    return status == noErr ? value : NAN;
}

static OSStatus Set(AudioObjectID device, AudioObjectPropertySelector selector, AudioObjectPropertyElement element,
                    Float32 value)
{
    AudioObjectPropertyAddress address = {selector, kAudioDevicePropertyScopeOutput, element};
    return AudioObjectSetPropertyData(device, &address, 0, NULL, 4, &value);
}

static Float32 Convert(AudioObjectID device, AudioObjectPropertySelector conversion, AudioObjectPropertyElement element,
                       Float32 value)
{
    AudioObjectPropertyAddress address = {conversion, kAudioDevicePropertyScopeOutput, element};
    UInt32 size = 4;
    return AudioObjectGetPropertyData(device, &address, 0, NULL, &size, &value) == noErr ? value : NAN;
}

static BOOL Has(AudioObjectID device, AudioObjectPropertySelector selector, AudioObjectPropertyElement element)
{
    AudioObjectPropertyAddress address = {selector, kAudioDevicePropertyScopeOutput, element};
    return AudioObjectHasProperty(device, &address);
}

// What an app that asks CoreAudio for the aggregate's volume itself, in any of
// the ways it can, finds.
static void TestHost(void *plugin, const struct mach_header *host, intptr_t slide,
                     AudioObjectID aggregate, AudioObjectID a, AudioObjectID b)
{
    UInt32 channels = 0;
    for (UInt32 element = 1; element < 64 && Has(aggregate, kAudioDevicePropertyVolumeScalar, element); element++)
        channels = element;
    CHECK(channels >= 4, "a volume on each output channel: %u", (unsigned)channels);
    CHECK(!Has(aggregate, kAudioDevicePropertyVolumeScalar, channels + 1), "and no further");

    // One volume, in every form: A's, the loudest subdevice's.
    Float32 volume = Volume(a);
    CHECK(Get(aggregate, kAVVirtualMasterVolume, 0) == volume, "virtual master volume %g, A %g",
          Get(aggregate, kAVVirtualMasterVolume, 0), volume);
    for (UInt32 element = 0; element <= channels; element++)
        CHECK(Get(aggregate, kAudioDevicePropertyVolumeScalar, element) == volume, "VolumeScalar %u: %g",
              (unsigned)element, Get(aggregate, kAudioDevicePropertyVolumeScalar, element));

    // Decibels as A's own volume control has them.
    AudioObjectPropertyElement decibelElement = 0;
    UInt32 stereo[2], size = sizeof stereo;
    AudioObjectPropertyAddress stereoAddress = Address(kAudioDevicePropertyPreferredChannelsForStereo,
                                                       kAudioDevicePropertyScopeOutput);
    if (!Has(a, kAudioDevicePropertyVolumeScalarToDecibels, 0) &&
        AudioObjectGetPropertyData(a, &stereoAddress, 0, NULL, &size, stereo) == noErr)
        decibelElement = stereo[0];
    Float32 decibels = Convert(a, kAudioDevicePropertyVolumeScalarToDecibels, decibelElement, volume);
    CHECK(Get(aggregate, kAudioDevicePropertyVolumeDecibels, 0) == decibels &&
          Get(aggregate, kAudioDevicePropertyVolumeDecibels, 2) == decibels, "VolumeDecibels %g, A %g",
          Get(aggregate, kAudioDevicePropertyVolumeDecibels, 0), decibels);
    Float32 target = Convert(a, kAudioDevicePropertyVolumeScalarToDecibels, decibelElement, 0.3f);
    CHECK(Set(aggregate, kAudioDevicePropertyVolumeDecibels, 0, target) == noErr &&
          Near(Volume(a), 0.3f) && Near(Volume(b), 0.15f), "set %g dB: A %g B %g", target, Volume(a), Volume(b));

    // Each preferred stereo channel set, as code that doesn't look for a
    // master volume does.
    size = sizeof stereo;
    CHECK(AudioObjectGetPropertyData(aggregate, &stereoAddress, 0, NULL, &size, stereo) == noErr &&
          Set(aggregate, kAudioDevicePropertyVolumeScalar, stereo[0], 0.4f) == noErr &&
          Set(aggregate, kAudioDevicePropertyVolumeScalar, stereo[1], 0.4f) == noErr &&
          Near(Volume(a), 0.4f) && Near(Volume(b), 0.2f), "stereo channels set: A %g B %g", Volume(a), Volume(b));

    // AudioHardwareService.
    AudioObjectPropertyAddress virtualMaster = Address(kAVVirtualMasterVolume, kAudioDevicePropertyScopeOutput);
    Boolean settable = false;
    Float32 value = NAN;
    size = 4;
    CHECK(AudioHardwareServiceHasProperty(aggregate, &virtualMaster) &&
          AudioHardwareServiceIsPropertySettable(aggregate, &virtualMaster, &settable) == noErr && settable &&
          AudioHardwareServiceGetPropertyData(aggregate, &virtualMaster, 0, NULL, &size, &value) == noErr &&
          value == Volume(a), "AudioHardwareService reads %g", value);
    value = 0.5f;
    CHECK(AudioHardwareServiceSetPropertyData(aggregate, &virtualMaster, 0, NULL, 4, &value) == noErr &&
          Near(Volume(a), 0.5f) && Near(Volume(b), 0.25f), "AudioHardwareService set: A %g B %g", Volume(a), Volume(b));

    // The AudioDevice functions, as Audio MIDI Setup uses.
    Boolean writable = false;
    size = 0;
    CHECK(AudioDeviceGetPropertyInfo(aggregate, 0, false, kAudioDevicePropertyVolumeScalar, &size, &writable) == noErr &&
          size == 4 && writable, "AudioDeviceGetPropertyInfo");
    value = NAN;
    size = 4;
    CHECK(AudioDeviceGetProperty(aggregate, 1, false, kAudioDevicePropertyVolumeScalar, &size, &value) == noErr &&
          value == Volume(a), "AudioDeviceGetProperty reads %g", value);
    value = 0.3f;
    CHECK(AudioDeviceSetProperty(aggregate, NULL, 0, false, kAudioDevicePropertyVolumeScalar, 4, &value) == noErr &&
          Near(Volume(a), 0.3f) && Near(Volume(b), 0.15f), "AudioDeviceSetProperty: A %g B %g", Volume(a), Volume(b));

    // Mute, through a channel.
    UInt32 on = 1, off = 0, muted = 0;
    AudioObjectPropertyAddress channelMute = {kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput, 2};
    CHECK(AudioObjectSetPropertyData(aggregate, &channelMute, 0, NULL, 4, &on) == noErr && Mute(a) == 1 && Mute(b) == 1,
          "muted through channel 2");
    size = 4;
    CHECK(AudioDeviceGetProperty(aggregate, 0, false, kAudioDevicePropertyMute, &size, &muted) == noErr && muted == 1,
          "reads muted");
    CHECK(AudioObjectSetPropertyData(aggregate, &channelMute, 0, NULL, 4, &off) == noErr && Mute(a) == 0 && Mute(b) == 0,
          "unmuted");

    // Listeners of each kind hear of a change made to A elsewhere, each with
    // the aggregate and the address it listened for.
    dispatch_queue_t queue = dispatch_queue_create("listener", DISPATCH_QUEUE_SERIAL);
    AudioObjectPropertyListenerBlock block = [[^(UInt32 count, const AudioObjectPropertyAddress *addresses) {
        gBlockAddress = addresses[0];
        __sync_fetch_and_add(&gBlockCalls, 1);
    } copy] autorelease];
    AudioObjectPropertyAddress scalar = Address(kAudioDevicePropertyVolumeScalar, kAudioDevicePropertyScopeOutput);
    AudioObjectPropertyAddress anyDecibels = {kAudioDevicePropertyVolumeDecibels, kAudioDevicePropertyScopeOutput,
                                              kAudioObjectPropertyElementWildcard};
    CHECK(AudioObjectAddPropertyListener(aggregate, &scalar, ObjectListener, NULL) == noErr &&
          AudioHardwareServiceAddPropertyListener(aggregate, &virtualMaster, ServiceListener, NULL) == noErr &&
          AudioObjectAddPropertyListenerBlock(aggregate, &anyDecibels, queue, block) == noErr, "listeners added");
    SetVolume(a, 0.35f);
    for (int i = 0; i < 30 && !(gObjectCalls && gServiceCalls && gBlockCalls); i++) Wait(0.1);
    CHECK(gObjectCalls && gObjectFrom == aggregate && gObjectAddress.mSelector == kAudioDevicePropertyVolumeScalar &&
          gObjectAddress.mElement == 0, "AudioObject function told: %d", gObjectCalls);
    CHECK(gServiceCalls && gServiceFrom == aggregate && gServiceAddress.mSelector == kAVVirtualMasterVolume,
          "AudioHardwareService function told: %d", gServiceCalls);
    CHECK(gBlockCalls && gBlockAddress.mSelector == kAudioDevicePropertyVolumeDecibels && gBlockAddress.mElement == 0,
          "block told: %d", gBlockCalls);
    CHECK(Get(aggregate, kAudioDevicePropertyVolumeScalar, 0) == Volume(a), "reads the change");

    CHECK(AudioObjectRemovePropertyListener(aggregate, &scalar, ObjectListener, NULL) == noErr &&
          AudioHardwareServiceRemovePropertyListener(aggregate, &virtualMaster, ServiceListener, NULL) == noErr &&
          AudioObjectRemovePropertyListenerBlock(aggregate, &anyDecibels, queue, block) == noErr, "listeners removed");
    Wait(0.3);
    int calls = gObjectCalls + gServiceCalls + gBlockCalls;
    SetVolume(a, 0.45f);
    Wait(1);
    CHECK(gObjectCalls + gServiceCalls + gBlockCalls == calls, "not told once removed");
    dispatch_release(queue);
}
#endif

// Stores a mix of A at full and B at `share` of it, leaving the record's
// volumes as the plugin last left them, which is where the devices still are.
static BOOL StoreMix(AudioObjectID a, AudioObjectID b, double share)
{
    CFStringRef domain = CFSTR("Wowfunhappy.AggregateVolume");
    CFPreferencesAppSynchronize(domain);
    NSDictionary *record = [NSMakeCollectable(CFPreferencesCopyAppValue(CFSTR(TEST_UID), domain)) autorelease];
    NSMutableDictionary *balance = [[[record objectForKey:@"Balance"] mutableCopy] autorelease];
    if (!balance || [[record objectForKey:@"Applied"] count] != 2) {
        printf("FAIL: no stored mix: %s\n", [[record description] UTF8String]);
        return NO;
    }
    [balance setObject:@1 forKey:UID(a)];
    [balance setObject:@(share) forKey:UID(b)];
    NSDictionary *changed = @{@"Balance": balance, @"Applied": [record objectForKey:@"Applied"]};
    CFPreferencesSetAppValue(CFSTR(TEST_UID), (CFDictionaryRef)changed, domain);
    return CFPreferencesAppSynchronize(domain);
}

static int RunChild(const char *pluginPath, const char *mode, const char *value)
{
    char *const argv[] = {(char *)getprogname(), (char *)pluginPath, (char *)mode, (char *)value, NULL};
    char path[4096];
    uint32_t pathSize = sizeof path;
    _NSGetExecutablePath(path, &pathSize);
    pid_t child;
    int status = -1;
    if (posix_spawn(&child, path, NULL, NULL, argv, *_NSGetEnviron()) == 0) waitpid(child, &status, 0);
    return status;
}

// In a second process, which reads the mix from the preferences.
static int ChildSet(void *plugin, AudioObjectID a, AudioObjectID b, Float32 volume)
{
    AudioObjectID aggregate = CreateAggregate(a, b);
    if (!aggregate) return 2;
    GuardAllow(a);
    GuardAllow(b);
    GuardAllow(aggregate);
    SetThroughPlugin(plugin, aggregate, volume);
    DestroyAggregate(aggregate);
    return gFailures != 0;
}

// A mix stored by one process, different from the devices' present
// proportion but with the devices just where the plugin left them, is
// followed by the next process to change the volume, rather than its
// learning a new one: whether that process has the record already (this one,
// whose aggregate the test then destroys) or reads it for the first time.
static void TestSharedMix(void *plugin, const char *pluginPath, AudioObjectID aggregate,
                          AudioObjectID a, AudioObjectID b)
{
    SetThroughPlugin(plugin, aggregate, 0.5f);
    int status = RunChild(pluginPath, "--child-store-mix", "0.25");
    CHECK(status == 0, "second process stored a mix: status %d", status);
    SetThroughPlugin(plugin, aggregate, 0.4f);
    CHECK(Near(Volume(a), 0.4f) && Near(Volume(b), 0.1f), "followed the mix another process stored: A %g B %g",
          Volume(a), Volume(b));

    DestroyAggregate(aggregate);
    if (!StoreMix(a, b, 0.5)) gFailures++;
    status = RunChild(pluginPath, "--child-set", "0.4");
    CHECK(status == 0, "second process set the volume: status %d", status);
    CHECK(Near(Volume(a), 0.4f) && Near(Volume(b), 0.2f), "second process followed the stored mix: A %g B %g",
          Volume(a), Volume(b));
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "usage: %s <plugin executable> [--child-set <volume> | --child-store-mix <share>]\n", argv[0]);
            return 2;
        }
        AudioObjectID outputs[2];
        if (FindTestOutputs(outputs) < 2) {
            printf("%s: skipped: needs two built-in outputs that aren't in use\n", getprogname());
            return 0;
        }
        AudioObjectID a = outputs[0], b = outputs[1];
#if defined(HOST_BEZEL_LATE)
        AudioObjectID lateAggregate = argc == 2 ? CreateAggregate(a, b) : 0;
        if (lateAggregate) WatchBeforePlugin(lateAggregate);
#endif
        void *plugin = LoadPlugin(argv[1]);
        if (argc == 3 && strcmp(argv[2], "--check-guard") == 0) {
            printf("%s: the guard covers every copy of the plugin\n", getprogname());
            return 0;
        }
        if (argc == 4 && strcmp(argv[2], "--child-set") == 0) return ChildSet(plugin, a, b, (Float32)atof(argv[3]));
        if (argc == 4 && strcmp(argv[2], "--child-store-mix") == 0) return !StoreMix(a, b, atof(argv[3]));

        Float32 savedVolume[] = {Volume(a), Volume(b)};
        UInt32 savedMute[] = {Mute(a), Mute(b)};
        AudioObjectID defaultOutput = SystemDevice(kAudioHardwarePropertyDefaultOutputDevice);
        Float32 defaultVolume = Volume(defaultOutput);
        AudioObjectID alertOutput = SystemDevice(kAudioHardwarePropertyDefaultSystemOutputDevice);
        Float32 alertVolume = Volume(alertOutput);
        UInt32 defaultMute = Mute(defaultOutput), alertMute = Mute(alertOutput);
        CFPreferencesSetAppValue(CFSTR(TEST_UID), NULL, CFSTR("Wowfunhappy.AggregateVolume"));
        CFPreferencesAppSynchronize(CFSTR("Wowfunhappy.AggregateVolume"));

#if defined(HOST_BEZEL_LATE)
        AudioObjectID aggregate = lateAggregate;
#else
        AudioObjectID aggregate = CreateAggregate(a, b);
#endif
        CHECK(aggregate, "private aggregate of %u and %u", (unsigned)a, (unsigned)b);
        if (aggregate) {
            GuardAllow(a);
            GuardAllow(b);
            GuardAllow(aggregate);
            SetVolume(a, 0.5f);
            SetVolume(b, 0.25f);
            SetMute(a, 0);
            SetMute(b, 0);

            if (!dlopen(kHostImage, RTLD_NOW | RTLD_LOCAL)) printf("FAIL: can't load %s: %s\n", kHostImage, dlerror());
            intptr_t slide = 0;
            const struct mach_header *host = LoadedImage(kHostImage, &slide);
            SlotCheck check = {plugin, 0, 0};
            if (host) AVVisitImports(host, slide, false, "_Audio", CheckSlot, &check);
            CHECK(check.checked >= kHostImports && check.redirected == check.checked, "host imports redirected: %u of %u",
                  check.redirected, check.checked);

            if (check.redirected == check.checked && check.checked) TestHost(plugin, host, slide, aggregate, a, b);

            SetThroughPlugin(plugin, aggregate, 0);
            SetThroughPlugin(plugin, aggregate, 0.6f);
            Float32 ratio = Volume(b) / Volume(a);
            SetThroughPlugin(plugin, aggregate, 0.5f);
            CHECK(Near(Volume(a), 0.5f) && Near(Volume(b), 0.5f * ratio), "mix kept: A %g B %g", Volume(a), Volume(b));
            TestSharedMix(plugin, argv[1], aggregate, a, b);
        }

        SetVolume(a, savedVolume[0]);
        SetVolume(b, savedVolume[1]);
        SetMute(a, savedMute[0]);
        SetMute(b, savedMute[1]);
        CHECK(Volume(a) == savedVolume[0] && Volume(b) == savedVolume[1], "test outputs put back");
        CHECK(Volume(defaultOutput) == defaultVolume, "default output untouched: %g, was %g",
              Volume(defaultOutput), defaultVolume);
        CHECK(Volume(alertOutput) == alertVolume, "alert output untouched: %g, was %g", Volume(alertOutput), alertVolume);
        CHECK(Mute(defaultOutput) == defaultMute && Mute(alertOutput) == alertMute, "default and alert mutes untouched");
        CFPreferencesSetAppValue(CFSTR(TEST_UID), NULL, CFSTR("Wowfunhappy.AggregateVolume"));
        CFPreferencesAppSynchronize(CFSTR("Wowfunhappy.AggregateVolume"));
    }
    printf("%s: %s\n", getprogname(), gFailures ? "FAILED" : "passed");
    return gFailures != 0;
}
