-- Numbers: sheets.
-- Makes a document, checks everything Numbers.m adds, closes the document without saving.
-- Returns "OK", or fails with an error that names the check.

on check(what, actual, expected)
	if actual is not expected then
		set AppleScript's text item delimiters to ", "
		set message to "Numbers test, " & what & ": expected {" & (expected as text) & "} but got {" & (actual as text) & "}"
		set AppleScript's text item delimiters to ""
		error message
	end if
end check

tell application "Numbers"
	using terms from script "Numbers Scripting"
		set D to make new document
		try
			set name of sheet 1 of D to "One"
			
			-- New sheets go where "at" says, in or out of a tell block.
			make new sheet at end of sheets of D with properties {name:"Last"}
			tell D to make new sheet at beginning of sheets with properties {name:"First"}
			make new sheet at after sheet "One" of D with properties {name:"Two"}
			make new sheet at before sheet "Last" of D with properties {name:"Three"}
			-- Without "at", Numbers puts the sheet after the active one.
			tell D to make new sheet with properties {name:"Plain"}
			move sheet "Plain" of D to end of sheets of D
			my check("make at", name of sheets of D, {"First", "One", "Two", "Three", "Last", "Plain"})
			
			-- move
			move sheet "Plain" of D to beginning of sheets of D
			my check("move to beginning", name of sheets of D, {"Plain", "First", "One", "Two", "Three", "Last"})
			move sheet 1 of D to end of sheets of D
			my check("move to end", name of sheets of D, {"First", "One", "Two", "Three", "Last", "Plain"})
			move sheet "Three" of D to before sheet "One" of D
			my check("move before", name of sheets of D, {"First", "Three", "One", "Two", "Last", "Plain"})
			move sheet "Three" of D to after sheet "Two" of D
			my check("move after", name of sheets of D, {"First", "One", "Two", "Three", "Last", "Plain"})
			move sheet "Two" of D to after sheet "Two" of D
			my check("move to itself", name of sheets of D, {"First", "One", "Two", "Three", "Last", "Plain"})
			
			-- duplicate
			set value of cell "B2" of table 1 of sheet "One" of D to 42
			duplicate sheet "One" of D
			my check("duplicate", count of sheets of D, 7)
			my check("the copy follows", name of sheet 2 of D, "One")
			my check("the copy's content", value of cell "B2" of table 1 of sheet 3 of D, 42.0)
			duplicate sheet "One" of D to end of sheets of D with properties {name:"Copy"}
			my check("duplicate to end", name of last sheet of D, "Copy")
			duplicate sheet "Copy" of D to beginning of sheets of D with properties {name:"Copy 2"}
			my check("duplicate to beginning", name of sheet 1 of D, "Copy 2")
			my check("the copy's content again", value of cell "B2" of table 1 of sheet "Copy 2" of D, 42.0)
			try
				duplicate sheet "One" of D with properties {name:"Copy"}
				error "Numbers test, duplicate with a name in use: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			my check("nothing duplicated", count of sheets of D, 9)
			
			-- delete, and the active sheet
			delete sheet "Copy 2" of D
			my check("delete", name of sheet 1 of D, "First")
			set active sheet of D to sheet "Last" of D
			my check("active sheet", name of active sheet of D, "Last")
			
			-- page settings
			set S to sheet "One" of D
			my check("page settings", {content scale, auto fit, page orientation} of S, {missing value, true, portrait orientation})
			set content scale of S to 75
			set page orientation of S to landscape orientation
			my check("page settings changed", {content scale, auto fit, page orientation} of S, {75.0, false, landscape orientation})
			set auto fit of S to true
			set page orientation of S to portrait orientation
			my check("page settings back", {content scale, auto fit, page orientation} of S, {missing value, true, portrait orientation})
			set auto fit of S to false
			my check("auto fit off", auto fit of S, false)
			try
				set content scale of S to 0
				error "Numbers test, content scale 0: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			set p to properties of S
			my check("properties", {name of p, auto fit of p, page orientation of p}, {"One", false, portrait orientation})
		on error message number n
			close D saving no
			error message number n
		end try
		close D saving no
	end using terms from
end tell
return "OK"
