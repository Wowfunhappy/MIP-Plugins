# WFHCalendar

A MIP plugin for Calendar 7.0 (1841.1) on OS X 10.9.5, with two changes to
the event inspector:

- **45 minutes of travel time.** The travel time menu lists 45 minutes
  between 30 minutes and 1 hour. Events that already have 45 minutes of
  travel time show it as the selected choice.
- **15 and 45 minute event durations.** Clicking into an event's end time
  lists suggested end times with the resulting durations. The list is
  15 minutes, 30 minutes, 45 minutes, 1 hour, 1.5 hours, 2 hours,
  2.5 hours and 3 hours. Clicking a suggestion or moving to it with
  Down Arrow sets the end time, as with Calendar's own suggestions.

The new titles come from Calendar's own duration formatting, so they follow
the system language. Calendar's existing labels are unchanged.

## Build and install

Requires MIP and the Xcode command-line tools. From this repository:

```sh
./WFHCalendar/build.sh
sudo mkdir -p /usr/share/mip/Bundles
sudo ditto WFHCalendar/build/WFHCalendar.bundle /usr/share/mip/Bundles/WFHCalendar.bundle
sudo chown -R root:wheel /usr/share/mip/Bundles/WFHCalendar.bundle
```

Quit and reopen Calendar to load the plugin. The build script only builds;
it does not install the bundle or restart Calendar.

To uninstall, remove `/usr/share/mip/Bundles/WFHCalendar.bundle` and reopen
Calendar.

## Implementation and compatibility

The hooks follow the installed Calendar 1841.1 implementation:

- `IITravelTimeGadget` fills its popup from `InspectorViews.nib`, with tags
  5–10 for the presets, tag 4 for a duration without a preset and tag 11 for
  Custom…. WFHCalendar inserts a 45-minute item with tag 45 after the
  30-minute item, before `awakeFromNib` styles the menu.
  `-chooseTravelTime:` reads the minutes for tag 4 from the selected item's
  `representedObject` and commits them with undo, so choosing 45 minutes
  briefly gives the new item tag 4 and calls Calendar's method.
  `-updateTravelTimeButton` would show a 45-minute event in the tag 4 item;
  WFHCalendar selects the 45-minute item instead and records it as the last
  selected tag, which Calendar restores when Custom… is cancelled. Travel
  time from a start location keeps Calendar's route item.
- `IIDatePickerWithMiniCal` builds the end-time suggestions in several
  methods that each assume six half-hour steps. WFHCalendar replaces the
  duration labels, suggested times, row count, end time for a row, and the
  checkmark row with one list of eight offsets. It also sets the suggestion
  table and panel to eight 16-point rows instead of six, keeping Calendar's
  margins, and extends Down Arrow to the last row. Drawing the table can
  call `_updateSuggestionPanelSize` again from inside itself, so the heights
  are set outright rather than added to. Calendar's own labels and text
  attributes are reused.

Both features validate method signatures before installing. An unsupported
feature logs under `[WFHCalendar]` and stays disabled. Calendar's older
inspector, available only through a debug preference, is unchanged. This is
an x86_64 plugin using Mavericks private APIs; later Calendar versions have
not been validated. It does not read or change calendar data except through
Calendar's own travel time commit.

## Verification

```sh
./WFHCalendar/tests/run.sh
```

The runtime harness installs the real hooks on stand-in Calendar classes
that follow Calendar 1841.1's code, with real `CALDuration` formatting and
AppKit tables, panels and popups. It covers the menu order, title, styling
and action of the new item; choosing 45 minutes and re-choosing it; other
presets; existing events with 45 minutes, other durations and a start
location; cancelling Custom…; exception cleanup; the eight labels and times;
row count; row and checkmark offsets; panel geometry, including a table that
sizes itself to its rows and a resize that starts inside another resize; and
arrow keys. It does not launch Calendar or read or change your calendars.

Live UI checks remain after installing:

1. Open an event's inspector and click its travel time menu. Verify
   45 minutes sits between 30 minutes and 1 hour, styled like its
   neighbours. Choose it, close and reopen the inspector, and verify it is
   still selected. Undo, and verify the previous travel time returns.
2. Choose Custom…, cancel, and verify 45 minutes stays selected. Choose
   another preset and verify it behaves as before.
3. Click into the end time of a timed event. Verify the list shows eight
   rows from 15 minutes to 3 hours with correct times, the checkmark marks
   the current duration, and no row is clipped. Click 15 minutes and
   45 minutes and verify the end time changes. Use Down Arrow from the top
   to the last row.

These live UI checks are not performed by the runtime harness.
