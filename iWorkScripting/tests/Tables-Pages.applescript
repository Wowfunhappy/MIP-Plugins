-- Tables: cells, ranges, rows and columns, for a table on a page of a Pages document.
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

tell application "Pages"
	using terms from script "Pages Scripting"
		set D to make new document
		try
			set body text of D to "A document with a table"
			tell page 1 of D to make new table with properties {position:{72, 150}}
			set T to table 1 of page 1 of D
			my check("a table of the page and of the document", {class of T, count of tables of page 1 of D, count of tables of D}, {table, 1, 1})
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
			-- In Pages text that reads as a duration is one once the cell's format says so.
			my check("duration as text", value of cell "B7" of T, "2h 30m")
			set format of cell "B7" of T to duration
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
			-- The cell goes on showing its value as it did; the format is no longer its own.
			my check("automatic again", {format, automatic format, value} of C, {scientific, true, 1234.5678})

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

			-- Sliders, steppers, checkboxes, star ratings and pop-up menus are of Numbers: a table in Pages has
			-- none, says so, and answers missing value for what only they have.
			set C to cell "D3" of T
			set value of C to 3
			repeat with aFormat in {slider, stepper, checkbox, rating, pop up menu}
				try
					set format of C to aFormat
					error "Tables test, control in a Pages table: no error" number 9999
				on error message number n
					if n is 9999 then error message
				end try
			end repeat
			my check("still a number", {format, value} of C, {automatic, 3.0})
			my check("no control", {minimum value, maximum value, increment, pop up menu items, custom format name} of C, {missing value, missing value, missing value, missing value, missing value})
			try
				set maximum value of C to 10
				error "Tables test, maximum of a number: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try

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
			unmerge range "C11:D12" of T
			my check("unmerged", merged ranges of T, {})
			my check("selection after merging", name of selection range of T, "A1:A2")

			-- With another table selected, a change goes to the table it names, and the selection stays.
			set {oldName, oldHeaders} to {name of T, header row count of T}
			tell page 1 of D to make new table with properties {name:"Other", row count:4, column count:3}
			set T2 to table "Other" of page 1 of D
			set selection range of T2 to range "B2:B2" of T2
			set name of T to "Renamed"
			set T to table "Renamed" of page 1 of D
			set header row count of T to 2
			set footer row count of T to 1
			set n to row count of T
			set row count of T to n + 1
			make new row at end of rows of T
			set background color of range "C11:D11" of T to {0, 65535, 0}
			set text color of range "C11:D11" of T to {65535, 0, 0}
			set font name of range "C11:D11" of T to "Courier-Bold"
			merge range "C11:D11" of T
			my check("the named table changed", {name of T, header row count of T, footer row count of T, row count of T, background color of cell "C11" of T, text color of cell "C11" of T, font name of cell "C11" of T, bold of cell "C11" of T, name of merged ranges of T}, {"Renamed", 2, 1, n + 2, {0, 65535, 0}, {65535, 0, 0}, "Courier-Bold", true, {"C11:D11"}})
			unmerge range "C11:D11" of T
			delete row (n + 1) of T
			delete row n of T
			set footer row count of T to 0
			set header row count of T to oldHeaders
			set background color of range "C11:D11" of T to {65535, 65535, 65535}
			my check("the table back", {row count, header row count, footer row count} of T, {n, oldHeaders, 0})
			my check("the selected table unchanged", {name, row count, column count, header row count, footer row count, merged ranges} of T2, {"Other", 4, 3, 1, 0, {}})
			my check("the selection unchanged", name of selection range of T2, "B2:B2")
			-- Names of tables are unique in a document, whatever the case of their letters.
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
			set T to table oldName of page 1 of D
			delete T2
			set selection range of T to range "A1:A2" of T

			-- Comments.
			my check("no comment", comment of cell "B2" of T, missing value)
			set comment of cell "B2" of T to "Check this"
			my check("comment", comment of cell "B2" of T, "Check this")
			set comment of cell "B2" of T to "Checked"
			my check("comment changed", comment of cell "B2" of T, "Checked")
			set comment of cell "B2" of T to missing value
			my check("comment removed", comment of cell "B2" of T, missing value)

			-- The table.
			set name visible of T to false
			set alternating rows of T to true
			my check("table", {name visible, alternating rows} of T, {false, true})
			set name visible of T to true
			set alternating rows of T to false
			my check("table back", {name visible, alternating rows} of T, {true, false})

			-- A table made with the new properties.
			tell page 1 of D to make new table with properties {name:"Second", row count:3, column count:2, name visible:false, alternating rows:true}
			set T2 to table "Second" of page 1 of D
			my check("new table", {row count, column count, name visible, alternating rows} of T2, {3, 2, false, true})
			delete T2
			my check("table deleted", count of tables of page 1 of D, 1)
			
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
			set p to properties of cell "D3" of T
			set p to properties of cell "B7" of T

			-- A table goes with the text, or in it, like any item of a page.
			make new table at page 1 of D with properties {name:"Third", row count:2, column count:2}
			set T3 to table "Third" of D
			my check("table made at a page", {row count of T3, column count of T3, placement of T3, count of tables of D}, {2, 2, fixed, 2})
			set value of cell "A1" of T3 to "x"
			-- A table that moves with the text is inline; there is no other way.
			try
				set placement of T3 to moving
				error "Tables test, table moving with the text: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			my check("table still fixed", {placement of T3, value of cell "A1" of T3}, {fixed, "x"})
			set placement of T3 to inline
			my check("inline table", {placement of table "Third" of D, count of tables of D, value of cell "A1" of table "Third" of D}, {inline, 2, "x"})
			set value of cell "B2" of table "Third" of D to 5
			set bold of range "A1:B2" of table "Third" of D to true
			my check("cells of an inline table", {value of cell "B2" of table "Third" of D, bold of cell "A1" of table "Third" of D, class of (get properties of table "Third" of D)}, {5.0, true, table})
			delete table "Third" of D
			my check("inline table deleted", {count of tables of D, name of table 1 of D}, {1, name of T})

			-- The details of a format, set on a whole column: each cell keeps the kind of format it has.
			tell page 1 of D to make new table with properties {position:{72, 400}, row count:5, column count:3, header column count:0, name:"Costs"}
			tell table "Costs" of D
				set value of range "A1:C4" to {{"Item", "Qty", "Cost"}, {"Paper", 10, 4500.5}, {"Ink", 2, 60}, {"Total", "=SUM(B2:B3)", "=SUM(C2:C3)"}}
				set format of column "C" to currency
				set thousands separator of column "C" to true
				my check("thousands separator of a column", {formatted value of column "C", format of cell "C1", format of cell "C4"}, {{"Cost", "$4,500.50", "$60.00", "$4,560.50", missing value}, automatic, currency})
				set decimal places of column "C" to 0
				set negative style of column "C" to parentheses
				set currency code of column "C" to "EUR"
				my check("details of a currency column", {format of every cell of range "C2:C4", decimal places of cell "C4", negative style of cell "C4", currency code of cell "C4", thousands separator of cell "C4", value of cell "C1"}, {{currency, currency, currency}, 0, parentheses, "EUR", true, "Cost"})
				-- Plain numbers get the number format, and text is left alone.
				set decimal places of column "B" to 1
				my check("decimal places of a column of numbers", {formatted value of column "B", format of cell "B1", format of cell "B2", format of cell "B4"}, {{"Qty", "10.0", "2.0", "12.0", missing value}, automatic, number, number})
				try
					set decimal places of range "A1:A4" to 1
					error "Tables test, decimal places of text: no error" number 9999
				on error message number n
					if n is 9999 then error message
				end try
				try
					set currency code of column "B" to "EUR"
					error "Tables test, currency code of numbers: no error" number 9999
				on error message number n
					if n is 9999 then error message
				end try
				my check("formats after the refusals", {format of every cell of range "A1:B4"}, {{automatic, automatic, automatic, number, automatic, number, automatic, number}})
				-- Dates and durations in one row, each with its own format.
				set value of cell "A5" to aDate
				set value of cell "B5" to "2h 30m"
				set format of cell "B5" to duration
				set date format of row 5 to "yyyy-MM-dd"
				set time format of row 5 to missing value
				set smallest duration unit of row 5 to duration minutes
				my check("date and duration formats of a row", {formatted value of cell "A5", format of every cell of row 5, date format of cell "A5", time format of cell "A5", smallest duration unit of cell "B5"}, {"2014-01-02", {date and time, duration, currency}, "yyyy-MM-dd", missing value, duration minutes})
				try
					set date format of column "C" to "yyyy"
					error "Tables test, date format of amounts: no error" number 9999
				on error message number n
					if n is 9999 then error message
				end try
				-- What is wrong with a formula, as the cell's warning says it.
				set value of cell "A2" to "=SUMM(B2:B3)"
				set value of cell "A3" to "=1/0"
				my check("formula errors", {value of cell "A2", formula of cell "A2", formula error of cell "A2" contains "SUMM", (length of (get formula error of cell "A3")) > 5, formula error of cell "A4"}, {missing value, "=SUMM(B2:B3)", true, true, missing value})
			end tell

			-- A font that is one typeface is set as the Text inspector sets a family and a
			-- typeface: every cell takes it, and the bold that the table's styles give the
			-- header and footer rows stays there, so a later change to a paragraph style
			-- of the document loses nothing.
			make new table at after paragraph 1 of body text of D with properties {name:"Faces", row count:4, column count:2, header column count:0, header row count:1, footer row count:1}
			tell table "Faces" of D
				set value of cell range to {{"H1", "H2"}, {"a", 1}, {"b", 2}, {"Total", 3}}
				set font name to "HelveticaNeue"
				my check("a typeface for the table", {font name, font name of cell "A1", bold of row 1, font name of cell "A4"}, {"Helvetica Neue", "HelveticaNeue", false, "HelveticaNeue"})
				set bold of row 1 to true
				set bold of row 4 to true
				set italic of cell "A2" to true
			end tell
			set size of paragraph style "Caption" of D to ((size of paragraph style "Caption" of D) + 1)
			tell table "Faces" of D
				my check("bold kept after a paragraph style changes", {bold of row 1, bold of row 4, italic of cell "A2", bold of row 2, font name of cell "A1"}, {true, true, true, false, "HelveticaNeue-Bold"})
				set font name to "Georgia-Italic"
				my check("another typeface", {font name, font name of cell "A3", italic of row 1}, {"Georgia", "Georgia-Italic", true})
			end tell
			delete table "Faces" of D

		on error message number n
			close D saving no
			error message number n
		end try
		close D saving no
	end using terms from
end tell
return "OK"
