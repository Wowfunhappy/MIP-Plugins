# iWorkScripting
More AppleScript for Pages 5, Keynote 6 and Numbers 3 on OS X 10.9.

The 2013 versions of the iWork apps came with a small scripting dictionary: you can make a document and put text in it, move a shape, fill a table, and not a great deal more. This plugin adds the rest of what a script needs to read a document properly and to write one:

- **Text**: bold, italic, underline, strikethrough, superscript and subscript, capitalization, tracking, background color, links; alignment, indents, line spacing, space before and after, tab stops and the other paragraph settings; `attribute run`s; the named paragraph, character and list styles of a document, as properties of text and as objects of their own that can be changed, made and deleted; list levels.
- **Editing text**: `set characters 5 thru 9 of …` replaces those characters (it used to set each of them in turn, and make a mess), `delete` works on ranges and on `every … whose …`, and `make new paragraph at after paragraph 3 of …` puts text in the middle of other text. A range of characters the app hands back (the selection, say) can be kept in a variable and worked on as one piece of text. A script's edits leave the user's selection where it was.
- **Items** (shapes, text boxes, images, lines, groups): fill, stroke and shadow; the kind of a shape and of the ends of a line; text inset, columns and vertical alignment; `make` for lines and groups and with `at`; `move` for front to back order and ungrouping; `duplicate`.
- **Tables**: formulas (`formula` can be set, `coordinate formula` reads one with cell coordinates rather than header names, `formula error` says what is wrong with one); a whole range read or written in one go (`value of range "A1:D50"` is a list of rows), with each cell keeping its format; `fill down` and the like; `paste style`; sorting by several columns; bold and italic; borders; decimal places, currency, date and duration formats and the other details of a cell's format; pop-up menus; hidden rows and columns; merged ranges; rows and columns made with `make`; comments on cells.
- **Charts**: the type of a chart, its data, titles, legend, axes and series; charts made from data, or in Numbers from the cells of a table.
- **Pages**: page size and margins; columns; sections with their headers, footers and page numbering; page, column and section breaks; footnotes; tables of contents; comments; change tracking, with `accept` and `reject`; items made at a place in the text (`make new table at after paragraph 12 of body text of …`) or moved there; whether an item stays on its page, moves with the text or is inline, and how text wraps around it.
- **Keynote**: wide slides (`make new document with properties {document theme:theme "White", width:1920, height:1080}` gets the theme's wide masters); `move` for slides, their indent in the navigator and their backgrounds; a settable current slide and the selection; builds; comments on slides; links on items and to slides; movies and audio clips made from files; renaming master slides and making items on them; PDFs with presenter notes.
- **Numbers**: `make`, `move` and `duplicate` for sheets; print settings of a sheet; the selection; reading items of a sheet that isn't showing, without switching to it.

Colors go in and come out as the same numbers (`{65535, 0, 0}` read back was `{64633, 466, 1797}`).

## Using it

A script gets at the new terms through a script library, one per app, which holds the app's whole dictionary, old terms and new:

```applescript
tell application "Pages"
	using terms from script "Pages Scripting"
		tell body text of document 1
			set paragraph style of paragraph 1 to "Title"
			set bold of word 2 of paragraph 3 to true
			make new paragraph at end with data "The end." with properties {alignment:center}
		end tell
	end using terms from
end tell
```

`tell` goes outside and `using terms from` inside. The libraries are `Pages Scripting`, `Keynote Scripting` and `Numbers Scripting`. To read the dictionary, open a library in AppleScript Editor with File ▸ Open Dictionary… (or drag it onto the Editor's icon).

Why a library: AppleScript reads an app's dictionary from the app on disk, not from the app as it runs, so what a plugin adds to the running app is invisible to it. The library is the same dictionary with the additions, and `using terms from` tells AppleScript to compile the block with that dictionary instead. Scripts written without it work as they always did.

## Build and install

    ./build.sh

Copy `build/iWorkScripting.bundle` into `/usr/share/mip/Bundles/`, and the three `build/… Scripting.scptd` into `/Library/Script Libraries/` (make the folder if it isn't there), then relaunch the apps. The libraries are put together from the copies of the apps in `/Applications`, so build on a Mac that has them.

`tests/` has a script per area; each makes a document, tries every term and returns "OK". `tests/run.sh` builds, installs and runs them all. `tests/terminology.py` checks the dictionaries for terms that AppleScript couldn't tell apart.

## Notes

- Lengths are in points, as elsewhere in iWork's dictionary; opacity and the like are percentages; angles are degrees.
- A paragraph, to iWork, doesn't include the paragraph break that ends it. `delete paragraph 3` takes the break along.
- AppleScript's `return` is a carriage return, which iWork keeps as it is and then counts as part of the paragraph before it. Text set from a script has its carriage returns made into line feeds, which is what the Return key types.
- Reading the `position`, `width` or `height` of an item no longer selects it, or shows its slide or sheet.
- Change tracking needs a name for the changes to be made under. iWork asks for one, in a dialog, the first time; a script can't answer that, so if no name has been set the plugin sets it to the user's full name.
