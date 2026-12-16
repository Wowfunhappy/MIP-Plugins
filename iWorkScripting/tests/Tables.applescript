-- Tables: cells, ranges, rows and columns. Runs in Numbers; the same terms are in Pages and Keynote.
-- Makes a document, checks everything Tables.m adds, closes the document without saving.
-- Returns "OK", or fails with an error that names the check.

on check(what, actual, expected)
	if actual is not expected then error "Tables test, " & what & ": expected " & my show(expected) & " but got " & my show(actual)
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

on near(what, actual, expected)
	if actual is missing value or (actual - expected) > 0.01 or (expected - actual) > 0.01 then error "Tables test, " & what & ": expected about " & expected & " but got " & my show(actual)
end near

on makeDate(y, m, d, h, min)
	set t to current date
	set day of t to 1
	set year of t to y
	set month of t to m
	set day of t to d
	set time of t to h * 3600 + min * 60
	return t
end makeDate

set aDate to makeDate(2014, 1, 2, 13, 30)

tell application "Numbers"
	using terms from script "Numbers Scripting"
		set D to make new document
		try
			set T to table 1 of sheet 1 of D
			set row count of T to 12
			set column count of T to 8
			set selection range of T to range "A1:A2" of T

			-- Values of one cell keep their type.
			set value of cell "B2" of T to 12.5
			set value of cell "B3" of T to "hello"
			set value of cell "B4" of T to true
			set value of cell "B5" of T to aDate
			set value of cell "B6" of T to "=B2*2"
			set value of cell "B7" of T to "2h 30m"
			my check("number", value of cell "B2" of T, 12.5)
			my check("text", value of cell "B3" of T, "hello")
			my check("boolean", value of cell "B4" of T, true)
			my check("boolean class", class of (get value of cell "B4" of T), boolean)
			my check("date", value of cell "B5" of T, aDate)
			my check("date shown", formatted value of cell "B5" of T, "1/2/14 1:30 PM")
			my check("formula value", value of cell "B6" of T, 25.0)
			my check("duration", value of cell "B7" of T, 9000.0)
			my check("empty", value of cell "B8" of T, missing value)
			set value of cell "B3" of T to missing value
			my check("emptied", value of cell "B3" of T, missing value)
			set value of cell "B3" of T to "hello"

			-- Formulas.
			my check("formula read", formula of cell "B6" of T, "=B2×2")
			my check("no formula", formula of cell "B2" of T, missing value)
			set formula of cell "C2" of T to "=SUM(B2,B6)"
			my check("formula set", formula of cell "C2" of T, "=SUM(B2,B6)")
			my check("formula result", value of cell "C2" of T, 37.5)
			set formula of cell "C3" of T to (get formula of cell "B6" of T)
			my check("formula round trip", value of cell "C3" of T, 25.0)
			try
				set formula of cell "C4" of T to "=SUM(B2:B3"
				error "Tables test, syntax error: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			my check("syntax error left the cell alone", value of cell "C4" of T, missing value)
			try
				set formula of cell "C4" of T to "12"
				error "Tables test, formula without =: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			set formula of cell "C4" of T to "=1/0"
			my check("error value", value of cell "C4" of T, missing value)
			my check("error formula", formula of cell "C4" of T, "=1÷0")
			if formula error of cell "C4" of T is missing value then error "Tables test, formula error: missing value"
			my check("no formula error", formula error of cell "C2" of T, missing value)
			set formula of cell "C4" of T to missing value
			my check("formula removed", formula of cell "C4" of T, missing value)

			-- Whole ranges in one event.
			my check("range value", value of range "B2:C3" of T, {{12.5, 37.5}, {"hello", 25.0}})
			my check("row value", items 2 thru 3 of (get value of row 2 of T), {12.5, 37.5})
			my check("column value", items 2 thru 4 of (get value of column 2 of T), {12.5, "hello", true})
			my check("range formula", formula of range "B2:C3" of T, {{missing value, "=SUM(B2,B6)"}, {missing value, "=B2×2"}})
			my check("range formatted value", formatted value of range "B2:C3" of T, {{"12.5", "37.5"}, {"hello", "25"}})
			set value of range "E2:F4" of T to {{1, "two"}, {missing value, true}, {"=E2+1", aDate}}
			my check("range set", value of range "E2:F4" of T, {{1.0, "two"}, {missing value, true}, {2.0, aDate}})
			set value of range "E2:F4" of T to 7
			my check("range fill", value of range "E2:F4" of T, {{7.0, 7.0}, {7.0, 7.0}, {7.0, 7.0}})
			set value of range "E2:F4" of T to {{1}, {2, 3}}
			my check("short lists", value of range "E2:F4" of T, {{1.0, 7.0}, {2.0, 3.0}, {7.0, 7.0}})
			set value of row 9 of T to {"a", "b", "c"}
			my check("row set", items 1 thru 4 of (get value of row 9 of T), {"a", "b", "c", missing value})
			set value of column "H" of T to {"h1", "h2"}
			my check("column set", items 1 thru 3 of (get value of column "H" of T), {"h1", "h2", missing value})
			set formula of range "E6:F7" of T to {{"=1+1", missing value}, {missing value, "=2+2"}}
			my check("range formula set", value of range "E6:F7" of T, {{2.0, missing value}, {missing value, 4.0}})
			set formula of range "G6:H7" of T to (get formula of range "E6:F7" of T)
			my check("range formula copied", value of range "G6:H7" of T, {{2.0, missing value}, {missing value, 4.0}})
			my check("whole table", count of (get value of cell range of T), 12)
			try
				set value of range "E2:F4" of T to {{1, 2, 3}}
				error "Tables test, list wider than range: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			try
				set value of range "E2:F4" of T to {1, 2, 3}
				error "Tables test, flat list for a block: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			try
				set value of range "E2:F4" of T to {{1, {2}}}
				error "Tables test, list in a cell: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try

			-- Text style.
			set R to range "B2:C3" of T
			set bold of R to true
			set italic of R to true
			set underline type of R to double underline
			set strikethrough type of R to single strikethrough
			my check("text style", {bold, italic, underline type, strikethrough type} of cell "C3" of T, {true, true, double underline, single strikethrough})
			set bold of R to false
			set italic of R to false
			set underline type of R to no underline
			set strikethrough type of R to no strikethrough
			my check("text style off", {bold, italic, underline type, strikethrough type} of R, {false, false, no underline, no strikethrough})

			-- iWork's own formatting properties, which must not move the selection.
			set font size of R to 14
			set alignment of R to right
			set vertical alignment of R to bottom
			set text wrap of R to false
			my check("stock formatting", {font size, alignment, vertical alignment, text wrap} of cell "C3" of T, {14.0, right, bottom, false})
			set alignment of R to justify
			set vertical alignment of R to center
			my check("stock alignment", {alignment, vertical alignment} of R, {justify, center})
			set height of row 5 of T to 40
			set width of column 5 of T to 150
			my near("row height", height of row 5 of T, 40)
			my near("column width", width of column 5 of T, 150)

			-- Borders.
			set bottom border of row 1 of T to {stroke width:1, stroke color:{0, 0, 0}}
			set b to bottom border of row 1 of T
			my check("bottom border", {stroke width of b, stroke type of b, stroke color of b}, {1.0, solid, {0, 0, 0}})
			my check("the border from below", stroke width of (get top border of cell "B2" of T), 1.0)
			set R to range "D5:F8" of T
			set outside border of R to {stroke width:2, stroke type:short dash}
			set b to outside border of R
			my check("outside border", {stroke width of b, stroke type of b}, {2.0, short dash})
			my check("left border", stroke width of (get left border of cell "D6" of T), 2.0)
			my check("right border", stroke type of (get right border of cell "F8" of T), short dash)
			set inner horizontal border of R to missing value
			my check("no inner horizontal", inner horizontal border of R, missing value)
			my check("no border under a cell", bottom border of cell "E6" of T, missing value)
			set inner vertical border of R to {stroke width:0.5, stroke type:round dash}
			set b to inner vertical border of R
			my check("inner vertical", {stroke width of b, stroke type of b}, {0.5, round dash})
			set top border of cell "B11" of T to {stroke type:long dash, stroke width:3}
			set left border of cell "B11" of T to {stroke type:medium dash}
			set right border of cell "B11" of T to (get top border of cell "B11" of T)
			my check("edges of a cell", {stroke type of (get top border of cell "B11" of T), stroke type of (get left border of cell "B11" of T), stroke width of (get right border of cell "B11" of T)}, {long dash, medium dash, 3.0})
			my check("sides differ", outside border of cell "B11" of T, missing value)
			set top border of cell "B11" of T to missing value
			my check("border removed", top border of cell "B11" of T, missing value)
			try
				set top border of cell "B11" of T to {stroke width:-1}
				error "Tables test, negative border width: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try

			-- Number formats.
			set C to cell "D2" of T
			set value of C to 1234.5678
			my check("automatic format", {format, decimal places, thousands separator, negative style, currency code, date format, minimum value} of C, {automatic, missing value, false, minus sign, missing value, missing value, missing value})
			set decimal places of C to 2
			set thousands separator of C to true
			set negative style of C to red parentheses
			my check("number format", {format, decimal places, thousands separator, negative style, formatted value} of C, {number, 2, true, red parentheses, "1,234.57"})
			set negative style of C to red text
			set negative style of C to parentheses
			set negative style of C to minus sign
			my check("negative style", negative style of C, minus sign)
			try
				set currency code of C to "EUR"
				error "Tables test, currency code of a number: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			set format of C to currency
			my check("currency", {format, currency code, currency symbol, accounting style} of C, {currency, "USD", "$", false})
			set currency code of C to "EUR"
			set accounting style of C to true
			set decimal places of C to missing value
			my check("currency changed", {currency code, currency symbol, accounting style, decimal places} of C, {"EUR", "€", true, missing value})
			try
				set currency code of C to "nonsense"
				error "Tables test, bad currency code: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			set format of C to fraction
			my check("fraction", {fraction accuracy, formatted value} of C, {up to three digits, "1234 67/118"})
			set fraction accuracy of C to quarters
			my check("quarters", {fraction accuracy, formatted value} of C, {quarters, "1234 2/4"})
			set fraction accuracy of C to up to one digit
			my check("one digit", fraction accuracy of C, up to one digit)
			my check("no fraction", fraction accuracy of cell "B2" of T, missing value)
			set format of C to percent
			my check("percent", format of C, percent)
			set format of C to scientific
			my check("scientific", format of C, scientific)
			set format of C to automatic
			my check("automatic again", {format, value} of C, {automatic, 1234.5678})

			-- Dates and durations.
			set C to cell "B5" of T
			my check("date format", {date format, time format} of C, {"M/d/yy", "h:mm a"})
			set date format of C to "EEEE, MMMM d, y"
			set time format of C to missing value
			my check("date only", {date format, time format, formatted value} of C, {"EEEE, MMMM d, y", missing value, "Thursday, January 2, 2014"})
			set time format of C to "HH:mm"
			my check("date and time", formatted value of C, "Thursday, January 2, 2014 13:30")
			my check("date unchanged", value of C, aDate)
			set C to cell "B7" of T
			my check("duration format", {automatic duration units, largest duration unit, smallest duration unit, duration style} of C, {true, duration hours, duration minutes, short unit labels})
			set smallest duration unit of C to duration seconds
			set duration style of C to long unit labels
			my check("duration units", {automatic duration units, smallest duration unit, duration style, formatted value} of C, {false, duration seconds, long unit labels, "2 hours 30 minutes 0 seconds"})
			set largest duration unit of C to duration minutes
			my check("largest unit", formatted value of C, "150 minutes 0 seconds")
			set duration style of C to no unit labels
			set duration style of C to short unit labels
			set automatic duration units of C to true
			my check("automatic units", automatic duration units of C, true)
			try
				set largest duration unit of cell "B2" of T to duration days
				error "Tables test, duration unit of a number: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try

			-- Controls.
			set C to cell "D3" of T
			set value of C to 3
			set format of C to slider
			set maximum value of C to 10
			set minimum value of C to -5
			set increment of C to 0.5
			my check("slider", {format, minimum value, maximum value, increment, value} of C, {slider, -5.0, 10.0, 0.5, 3.0})
			set format of C to stepper
			my check("stepper", {format, maximum value} of C, {stepper, 10.0})
			try
				set maximum value of cell "B2" of T to 10
				error "Tables test, maximum of a number: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			set C to cell "D4" of T
			set value of C to true
			set format of C to checkbox
			set value of C to false
			my check("checkbox", {format, value} of C, {checkbox, false})
			set C to cell "D9" of T
			set value of C to 4
			set format of C to rating
			my check("rating", {format, value} of C, {rating, 4.0})

			-- Pop-up menus: the value is an item, and choosing another keeps the menu.
			set value of range "G2:G4" of T to {"red", "green", 5}
			set format of range "G2:G4" of T to pop up menu
			my check("pop-up items", pop up menu items of cell "G2" of T, {"red", "green", 5.0})
			my check("pop-up values", value of range "G2:G4" of T, {{"red"}, {"green"}, {5.0}})
			set value of cell "G2" of T to "green"
			set value of cell "G3" of T to 5
			my check("pop-up chosen", {value of cell "G2" of T, value of cell "G3" of T, format of cell "G2" of T}, {"green", 5.0, pop up menu})
			try
				set value of cell "G2" of T to "blue"
				error "Tables test, no such pop-up item: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			my check("not a pop-up", pop up menu items of cell "B2" of T, missing value)
			my check("no custom format", custom format name of cell "B2" of T, missing value)

			-- Hidden rows and columns.
			set hidden of row 10 of T to true
			set hidden of column 6 of T to true
			my check("hidden", {hidden of row 10 of T, hidden of row 9 of T, hidden of column 6 of T, name of rows of T whose hidden is true}, {true, false, true, {"10"}})
			set hidden of row 10 of T to false
			set hidden of column 6 of T to false
			my check("shown", {hidden of row 10 of T, hidden of column 6 of T}, {false, false})

			-- Nothing so far has moved the selection.
			my check("selection untouched", name of selection range of T, "A1:A2")
			
			-- Merged cells.
			my check("not merged", merged range of cell "B11" of T, missing value)
			merge range "C11:D12" of T
			my check("merged", name of merged range of cell "D12" of T, "C11:D12")
			set m to merged ranges of T
			my check("merged ranges", {count of m, name of item 1 of m}, {1, "C11:D12"})
			merge range "B9:B10" of T
			my check("names of merged ranges", name of merged ranges of T, {"B9:B10", "C11:D12"})
			my check("an item of merged ranges", {name of item 2 of merged ranges of T, name of (get item -1 of merged ranges of T), count of merged ranges of T}, {"C11:D12", "C11:D12", 2})
			try
				get name of item 3 of merged ranges of T
				error "Tables test, no such merged range: no error" number 9999
			on error message number n
				if n is not -1719 then error "Tables test, no such merged range: " & n & ", " & message
			end try
			unmerge range "B9:B10" of T
			unmerge range "C11:D12" of T
			my check("unmerged", merged ranges of T, {})
			my check("selection after merging", name of selection range of T, "A1:A2")

			-- With another table selected, a change goes to the table it names, and neither the selection nor the sheet shown changes.
			set {oldName, oldHeaders} to {name of T, header row count of T}
			tell sheet 1 of D to make new table with properties {name:"Other", row count:4, column count:3}
			set T2 to table "Other" of sheet 1 of D
			set selection range of T2 to range "B2:B2" of T2
			set name of T to "Renamed"
			set T to table "Renamed" of sheet 1 of D
			set header row count of T to 2
			set footer row count of T to 1
			set n to row count of T
			set row count of T to n + 1
			make new row at end of rows of T
			set background color of range "C11:D11" of T to {0, 65535, 0}
			set text color of range "C11:D11" of T to {65535, 0, 0}
			set font name of range "C11:D11" of T to "Courier-Bold"
			merge range "C11:D11" of T
			set newRow to add row below row 11 of T
			my check("the named table changed", {name of T, header row count of T, footer row count of T, row count of T, background color of cell "C11" of T, text color of cell "C11" of T, font name of cell "C11" of T, bold of cell "C11" of T, name of merged range of cell "D11" of T, name of newRow, name of merged range of cell "D12" of T}, {"Renamed", 2, 1, n + 3, {0, 65535, 0}, {65535, 0, 0}, "Courier-Bold", true, "C11:D11", "12", "C12:D12"})
			remove row 12 of T
			unmerge range "C11:D11" of T
			add column after column 2 of T
			set header rows frozen of T to false
			my check("more of the named table", {column count of T, header rows frozen of T, merged ranges of T}, {9, false, {}})
			set header rows frozen of T to true
			remove column 3 of T
			delete row (n + 1) of T
			delete row n of T
			set footer row count of T to 0
			set header row count of T to oldHeaders
			my check("the table back", {row count, column count, header row count, footer row count} of T, {n, 8, oldHeaders, 0})
			my check("the selected table unchanged", {name, row count, column count, header row count, footer row count, merged ranges} of T2, {"Other", 4, 3, 1, 0, {}})
			my check("the selection unchanged", name of selection range of T2, "B2:B2")
			-- A table on a sheet that isn't showing.
			set S2 to make new sheet at end of sheets of D
			tell S2 to make new table with properties {name:"Away", row count:5, column count:3}
			set active sheet of D to sheet 1 of D
			set selection range of T2 to range "B2:B2" of T2
			set T3 to table "Away" of S2
			set name of T3 to "Far"
			set T3 to table "Far" of S2
			set header row count of T3 to 2
			set row count of T3 to 6
			add row above row 3 of T3
			remove row 4 of T3
			merge range "B4:C4" of T3
			set background color of range "B5:C5" of T3 to {0, 0, 65535}
			my check("the table on the other sheet changed", {name, row count, header row count, name of merged ranges, background color of cell "B5"} of T3, {"Far", 6, 2, {"B4:C4"}, {0, 0, 65535}})
			set value of range "B3:B6" of T3 to {{3}, {1}, {4}, {2}}
			sort T3 by column 2 of T3
			my check("the table on the other sheet sorted", value of column 2 of T3, {missing value, missing value, 1.0, 2.0, 3.0, 4.0})
			my check("the sheet shown and the selection unchanged", {name of active sheet of D, name of selection range of T2}, {name of sheet 1 of D, "B2:B2"})
			delete S2
			-- Names of tables are unique in a sheet, whatever the case of their letters.
			repeat with aName in {"other", ""}
				try
					set name of T to aName
					error "Tables test, name " & aName & ": no error" number 9999
				on error message number errorNumber
					if errorNumber is 9999 then error message
				end try
			end repeat
			set name of T to "RENAMED"
			my check("a name in other letters", name of T, "RENAMED")
			set name of T to oldName
			set T to table oldName of sheet 1 of D
			delete T2
			set selection range of T to range "A1:A2" of T

			-- Comments.
			my check("no comment", comment of cell "B2" of T, missing value)
			set comment of cell "B2" of T to "Check this"
			my check("comment", comment of cell "B2" of T, "Check this")
			set comment of cell "B2" of T to "Checked"
			my check("comment changed", comment of cell "B2" of T, "Checked")
			set comment of cell "B2" of T to "Checked" & return & "Twice"
			my check("comment of lines", comment of cell "B2" of T, "Checked" & linefeed & "Twice")
			set comment of cell "B2" of T to missing value
			my check("comment removed", comment of cell "B2" of T, missing value)
			
			-- A row that isn't there can't be deleted, and the error says which it is.
			try
				delete row 99 of T
				error "Tables test, delete a row that isn't there: no error" number 9999
			on error message number n
				if n is 9999 then error message
				my check("delete a row that isn't there", {n, message contains "row 99"}, {-1719, true})
			end try

			-- The table.
			set name visible of T to false
			set alternating rows of T to true
			my check("table", {name visible, alternating rows} of T, {false, true})
			set name visible of T to true
			set alternating rows of T to false
			my check("table back", {name visible, alternating rows} of T, {true, false})

			-- A table made with the new properties.
			tell sheet 1 of D to make new table with properties {name:"Second", row count:3, column count:2, name visible:false, alternating rows:true}
			set T2 to table "Second" of sheet 1 of D
			my check("new table", {row count, column count, name visible, alternating rows} of T2, {3, 2, false, true})
			delete T2
			my check("table deleted", count of tables of sheet 1 of D, 1)
			
			-- Rows and columns made with properties, wherever "at" points.
			set n to row count of T
			make new row at end of rows of T with properties {height:50, bold:true}
			my check("row added", row count of T, n + 1)
			my near("new row height", height of last row of T, 50)
			my check("new row bold", bold of last row of T, true)
			tell T to make new row at after row 2 with data {"x", "y"}
			my check("row with data", items 1 thru 3 of (get value of row 3 of T), {"x", "y", missing value})
			make new column at before column 2 of T with properties {width:99}
			my near("new column width", width of column 2 of T, 99)
			delete column 2 of T
			delete row 3 of T
			my check("rows after delete", row count of T, n + 1)
			my check("values still in place", value of cell "B2" of T, 12.5)

			-- clear, without selecting.
			set selection range of T to range "A1:A2" of T
			clear range "E2:F4" of T
			my check("selection after clear", name of selection range of T, "A1:A2")
			my check("cleared", value of range "E2:F3" of T, {{missing value, missing value}, {missing value, missing value}})

			-- A new value leaves the format of a cell as it is.
			tell sheet 1 of D to make new table with properties {name:"Work", row count:14, column count:8}
			set W to table "Work" of sheet 1 of D
			set selection range of W to range "A1:A2" of W
			set format of range "B2:B3" of W to currency
			set value of cell "B2" of W to 1200
			set value of cell "B3" of W to "1200"
			my check("a number in a currency cell", {format of cell "B2" of W, formatted value of cell "B2" of W, format of cell "B3" of W, formatted value of cell "B3" of W}, {currency, "$1200.00", currency, "$1200.00"})
			set value of range "B2:B3" of W to {{101}, {0.1}}
			my check("numbers in a currency range", {format of range "B2:B3" of W, formatted value of range "B2:B3" of W, value of cell "B3" of W}, {currency, {{"$101.00"}, {"$0.10"}}, 0.1})
			set value of cell "B2" of W to "=B3*2"
			set value of cell "B2" of W to 7
			my check("a number over a formula in a currency cell", {format, formatted value, formula} of cell "B2" of W, {currency, "$7.00", missing value})
			set format of cell "B4" of W to text
			set value of cell "B4" of W to 1200
			my check("a number in a text cell", {format, value, formatted value} of cell "B4" of W, {text, "1200", "1200"})
			set value of cell "B4" of W to 0.25
			my check("a fraction in a text cell", value of cell "B4" of W, "0.25")
			set value of cell "B5" of W to "abc"
			set value of cell "B5" of W to 12
			my check("a number over text that has no format", {format, value} of cell "B5" of W, {automatic, 12.0})
			set value of range "C2:C5" of W to 1
			set format of cell "C2" of W to percent
			set format of cell "C3" of W to scientific
			set format of cell "C4" of W to number
			set format of cell "C5" of W to fraction
			set value of range "C2:C5" of W to 0.5
			my check("formats that iWork keeps", {format of cell "C2" of W, format of cell "C3" of W, format of cell "C4" of W, format of cell "C5" of W, formatted value of cell "C2" of W}, {percent, scientific, number, fraction, "50%"})
			-- Controls stay controls.
			set value of range "D2:D5" of W to 2
			set format of cell "D2" of W to checkbox
			set format of cell "D3" of W to rating
			set format of cell "D4" of W to slider
			set format of cell "D5" of W to stepper
			set maximum value of range "D4:D5" of W to 10
			set value of cell "D2" of W to false
			set value of range "D3:D5" of W to 4
			my check("controls keep their format", {format of cell "D2" of W, format of cell "D3" of W, format of cell "D4" of W, format of cell "D5" of W, value of range "D2:D5" of W}, {checkbox, rating, slider, stepper, {{false}, {4.0}, {4.0}, {4.0}}})
			set value of cell "D2" of W to 1
			my check("a number in a checkbox", {format, value} of cell "D2" of W, {checkbox, true})
			-- Dates keep the date format of their cell.
			set format of range "E2:E3" of W to date and time
			set date format of range "E2:E3" of W to "yyyy-MM-dd"
			set time format of range "E2:E3" of W to missing value
			set value of cell "E2" of W to aDate
			my check("a date in a date cell", {format, formatted value, value} of cell "E2" of W, {date and time, "2014-01-02", aDate})
			
			-- Durations: read as seconds, and a number set in a duration cell is seconds.
			set value of cell "F2" of W to "1h 30m"
			set theSeconds to value of cell "F2" of W
			my check("a duration is seconds", theSeconds, 5400.0)
			set value of cell "F3" of W to "1h 30m"
			set value of cell "F3" of W to 60
			set value of cell "F3" of W to theSeconds
			my check("a duration round trip", {formatted value, value} of cell "F3" of W, {"1h 30m", 5400.0})
			set value of cell "F3" of W to 90.5
			my check("seconds and a fraction", value of cell "F3" of W, 90.5)
			set format of cell "F4" of W to duration
			set value of cell "F4" of W to 7200
			my check("a number in an empty duration cell", {format, value, formatted value} of cell "F4" of W, {duration, 7200.0, "2h"})
			set value of cell "F5" of W to "=F2*2"
			my check("a duration from a formula", value of cell "F5" of W, 10800.0)
			set value of cell "F5" of W to 3600
			my check("a number over a duration formula", {value, formatted value, formula} of cell "F5" of W, {3600.0, "1h", missing value})
			set value of range "F2:F3" of W to {{60}, {120}}
			my check("durations in a range", {value of range "F2:F3" of W, formatted value of cell "F3" of W}, {{{60.0}, {120.0}}, "2m"})
			set value of cell "F2" of W to "2h 15m"
			my check("a duration as typed", value of cell "F2" of W, 8100.0)
			-- A duration takes the number formats as a number of days.
			set value of cell "F6" of W to "36h"
			set format of cell "F6" of W to scientific
			my check("a duration made scientific", {format, value} of cell "F6" of W, {scientific, 1.5})
			set value of cell "F7" of W to "36h"
			set format of cell "F7" of W to currency
			my check("a duration made a currency", {format, formatted value} of cell "F7" of W, {currency, "$1.50"})
			set value of range "F8:F10" of W to {{"1h"}, {6}, {"36h"}}
			set format of range "F8:F10" of W to scientific
			my check("durations among numbers made scientific", {value of range "F9:F10" of W, format of range "F8:F10" of W}, {{{6.0}, {1.5}}, scientific})
			set value of cell "F8" of W to "36h"
			try
				set format of cell "F8" of W to date and time
				error "Tables test, a duration as a date: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			my check("the duration is still one", value of cell "F8" of W, 129600.0)
			
			-- The items of a pop-up menu can be set, for a cell or a range.
			set value of range "G2:G4" of W to {"red", "green", "red"}
			set format of range "G2:G5" of W to pop up menu
			set pop up menu items of range "G2:G5" of W to {"green", "blue", "black"}
			my check("new pop-up items", {pop up menu items of cell "G5" of W, value of range "G2:G5" of W, format of cell "G2" of W}, {{"green", "blue", "black"}, {{"green"}, {"green"}, {"green"}, {missing value}}, pop up menu})
			set value of cell "G2" of W to "black"
			my check("a new item chosen", value of cell "G2" of W, "black")
			set pop up menu items of cell "G2" of W to {"white", "black"}
			my check("the value stays if it is still an item", {value of cell "G2" of W, pop up menu items of cell "G2" of W, pop up menu items of cell "G3" of W}, {"black", {"white", "black"}, {"green", "blue", "black"}})
			set format of range "H2:H4" of W to pop up menu
			set pop up menu items of range "H2:H4" of W to {"Food", "Rent"}
			set value of cell "H3" of W to "Rent"
			my check("a pop-up column made in two steps", {pop up menu items of cell "H4" of W, value of range "H2:H4" of W}, {{"Food", "Rent"}, {{"Food"}, {"Rent"}, {"Food"}}})
			repeat with wrong in {{}, {"a", "a"}, {"a", 1}, "a"}
				try
					set pop up menu items of cell "H2" of W to contents of wrong
					error "Tables test, bad pop-up items: no error" number 9999
				on error message number n
					if n is 9999 then error message
				end try
			end repeat
			try
				set pop up menu items of cell "A2" of W to {"a"}
				error "Tables test, pop-up items of a plain cell: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			-- Sliders and steppers of a range.
			set value of range "C10:C12" of W to 3
			set format of range "C10:C12" of W to slider
			set minimum value of range "C10:C12" of W to 1
			set maximum value of range "C10:C12" of W to 9
			set increment of range "C10:C12" of W to 2
			my check("sliders of a range", {minimum value, maximum value, increment} of cell "C12" of W, {1.0, 9.0, 2.0})
			set format of range "C10:C12" of W to stepper
			set maximum value of range "C10:C12" of W to 20
			my check("steppers of a range", {format, maximum value, increment} of cell "C11" of W, {stepper, 20.0, 2.0})
			my check("the selection is where it was", name of selection range of W, "A1:A2")
			
			-- Formulas with every reference as coordinates.
			tell sheet 1 of D to make new table with properties {name:"Costs", row count:4, column count:3}
			set C to table "Costs" of sheet 1 of D
			set value of range "A1:C3" of C to {{"Kind", "Category", "Amount"}, {"Rent", "x", 10}, {"Food", "y", 20}}
			tell sheet 1 of D to make new table with properties {name:"Sums", row count:10, column count:6}
			set F to table "Sums" of sheet 1 of D
			set value of range "A1:C3" of F to {{"", "North", "South"}, {"Revenue", 100, 200}, {"Rent", 5, 6}}
			set theFormulas to {"=B2*C$3+$B3+$C$3", "=SUM(B2:C3)", "=SUM(B)+SUM(2:2)+SUM($B:$C)", "=SUM(2:3)+COUNT($3:$3)", "=SUMIF(Costs::B,A2,Costs::$C)", "=Costs::C2+Costs::$C$3+SUM(Costs::C2:C3)", "=IF(B2>1,\"a b\",B3)&\"x\""}
			set theCoordinates to {"=B2×C$3+$B3+$C$3", "=SUM(B2:C3)", "=SUM(B)+SUM(2:2)+SUM($B:$C)", "=SUM(2:3)+COUNT($3:$3)", "=SUMIF(Costs::B,A2,Costs::$C)", "=Costs::C2+Costs::$C$3+SUM(Costs::C2:C3)", "=IF(B2>1,\"a b\",B3)&\"x\""}
			repeat with i from 1 to count of theFormulas
				set theCell to cell (i + 3) of column 5 of F
				set theCopy to cell (i + 3) of column 6 of F
				set formula of theCell to item i of theFormulas
				my check("coordinate formula " & i, coordinate formula of theCell, item i of theCoordinates)
				set formula of theCopy to (get coordinate formula of theCell)
				my check("coordinate formula set back " & i, {coordinate formula of theCopy, formula of theCopy, value of theCopy}, {coordinate formula of theCell, formula of theCell, value of theCell})
			end repeat
			my check("names in the formula", formula of cell "E4" of F, "=North Revenue×South $Rent+$North Rent+$South $Rent")
			my check("coordinate formulas of a range", coordinate formula of range "D4:E5" of F, {{missing value, "=B2×C$3+$B3+$C$3"}, {missing value, "=SUM(B2:C3)"}})
			my check("no coordinate formula", coordinate formula of cell "B2" of F, missing value)
			my check("names again afterwards", formula of cell "E8" of F, "=SUMIF(Category,A2,$Amount)")
			
			-- Autofill.
			set selection range of W to range "A1:A2" of W
			set value of range "A6:D6" of W to {"k", 1, "=B6*2", "word"}
			set format of cell "B6" of W to currency
			set bold of cell "D6" of W to true
			fill down range "B6:D9" of W
			my check("fill down", {value of range "B6:D9" of W, coordinate formula of range "C8:C9" of W, format of cell "B9" of W, bold of cell "D9" of W}, {{{1.0, 2.0, "word"}, {1.0, 2.0, "word"}, {1.0, 2.0, "word"}, {1.0, 2.0, "word"}}, {{"=B8×2"}, {"=B9×2"}}, currency, true})
			set value of cell "E11" of W to "=B6+1"
			fill right range "E11:G11" of W
			my check("fill right", coordinate formula of range "E11:G11" of W, {{"=B6+1", "=C6+1", "=D6+1"}})
			set value of cell "E14" of W to 7
			fill up range "E12:E14" of W
			my check("fill up", value of range "E12:E14" of W, {{7.0}, {7.0}, {7.0}})
			set value of cell "H12" of W to "=G12"
			fill left range "F12:H12" of W
			my check("fill left", coordinate formula of range "F12:H12" of W, {{"=E12", "=F12", "=G12"}})
			repeat with i from 1 to 2
				try
					if i is 1 then fill down cell "B6" of W
					if i is 2 then fill right column 2 of W
					error "Tables test, fill of one row or column: no error" number 9999
				on error message number n
					if n is 9999 then error message
				end try
			end repeat
			my check("the selection after the fills", name of selection range of W, "A1:A2")
			
			-- The style of cells given to others.
			set background color of cell "B6" of W to {65535, 0, 0}
			set alignment of cell "B6" of W to center
			set bold of cell "B6" of W to true
			set selection range of W to range "A1:A2" of W
			set value of range "F6:G8" of W to {{10, 20}, {30, "x"}, {"=1+1", 5}}
			paste style range "F6:G8" of W from cell "B6" of W
			my check("paste style", {value of range "F6:G8" of W, format of range "F6:G8" of W, bold of cell "G8" of W, background color of cell "G7" of W, alignment of cell "F8" of W, formatted value of cell "F6" of W, formula of cell "F8" of W}, {{{10.0, 20.0}, {30.0, "x"}, {2.0, 5.0}}, currency, true, {65535, 0, 0}, center, "$10.00", "=1+1"})
			my check("paste style leaves the source", {value, format, bold} of cell "B6" of W, {1.0, currency, true})
			paste style range "B2:B3" of C from cell "B6" of W
			my check("paste style from another table", {bold of cell "B3" of C, value of cell "B3" of C}, {true, "y"})
			set italic of cell "B7" of W to true
			paste style range "H6:H9" of W from range "B6:B7" of W
			my check("paste style of a range repeats", {bold of cell "H8" of W, italic of cell "H7" of W, italic of cell "H9" of W, italic of cell "H8" of W}, {true, true, true, false})
			try
				paste style range "F6:G8" of W
				error "Tables test, paste style without from: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			my check("the selection is still where it was", name of selection range of W, "A1:A2")
			
			-- Sorting by several columns.
			tell sheet 1 of D to make new table with properties {name:"Sorted", row count:8, column count:3, header row count:1, header column count:0}
			set S to table "Sorted" of sheet 1 of D
			set value of range "A2:C8" of S to {{"b", 2, 1}, {"a", 2, 2}, {"c", 1, 3}, {"a", 1, 4}, {"d", 3, 5}, {"d", 3, 6}, {"e", 0, 7}}
			sort S by {column 2 of S, column 1 of S} direction {descending, ascending}
			my check("sort by two columns", value of column 3 of S, {missing value, 5.0, 6.0, 2.0, 1.0, 4.0, 3.0, 7.0})
			sort S by {column 1 of S, column 3 of S} direction descending
			my check("sort with one direction for all", value of column 3 of S, {missing value, 7.0, 6.0, 5.0, 3.0, 1.0, 4.0, 2.0})
			sort S by {column 1 of S, column 2 of S}
			my check("sort ascending by default", value of column 3 of S, {missing value, 4.0, 2.0, 1.0, 3.0, 6.0, 5.0, 7.0})
			sort S by {column 3 of S} direction {ascending} in rows (range "A2:A4" of S)
			my check("sort some rows", value of column 3 of S, {missing value, 1.0, 2.0, 4.0, 3.0, 6.0, 5.0, 7.0})
			sort S by column 3 of S direction descending
			my check("sort by one column, as before", value of column 3 of S, {missing value, 7.0, 6.0, 5.0, 4.0, 3.0, 2.0, 1.0})
			sort S by column 3 of S
			my check("sort by one column, ascending", value of cell "C2" of S, 1.0)
			set selection range of W to range "A1:A2" of W
			sort S by column 3 of S direction descending
			my check("sort by one column, another table selected", {value of cell "C2" of S, name of selection range of W}, {7.0, "A1:A2"})
			repeat with i from 1 to 3
				try
					if i is 1 then sort S by {column 2 of S, column 2 of S}
					if i is 2 then sort S by {column 2 of S, column 1 of S} direction {ascending}
					if i is 3 then sort S by {column 2 of S, column 1 of W}
					error "Tables test, bad sort " & i & ": no error" number 9999
				on error message number n
					if n is 9999 then error message
				end try
			end repeat
			
			-- A row made at the end or the beginning is a row of the body.
			delete S
			tell sheet 1 of D to make new table with properties {name:"Sorted", row count:5, column count:3, header row count:1, header column count:0}
			set S to table "Sorted" of sheet 1 of D
			set footer row count of S to 1
			set value of row 4 of S to {"last", 1, "=B4*2"}
			set format of cell "B4" of S to currency
			make new row at end of rows of S
			my check("a row at the end, above the footer", {row count of S, footer row count of S, header row count of S, format of cell "B5" of S, value of cell "A4" of S}, {6, 1, 1, currency, "last"})
			make new row at beginning of rows of S with data {"first"}
			my check("a row at the beginning, below the header", {row count of S, footer row count of S, header row count of S, value of cell "A2" of S, value of cell "A5" of S}, {7, 1, 1, "first", "last"})
			tell S to make new row at end of rows with data {"x", 2}
			my check("a row at the end, in a tell", {row count of S, footer row count of S, items 1 thru 2 of (get value of row 7 of S)}, {8, 1, {"x", 2.0}})
			set header column count of S to 1
			make new column at beginning of columns of S
			my check("a column at the beginning, after the header column", {column count of S, header column count of S, value of cell "A2" of S, value of cell "B2" of S}, {4, 1, "first", missing value})
			make new column at end of columns of S
			my check("a column at the end", {column count of S, header column count of S}, {5, 1})
			-- Next to a row, the new row is of the same kind, as with Add Row Above and Below.
			make new row at after row 1 of S
			my check("a row after a header row", {row count of S, header row count of S, footer row count of S}, {9, 2, 1})
			make new row at before last row of S
			my check("a row before a footer row", {row count of S, header row count of S, footer row count of S}, {10, 2, 2})
			
			-- References to what a table doesn't have.
			repeat with i from 1 to 8
				try
					if i is 1 then delete row 99 of S
					if i is 2 then delete column 99 of S
					if i is 3 then delete rows 9 thru 20 of S
					if i is 4 then get value of row 99 of S
					if i is 5 then set value of row 99 of S to 1
					if i is 6 then get value of cell 9999 of S
					if i is 7 then set bold of column 99 of S to true
					if i is 8 then delete row 2 of table 9 of sheet 1 of D
					error "Tables test, no such row " & i & ": no error" number 9999
				on error message number n
					if n is 9999 then error message
					if n is not -1719 then error "Tables test, no such row " & i & ": error " & n & ", " & message
					if message does not contain "99" and message does not contain "20" and message does not contain "table 9" then error "Tables test, no such row " & i & ": the error doesn't name it: " & message
				end try
			end repeat
			try
				delete cell "Z99" of S
				error "Tables test, no such cell: no error" number 9999
			on error message number n
				if n is 9999 then error message
				if n is not -1728 or message does not contain "Z99" then error "Tables test, no such cell: " & n & ", " & message
			end try
			try
				get value of range "A1:Z99" of S
				error "Tables test, no such range: no error" number 9999
			on error message number n
				if n is 9999 then error message
				if n is not -1728 or message does not contain "A1:Z99" then error "Tables test, no such range: " & n & ", " & message
			end try
			my check("nothing was deleted", {row count of S, column count of S}, {10, 5})
			
			-- A count that can't be says what can.
			try
				set row count of S to 3
				error "Tables test, too few rows: no error" number 9999
			on error message number n
				if n is 9999 then error message
				if message does not contain "from 10 to" then error "Tables test, too few rows: " & message
			end try
			try
				set column count of S to 1
				error "Tables test, too few columns: no error" number 9999
			on error message number n
				if n is 9999 then error message
				if message does not contain "from 4 to" then error "Tables test, too few columns: " & message
			end try
			-- More than a table can have is refused, not cut down.
			repeat with aCount in {65536, 100000}
				try
					set row count of S to aCount
					error "Tables test, too many rows: no error" number 9999
				on error message number n
					if n is 9999 then error message
					if message does not contain "from 10 to 65535" then error "Tables test, too many rows: " & message
				end try
			end repeat
			my check("rows after too many", row count of S, 10)
			
			-- The table of a cell, a row, a column and a range.
			my check("table of a cell", {name of table of cell "B2" of S, name of table of row 2 of S, name of table of column 2 of S, name of table of range "A1:B2" of S}, {"Sorted", "Sorted", "Sorted", "Sorted"})
			set selection range of W to range "B2:C3" of W
			my check("table of the selected cells", name of table of (get selection range of W), "Work")
			set selection range of T to range "A1:A2" of T
			my check("number format", format of cell "C4" of W is number, true)
			repeat with aName in {"Work", "Costs", "Sums", "Sorted"}
				delete table aName of sheet 1 of D
			end repeat

			-- Everything in one record, for every kind of object.
			set p to properties of T
			my check("table properties", {name visible of p, alternating rows of p}, {true, false})
			set p to properties of cell "B2" of T
			my check("cell properties", {value of p, bold of p, comment of p, decimal places of p, merged range of p}, {12.5, false, missing value, missing value, missing value})
			set p to properties of row 2 of T
			my check("row properties", {hidden of p, item 2 of (value of p)}, {false, 12.5})
			set p to properties of column 2 of T
			my check("column properties", {hidden of p, item 2 of (value of p)}, {false, 12.5})
			set p to properties of range "B2:C3" of T
			my check("range properties", value of p, {{12.5, 37.5}, {"hello", 25.0}})
			set p to properties of cell "C4" of T
			set p to properties of cell "G2" of T
			set p to properties of cell "D3" of T

		on error message number n
			close D saving no
			error message number n
		end try
		close D saving no
	end using terms from
end tell
return "OK"
