-- Numbers: sheets, and the filters of tables.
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
			
			-- The rules of a table's filter.
			set T to table 1 of S
			set row count of T to 6
			set column count of T to 3
			set value of cell range of T to {{"Name", "Qty", "City"}, {"a", 1, "Rome"}, {"b", 2, "Oslo"}, {"c", 3, "Rome"}, {"d", 4, "Bern"}, {"e", 5, "Rome"}}
			my check("no filter", {count of filter rules of T, filter mode of T, filtered of T, filtered out of rows of T}, {0, all rules, false, {false, false, false, false, false, false}})
			set R to make new filter rule at end of filter rules of T with data cell "C2" of T
			my check("make filter rule", {class of R, name of column of R, enabled of R, name of R contains "Rome"}, {filter rule, "City", true, true})
			my check("a rule turns the filter on", filtered of T, true)
			my check("filtered out", filtered out of rows of T, {false, false, true, false, true, false})
			my check("filtered out rows are hidden", hidden of rows of T, {false, false, true, false, true, false})
			tell T to make new filter rule with data cell "B5"
			my check("rules of two columns", {count of filter rules of T, name of column of filter rule 2 of T}, {2, "Qty"})
			my check("all rules", filtered out of rows of T, {false, true, true, true, true, true})
			set filter mode of T to any rule
			my check("any rule", {filter mode of T, filtered out of rows of T}, {any rule, {false, false, true, false, false, false}})
			-- A second rule for a column goes with the first.
			make new filter rule at end of filter rules of T with data cell "C3" of T
			my check("rules of a column are together", name of column of filter rules of T, {"City", "City", "Qty"})
			my check("rules of a column are alternatives", filtered out of rows of T, {false, false, false, false, false, false})
			set filter mode of T to all rules
			my check("all rules again", filtered out of rows of T, {false, true, true, true, true, true})
			set enabled of filter rule 3 of T to false
			my check("rule not enabled", {enabled of filter rules of T, filtered out of rows of T}, {{true, true, false}, {false, false, false, false, true, false}})
			set p to properties of filter rule 3 of T
			my check("properties of a rule", {class of p, enabled of p, name of column of p}, {filter rule, false, "Qty"})
			set hidden of row 2 of T to true
			my check("hidden by hand is not filtered out", {filtered out of row 2 of T, hidden of row 2 of T}, {false, true})
			set hidden of row 2 of T to false
			set enabled of filter rule 3 of T to true
			delete filter rule 1 of T
			my check("delete filter rule", {count of filter rules of T, filtered out of rows of T}, {2, {false, true, true, true, true, true}})
			set filtered of T to false
			my check("filter off", {filtered of T, filtered out of rows of T, count of filter rules of T}, {false, {false, false, false, false, false, false}, 2})
			delete every filter rule of T
			my check("delete every filter rule", count of filter rules of T, 0)
			try
				make new filter rule at end of filter rules of T with data "Rome"
				error "Numbers test, filter rule without a cell: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			set locked of T to true
			try
				make new filter rule at end of filter rules of T with data cell "C2" of T
				error "Numbers test, filter rule of a locked table: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			set locked of T to false
		on error message number n
			close D saving no
			error message number n
		end try
		close D saving no
	end using terms from
end tell
return "OK"
