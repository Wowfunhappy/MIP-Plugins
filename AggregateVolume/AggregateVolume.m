// Gives aggregate devices (Multi-Output Devices included) an output volume and
// mute, for every app: the volume menu (SystemUIServer), the volume keys
// (loginwindow), Sound preferences, AppleScript, and any other app that asks
// CoreAudio for a device's volume. MIP loads the plugin into every app; in
// each, the calls every image makes to CoreAudio's property functions go to
// AVCore instead, which passes on all but those about an aggregate's volume
// or mute.

#import <Foundation/Foundation.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <objc/runtime.h>
#include <string.h>
#include "AVCore.h"
#include "AVRebind.h"

static const AVRebinding kAVRebindings[] = {
    {"_AudioObjectHasProperty", (void *)AVHasProperty},
    {"_AudioObjectIsPropertySettable", (void *)AVIsPropertySettable},
    {"_AudioObjectGetPropertyDataSize", (void *)AVGetPropertyDataSize},
    {"_AudioObjectGetPropertyData", (void *)AVGetPropertyData},
    {"_AudioObjectSetPropertyData", (void *)AVSetPropertyData},
    {"_AudioObjectAddPropertyListener", (void *)AVAddPropertyListener},
    {"_AudioObjectRemovePropertyListener", (void *)AVRemovePropertyListener},
    {"_AudioObjectAddPropertyListenerBlock", (void *)AVAddPropertyListenerBlock},
    {"_AudioObjectRemovePropertyListenerBlock", (void *)AVRemovePropertyListenerBlock},
    {"_AudioHardwareServiceHasProperty", (void *)AVServiceHasProperty},
    {"_AudioHardwareServiceIsPropertySettable", (void *)AVServiceIsPropertySettable},
    {"_AudioHardwareServiceGetPropertyDataSize", (void *)AVServiceGetPropertyDataSize},
    {"_AudioHardwareServiceGetPropertyData", (void *)AVServiceGetPropertyData},
    {"_AudioHardwareServiceSetPropertyData", (void *)AVServiceSetPropertyData},
    {"_AudioHardwareServiceAddPropertyListener", (void *)AVServiceAddPropertyListener},
    {"_AudioHardwareServiceRemovePropertyListener", (void *)AVServiceRemovePropertyListener},
    {"_AudioDeviceGetPropertyInfo", (void *)AVDeviceGetPropertyInfo},
    {"_AudioDeviceGetProperty", (void *)AVDeviceGetProperty},
    {"_AudioDeviceSetProperty", (void *)AVDeviceSetProperty},
};
#define AV_REBINDING_COUNT (sizeof kAVRebindings / sizeof *kAVRebindings)

static const struct mach_header *gAVOwnImage;

// Called by dyld, with its lock held, for every image already loaded and every
// image loaded later. Only an image that links CoreAudio, or AudioToolbox
// (which has the AudioHardwareService functions), can call these functions.
// Passed over: CoreAudio itself; libraries that interpose functions, which
// call the originals on purpose; and every copy of this plugin, whose calls
// must reach CoreAudio.
static void AVImageAdded(const struct mach_header *header, intptr_t slide)
{
    static const char *const audio[] = {"/CoreAudio", "/AudioToolbox"};
    if (header == gAVOwnImage || !AVImageLinks(header, audio, 2) ||
        AVImageIs(header, "/CoreAudio") || AVImageInterposes(header)) return;
    if (header->filetype == MH_BUNDLE) {
        Dl_info info;
        if (dladdr(header, &info) && info.dli_fname && strstr(info.dli_fname, "/AggregateVolume.bundle/")) return;
    }
    AVRebindImage(header, slide, kAVRebindings, AV_REBINDING_COUNT);
}

#pragma mark BezelServices

// What handles the volume keys in loginwindow (private, 10.9).
@protocol AVBezelServices
+ (id)sharedSoundSettings;                      // AppleSoundSettings
- (unsigned int)outputDevice;                   // SSAudioMonitor
- (void)monitorDevice:(unsigned int)device;     // called with _updateLock held
- (void)dirtyChangeMask:(unsigned int)mask;
@end
enum { kAVLevelBalanceAndMuteChanged = 0x38 };

static id AVObjectIvar(id object, const char *name)
{
    Ivar ivar = object ? class_getInstanceVariable(object_getClass(object), name) : NULL;
    return ivar ? object_getIvar(object, ivar) : nil;
}

// BezelServices' monitor finds out whether the output device has a volume, and
// adds its listeners, only when it starts to watch the device. If it did so
// before the plugin loaded, it takes an aggregate to have no volume, and the
// volume keys do nothing. This has it let go of the device and watch it afresh.
static void AVRefreshBezelServices(void *context)
{
    Class settings = objc_getClass("AppleSoundSettings");
    if (![settings respondsToSelector:@selector(sharedSoundSettings)]) return;
    id monitor = AVObjectIvar([(id)settings sharedSoundSettings], "_monitor");
    NSLock *lock = AVObjectIvar(monitor, "_updateLock");
    if (![lock isKindOfClass:[NSLock class]] || ![monitor respondsToSelector:@selector(outputDevice)] ||
        ![monitor respondsToSelector:@selector(monitorDevice:)] ||
        ![monitor respondsToSelector:@selector(dirtyChangeMask:)]) return;
    [lock lock];
    unsigned int device = [monitor outputDevice];
    if (device) {
        [monitor monitorDevice:0];
        [monitor monitorDevice:device];
    }
    [lock unlock];
    if (device) [monitor dirtyChangeMask:kAVLevelBalanceAndMuteChanged];
}

__attribute__((constructor)) static void AVInstall(void)
{
    Dl_info info;
    if (!dladdr((const void *)AVInstall, &info) || !info.dli_fbase) return;
    gAVOwnImage = info.dli_fbase;
    _dyld_register_func_for_add_image(AVImageAdded);
    // Not from here: dyld's lock is held, which a thread holding the monitor's
    // lock may be waiting for.
    if (objc_getClass("AppleSoundSettings")) dispatch_async_f(dispatch_get_main_queue(), NULL, AVRefreshBezelServices);
}
