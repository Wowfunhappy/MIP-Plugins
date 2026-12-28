// A volume and a mute control for aggregate devices (Multi-Output Devices
// included), presented through every CoreAudio call that asks a device for
// its output volume or mute.
//
// An aggregate's volume is that of its loudest subdevice. Setting it sets
// every subdevice that has a volume control, keeping their levels in the
// proportion last set on the subdevices themselves (in Audio MIDI Setup, for
// instance). That proportion is stored in the user's preferences, under the
// aggregate's UID, so it survives the volume reaching zero and is shared by
// every process that uses these functions outside the App Sandbox (whose apps
// have preferences of their own). Muting mutes every subdevice that has a mute
// control.
//
// The aggregate presents that one volume in each form CoreAudio has for a
// device's output volume, on its master element and on each of its output
// channels alike: the virtual master volume (master element only), the
// volume scalar, the volume in decibels, the decibel range, and conversions
// between scalar and decibels. Decibels are those of the loudest subdevice's
// own volume control. Mute likewise, on every element.

#ifndef AVCORE_H
#define AVCORE_H

#include <CoreAudio/CoreAudio.h>
#include <dispatch/dispatch.h>

// The selector of kAudioHardwareServiceDeviceProperty_VirtualMasterVolume.
enum { kAVVirtualMasterVolume = 'vmvc' };

// Replacements for the CoreAudio functions of the same names (with "AV" in
// place of "AudioObject", "AudioHardwareService" or "AudioDevice"). They
// behave exactly like those, except on an aggregate device that has no output
// volume or mute of its own: there they provide them. Listeners for those
// properties are called when a subdevice's volume or mute changes, and when
// the aggregate's subdevices change.
Boolean AVHasProperty(AudioObjectID object, const AudioObjectPropertyAddress *address);
OSStatus AVIsPropertySettable(AudioObjectID object, const AudioObjectPropertyAddress *address,
                              Boolean *outIsSettable);
OSStatus AVGetPropertyDataSize(AudioObjectID object, const AudioObjectPropertyAddress *address,
                               UInt32 qualifierSize, const void *qualifier, UInt32 *outDataSize);
OSStatus AVGetPropertyData(AudioObjectID object, const AudioObjectPropertyAddress *address,
                           UInt32 qualifierSize, const void *qualifier,
                           UInt32 *ioDataSize, void *outData);
OSStatus AVSetPropertyData(AudioObjectID object, const AudioObjectPropertyAddress *address,
                           UInt32 qualifierSize, const void *qualifier,
                           UInt32 dataSize, const void *data);
OSStatus AVAddPropertyListener(AudioObjectID object, const AudioObjectPropertyAddress *address,
                               AudioObjectPropertyListenerProc listener, void *clientData);
OSStatus AVRemovePropertyListener(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                  AudioObjectPropertyListenerProc listener, void *clientData);
OSStatus AVAddPropertyListenerBlock(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                    dispatch_queue_t queue, AudioObjectPropertyListenerBlock listener);
OSStatus AVRemovePropertyListenerBlock(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                       dispatch_queue_t queue, AudioObjectPropertyListenerBlock listener);

Boolean AVServiceHasProperty(AudioObjectID object, const AudioObjectPropertyAddress *address);
OSStatus AVServiceIsPropertySettable(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                     Boolean *outIsSettable);
OSStatus AVServiceGetPropertyDataSize(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                      UInt32 qualifierSize, const void *qualifier, UInt32 *outDataSize);
OSStatus AVServiceGetPropertyData(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                  UInt32 qualifierSize, const void *qualifier,
                                  UInt32 *ioDataSize, void *outData);
OSStatus AVServiceSetPropertyData(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                  UInt32 qualifierSize, const void *qualifier,
                                  UInt32 dataSize, const void *data);
OSStatus AVServiceAddPropertyListener(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                      AudioObjectPropertyListenerProc listener, void *clientData);
OSStatus AVServiceRemovePropertyListener(AudioObjectID object, const AudioObjectPropertyAddress *address,
                                         AudioObjectPropertyListenerProc listener, void *clientData);

OSStatus AVDeviceGetPropertyInfo(AudioDeviceID device, UInt32 channel, Boolean isInput,
                                 AudioDevicePropertyID property, UInt32 *outSize, Boolean *outWritable);
OSStatus AVDeviceGetProperty(AudioDeviceID device, UInt32 channel, Boolean isInput,
                             AudioDevicePropertyID property, UInt32 *ioPropertyDataSize, void *outPropertyData);
OSStatus AVDeviceSetProperty(AudioDeviceID device, const AudioTimeStamp *when, UInt32 channel, Boolean isInput,
                             AudioDevicePropertyID property, UInt32 propertyDataSize, const void *propertyData);

// The serial queue on which listeners follow an aggregate's subdevices as
// they change.
dispatch_queue_t AVQueue(void);

#endif
