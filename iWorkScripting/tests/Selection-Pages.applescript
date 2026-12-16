-- The selection of a Pages document: set, then read back, for each kind of thing that can be selected.
-- Makes a document, checks the selection property, closes the document without saving.
-- Returns "OK", or fails with an error that names the check.

on check(what, actual, expected)
	if actual is not expected then error "Selection test, " & what & ": expected " & my show(expected) & " but got " & my show(actual)
end check

on show(x)
	try
		return "«" & (x as text) & "»"
	on error
		try
			set AppleScript's text item delimiters to ", "
			set t to "{" & (x as text) & "}"
			set AppleScript's text item delimiters to ""
			return t
		on error
			return "(a value that can't be shown)"
		end try
	end try
end show

-- The text that a reference to a range of characters stands for.
on joined(aRange)
	tell application "Pages" to set theCharacters to contents of aRange
	set AppleScript's text item delimiters to ""
	return theCharacters as text
end joined

tell application "Pages"
	using terms from script "Pages Scripting"
		set D to make new document
		try
			set body text of D to "Hello brave new world" & linefeed & "Second paragraph here"
			tell page 1 of D
				make new shape with properties {position:{100, 300}, width:120, height:80, object text:"Shape text"}
				make new line with properties {start point:{300, 300}, end point:{400, 350}}
				make new table with properties {position:{100, 450}}
			end tell
			make new footnote at end of paragraph 2 of body text of D with data "A footnote"
			set center header of section 1 of D to "Header text"

			-- Text of the body.
			set selection of D to words 2 thru 3 of body text of D
			set s to selection of D
			my check("words of the body", {my joined(s), character offset of s, length of s}, {"brave new", 7, 9})
			set bold of s to true
			my check("formatting the selection", bold of every word of paragraph 1 of body text of D, {false, true, true, false})
			set selection of D to word 2 of paragraph 2 of body text of D
			my check("a word of the body", {my joined(selection of D), (selection of D) as text}, {"paragraph", "paragraph"})
			set selection of D to paragraph 1 of body text of D
			my check("a paragraph", my joined(selection of D), "Hello brave new world")
			-- Text of another document is no selection of this one.
			set other to make new document
			set body text of other to "Other text"
			try
				set selection of D to word 1 of body text of other
				close other saving no
				error "Selection test, text of another document: no error" number 9999
			on error message number n
				if n is 9999 then error message
				close other saving no
				my check("text of another document refused", message contains "this document", true)
			end try
			my check("selection kept", my joined(selection of D), "Hello brave new world")
			set selection of D to characters 3 thru 4 of word 2 of body text of D
			my check("characters of a word", my joined(selection of D), "av")

			-- Just the insertion point: a place, which make takes.
			set selection of D to after word 1 of body text of D
			set thePlace to selection of D
			make new word at thePlace with data "!"
			my check("making text at the insertion point", paragraph 1 of body text of D as text, "Hello! brave new world")
			set selection of D to beginning of body text of D
			set thePlace to selection of D
			make new word at thePlace with data "Oh, "
			my check("the beginning", paragraph 1 of body text of D as text, "Oh, Hello! brave new world")
			set selection of D to end of paragraph 1 of body text of D
			set thePlace to selection of D
			make new character at thePlace with data "?"
			my check("the end of a paragraph", paragraph 1 of body text of D as text, "Oh, Hello! brave new world?")
			set selection of D to before word 2 of paragraph 2 of body text of D
			set thePlace to selection of D
			make new word at thePlace with data "short "
			my check("before a word", (words 1 thru 3 of paragraph 2 of body text of D) as text, "Secondshortparagraph")

			-- Text elsewhere.
			set selection of D to word 2 of object text of shape 1 of D
			my check("text of a shape", my joined(selection of D), "text")
			set s to selection of D
			set color of s to {65535, 0, 0}
			my check("formatting the selection in a shape", {color of word 2 of object text of shape 1 of D, color of word 1 of object text of shape 1 of D is {65535, 0, 0}}, {{65535, 0, 0}, false})
			set selection of D to characters 3 thru 6 of footnote 1 of body text of D
			my check("text of a footnote", my joined(selection of D), "foot")
			set selection of D to word 1 of center header of section 1 of D
			my check("text of a header", my joined(selection of D), "Header")
			set selection of D to end of center header of section 1 of D
			set thePlace to selection of D
			make new word at thePlace with data " here"
			my check("the insertion point in a header", center header of section 1 of D as text, "Header text here")

			-- Items.
			set selection of D to {shape 1 of D, line 1 of D}
			my check("items", selection of D, {shape 1 of page 1 of D, line 1 of page 1 of D})
			set selection of D to line 1 of page 1 of D
			my check("one item", selection of D, {line 1 of page 1 of D})
			set stroke width of (item 1 of (get selection of D)) to 3
			my check("changing the selected item", stroke width of line 1 of D, 3.0)

			-- Cells of a table.
			set selection of D to range "B2:C3" of table 1 of D
			my check("cells", {class of (get selection of D), name of (get selection of D), name of selection range of table 1 of D}, {range, "B2:C3", "B2:C3"})
			set selection of D to cell "A1" of table 1 of D
			my check("one cell", name of (get selection of D), "A1:A1")

			-- Nothing.
			set selection of D to {}
			my check("nothing", selection of D, {})
			try
				set selection of D to 5
				error "Selection test, selection set to a number: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			try
				set selection of D to page 1 of D
				error "Selection test, selection set to a page: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			my check("still nothing", selection of D, {})
			my check("selection in the properties of the document", selection of (get properties of D), {})

			-- What the plugin makes and changes leaves the selection as it was. (iWork's own make
			-- selects what it makes, and its own setters of width and height select the item.)
			tell page 1 of D
				set A to make new shape with properties {position:{100, 500}, width:60, height:60}
				set B to make new shape with properties {position:{250, 500}, width:60, height:60}
			end tell
			set selection of D to word 1 of paragraph 2 of body text of D
			set theSelection to {my joined(selection of D), character offset of (get selection of D)}
			tell page 1 of D
				make new line with properties {connected from:A, connected to:B, connection kind:curved connection}
				make new movie with properties {file name:POSIX file "/System/Library/Compositions/Fish.mov", position:{350, 500}}
			end tell
			duplicate A
			set item style of A to 3
			create item style A
			set shadow kind of B to contact shadow
			set placeholder of word 1 of paragraph 1 of body text of D to true
			set shadow of word 2 of paragraph 1 of body text of D to true
			unite shapes {A, B}
			my check("the selection after the plugin's commands", {my joined(selection of D), character offset of (get selection of D)}, theSelection)

			-- The selection follows its text when a script changes the text before it or in it, and stays when the change is after it.
			set body text of D to "One two three." & linefeed & "Four five six." & linefeed & "Seven eight nine."
			set selection of D to word 2 of paragraph 2 of body text of D
			make new footnote at end of paragraph 1 of body text of D with data "A note."
			my check("selection after a footnote before it", my joined(selection of D), "five")
			make new page number at end of paragraph 1 of body text of D
			my check("selection after a page number before it", my joined(selection of D), "five")
			make new page count at end of paragraph 1 of body text of D
			my check("selection after a page count before it", my joined(selection of D), "five")
			make new date field at end of paragraph 1 of body text of D
			my check("selection after a date before it", my joined(selection of D), "five")
			make new paragraph at before paragraph 1 of body text of D with data "Zero."
			my check("selection after a paragraph made before it", my joined(selection of D), "five")
			set word 1 of paragraph 2 of body text of D to "Uno, dos"
			my check("selection after a word set before it", my joined(selection of D), "five")
			make new word at end of paragraph 2 of body text of D with data " more"
			my check("selection after a word made before it", my joined(selection of D), "five")
			delete word 1 of paragraph 1 of body text of D
			my check("selection after a word deleted before it", my joined(selection of D), "five")
			make new section at before paragraph 3 of body text of D
			my check("selection after a section break before it", my joined(selection of D), "five")
			set word 1 of paragraph 4 of body text of D to "Seventy"
			my check("selection after a change after it", {my joined(selection of D), paragraph 3 of body text of D as text}, {"five", "Four five six."})
			set selection of D to words 2 thru 3 of paragraph 3 of body text of D
			set word 2 of paragraph 3 of body text of D to "FIVE!"
			my check("selection with a word in it changed", my joined(selection of D), "FIVE! six")
			set selection of D to word 3 of paragraph 3 of body text of D
			set word 3 of paragraph 3 of body text of D to "sixty"
			my check("selection set to other text", my joined(selection of D), "sixty")
			set selectedText to selection of D
			set contents of selectedText to "6 and 60"
			my check("selection set through the selection", {my joined(selection of D), paragraph 3 of body text of D as text}, {"6 and 60", "Four FIVE! 6 and 60."})
			set selection of D to before word 2 of paragraph 3 of body text of D
			set word 1 of paragraph 3 of body text of D to "Quatre"
			set thePlace to selection of D
			make new character at thePlace with data "|"
			my check("insertion point after a word set before it", paragraph 3 of body text of D as text, "Quatre |FIVE! 6 and 60.")
			set selection of D to word 2 of object text of shape 1 of D
			set word 1 of object text of shape 1 of D to "Shape's"
			my check("selection in a shape after a word set before it", my joined(selection of D), "text")

			-- None of this has brought Pages forward.
			my check("Pages in the background", frontmost, false)
		on error message number n
			close D saving no
			error message number n
		end try
		close D saving no
	end using terms from
end tell
return "OK"
