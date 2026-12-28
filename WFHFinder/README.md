# WFH Finder

A MIP plugin for the OS X 10.9.5 Finder:

- **Dragging out of /Applications moves**, as from any other folder. Stock Finder makes an
  alias when you drag anything out of the Applications folder (or a folder inside it) to
  somewhere outside it; that special case is gone. Nothing else changes: Go > Applications,
  the sidebar and toolbar items, the Open With chooser and so on still use /Applications.
  This covers drags out of the Dock's Applications stack too: where a drop lands in a Finder
  window or on the desktop, Finder decides what it does, so nothing needs loading into the
  Dock.
- **New windows and tabs open where you are.** File > New Finder Window (⌘N), File > New Tab
  (⌘T) and the tab bar's + open the folder of the Finder window you're in, rather than the
  "New Finder windows show" location. That location is still used when you aren't in a
  Finder window with a folder: another app or the desktop is active, no window is open, or
  the window shows All My Files, AirDrop, Computer or search results. New Finder Window in
  the Dock's Finder menu always opens it.
- **A spinner shows while a folder loads.** When a folder takes more than half a second to
  load (a network share, a slow disk), a spinner appears in the middle of the window until it
  has loaded. Clicks and scrolling go through it. When the delay is Finder itself working
  through a very large local folder, Finder can't draw anything until it's done, so no spinner
  appears.
- **The list under Cover Flow stays whole.** In stock Finder, when a Cover Flow window with a
  tall Cover Flow pane gets shorter in one big step (leaving full screen, zooming, a quick drag
  of the window's edge), the list's scroll view ends up taller than the list, with its column
  headers and the top of its scroll bar hidden behind the Cover Flow pane. With WFH Finder the
  Cover Flow pane gets shorter, leaving the list at least Finder's own minimum height (128
  points, the limit for dragging the divider too). As in Finder, the Cover Flow pane keeps that
  height when the window grows again.

## Build and install

    ./build.sh
    sudo cp -R build/WFHFinder.bundle /usr/share/mip/Bundles/
    killall Finder

To uninstall, delete `/usr/share/mip/Bundles/WFHFinder.bundle` and relaunch Finder.

`tests/run.sh` builds and runs the Cover Flow layout tests: stand-ins for Finder's Cover Flow
classes, laid out by AppKit, with and without WFH Finder's layout. Nothing is loaded into Finder.

## How it works

See the comment at the top of `WFHFinder.mm`. In short:

- The alias rule lives in Finder's C++ drop code, which asks a cached accessor for the
  Applications folder (the same accessor reads the `ApplicationsFolder` default, which is
  why setting that default has side effects). The accessor is hooked with MIP's
  `MSHookFunction` and answers "no folder" only when called from the drop code, identified
  by its return address.
- New windows and tabs ask `+[TGlobalWindowController defaultWindowTarget]` where to open.
  ZKSwizzle hooks on `-cmdNewFileViewer:` and `-[TBrowserWindowController newTab]` make it
  answer with the current window's folder while they run, and only then.
- The spinner follows `-[TBrowserContainerController setIsPopulationInProgress:]`. It's placed
  over the file view in the container's view, not inside the scrolling browser view, so it
  stays centred in the visible area.
- Cover Flow's split view, `TFlowSplitView`, lays out its two panes in `-adjustSubviews`. Finder's
  version keeps the Cover Flow height and compares the list with its minimum as it was before
  the resize, so a big shrink gives the list's container a negative height; AppKit stops
  shrinking the scroll view inside at zero, and the difference stays as extra height once the
  list gets its minimum back. A ZKSwizzle hook replaces it with the same layout checked against
  the new height, using Finder's limits (`+flowViewMinHeight`, `-minimumViewSize`).

## Limits

- The drag fix uses addresses in Finder 10.9.5 (build 10.9.5). It checks the code at both
  addresses before hooking and stays off (logging "WFH Finder: ..." to the console) if they
  don't match, so on another Finder build only the new window/tab, spinner and Cover Flow
  parts work.
- 64-bit only, like Finder.
