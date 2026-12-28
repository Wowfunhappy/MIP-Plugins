# FusionRunInBackground
Adds **Move to Background** to VMware Fusion's Virtual Machine menu, below Pause. It closes the front virtual machine's window and leaves the virtual machine running. Fusion stays open, and when you quit it, the virtual machine keeps running.

- To get the window back while Fusion is open, open the virtual machine from the Virtual Machine Library. After quitting Fusion, open it again: it opens a window for each virtual machine that is running.
- Virtual machines you haven't sent to the background are suspended or powered off when Fusion quits, according to Fusion's preferences. So is one whose window you have opened again.
- When you log out, restart or shut down the Mac with Fusion open, it suspends the virtual machines it has in the background along with the rest.
- If Fusion has quit, it isn't there to suspend a background virtual machine when you log out or shut down the Mac. Suspend or shut it down first, as with one started by `vmrun start … nogui`.

Fusion itself has a **Run in Background** button, in the dialog it shows when you close a window with “Confirm before closing” on. That only closes the window: the virtual machine still stops when Fusion quits.

Written for Fusion 8.5.10. In a version that lacks the classes it uses, it does nothing.

## Build and install

    ./build.sh

Copy `build/FusionRunInBackground.bundle` into `/usr/share/mip/Bundles/` and relaunch Fusion.

Run `./tests/run.sh` to check the menu item and quitting against stand-in classes, and the hooks against the installed Fusion's executable. Fusion doesn't launch, and a running one isn't affected.
