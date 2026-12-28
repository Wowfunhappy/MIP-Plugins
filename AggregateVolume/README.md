# AggregateVolume

A MIP plugin for OS X Mavericks that gives aggregate devices and Multi-Output
Devices a volume and mute, for every app that asks CoreAudio for a device's
volume: the volume menu, the volume and mute keys (and their bezel), the
Output tab of Sound preferences, AppleScript's volume commands
(`set volume output volume 40`, `set volume output muted true`,
`get volume settings`, `set volume 3`) wherever a script runs, and any other
app.

## How the volume works

An aggregate device is made of other devices, each with its own volume. The
plugin gives the aggregate one volume that moves them together:

- The aggregate's volume is that of its loudest device.
- Changing it sets the loudest device to the new volume and the others in
  proportion, so their mix stays the same. With the headphones at full volume
  and the speakers at half, turning the aggregate down to 40% puts the
  headphones at 40% and the speakers at 20%.
- **To set the mix**, change the devices themselves: in Audio MIDI Setup,
  select each device in the list and set its volume in the Output tab. (Or
  pick it as the output in Sound preferences, set it, and pick the aggregate
  again.) The next change to the aggregate's volume keeps the new mix.
- The mix is remembered, so turning the volume all the way down and back up
  brings it back as it was, and stepping the volume up and down doesn't wear
  it away. A device that's unplugged keeps its place in the mix for when it's
  back; while it's away, the loudest device left takes the aggregate's
  volume. When a device is in the aggregate for the first time, the next
  change takes the devices' present volumes as the mix.
- Mute mutes every device in the aggregate that has a mute control, and the
  aggregate shows as muted when all of them are.
- A device with no volume control (HDMI or digital out, for instance) plays
  at its fixed level, as it does on its own. When no device in the aggregate
  has a volume control, the aggregate's volume stays unavailable.
- Each device keeps its own left/right balance; the aggregate has no balance
  control.

The aggregate presents that one volume in every form CoreAudio has for an
output volume, so an app finds it however it asks:

- the virtual master volume (`kAudioHardwareServiceDeviceProperty_VirtualMasterVolume`);
- the volume scalar and the volume in decibels, with its decibel range and the
  conversions between the two, on the master element and on each of the
  aggregate's output channels alike (setting any of them sets the one volume);
- mute, likewise on every element.

Decibels are those of the loudest device's own volume control. Listeners for
any of these hear of a change to any of the devices, and of devices coming
and going.

The mix is stored in the preferences domain `Wowfunhappy.AggregateVolume`,
under the aggregate's UID. `defaults delete Wowfunhappy.AggregateVolume`
forgets it; the devices' present volumes then become the mix. An app in the
App Sandbox has preferences of its own and can't read the stored mix: when
one changes the aggregate's volume, it takes the devices' present proportion
as the mix, so raising the volume from silence there sets the devices alike.

AppleScript and the volume keys also set the volume and mute of the device
that plays alert sounds when that's a different device ("Play sound effects
through" in Sound preferences), as they do without this plugin.

### What doesn't see it

- Audio MIDI Setup shows an aggregate's composition, not a volume; that is
  where each device's own volume is set.
- An aggregate's input volume.
- Processes MIP doesn't load into: those without AppKit or HIToolbox, such as
  daemons and most command-line tools (osascript does load AppKit).
- Code that finds volume controls as control objects
  (`kAudioObjectPropertyControlList`), or listens with the deprecated
  `AudioDeviceAddPropertyListener`.

## Build and install

    ./build.sh
    sudo ditto build/AggregateVolume.bundle /usr/share/mip/Bundles/AggregateVolume.bundle
    sudo chown -R root:wheel /usr/share/mip/Bundles/AggregateVolume.bundle

Requires MIP, the Xcode command-line tools, and the clang that
`../tools/gc-clang.sh` downloads (some apps, System Preferences among them,
use garbage collection). The plugin loads into each app as it opens:

- **Volume menu**: `killall SystemUIServer` (it restarts by itself).
- **Volume and mute keys**: log out and back in, which restarts loginwindow.
  (When MIP loads the plugin into a loginwindow that is already running, as it
  can at startup, the plugin has BezelServices, which handles the keys, look at
  the output device afresh, so that it finds the aggregate's volume.)
- **Any other app**, Sound preferences included: quit and reopen it.
  osascript picks it up at once.

To uninstall, remove `/usr/share/mip/Bundles/AggregateVolume.bundle`, then do
the same. Should loginwindow ever fail to start with it, so that you can't log
in, remove the bundle from another Mac over SSH, or in single-user mode
(hold ⌘S at startup, then `mount -uw /` and
`rm -rf /usr/share/mip/Bundles/AggregateVolume.bundle`).

## Tests

    ./tests/run.sh

- The logic against a stand-in CoreAudio, with and without garbage collection:
  each form of the volume, through each set of functions, the mix, mute, and
  listeners.
- The import rebinding against the installed SystemUIServer, BezelServices,
  Sound preferences and StandardAdditions files.
- The built bundle inside stand-ins for loginwindow, System Preferences and
  other apps, 32-bit, 64-bit and garbage-collected, and in loginwindow's case
  loaded both before and after BezelServices. These drive BezelServices'
  and Sound preferences' own volume code, AppleScript's volume commands, and
  every way an app can ask CoreAudio for a volume (AudioObject,
  AudioHardwareService and AudioDevice functions, each form, and listeners of
  each kind), on a private aggregate made of two built-in outputs, which no
  other process sees.

Those two outputs' volumes and mutes change during the test and are put back
afterwards, however the test ends. Nothing else can be changed:
`tests/Guard.c`, inserted into each of those processes, refuses every other
change to an audio device, whichever image makes it. That includes the
installed copy of the plugin, which MIP also loads into them. Before changing
anything, each test checks that the guard covers every copy of the plugin in
it, and stops if not. The default output isn't changed.

## How it works

MIP loads the plugin into every app (every process with AppKit or HIToolbox,
loginwindow and SystemUIServer included). In each, it redirects the calls that
every image linking CoreAudio or AudioToolbox makes to CoreAudio's property
functions: the `AudioObject…` functions (properties and both kinds of
listener), the `AudioHardwareService…` functions, and the deprecated
`AudioDevice{Get,Set}Property` and `AudioDeviceGetPropertyInfo`. It does this
by rewriting each image's symbol pointers, whether the image is already loaded
or loads later. CoreAudio itself, libraries that interpose functions, and the
plugin are left as they are. This takes a fraction of a millisecond as an app opens.

The redirected calls behave exactly like CoreAudio's, except on an aggregate
device without an output volume or mute of its own. There, the plugin answers
for the forms of volume and mute above from the aggregate's active
subdevices. A listener for one of them has a relay added to each subdevice,
which calls it with the aggregate and the address it listened for; the relays
follow the subdevices as they come and go.

These are Mavericks' private implementation details; compatibility with later
versions of OS X is not established.
