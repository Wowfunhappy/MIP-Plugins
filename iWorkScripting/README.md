# iWorkScripting
More AppleScript for Pages 5, Keynote 6 and Numbers 3 on OS X 10.9.

The 2013 versions of the iWork apps came with a small scripting dictionary: you can make a document and put text in it, move a shape, fill a table, and not a great deal more. This plugin adds the rest of what a script needs to read a document properly and to write one:

- **Text**: bold, italic, underline, strikethrough, superscript and subscript, capitalization, tracking, background color, shadow, links; alignment, indents, line spacing, space before and after, tab stops (and the default spacing and decimal character), borders and rules, and the other paragraph settings; `attribute run`s; the named paragraph, character and list styles of a document, as properties of text and as objects of their own that can be changed, made and deleted; a list style's bullets or numbers at each level, and numbering that restarts or continues; the words the spell checker would underline, with its suggestions.
- **Editing text**: `set characters 5 thru 9 of …` replaces those characters (it used to set each of them in turn, and make a mess), `delete` works on ranges and on `every … whose …`, and `make new paragraph at after paragraph 3 of …` puts text in the middle of other text. A range of characters the app hands back (the selection, say) can be kept in a variable and worked on as one piece of text, and `set bold of selection of document 1 to true` works as written. Setting a template's placeholder text replaces it as typing over it does. A script's edits leave the user's selection on the words it was on, and a cell the user is typing in stays open.
- **Items** (shapes, text boxes, images, lines, groups): fill, including gradients with several stops and image fills, stroke and shadow; the kind of a shape and of the ends of a line; text inset, columns and vertical alignment, and whether the text is cut off; the mask and the adjustments of an image (and the corners of a rounded mask), and its Instant Alpha; lines that connect two items; uniting, intersecting and subtracting shapes, and making a shape's points editable; the shape and image styles of a document; comments on items; placeholders; `make` for lines and groups and with `at`; `move` for front to back order and ungrouping; `duplicate`. Making, sizing, moving, locking and deleting an item is one Undo step and leaves the selection and the window as they were.
- **Tables**: formulas (`formula` can be set, `coordinate formula` reads one with cell coordinates rather than header names, `formula error` says what is wrong with one); a whole range read or written in one go (`value of range "A1:D50"` is a list of rows), with each cell keeping its format; `fill down` and the like; `paste style`; sorting by several columns; conditional highlighting and filter rules; text in a cell formatted word by word; bold and italic; borders; gradient and image fills; decimal places, currency, date and duration formats, numeral systems, custom formats and the other details of a cell's format, with `format` saying what the cell shows; pop-up menus, sliders and steppers; table styles, outline, gridlines and alternating row color; hidden rows and columns; merged ranges; rows and columns made with `make`; comments on cells. A table is changed without selecting it.
- **Charts**: the type of a chart, its data, titles, legend, axes and series; charts made from data, or in Numbers from the cells of a table; series added and removed; trendlines and error bars; number formats, fonts and sizes of labels; tick marks, label angles and value labels; Chart Colors, textures, gradient and image fills, and opacity.
- **Documents**: passwords, Reduce File Size, and saving as a template or theme; the warnings the app showed when it opened a file; PDF image quality and passwords. A `scripting author` that comments and changes made by scripts are put under, so they can be told from the user's own.
- **Pages**: page size and margins; columns; sections with their headers, footers, page numbering and section masters; page, column and section breaks; footnotes and endnotes, and how they are numbered; date fields; tables of contents, with the styles they list; comments; change tracking, with `accept` and `reject`, and whether the document shows its markup; hyphenation and ligatures; table header rows repeated on each page; items made at a place in the text (`make new table at after paragraph 12 of body text of …`) or moved there; whether an item stays on its page, moves with the text or is inline, and how text wraps around it; the page that text is on, and where on it.
- **Keynote**: wide slides (`make new document with properties {document theme:theme "White", width:1920, height:1080}` gets the theme's wide masters); `move` for slides, their indent in the navigator, whether they are collapsed, and their backgrounds, all without changing the slide that shows; a settable current slide and the selection; Shrink Text to Fit, and how small it has made the text; builds with their options and steps, and motion paths; transitions with their options; comments on slides; links on items and to slides; movies and audio clips made from files; master slides, their layout settings and placeholders, and items made on them without leaving the slide; guides; the presentation type, soundtrack and recording; every option of the Export panel.
- **Numbers**: `make`, `move` and `duplicate` for sheets, without changing the sheet that shows; print setup of a sheet, with headers and footers and their page number and date fields, and a PDF of one sheet laid out as Print lays it out; the selection; items of a sheet that isn't showing read, made and changed without switching to it.

Colors go in and come out as the same numbers (`{65535, 0, 0}` read back was `{64633, 466, 1797}`). And what `properties` gives can be given back: `set properties of shape 2 to properties of shape 1` makes one item look like another, passing over the class, the parent and whatever doesn't apply.

## Using it

In AppleScript Editor, Automator and other apps, the new terms are part of each app's dictionary, along with the old:

```applescript
tell application "Pages"
	tell body text of document 1
		set paragraph style of paragraph 1 to "Title"
		set bold of word 2 of paragraph 3 to true
		make new paragraph at end with data "The end." with properties {alignment:center}
	end tell
end tell
```

To read the dictionary, choose File ▸ Open Dictionary… in AppleScript Editor and pick the app.

The command line tools are different. `osascript` compiles the script it is given before MIP loads the plugin into it, so the new terms are syntax errors there. Have it run the script with `run script`, which compiles later:

```sh
osascript -e 'run script POSIX file "/full/path/to/script.applescript"'
```

`osacompile` and `osadecompile` don't get the plugin at all. A script saved as compiled, from AppleScript Editor for instance, runs anywhere, `osascript` included.

How it works: AppleScript reads an app's dictionary from the app on disk, not from the app as it runs, and it does so in the app that compiles the script. So the plugin loads into every app, and adds its terms to the dictionaries of Pages 5, Keynote 6 and Numbers 3 as they are read (`Dictionary.c`). On a Mac without the plugin, a compiled script shows the new terms as codes, such as `«class pBld»` for `bold`.

## Build and install

    ./build.sh

Copy `build/iWorkScripting.bundle` into `/usr/share/mip/Bundles/`, then relaunch the iWork apps and AppleScript Editor.

`tests/` has a script per area; each makes a document, tries every term and returns "OK". `tests/run.sh` builds, installs and runs them all. `tests/terminology.py` checks the dictionaries for terms that AppleScript couldn't tell apart.

## Notes

- Lengths are in points, as elsewhere in iWork's dictionary; opacity and the like are percentages; angles are degrees.
- A paragraph, to iWork, doesn't include the paragraph break that ends it. `delete paragraph 3` takes the break along.
- `delete`, `duplicate` and `move` sent to a property that names an element of a document act on that element: `delete current slide of document 1` deletes the slide shown, as `delete slide 3 of document 1` does, and the same goes for `active sheet`, the `parent` of an item, the `row` of a cell and the like. Deleting a property for something an object uses (its paragraph style, base slide, theme or template) doesn't delete that thing; it is refused, and the error says to set the property instead. Text that is a property (`body text`, `object text`, `presenter notes`, a header) is emptied.
- AppleScript's `return` is a carriage return, which iWork keeps as it is and then counts as part of the paragraph before it. Text set from a script has its carriage returns made into line feeds, which is what the Return key types.
- Reading or setting the `position`, `width` or `height` of an item no longer selects it, or shows its slide or sheet.
- A comment a script makes isn't opened in a popover, as one added in the window is; it shows by its marker.
- Change tracking needs a name for the changes to be made under. iWork asks for one, in a dialog, the first time; a script can't answer that, so if no name has been set the plugin sets it to the user's full name.
