# NoLowBatteryWarnings

A MIP plugin for OS X Mavericks that removes Bluetooth keyboard, mouse, and
trackpad low battery warnings, including critical battery warnings and the
Bluetooth menu's low battery indicator. Suppression is unconditional, even at
0% or when a device does not report a percentage. There are no settings.

Based on the older SIMBL LowBatteryWarningThreshold plugin, with its percentage
thresholds and preferences removed. Battery percentages remain available in
the Bluetooth menu; the device's actual battery properties are not changed.
The Mac's own battery warnings are unaffected.

## Build and install

Run from this repository:

```sh
./NoLowBatteryWarnings/build.sh
sudo mkdir -p /usr/share/mip/Bundles
sudo ditto NoLowBatteryWarnings/build/NoLowBatteryWarnings.bundle /usr/share/mip/Bundles/NoLowBatteryWarnings.bundle
sudo chown -R root:wheel /usr/share/mip/Bundles/NoLowBatteryWarnings.bundle
```

Requires MIP and the Xcode command-line tools. Builds an x86_64 bundle for the
two 64-bit Mavericks host processes. The build script only builds the bundle.
Remove the older LowBatteryWarningThreshold plugin if it is still installed,
then log out and back in to activate both halves. Restarting SystemUIServer
alone only activates the menu indicator half.

To uninstall, remove `/usr/share/mip/Bundles/NoLowBatteryWarnings.bundle` and
log out and back in.

## How it works

In `loginwindow`, the plugin hooks
`-[DriverServices isActionCanceled:forMessage:withName:andService:]` and cancels
battery alerts identified by the message's `SuppressBatteryActions` flag or a
`LowBattery` action name (including critical variants). Other actions retain
their original cancellation behavior, even while the peripheral battery is
low. This covers the warning path used for bezels, dialogs, and Notification
Center alerts.

In `SystemUIServer`, `-[AppleBluetoothHIDDevice batteryLow]` and
`batteryDangerouslyLow` return `NO`, hiding the menu's low battery state without
altering the reported percentage.

MIP targets only these two processes. The plugin installs immediately when the
classes are available and observes subsequent bundle loads for classes loaded
later. It checks private method signatures before replacing them and logs
successful hook installation to Console under `[NoLowBatteryWarnings]`.
These are Mavericks private APIs; compatibility with later macOS versions is
not established.
