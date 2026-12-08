# WFHNotes

A MIP plugin for Notes 2.0 (284) on OS X 10.9.5, with two changes:

- **Keep your search while opening and editing a result.** Clicking into a
  note keeps the search text and the filtered note list. Clear the search
  with its cancel button as usual. Creating a new note still clears the
  search so the new note can appear in the list.
- **Keep an empty minimal note open when closing the main window.** Create
  a blank note, double-click it in the list, then close the main window:
  the minimal window stays open so you can write in it later. This also
  works if the minimal window is minimized, or you select another note in
  the main window. Nonempty notes keep their existing behavior.

Blank drafts still receive Notes' normal cleanup once no other open minimal
window is using them. Explicitly deleting a note still works.

## Build and install

Requires MIP and the Xcode command-line tools. From this repository:

```sh
./WFHNotes/build.sh
sudo mkdir -p /usr/share/mip/Bundles
sudo ditto WFHNotes/build/WFHNotes.bundle /usr/share/mip/Bundles/WFHNotes.bundle
sudo chown -R root:wheel /usr/share/mip/Bundles/WFHNotes.bundle
```

Quit and reopen Notes to load the plugin. The build script only builds;
it does not install the bundle or restart Notes.

To uninstall, remove `/usr/share/mip/Bundles/WFHNotes.bundle` and reopen Notes.

## Implementation and compatibility

The hooks follow the installed Notes 284 implementation:

- `-[PadViewController webViewDidBeginEditing:]` clears its parent array
  controller's filter even when an existing note gains focus. WFHNotes
  suppresses that synchronous `setFilterPredicate:nil` call on
  `NoteListArrayController` when the editor already represents a note.
  The predicate binding preserves both the list and search field. Other
  filter changes, including search cancellation and new-note creation,
  retain their native behavior. The override is local to Notes' subclass;
  `NSArrayController` itself is unchanged.
- `-[PadViewController _finalizeCurrentEditingSession]` commits editing and
  auto-trashes blank new notes. If another open `SingleNoteWindowController`
  is editing that same note, WFHNotes suppresses only the finalizer's
  `-[NFNote undoablyMoveToTrash]` call for that note. The remaining commit
  and cleanup code runs normally. Without this protection, moving the
  draft to trash makes its minimal window close automatically.

Both features validate method signatures before installing. An unsupported
feature logs under `[WFHNotes]` and stays disabled. This is an x86_64 plugin
using Mavericks private APIs; later Notes versions have not been validated.
It does not access note databases directly or change account settings.

## Verification

```sh
./WFHNotes/tests/run.sh
```

The runtime harness installs the real hooks on stand-in Notes classes and
uses real `NSArrayController` filtering. It covers retained filtering and
selection, clearing searches, an empty editor, nested callbacks, exception
cleanup, blank and nonempty drafts, minimized and closed windows, another
note's window, closing the last editor, and explicit deletion. It does not
launch Notes or read or change your notes.

The bundle and harness build on 10.9.5. Live UI checks remain after installing:

1. Search All Notes for a term with multiple results. Select different results,
   click into their editors, and type. Confirm the query and filtered list
   remain. Clear the query with the cancel button and verify all notes return.
2. Create a new note while a search is active; verify it appears and is editable.
3. Create an empty note, double-click it to open its minimal window, and close
   the main window without typing. Verify the minimal window stays open and
   accepts text. Repeat with the minimal window minimized, and with a nonempty
   note. Reopen the main window and verify the text you entered is there.
4. With a disposable blank note, check that closing its last editor still
   allows native blank-draft cleanup, and explicitly deleting a note still
   closes its minimal window.

These live UI checks are not performed by the runtime harness.
