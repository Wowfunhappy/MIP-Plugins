# WFHDictionary

A MIP plugin for OS X 10.9 Mavericks with two changes:

- **"No results found" is a link.** In the Lookup popover (Look Up,
  Command-Control-D, a three-finger tap), "No results found" links to the
  Dictionary application, like the heading of a section with a match.
- **Dictionary uses your proxy.** The Dictionary application fetches Wikipedia
  through the proxies set in System Preferences > Network > Advanced > Proxies,
  rather than connecting directly.

Clicking "No results found" opens Dictionary searching for the same term and
closes the popover, just as clicking a heading such as "Dictionary" does. It
highlights the way the heading does: the text turns black and the pointer
becomes a pointing hand while over it, and a light grey background shows while
the mouse button is down. Dragging off before releasing cancels the click. At
rest the popover looks exactly as it does without the plugin.

## Build and install

Requires MIP and the Xcode command-line tools. From this repository:

```sh
./WFHDictionary/build.sh
sudo mkdir -p /usr/share/mip/Bundles
sudo ditto WFHDictionary/build/WFHDictionary.bundle /usr/share/mip/Bundles/WFHDictionary.bundle
sudo chown -R root:wheel /usr/share/mip/Bundles/WFHDictionary.bundle
```

The plugin loads into every app (it targets `com.apple.AppKit`), so quit and
reopen an app for its Lookup popover to get the link, and quit and reopen
Dictionary for the proxy settings. The build script only
builds. It produces an i386 + x86_64 bundle that also supports garbage
collection, using the clang that `tools/gc-clang.sh` provides. Lookup.framework
itself cannot load into garbage-collected apps on this system, so there the
plugin stays idle.

To uninstall, remove `/usr/share/mip/Bundles/WFHDictionary.bundle` and reopen
your apps.

## How it works

The popover comes from Lookup.framework, a private framework that is loaded
into an app the first time something is looked up: by AppKit with
`-[NSBundle load]`, or by WebKit (Safari, Mail and other web views) with
`dlopen`. The plugin installs its hook as the framework loads, either way,
using dyld's per-image "initialized" notification
(`dyld_register_image_state_change_handler`), and logs
`[WFHDictionary] Installed` to Console.

- **Headings.** Each heading is an `LUTitleLink`: a borderless `NSButton`
  whose text turns from grey to black on rollover, with a pointing-hand cursor.
  Its action opens the module's `-moreURL`
  (`x-dictionary:d:<term>:<dictionary identifier>`) with `NSWorkspace`, then
  calls `+[LULookupDefinitionModule hideDefinition]`.
- **The no-results text.** "No results found" is an `NSTextField` in
  `LUNoResultsViewController`'s no-results view.
  `-[LUResultsViewController refreshView]` is the only method that shows or
  hides that view. After each refresh, the plugin gives the field the class
  `WFHDictionaryNoResultsField`, an `NSTextField` subclass with no instance
  variables of its own, so the field still draws its own text.
- **Where the link goes.** It uses the URL that the heading of the popover's
  first dictionary would use: the first local dictionary if there is one,
  otherwise a network one such as Wikipedia. Dictionary opens on the term in
  its "All" view, showing "No entries found."
- **Active area.** The clickable area is the frame a heading with that text
  would have: a borderless button sized to the text, centred on it. In
  localizations where the text wraps, the whole field is clickable. A button
  cell configured like the heading's draws the pressed background.

The hook is installed only if all the private classes and methods it uses
exist, with the expected signature for `-refreshView`. Otherwise it logs
`[WFHDictionary] Lookup.framework is not the expected version` and leaves
Lookup unchanged. These are Mavericks private APIs; later macOS versions have
not been validated.

### Proxy settings in Dictionary

DictionaryServices makes Dictionary's Wikipedia requests with
`CFReadStreamCreateForHTTPRequest`. A stream made that way uses no proxy unless
it is given one, and DictionaryServices gives it none. In Dictionary
(`com.apple.Dictionary`) the plugin hooks that function with MIP's
`MSHookFunction` when it loads, and gives each new stream the system's proxy
settings: `CFNetworkCopySystemProxySettings()`, set as
`kCFStreamPropertyHTTPProxy`, which takes that dictionary as it is. It logs
`[WFHDictionary] Installed system proxy settings` to Console. Other apps'
streams are left alone.

The Lookup popover's Wikipedia section is fetched by `com.apple.lookupd`, a
background agent that MIP does not load into, so those requests keep
connecting directly.

## Verification

```sh
./WFHDictionary/tests/run.sh
```

The harness runs off screen, with the real Lookup.framework and the real hook,
as 64-bit and 32-bit processes, loading the framework the way AppKit does and
the way WebKit does. It looks up a word with no results and checks that:

- the hook installs as the framework loads;
- the no-results field changes class but the "Searching…" field does not;
- at rest, the view renders pixel-for-pixel the same as Lookup's own field;
- rollover changes only the text, to black;
- the pressed background has the extent of the active area and the same colour
  as a pressed heading;
- the link is the first local dictionary's heading URL, and there is no link
  outside the presenter's popover;
- clicks behave like button clicks (dragging off cancels; releasing inside
  opens the URL once and hides the popover), with `-[NSWorkspace openURL:]`
  and `+hideDefinition` recorded instead of performed;
- the field returns to its standard look on hiding and on a refresh when the
  pointer is not over it.

Then it checks the proxy hook: it is not installed outside Dictionary; once
installed as Dictionary installs it, each new HTTP stream carries exactly the
system's proxy settings, where one made before it carries none. No setting is
changed, so this runs against whatever proxies are configured, and does not
send a request through a proxy.

The lookup still asks Wikipedia (through lookupd) before reporting no results.
The harness carries its own copy of the plugin, so it runs as an app whose
bundle identifier, `Wowfunhappy.WFHDictionary.Tests`, is in the plugin's
`MIPExcludedBundleNames`; MIP keeps an installed WFHDictionary out of it.
