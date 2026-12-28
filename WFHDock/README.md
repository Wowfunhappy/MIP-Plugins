# WFH Dock

A MIP plugin for the OS X 10.9.5 Dock and Finder, with no settings.

- Right-click or Control-click a file or folder in an expanded Fan or Grid stack to show
  a context menu for it, with these commands where they apply to the item:

  > Open<br>
  > Open With ▸
  >
  > Move to Trash
  >
  > Get Info<br>
  > Quick Look “Foo”<br>
  > Share ▸
  >
  > Copy “Foo”
  >
  > Services ▸

  Quick Look uses the stack's own preview, the one the space bar shows. Finder
  builds, validates and performs the other commands. Nested folders use the
  item in the current stack level.
- Launchpad activation is blocked, including its Dock icon/application,
  keyboard shortcut, hot corner and trackpad gesture. Dashboard and Mission
  Control retain their own behavior.

Stacks keep their existing presentation, including the original List stacks.
Right-click menus are supported in Fan and Grid; the original List menu is
left unchanged.

The file context menu uses the same native dark material as an original List
stack, with a triangular callout pointing to the clicked file's icon. Its
position adapts to the file's display and available screen space. Holding
Option does not change the commands.

When the final menu frame lies diagonally from the file, no triangle is shown.
Other layouts retain the native edge callout. Submenus use the same native
spacing as List stacks, and dynamically populated menus such as Services use
the same dark styling. Highlighted rows fill the visible menu body, including
when a corner layout suppresses the triangle.

The stack stays open while Finder handles the context menu. The clicked item
uses Dock's keyboard-selection highlight. The stack closes when the menu
finishes, whether you choose a command, click outside the menu, or press Escape.
Quick Look is the exception: the stack stays open behind the preview and takes
the keyboard again, so the arrow keys preview other files, and the space bar or
Escape closes the preview.
The front application stays in front unless a command shows something in Finder.
Dock does not respond to right-clicks in a stack while a preview is open.
Right-clicking or Control-clicking another file in the same open stack replaces
the menu and moves the highlight to that file, keeping the stack open. A click
on the background or a synthetic Finder item still dismisses normally.
Ordinary clicks and drags retain Dock's
behavior. Synthetic items such as Open in Finder, More in Finder and Back are
not treated as files. The context menu of the stack's Dock icon itself stays
Dock's menu.

## Build and install

Requires MIP and the Xcode command-line tools. From this repository:

```sh
./WFHDock/build.sh
sudo mkdir -p /usr/share/mip/Bundles
sudo ditto WFHDock/build/WFHDock.bundle /usr/share/mip/Bundles/WFHDock.bundle
sudo chown -R root:wheel /usr/share/mip/Bundles/WFHDock.bundle
killall Finder
killall Dock
```

The build script only builds the bundle. Both hosts need restarting: Finder
provides the context-menu service, and Dock handles clicks and Launchpad.
WFHDock can coexist with WFHFinder.

To uninstall, remove `/usr/share/mip/Bundles/WFHDock.bundle` and restart Finder
and Dock again. Launchpad returns. The
plugin leaves Launchpad's application, Dock tile, database and saved shortcut
and gesture preferences in place.

## Implementation and compatibility

- `DOCKStackExpandedHandler` receives secondary clicks. The expanded layer
  maps the clicked item layer to its index, and the current data source
  provides its `previewURL`. No hovered index, displayed filename or Finder
  selection is used to guess which file was clicked.
- A secondary mouse-down sets the expanded layer's native `selectedIndex`,
  using the same highlight as keyboard navigation. At mouse-up, Dock removes
  the stack's modal input handler without hiding or collapsing the stack.
  A per-user local `CFMessagePort` sends Finder the path, original screen
  position and a unique request ID. Finder acknowledges before tracking the
  menu and sends a completion message when it closes.
- Dock closes the stack when Finder reports that the menu has finished.
  If the request fails or Finder exits, Dock restores the stack's modal handler.
- For Quick Look, the menu item only records the choice, and Finder reports it
  in place of the usual completion. Dock restores the stack's modal handler,
  selects the file by path and sends the stack's `keyDown:` a space, so Dock
  creates, updates and closes the preview itself. If the folder does not
  contain the file, Dock beeps and previews nothing. Finder's own
  `cmdQuickLook:` previews the selection of a Finder window, which need not
  include the clicked file.
- Removing the modal input handler sends the stack a mouse-exited event, which
  clears a Grid's selection, so Dock selects the clicked file again afterward.
- The request message's number identifies the protocol. If only one of Dock and
  Finder has been restarted after an update, the request is refused and the
  stack keeps working.
  Focus loss is ignored only for the stack currently handed off to Finder.
  Each session owns cleanup of its original stack, even after Dock changes its
  current-stack pointer. Input can be restored only while that stack still owns
  the current UI; otherwise the original stack closes by identity.
  Native stack expansion, stack dismissal and modal-handler takeover all end
  the session through this same cleanup path. Its token is invalidated before
  native callbacks run, so repeated or stale callbacks cannot affect a newer
  session. Native callbacks during handler removal can abort the handoff safely.
  Ending a session also sends Finder a cancellation request for that token,
  closing its menu or preventing a queued menu from appearing after takeover.
  A missing or busy Finder service never converts the click into Open.
- Finder captures the secondary mouse event that ends menu tracking and sends
  its position back with the original request ID. Dock hit-tests the held
  expanded layer in its superlayer's coordinates, as Dock's own event controller
  does, walking text/image sublayers to their owning file item.
  A valid same-stack target transfers the handoff to a new request ID, updates
  native selection and replaces the menu after mouse-button release. A short
  pending timer is owned and canceled by the same lifecycle cleanup as the menu;
  switching stacks or other input takeover cannot leave it behind.
- In Finder, `NodeCopyFromURL` creates a node and
  `+[TContextMenu contextMenuClickedOnNodes:event:clickedView:browserViewController:]`
  presents the native menu using the desktop's controller, or the front browser
  window's if there is no desktop window. The desktop gives commands the same
  surroundings whichever windows are open. Open in particular takes its window
  options from the controller, so a browser window's can navigate that window.
  Finder's context-menu state supplies the clicked node to its commands;
  no folder window is opened and the existing selection is not changed to
  construct the menu. The menu state and node references are released afterward.
- `WFHDockMenu.mm` reduces the completed Finder menu to the commands above,
  recognizing them by selector, and Open With and Share by the controllers that
  fill their submenus. The items remain Finder's own, with their localized
  titles and actions. AppKit adds Services when it presents the menu; a hook on
  its item threshold gives this menu a submenu however few services apply.
- Finder tracks the menu without being activated. `NSMenuWillSendActionNotification`
  activates it just before a command that needs it: Get Info, Share, Open With ▸
  Other, opening a folder, an alias or a file that no application opens, and
  moving a locked file, or one on a network volume, to the Trash. Finder asks
  about the last two, and an alert from a background Finder stays hidden.
- During this
  menu's tracking call only, it applies Dock's native `dock`/`dark` menu
  property and `_SetMenuCallout`, positioning the menu beside the actual file
  icon bounds supplied by Dock. Existing submenu properties are restored
  afterward. AppKit continues to handle menu tracking, submenus and commands;
  normal Finder menus keep their original presentation.
- MIP resolves HIToolbox's named popup frame function, without fixed
  addresses. The final popup frame suppresses the callout when the file lies
  diagonally beyond a menu corner. AppKit retains all menu interaction.
  Submenu positioning uses HIToolbox's native dark-menu calculation. Its parent
  row's horizontal bounds come from the actual laid-out menu view in screen
  coordinates, so an obsolete callout gutter cannot separate the windows.
  Native padding, choice of side and screen constraints are preserved at every
  submenu level.
  The scoped native background-style hook also covers Services menus created
  after the initial menu build.
- The root menu's row layout reads fresh native insets after callout placement.
  HIToolbox normally caches them; suppressing a corner triangle otherwise
  leaves its old gutter beside every highlight. Only the item-layout operation
  receives those updated insets. Native window and submenu placement keep
  their original frame measurements, including on the root menu. The owning
  frame is resolved during layout because native tracking can attach the rows
  after popup placement, or reparent them when reusing a menu. Only the actual
  root menu can update its callout and ownership state.
- Visibility and fluid-gesture hooks are installed only on `LPSpringboard`.
  Inherited methods receive local overrides, leaving the shared `Springboard`
  superclass and Dashboard unchanged. Launchpad's background model is not
  removed; the hooks prevent its interface from opening.

This is an x86_64 Mavericks plugin using private APIs. Hook signatures and
Finder's node-vector ABI are checked before use; unsupported components log
under `[WFHDock]` and remain disabled. Compatibility with later releases has
not been established. Dock and Finder must both be able to load MIP bundles.

## Verification

```sh
./WFHDock/tests/run.sh
```

The runtime harness exercises Objective-C hook installation, primary-click
and drag forwarding, both secondary-click sequences, Control released before
mouse-up, exact paths containing spaces and punctuation, message-port transport,
native selection, preserved stack visibility during menus, closing on completion,
input restoration on failure, stale completions,
rejected requests, Finder disconnection, absent Finder, signature rejection,
Launchpad blocking, Dashboard isolation and malformed requests. It uses mock
Dock objects and a temporary message port; it does not install the plugin or
modify the running Dock or Finder. A sandbox must allow local Mach port
registration to run the transport checks.

Quick Look checks cover the complete route from menu item to the stack's key
handler, a preview that is already open, folders whose contents change while
the menu is open, missing files, stale choices and stacks that lose the input.

Menu checks also cover the commands offered and their order with localized
titles and Option alternates, the identity, targets and submenus of Finder's
items, groups that do not apply, the Services threshold, which commands bring
Finder forward, ordinary-menu isolation, native dark properties and their
restoration, and callout placement along all four edges and on another display.
These checks do not display a menu or drive the UI.
They include the supplied corner-layout regression, all four diagonal
directions, late Services styling, and comparisons with native List-stack
submenu frames using isolated hierarchical menu views. The comparisons cover
left-opening menus, screen-edge flipping and another display. When MIP is
installed, its real hook
trampolines are exercised inside the test process only.
An offscreen AppKit menu regression reproduces the cached callout gutter on
all four edges, then compares actual row frames with native List menus at
multiple widths, including reflow without resizing. It also verifies that
shared frame measurements remain identical before and after the row correction,
so highlight changes cannot alter submenu attachment. The fixture supplies the
menu type normally available only during tracking, without opening a menu.
Combined rendering tests also create the real native menu-window hierarchy in
hidden windows. They compare rendered highlight extents with a native List-menu
reference while checking attachment through two submenu levels, stale parent
rectangles, deferred attachment, reused rows, retained/suppressed callouts,
left/right opening, screen-edge flipping and negative screen coordinates. The
same comparisons detect the original highlight gutter when its correction is
disabled. The test windows are never shown and no input is sent to the desktop.

Ownership tests use independently tracked stacks and cover opening another
stack before/after completion, modal takeover, native collapse, callbacks during
handler removal, repeated and stale completions, failure after ownership has
changed, and cancellation before presentation. Repeated transition sequences
assert that no expanded stack is left without native input or an active session.
Replacement tests cover native end-tracking events, file-label hit testing,
right-click and Ctrl-click button-release gating, stale completions, failed
replacement, synthetic items and takeover while a replacement is pending.

The bundle was built on 10.9.5, and the installed Dock/Finder method encodings
were inspected. Native menu tracking still requires a live desktop check after
installation:

1. In Fan and Grid, test right-click and Control-click on files, applications
   and folders, including a folder drilled into from Grid. Verify the stack
   stays visible and the clicked item has its keyboard-selection highlight.
   Check that the dark menu's triangle points to that file, including near
   screen edges, and that only the commands listed above appear, with and
   without Option held.
   In the corner case, verify that no triangle appears. Open Open With, Share and
   Services and verify that the child menu touches its parent and remains dark.
   Hover commands and compare the full-width highlight with the original List
   stack, including after the triangle has been suppressed near a corner.
   Confirm List stacks retain their original appearance and behavior.
2. With a different file selected in a Finder window, try every command and
   check that it acts on the clicked file and leaves that window alone, and that
   Finder comes forward only for its own windows. Open a folder, and check that
   it gets its own window. After Quick Look, check the arrow keys, the space bar
   and Escape. Repeat Copy with a Get Info window in front. Cancel with Escape
   and click outside the menu.
   Verify the stack closes too after choosing any command but Quick Look,
   pressing Escape, or clicking outside the menu. Reopen it and check arrow keys
   and ordinary clicks.
   Test Move to Trash only on a disposable file.
3. Confirm normal click-to-open, folder navigation, drags and synthetic Finder
   items still work. Repeat on another display and with no Finder windows open.
   Open a context menu, then open a different stack; only the new stack should
   remain. Repeat quickly, including a switch to an original List stack.
   Within one Fan/Grid stack, open a file's context menu and secondary-click a
   different file: the menu and highlight should switch without closing the
   stack. Repeat with Control-click and while holding the mouse button down.
4. Try Launchpad through its icon/application, assigned key, hot corner and
   pinch gesture. Confirm Mission Control and Dashboard still open and close.

These live UI checks have not been performed by the build or runtime harness.
