-- Numbers: sheets, the filters of tables, and the selection of a document.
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

on makeDate(y, m, d, h, min)
	set t to current date
	set day of t to 1
	set year of t to y
	set month of t to m
	set day of t to d
	set time of t to h * 3600 + min * 60
	return t
end makeDate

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

			-- Sheets made, duplicated, moved and deleted leave the sheet shown and the selection as they were. The
			-- sheet shown, deleted, is followed by the one before it, as when the user deletes it.
			set sheetCount to count of sheets of D
			set active sheet of D to sheet "One" of D
			set selection range of table 1 of sheet "One" of D to range "B2:C3" of table 1 of sheet "One" of D
			make new sheet at end of sheets of D with properties {name:"Kept"}
			duplicate sheet "Two" of D to beginning of sheets of D with properties {name:"Kept too"}
			move sheet "Kept" of D to after sheet "First" of D
			my check("the sheet shown kept: making, duplicating, moving", {name of active sheet of D, name of selection range of table 1 of sheet "One" of D}, {"One", "B2:C3"})
			delete sheet "Kept" of D
			delete sheet "Kept too" of D
			my check("the sheet shown kept: deleting", {name of active sheet of D, name of selection range of table 1 of sheet "One" of D, count of sheets of D}, {"One", "B2:C3", sheetCount})
			make new sheet at after sheet "One" of D with properties {name:"Gone"}
			set active sheet of D to sheet "Gone" of D
			delete sheet "Gone" of D
			my check("the sheet shown, deleted", {name of active sheet of D, count of sheets of D}, {"One", sheetCount})
			-- The active sheet is the sheet shown: delete, duplicate and move act on it, as on the sheet by its name.
			make new sheet at after sheet "One" of D with properties {name:"Gone"}
			set active sheet of D to sheet "Gone" of D
			duplicate active sheet of D
			my check("the active sheet duplicated", {name of active sheet of D, count of sheets of D}, {"Gone", sheetCount + 2})
			set theNames to name of sheets of D
			repeat with i from 1 to count of theNames
				if item i of theNames is "Gone" then set goneIndex to i
			end repeat
			delete sheet (goneIndex + 1) of D
			move active sheet of D to end of sheets of D
			my check("the active sheet moved", {name of last sheet of D, name of active sheet of D}, {"Gone", "Gone"})
			move active sheet of D to after sheet "One" of D
			delete active sheet of D
			my check("the active sheet deleted", {name of active sheet of D, count of sheets of D, name of sheets of D contains "Gone"}, {"One", sheetCount, false})
			try
				delete document template of D
				error "Numbers test, delete the document template: no error" number 9999
			on error message number n
				if n is 9999 then error message
				my check("delete the document template", {n, message}, {-10003, "The document template of a document can’t be deleted."})
			end try
			set active sheet of D to sheet "Last" of D
			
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

			-- The rest of Print Setup: page order, page numbers, margins, header and footer, repeated table headers.
			my check("print setup", {page order, page number start} of S, {down then across, missing value})
			set footer0 to footer margin of S
			set page order of S to across then down
			set page number start of S to 5
			set top margin of S to 30
			set left margin of S to 40
			set header margin of S to 10
			my check("print setup changed", {page order, page number start, top margin, left margin, header margin, footer margin} of S, {across then down, 5, 30.0, 40.0, 10.0, footer0})
			set page number start of S to missing value
			my check("page numbers go on", page number start of S, missing value)
			try
				set left margin of S to 2000
				error "Numbers test, margin too wide: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			set center header of S to "Report"
			set right footer of S to "Draft"
			my check("header and footer", {center header of S as text, right footer of S as text, left header of S as text}, {"Report", "Draft", ""})
			-- Insert > Page Number, Page Count, Date & Time in a header or footer.
			my check("the page number of a new sheet", count page numbers of center footer of S, 1)
			set selection range of table 1 of S to range "B2" of table 1 of S
			set left header of S to "Page "
			set pageNumber to make new page number at end of left header of S
			make new page count at end of left header of S
			my check("page number and count", {class of pageNumber, count page numbers of left header of S, count page counts of left header of S, id of (left header of S as text)}, {page number, 1, 1, {80, 97, 103, 101, 32, 65532, 65532}})
			set theDate to make new date field at end of right header of S
			my check("a date", {class of theDate, date style of theDate, time style of theDate, date format of theDate}, {date field, full, none, "EEEE, MMMM d, y"})
			set field date of theDate to my makeDate(2014, 1, 2, 13, 30)
			set date style of theDate to short
			set time style of theDate to short
			my check("a date changed", {right header of S as text, field date of date field 1 of right header of S}, {"1/2/14, 1:30 PM", my makeDate(2014, 1, 2, 13, 30)})
			try
				set date style of theDate to none
				set time style of theDate to none
				error "Numbers test, a date with no style: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			my check("a time alone", right header of S as text, "1:30 PM")
			-- Update All: every date of the document gets one date, each in its own styles.
			make new date field at end of right footer of S
			update date fields D to my makeDate(2015, 6, 7, 8, 9)
			my check("update date fields", {field date of date field 1 of right header of S, field date of date field 1 of right footer of S, right header of S as text, right footer of S as text}, {my makeDate(2015, 6, 7, 8, 9), my makeDate(2015, 6, 7, 8, 9), "8:09 AM", "DraftSunday, June 7, 2015"})
			delete date field 1 of right footer of S
			delete page count 1 of left header of S
			delete date field 1 of right header of S
			my check("fields deleted", {count page counts of left header of S, count date fields of right header of S, right header of S as text}, {0, 0, ""})
			-- A date made with its properties.
			set theDate to make new date field at end of right header of S with properties {field date:my makeDate(2014, 1, 2, 13, 30), date style:short, time style:short}
			my check("a date made with properties", {right header of S as text, date style of theDate}, {"1/2/14, 1:30 PM", short})
			delete theDate
			my check("selection after the fields", name of selection range of table 1 of S, "B2:B2")
			set active sheet of D to sheet "Last" of D
			make new page number at end of left footer of S
			set theDate to make new date field at end of left footer of S
			set date style of theDate to long
			my check("fields on a sheet that isn't showing", {name of active sheet of D, count page numbers of left footer of S, date style of date field 1 of left footer of S}, {"Last", 1, long})
			delete every date field of left footer of S
			delete page number 1 of left footer of S
			my check("left footer emptied", left footer of S as text, "")
			set headers repeated of S to false
			my check("headers not repeated", {headers repeated of S, header rows repeated of table 1 of S, header columns repeated of table 1 of S}, {false, false, false})
			set headers repeated of S to true
			my check("headers repeated", {headers repeated of S, header rows repeated of table 1 of S}, {true, true})
			set paper0 to paper name of D
			set paper name of D to "A4"
			my check("paper", {paper name of D, round (get page width of D), round (get page height of D)}, {"A4", 595, 842})
			set paper name of D to "na-letter"
			my check("paper by its system name", {round (get page width of D), round (get page height of D)}, {612, 792})
			try
				set paper name of D to "No Such Paper"
				error "Numbers test, no such paper: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			set printer0 to target printer of D
			set target printer of D to missing value
			my check("any printer", target printer of D, missing value)
			my check("prints the sheet shown", prints all sheets of D, false)
			set prints all sheets of D to true
			my check("prints all sheets", prints all sheets of D, true)
			set prints all sheets of D to false
			try
				set target printer of D to "No Such Printer"
				error "Numbers test, no such printer: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			set page order of S to down then across
			
			-- The rules of a table's filter.
			set T to table 1 of S
			set row count of T to 6
			set column count of T to 3
			set value of cell range of T to {{"Name", "Qty", "City"}, {"a", 1, "Rome"}, {"b", 2, "Oslo"}, {"c", 3, "Rome"}, {"d", 4, "Bern"}, {"e", 5, "Rome"}}
			my check("no filter", {count of filter rules of T, filter mode of T, filtered of T, filtered out of rows of T}, {0, all rules, false, {false, false, false, false, false, false}})
			set R to make new filter rule at end of filter rules of T with data cell "C2" of T
			my check("make filter rule", {class of R, name of column of R, enabled of R, name of R contains "Rome"}, {filter rule, "C", true, true})
			-- The column of a rule is given by its coordinates, which stay as they are
			-- when the header changes; the header still finds the column.
			my check("names of columns and rows are coordinates", {name of every column of T, name of row 2 of T, name of column "City" of T}, {{"A", "B", "C"}, "2", "C"})
			set value of cell "C1" of T to "Town"
			my check("column of a rule after the header changed", {name of column of R, value of cell 1 of column of R}, {"C", "Town"})
			set value of cell "C1" of T to "City"
			my check("a rule turns the filter on", filtered of T, true)
			my check("filtered out", filtered out of rows of T, {false, false, true, false, true, false})
			my check("filtered out rows are hidden", hidden of rows of T, {false, false, true, false, true, false})
			tell T to make new filter rule with data cell "B5"
			my check("rules of two columns", {count of filter rules of T, name of column of filter rule 2 of T}, {2, "B"})
			my check("all rules", filtered out of rows of T, {false, true, true, true, true, true})
			set filter mode of T to any rule
			my check("any rule", {filter mode of T, filtered out of rows of T}, {any rule, {false, false, true, false, false, false}})
			-- A second rule for a column goes with the first.
			make new filter rule at end of filter rules of T with data cell "C3" of T
			my check("rules of a column are together", name of column of filter rules of T, {"C", "C", "B"})
			my check("rules of a column are alternatives", filtered out of rows of T, {false, false, false, false, false, false})
			set filter mode of T to all rules
			my check("all rules again", filtered out of rows of T, {false, true, true, true, true, true})
			set enabled of filter rule 3 of T to false
			my check("rule not enabled", {enabled of filter rules of T, filtered out of rows of T}, {{true, true, false}, {false, false, false, false, true, false}})
			set p to properties of filter rule 3 of T
			my check("properties of a rule", {class of p, enabled of p, name of column of p}, {filter rule, false, "B"})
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
			
			-- Rules with the conditions of the Sort & Filter pane, on any column.
			delete every filter rule of T
			set R to make new filter rule at end of filter rules of T with properties {column:column 2 of T, condition:number greater than, value:2}
			my check("filter rule with a condition", {condition of R, value of R, second value of R, unit of R, name of column of R, enabled of R}, {number greater than, 2, missing value, missing value, "B", true})
			my check("filter rule condition", filtered out of rows of T, {false, true, true, false, false, false})
			set value of R to 3
			my check("filter rule value", {value of R, filtered out of rows of T}, {3, {false, true, true, true, false, false}})
			set condition of R to number less than or equal to
			my check("filter rule condition changed", {condition of R, value of R, filtered out of rows of T}, {number less than or equal to, 3, {false, false, false, false, true, true}})
			set properties of R to {condition:number between, value:2, second value:4}
			my check("filter rule between", {second value of R, filtered out of rows of T}, {4, {false, true, false, false, false, true}})
			set enabled of R to false
			set value of R to 1
			my check("a changed rule stays off", {enabled of R, value of R, filtered out of rows of T}, {false, 1, {false, false, false, false, false, false}})
			set properties of R to {value:2, enabled:true}
			set R2 to make new filter rule at end of filter rules of T with properties {column:column 3 of T, condition:text equal to, value:"Rome"}
			my check("text filter rule", {condition of R2, value of R2, name of column of R2, name of R2}, {text equal to, "Rome", "C", name of R2})
			my check("two conditions", filtered out of rows of T, {false, true, true, false, true, true})
			set filter mode of T to any rule
			my check("either condition", filtered out of rows of T, {false, false, false, false, false, false})
			set filter mode of T to all rules
			set p to properties of R2
			my check("properties of a rule with a condition", {class of p, condition of p, value of p, name of column of p}, {filter rule, text equal to, "Rome", "C"})
			set R3 to make new filter rule at end of filter rules of T with properties {column:column 2 of T, condition:number in top, value:2, unit:percent}
			my check("top filter rule", {condition of R3, value of R3, unit of R3}, {number in top, 2, percent})
			set R4 to make new filter rule at end of filter rules of T with properties {column:column 1 of T, condition:date in last, value:2, unit:calendar weeks, enabled:false}
			my check("date filter rule", {condition of R4, value of R4, unit of R4, ago of R4, enabled of R4}, {date in last, 2, calendar weeks, false, false})
			set Q to make new filter rule at end of filter rules of T with data cell "C3" of T
			my check("quick filter rule", {condition of Q, value of Q}, {text equal to, "Oslo"})
			try
				make new filter rule at end of filter rules of T with properties {column:column 2 of T, condition:number greater than, value:cell "B2" of T}
				error "Numbers test, filter rule with a cell as value: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			try
				make new filter rule at end of filter rules of T with properties {condition:number greater than, value:2}
				error "Numbers test, filter rule without a column: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			try
				make new filter rule at end of filter rules of T with properties {column:column 2 of T, condition:text containing, value:2}
				error "Numbers test, filter rule with a value of the wrong kind: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			my check("no rule made by mistake", count of filter rules of T, 5)

			-- While the filter is on, rows can't be added, as in the window.
			delete every filter rule of T
			set R to make new filter rule at end of filter rules of T with properties {column:column 2 of T, condition:number less than, value:4}
			my check("filter for the cells of hidden rows", filtered out of rows of T, {false, false, false, false, true, true})
			repeat with way in {"add row below", "row count", "make new row"}
				set way to contents of way
				try
					if way is "add row below" then add row below row 3 of T
					if way is "row count" then set row count of T to 8
					if way is "make new row" then make new row at end of rows of T
					error "Numbers test, " & way & " while filtered: no error" number 9999
				on error message number n
					if n is 9999 then error message
					my check(way & " while filtered", message contains "filtered", true)
				end try
			end repeat
			my check("no row added while filtered", row count of T, 6)
			-- Formats and highlight rules pass over the rows the filter hides, as
			-- the inspector does with cells selected across them; values reach them.
			set italic of range "A2:A6" of T to true
			my check("formatting passes over filtered out rows", italic of cells of range "A2:A6" of T, {true, true, true, false, false})
			make new highlight rule at end of highlight rules of range "B2:B6" of T with properties {condition:number greater than, value:0, highlight style:green fill}
			my check("highlight rules pass over filtered out rows", {count highlight rules of cell "B2" of T, count highlight rules of cell "B6" of T}, {1, 0})
			set value of cell "A6" of T to missing value
			clear range "A5" of T
			my check("cells of filtered out rows are emptied", {value of cell "A5" of T, value of cell "A6" of T}, {missing value, missing value})
			set value of range "A5:A6" of T to {"d", "e"}
			set filtered of T to false
			add row below row 6 of T
			my check("rows are added once the filter is off", row count of T, 7)
			delete row 7 of T
			delete every highlight rule of range "B2:B6" of T
			set italic of range "A2:A6" of T to false

			-- The selection of the document: cells, text or items.
			delete every filter rule of T
			tell S
				set theShape to make new shape with properties {object text:"Hello brave new world", position:{400, 300}}
				set theBox to make new text item with properties {object text:"Words in a box", position:{400, 450}}
			end tell
			set selection of D to range "B2:C4" of T
			my check("select a range", {selection of D, name of selection range of T, name of active sheet of D}, {get range "B2:C4" of T, "B2:C4", "One"})
			set theCells to selection of D
			my check("the selection is a reference", value of theCells, {{1, "Rome"}, {2, "Oslo"}, {3, "Rome"}})
			set selection of D to cell "A1" of T
			my check("select a cell", selection of D, get range "A1:A1" of T)
			set selection of D to {range "A2:A3" of T, range "C5:C6" of T}
			my check("select ranges that are apart", selection of D, {get range "A2:A3" of T, get range "C5:C6" of T})
			set selection of D to column 2 of T
			my check("select a column", selection of D, get range "B1:B6" of T)
			-- Items, from the back.
			set selection of D to {theBox, theShape}
			my check("select items", selection of D, {theShape, theBox})
			set selection of D to theBox
			my check("select one item", selection of D, {theBox})
			set selection of D to T
			my check("select a table", selection of D, {T})
			-- Text of a shape, which a script can go on to use.
			set selection of D to characters 7 thru 11 of object text of theShape
			set theText to selection of D
			my check("select text", {theText as text, count of theText}, {"brave", 5})
			set selection of D to word 2 of object text of theBox
			my check("select a word", (selection of D) as text, "in")
			set selection of D to theText
			my check("select what was selected", (selection of D) as text, "brave")
			-- Properties and elements of the selection, directly: as they are of what it refers to.
			set bold of (selection of D) to true
			my check("bold of the selection", {bold of (selection of D), bold of word 1 of object text of theShape, bold of word 2 of object text of theShape}, {true, false, true})
			my check("characters of the selection", {count characters of (selection of D), character 1 of (selection of D)}, {5, "b"})
			-- Selected text follows its text when a script changes the text before it or in it.
			set theWords to object text of theShape
			set word 1 of object text of theShape to (word 1 of theWords) & "XY"
			my check("selection after a word set before it", {(selection of D) as text, character offset of (get selection of D)}, {"brave", 9})
			set word 2 of object text of theShape to "bold"
			my check("selection with its word changed", (selection of D) as text, "bold")
			set object text of theShape to theWords
			-- Just the insertion point: a place, which make takes.
			set selection of D to after word 1 of object text of theBox
			set thePlace to selection of D
			make new character at thePlace with data "!"
			my check("making text at the insertion point", object text of theBox as text, "Words! in a box")
			set selection of D to beginning of object text of theBox
			set thePlace to selection of D
			make new word at thePlace with data "Some "
			my check("the beginning of the text", object text of theBox as text, "Some Words! in a box")
			set object text of theBox to "Words in a box"
			set selection of D to characters 7 thru 11 of object text of theShape
			set selection of D to range "A5:B6" of T
			set value of (selection of D) to 7
			my check("value of the selection", {value of cell "A5" of T, value of cell "B6" of T, count cells of (selection of D)}, {7.0, 7.0, 4})
			set value of range "A5:B6" of T to {{"d", 4}, {"e", 5}}
			set selection of D to {theBox, theShape}
			set opacity of (selection of D) to 40
			my check("opacity of the selected items", {opacity of (selection of D), opacity of theBox}, {{40, 40}, 40})
			set selection of D to {}
			my check("select nothing", selection of D, {})
			-- Selecting something of another sheet shows that sheet.
			set selection of D to table 1 of sheet "Two" of D
			my check("select on another sheet", {selection of D, name of active sheet of D}, {{get table 1 of sheet "Two" of D}, "Two"})
			set selection of D to range "A1:B2" of T
			my check("and back", {selection of D, name of active sheet of D}, {get range "A1:B2" of T, "One"})
			-- Reading the document doesn't change it.
			set p to properties of D
			my check("selection in properties", {selection of p, selection of D}, {get range "A1:B2" of T, get range "A1:B2" of T})
			repeat with wrong in {{theShape, table 1 of sheet "Two" of D}, {theShape, cell "A1" of T}, {range "A1:B2" of T, range "A1:B2" of table 1 of sheet "Two" of D}, 3, "A1"}
				try
					set selection of D to contents of wrong
					error "Numbers test, selection that can't be: no error" number 9999
				on error message number n
					if n is 9999 then error message
				end try
			end repeat
			my check("selection unchanged by the errors", selection of D, get range "A1:B2" of T)
			set locked of theShape to true
			try
				set selection of D to word 1 of object text of theShape
				error "Numbers test, text of a locked shape selected: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			set locked of theShape to false
			
			-- Reading where an item of another sheet is, or setting it, leaves the window as it is.
			tell sheet "Two" of D
				set farText to make new text item with properties {object text:"Far away", position:{100, 120}}
				set farShape to make new shape with properties {position:{300, 300}, width:120, height:80}
				set farChart to make new chart with properties {position:{400, 50}}
			end tell
			set shownGeometry to {position of farText, width of farText, height of farText, rotation of farText, position of farChart, width of farChart, height of farChart}
			set selection of D to range "B2:B3" of T
			set hiddenGeometry to {position of farText, width of farText, height of farText, rotation of farText, position of farChart, width of farChart, height of farChart}
			set p to properties of farText
			set p to properties of farChart
			my check("geometry of items that aren't showing", hiddenGeometry, shownGeometry)
			my check("reading geometry keeps the sheet and the selection", {name of active sheet of D, selection of D}, {"One", get range "B2:B3" of T})
			set width of farText to 200
			set rotation of farText to 30
			set width of farChart to 300
			set height of farChart to 250
			set position of farChart to {410, 60}
			set width of farShape to 130
			set height of farShape to 90
			set locked of farShape to true
			my check("setting geometry keeps the sheet and the selection", {name of active sheet of D, selection of D}, {"One", get range "B2:B3" of T})
			my check("geometry set where it isn't showing", {width of farText, rotation of farText, width of farChart, height of farChart, position of farChart, width of farShape, height of farShape, locked of farShape}, {200, 30, 300, 250, {410, 60}, 130, 90, true})
			set locked of farShape to false
			set selection of D to {}
			set width of farShape to 140
			my check("with nothing selected", {name of active sheet of D, selection of D, width of farShape}, {"One", {}, 140})
			
			-- A formula's references to another sheet, as coordinates.
			set name of table 1 of sheet "Two" of D to "Rates"
			set value of range "A1:B2" of table "Rates" of sheet "Two" of D to {{"Item", "Rate"}, {"Tax", 0.5}}
			tell sheet "Three" of D to set name of table 1 to "Rates"
			set value of cell "B2" of table "Rates" of sheet "Three" of D to 0.25
			set row count of T to 8
			set formula of cell "C7" of T to "=B2*Two::Rates::B$2+Three::Rates::$B2"
			my check("formula across sheets", {coordinate formula of cell "C7" of T, value of cell "C7" of T}, {"=B2×Two::Rates::B$2+Three::Rates::$B2", 0.75})
			my check("its cells by their headers", formula of cell "C7" of T contains "Rate $Tax", true)
			set formula of cell "C8" of T to (get coordinate formula of cell "C7" of T)
			my check("coordinate formula across sheets, set back", {coordinate formula of cell "C8" of T, formula of cell "C8" of T, value of cell "C8" of T}, {"=B2×Two::Rates::B$2+Three::Rates::$B2", formula of cell "C7" of T, 0.75})
			my testFileMenu()
			my testExportPDF()
			my check("not brought to the front", frontmost, false)
		on error message number n
			close D saving no
			error message number n
		end try
		close D saving no
	end using terms from
end tell
return "OK"

-- File > Set Password and Change Password, saved and encrypted; File >
-- Advanced > Reduce File Size; and File > Save as Template.
on testFileMenu()
	set f to POSIX path of (path to temporary items) & "Numbers Test Password.numbers"
	set t to POSIX path of (path to temporary items) & "Numbers Test.nmbtemplate"
	do shell script "rm -rf " & quoted form of f & " " & quoted form of t
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set E to make new document
			try
				my check("no password", {password protected of E, password hint of E}, {false, missing value})
				change password E to "abc123" hint "letters and numbers"
				my check("password set", {password protected of E, password hint of E}, {true, "letters and numbers"})
				try
					change password E to "x"
					error "Numbers test, password changed without the old one" number 9999
				on error message number n
					if n is 9999 then error message
				end try
				try
					change password E to "x" old password "wrong"
					error "Numbers test, password changed with a wrong old one" number 9999
				on error message number n
					if n is 9999 then error message
				end try
				change password E to "def456" old password "abc123"
				my check("password changed, hint kept", {password protected of E, password hint of E}, {true, "letters and numbers"})
				save E in POSIX file f
				set E to document 1
				my check("saved encrypted", do shell script "cat " & quoted form of (f & "/.iwph"), "letters and numbers")
				remove password E old password "def456"
				my check("password removed", {password protected of E, password hint of E}, {false, missing value})
				save E
				my check("saved plain", do shell script "test -e " & quoted form of (f & "/.iwph") & " && echo encrypted || echo plain", "plain")

				-- A picture far bigger than it is shown.
				set I to make new image at sheet 1 of E with properties {file:POSIX file "/Library/Desktop Pictures/Zebras.jpg", position:{100, 300}, width:120}
				set saved to reduce file size E
				if saved ≤ 0 then error "Numbers test, reduce file size: nothing saved"
				my check("reduced already", reduce file size E, 0)
				my check("image as it was", width of I, 120)

				set theFile to save as template E in POSIX file t
				my check("template file", {POSIX path of theFile, (do shell script "test -d " & quoted form of t & " && echo yes")}, {t, "yes"})
				try
					save as template E in POSIX file f
					error "Numbers test, template file without .nmbtemplate" number 9999
				on error message number n
					if n is 9999 then error message
				end try
				try
					save as template E name "a/b"
					error "Numbers test, template name with a slash" number 9999
				on error message number n
					if n is 9999 then error message
				end try
				set theTemplate to save as template E name "Numbers Test Template"
				try
					my check("template in the Template Chooser", name of every template whose name is "Numbers Test Template", {"Numbers Test Template"})
					try
						save as template E name "Numbers Test Template"
						error "Numbers test, second template of the same name" number 9999
					on error message number n
						if n is 9999 then error message
					end try
				on error message number n
					do shell script "rm -rf " & quoted form of POSIX path of theTemplate
					error message number n
				end try
				do shell script "rm -rf " & quoted form of POSIX path of theTemplate
			on error message number n
				close E saving no
				do shell script "rm -rf " & quoted form of f & " " & quoted form of t
				error message number n
			end try
			close E saving no
		end using terms from
	end tell
	do shell script "rm -rf " & quoted form of f & " " & quoted form of t
end testFileMenu

-- A PDF of one sheet, and one with the pages that File > Print prints, as
-- Print Setup lays them out: a page orientation, a header and a content
-- scale of their own; the window keeps showing its sheet.
on testExportPDF()
	set f to POSIX path of (path to temporary items) & "Numbers Test PDF "
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set E to make new document
			try
				set name of sheet 1 of E to "Summary"
				set value of cell "A2" of table 1 of sheet 1 of E to "Summary only"
				set S to make new sheet at end of sheets of E with properties {name:"Data"}
				tell table 1 of S
					set row count to 160
					set column count to 14
					set value of cell "A2" to "Data first"
					set value of cell "N160" to "Data last"
				end tell
				set page orientation of S to landscape orientation
				set center header of S to "Data header"
				set content scale of S to 80
				set active sheet of E to sheet "Summary" of E
				
				-- The Export panel's PDF: each sheet whole, on a page.
				export E to POSIX file (f & "all.pdf") as PDF
				my check("PDF of all sheets", my pdfPages(f & "all.pdf", "Data header"), "2 796 0")
				export E to POSIX file (f & "one.pdf") as PDF with properties {sheet:S}
				my check("PDF of one sheet", my pdfPages(f & "one.pdf", "Data last"), "1 1520 1")
				-- As printed: the sheet shown, another sheet, all the sheets.
				export E to POSIX file (f & "shown.pdf") as PDF with properties {paginated:true}
				my check("printed sheet shown", my pdfPages(f & "shown.pdf", "Summary only"), "1 612 1")
				export E to POSIX file (f & "data.pdf") as PDF with properties {sheet:"data", paginated:true}
				my check("printed other sheet", my pdfPages(f & "data.pdf", "Data header"), "14 792 14")
				set prints all sheets of E to true
				export E to POSIX file (f & "every.pdf") as PDF with properties {paginated:true}
				my check("printed all sheets", my pdfPages(f & "every.pdf", "Data header"), "15 612 14")
				set prints all sheets of E to false
				export E to POSIX file (f & "locked.pdf") as PDF with properties {sheet:"Data", paginated:true, password:"pw"}
				my check("printed with a password", my pdfPages(f & "locked.pdf", ""), "locked")
				my check("window keeps its sheet", name of active sheet of E, "Summary")
				
				set I to make new image at sheet 1 of E with properties {file:POSIX file "/Library/Desktop Pictures/Zebras.jpg", position:{100, 300}, width:120}
				export E to POSIX file (f & "good.pdf") as PDF with properties {sheet:"Summary", image quality:Good}
				export E to POSIX file (f & "best.pdf") as PDF with properties {sheet:"Summary", image quality:Best}
				set goodSize to (do shell script "stat -f %z " & quoted form of (f & "good.pdf")) as integer
				set bestSize to (do shell script "stat -f %z " & quoted form of (f & "best.pdf")) as integer
				if goodSize * 2 > bestSize then error "Numbers test, image quality: Good isn't smaller than Best"
				
				try
					export E to POSIX file (f & "x.pdf") as PDF with properties {sheet:"Nowhere"}
					error "Numbers test, PDF of a sheet that isn't there" number 9999
				on error message number n
					if n is 9999 then error message
				end try
				try
					export E to POSIX file (f & "x.xlsx") as Microsoft Excel with properties {paginated:true}
					error "Numbers test, paginated Excel file" number 9999
				on error message number n
					if n is 9999 then error message
				end try
				try
					export E to POSIX file (f & "x.pdf") as PDF with properties {paginated:true, image quality:Best}
					error "Numbers test, image quality of a printed PDF" number 9999
				on error message number n
					if n is 9999 then error message
				end try
			on error message number n
				close E saving no
				do shell script "rm -f " & quoted form of f & "*"
				error message number n
			end try
			close E saving no
		end using terms from
	end tell
	do shell script "rm -f " & quoted form of f & "*"
end testExportPDF

-- The number of pages of a PDF, the width of its first page and on how many
-- pages some text is; or that it is locked with a password.
on pdfPages(thePath, theText)
	return do shell script "/usr/bin/python -c 'import sys
from Quartz import PDFDocument, kPDFDisplayBoxMediaBox
from Foundation import NSURL
d = PDFDocument.alloc().initWithURL_(NSURL.fileURLWithPath_(sys.argv[1]))
t = sys.argv[2].decode(\"utf-8\")
print \"locked\" if d.isLocked() else \"%d %d %d\" % (d.pageCount(), d.pageAtIndex_(0).boundsForBox_(kPDFDisplayBoxMediaBox).size.width, sum(1 for i in range(d.pageCount()) if t in (d.pageAtIndex_(i).string() or u\"\")))' " & quoted form of thePath & " " & quoted form of theText
end pdfPages
