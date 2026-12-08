# Snow Leopard scroll bars for Mavericks

A plugin that gives OS X 10.9 the scroll bars of Mac OS X 10.6: arrows, rounded track,
and the Aqua thumb whose stripes stay put while the thumb slides over them. It covers
Cocoa apps, Carbon apps and web content (Safari pages, WebViews), and puts 10.6's
"Place scroll arrows:" setting back in System Preferences.

It is a MIP bundle. It also still loads as a SIMBL plugin, but sandboxed processes such
as Safari's page content can't read the SIMBL plugin folders, so install it in MIP's
`Bundles` folder.

## Build and install

Install MIP first. Then, with a Mac OS X 10.6 install DVD mounted at
`/Volumes/Mac OS X Install DVD` (or pass its path to `extract.sh`):

    ./extract.sh          # once: makes build/assets/ (see below)
    ./build.sh            # builds build/SnowLeopardScrollBars.bundle (i386 + x86_64)

and copy `build/SnowLeopardScrollBars.bundle` into `/usr/share/mip/Bundles/`. Relaunch an
app to pick it up. To uninstall, delete it from there.

`extract.sh` makes the 2x arrow images from the system's `Extras2.rsrc`
(`hidpi/glyphs.py`) and reads 10.6's "Place scroll arrows:" text, in each of 10.6's
languages, from the DVD's packages (`arrowstrings.py`). It needs the DVD's language
packages as well as `Essentials.pkg`.

## Settings

- **System Preferences > General > Show scroll bars**
  - *When scrolling*: the plugin does nothing; you get Mavericks' overlay scroll bars.
  - *Automatically* or *Always*: Snow Leopard scroll bars. Snow Leopard had no overlay
    style, so with *Automatically* the plugin always chooses the classic style. Changing
    the setting applies to running apps straight away.
- **System Preferences > General > Place scroll arrows**: *Together* or *At top and
  bottom*, as on 10.6 (disabled with overlay scroll bars). Two more arrangements can be
  set with `defaults`:

      defaults write -g AppleScrollBarVariant DoubleMin    # together at the top/left
      defaults write -g AppleScrollBarVariant DoubleBoth   # both at both ends

  (*Together* is `DoubleMax`, *At top and bottom* is `Single`.) Changes apply to running
  apps straight away.
- *Click in the scroll bar to* and the Blue/Graphite appearance work as usual.

## How it works

| File | Contents |
| --- | --- |
| `SLDraw.m` | 10.6 geometry and painting, ported from AppKit 1038 (10.6.3), driven by a small state struct |
| `SLScrollBars.m` | `NSScroller` hooks, scroller style handling, setup |
| `SLWebKit.m` | Web content (see below) |
| `SLCarbon.m` | Carbon scroll bars: HIToolbox still has 10.6's, behind its CoreUI switch |
| `SLSkinned.m` | Scrollers apps skin themselves (left alone if made for Lion's), plus Reminders and Aperture |
| `SLCalendar.m` | Calendar's Day and Week views, laid out for overlay scrollers |
| `SLPrefPane.m` | "Place scroll arrows:" in the General preference pane |
| `SLArt.m`, `ThemeTable.inc` | Reads the 10.6 artwork from HIToolbox's `Extras2.rsrc`, which Mavericks still ships unchanged |
| `ApertureArt/` | Aperture's full-screen scroll arrows, from an Aperture 3 that ran on 10.6 (Aperture 3.5 no longer has them) |

The scroll bar art is read from the system at run time. The moving stripes work as in
10.6: the thumb's middle is a pattern anchored to the scroll bar, and its caps come in
one variant per pattern phase. On Retina displays the art is drawn scaled up, as 10.6
did, except that the arrow triangles are drawn sharp from the 2x images `extract.sh`
makes.

A few app-specific details follow the surrounding design: Reminders keeps its narrow
pill thumb inset from both rounded track ends; Notes' note list and Contacts' person
list feather the top of their scroll bars; Safari's Downloads popover feathers both
ends over the same eight points as its content. Contacts' detail-pane scroll bar keeps
its standard ends.

Each file starts with a comment describing what it does in more detail.

### Web content

WebKit draws page scrollbars through `NSScrollerImp` and does its own layout and hit
testing. Since WebKit differs between versions, and Mavericks has WebKit backports,
`SLWebKit.m` uses no WebCore struct offsets or addresses. It works in layers that each
check what they need by name and switch themselves off if anything is missing:

| Layer | What it does | Needs | Without it |
| --- | --- | --- | --- |
| appearance | Snow Leopard track and thumb | AppKit's `NSScrollerImp` only | — |
| arrows | Turns WebCore's scroll arrows back on, with 10.6 geometry | Six `ScrollbarThemeMac` virtual methods (any of the three spellings WebKit has used), each exactly once in its vtable | No arrows; the thumb still lines up with WebKit's dragging |
| pressed | Lights the pressed arrow; moving onto the other arrow scrolls the other way; holding an arrow in the window's resize corner scrolls | `Scrollbar::setPressedPart` / `setHoveredPart`, hooked with MIP's `MSHookFunction` (and `Scrollbar::startTimerIfNeeded` for switching arrows) | Arrows don't light up or switch; an arrow in the resize corner only takes clicks |
| active | Inactive look in background windows | The window being drawn, or `FocusController::setActive(Internal)` | Always looks active |

Tested with Safari 9.1.3's WebKit (9601) and with Mavericks' original WebKit (9537),
in 64- and 32-bit processes. If a particular WebKit build misbehaves, layers can be
switched off individually:

    defaults write -g SLDisabledWebKitLayers -array arrows     # or appearance, pressed, active

## Limits

- Only AppKit 1265 (10.9.x) is hooked; elsewhere the plugin does nothing.
- Apps that draw their own scrollers keep them: skins made for Lion's arrowless scroll
  bars (Reminders aside), and pages that style their scrollbars with CSS
  (`::-webkit-scrollbar`).
- Changing `AppleScrollBarVariant` while a page is open takes effect on that page's
  next layout.
