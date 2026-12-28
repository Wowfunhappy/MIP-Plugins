// Saves, and puts back, the volume and mute of the built-in outputs the host
// tests may change, so that tests/run.sh restores them however a test ends.
//
//   Outputs save <file>
//   Outputs restore <file>
//
// The file lists each output's UID, volume and mute; restore changes only
// those outputs.

#include <CoreAudio/CoreAudio.h>
#include <stdio.h>
#include <string.h>

static AudioObjectPropertyAddress Output(AudioObjectPropertySelector selector)
{
    AudioObjectPropertyAddress address = {selector, kAudioDevicePropertyScopeOutput, kAudioObjectPropertyElementMaster};
    return address;
}

static AudioObjectPropertyAddress Global(AudioObjectPropertySelector selector)
{
    AudioObjectPropertyAddress address = {selector, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMaster};
    return address;
}

static UInt32 Devices(AudioObjectID devices[64])
{
    AudioObjectPropertyAddress address = Global(kAudioHardwarePropertyDevices);
    UInt32 size = 64 * sizeof(AudioObjectID);
    return AudioObjectGetPropertyData(kAudioObjectSystemObject, &address, 0, NULL, &size, devices) == noErr ?
        size / sizeof(AudioObjectID) : 0;
}

static int UID(AudioObjectID device, char *uid, size_t size)
{
    AudioObjectPropertyAddress address = Global(kAudioDevicePropertyDeviceUID);
    CFStringRef string = NULL;
    UInt32 dataSize = sizeof string;
    if (AudioObjectGetPropertyData(device, &address, 0, NULL, &dataSize, &string) != noErr || !string) return 0;
    int ok = CFStringGetCString(string, uid, size, kCFStringEncodingUTF8);
    CFRelease(string);
    return ok;
}

int main(int argc, char **argv)
{
    if (argc != 3 || (strcmp(argv[1], "save") != 0 && strcmp(argv[1], "restore") != 0)) {
        fprintf(stderr, "usage: %s save|restore <file>\n", argv[0]);
        return 2;
    }
    AudioObjectID devices[64];
    UInt32 count = Devices(devices);
    AudioObjectPropertyAddress volume = Output('vmvc'), mute = Output(kAudioDevicePropertyMute);

    if (strcmp(argv[1], "save") == 0) {
        FILE *file = fopen(argv[2], "w");
        if (!file) return 1;
        for (UInt32 i = 0; i < count; i++) {
            AudioObjectPropertyAddress transportAddress = Global(kAudioDevicePropertyTransportType);
            UInt32 transport = 0, size = 4, muted = 0;
            Float32 level = 0;
            char uid[512];
            AudioObjectGetPropertyData(devices[i], &transportAddress, 0, NULL, &size, &transport);
            if (transport != kAudioDeviceTransportTypeBuiltIn || !UID(devices[i], uid, sizeof uid)) continue;
            size = 4;
            if (AudioObjectGetPropertyData(devices[i], &volume, 0, NULL, &size, &level) != noErr) continue;
            size = 4;
            if (AudioObjectGetPropertyData(devices[i], &mute, 0, NULL, &size, &muted) != noErr) continue;
            fprintf(file, "%a %u %s\n", level, (unsigned)muted, uid);
        }
        return fclose(file) != 0;
    }

    FILE *file = fopen(argv[2], "r");
    if (!file) return 0;
    char line[600];
    while (fgets(line, sizeof line, file)) {
        float level;
        unsigned muted;
        char uid[512];
        if (sscanf(line, "%a %u %511[^\n]", &level, &muted, uid) != 3) continue;
        for (UInt32 i = 0; i < count; i++) {
            char deviceUID[512];
            if (!UID(devices[i], deviceUID, sizeof deviceUID) || strcmp(uid, deviceUID) != 0) continue;
            Float32 current = 0;
            UInt32 currentMuted = 0, size = 4;
            AudioObjectGetPropertyData(devices[i], &volume, 0, NULL, &size, &current);
            size = 4;
            AudioObjectGetPropertyData(devices[i], &mute, 0, NULL, &size, &currentMuted);
            if (current != level) AudioObjectSetPropertyData(devices[i], &volume, 0, NULL, 4, &level);
            if (currentMuted != muted) {
                UInt32 value = muted;
                AudioObjectSetPropertyData(devices[i], &mute, 0, NULL, 4, &value);
            }
        }
    }
    fclose(file);
    return 0;
}
