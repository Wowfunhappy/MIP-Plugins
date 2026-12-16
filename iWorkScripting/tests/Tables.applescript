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
			set top border of cell "B11" of T to {stroke type:solid, stroke width:1}
			set top border of cell "B11" of T to {stroke color:missing value}
			my check("border of no color removed", top border of cell "B11" of T, missing value)
			try
				set top border of cell "B11" of T to {stroke width:-1}
				error "Tables test, negative border width: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try

			-- Gradient and image fills.
			set background color of range "G9:H10" of T to {65535, 0, 0}
			set end color of range "G9:H10" of T to {0, 0, 65535}
			my check("gradient fill", {start color, end color, color angle, background color} of cell "H10" of T, {{65535, 0, 0}, {0, 0, 65535}, 90.0, missing value})
			set color angle of range "G9:H10" of T to 45
			my check("gradient angle", color angle of cell "G9" of T, 45.0)
			set fill image of cell "G9" of T to POSIX file "/Library/Desktop Pictures/Galaxy.jpg"
			my check("image fill", {fill image of cell "G9" of T is not missing value, start color of cell "G9" of T}, {true, missing value})
			set fill image of cell "G9" of T to missing value
			my check("image fill removed", fill image of cell "G9" of T, missing value)
			try
				set fill image of cell "G9" of T to POSIX file "/etc/hosts"
				error "Tables test, a fill image that isn't an image: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			-- Advanced gradients: stops, linear or radial. A range gets the first cell's fill with the change.
			my check("kind of a gradient fill", {background fill type of cell "H10" of T, gradient type of cell "H10" of T, count of (get gradient stops of cell "H10" of T)}, {gradient fill, linear, 2})
			set gradient stops of range "H9:H10" of T to {{color:{65535, 0, 0}, location:0}, {color:{0, 0, 65535}, location:100, opacity:50}, {color:{65535, 65535, 0}, location:40, midpoint:30}}
			my check("gradient stops", gradient stops of cell "H10" of T, {{color:{65535, 0, 0}, location:0.0, midpoint:50.0, opacity:100}, {color:{65535, 65535, 0}, location:40.0, midpoint:30.0, opacity:100}, {color:{0, 0, 65535}, location:100.0, midpoint:50.0, opacity:50}})
			my check("advanced gradient", {background fill type, color angle} of cell "H10" of T, {advanced gradient fill, 45.0})
			set gradient type of range "H9:H10" of T to radial
			my check("radial gradient", {gradient type of cell "H9" of T, count of (get gradient stops of cell "H9" of T)}, {radial, 3})
			set gradient stops of cell "G9" of T to {{color:{0, 0, 0}}, {color:{65535, 65535, 65535}}, {color:{0, 0, 0}}}
			my check("stops spread evenly", location of item 2 of (get gradient stops of cell "G9" of T), 50.0)
			repeat with stops in {{{color:{0, 0, 0}}}, {{color:{0, 0, 0}, location:10}, {color:{0, 0, 0}}}, {{color:{0, 0, 0}, location:10}, {color:{0, 0, 0}, location:120}}}
				try
					set gradient stops of cell "G9" of T to contents of stops
					error "Tables test, wrong gradient stops: no error" number 9999
				on error message number n
					if n is 9999 then error message
				end try
			end repeat
			set background fill type of cell "G10" of T to no fill
			my check("no fill", {background fill type, gradient stops, gradient type} of cell "G10" of T, {no fill, missing value, missing value})
			-- Advanced images: how they fill, scale and tint.
			try
				set image fill type of cell "G10" of T to tile
				error "Tables test, image fill type without an image: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			set fill image of cell "G10" of T to POSIX file "/Library/Desktop Pictures/Galaxy.jpg"
			my check("image fill", {background fill type, image fill type, image scale, image tint color, image tint opacity} of cell "G10" of T, {image fill, scale fill, missing value, missing value, missing value})
			try
				set image scale of cell "G10" of T to 50
				error "Tables test, image scale when scaled to fill: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			set image fill type of cell "G10" of T to tile
			set image scale of cell "G10" of T to 25
			set image tint color of cell "G10" of T to {65535, 0, 0}
			set image tint opacity of cell "G10" of T to 40
			my check("advanced image fill", {background fill type, image fill type, image scale, image tint color, image tint opacity} of cell "G10" of T, {advanced image fill, tile, 25, {65535, 0, 0}, 40})
			set fill image of cell "G10" of T to POSIX file "/Library/Desktop Pictures/Beach.jpg"
			my check("image replaced", {image fill type, image scale, image tint opacity} of cell "G10" of T, {tile, 25, 40})
			set image tint color of cell "G10" of T to missing value
			my check("tint removed", {background fill type, image tint color} of cell "G10" of T, {image fill, missing value})
			set background fill type of cell "G10" of T to advanced gradient fill
			my check("fill kind from the menu", {background fill type of cell "G10" of T, (count of (get gradient stops of cell "G10" of T)) ≥ 2}, {advanced gradient fill, true})
			set background color of range "G9:H10" of T to {65535, 65535, 65535}
			-- missing value is No Fill, for a header cell too (whose table style fills it).
			set headerFill to background color of cell "G1" of T
			set background color of range "G1:G2" of T to missing value
			my check("no fill", {background color of cell "G1" of T, background fill type of cell "G1" of T, background color of cell "G2" of T, background color of cell "H1" of T is headerFill, headerFill is missing value}, {missing value, no fill, missing value, true, false})
			set background color of cell "G1" of T to headerFill
			try
				set text color of cell "G2" of T to missing value
				error "Tables test, text color missing value: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			set text inset of range "G9:H10" of T to 10
			my check("text inset", {text inset of cell "H10" of T, text inset of cell "B2" of T}, {10.0, 4.0})
			set text inset of range "G9:H10" of T to 4

			-- Sizes read on a sheet that isn't showing.
			set {oldHeight, oldSelection} to {height of row 2 of T, name of selection range of T}
			tell D to set otherSheet to make new sheet
			set active sheet of D to otherSheet
			set height of row 2 of T to 40
			my check("height on a sheet that isn't showing", height of row 2 of T, 40.0)
			set height of row 2 of T to oldHeight
			set active sheet of D to sheet 1 of D
			delete otherSheet
			set selection range of T to range oldSelection of T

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
			set format of C to currency
			my check("a format of its own", {format, automatic format} of C, {currency, false})
			set format of C to automatic

			-- A cell with the automatic format shows the format of what was typed in it.
			set theTyped to {"$5", "12%", "1h 30m", "3/4/2014", "1E3", "1 1/2", "12", "hello", "=1+1"}
			set theFormats to {currency, percent, duration, date and time, scientific, fraction, automatic, automatic, automatic}
			repeat with i from 1 to count of theTyped
				set value of cell "H2" of T to item i of theTyped
				my check("format shown for " & item i of theTyped, {format, automatic format} of cell "H2" of T, {item i of theFormats, true})
			end repeat
			set value of cell "H2" of T to "$5"
			my check("details of a typed currency", {decimal places, currency code} of cell "H2" of T, {2, "USD"})
			set value of cell "H2" of T to missing value
			set format of cell "H2" of T to automatic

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
			my check("slider shows a number", (control format of C) is number, true)
			set control format of C to percent
			my check("slider shows a percent", {control format, formatted value, value} of C, {percent, "300%", 3.0})
			set control format of C to number
			set format of C to stepper
			my check("stepper", {format, maximum value} of C, {stepper, 10.0})
			try
				set control format of C to date and time
				error "Tables test, a control showing a date: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			my check("no control format", control format of cell "B2" of T, missing value)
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
			my check("not a pop-up", {pop up menu items, pop up menu starts blank} of cell "B2" of T, {missing value, missing value})
			-- Start with First Item gives an empty pop-up cell the first item.
			set row count of T to 17
			set value of range "F15:F16" of T to {"x", "y"}
			set format of range "F15:F17" of T to pop up menu
			my check("a pop-up starts blank", {pop up menu starts blank, value} of cell "F17" of T, {true, missing value})
			set pop up menu starts blank of range "F15:F17" of T to false
			my check("a pop-up starts with the first item", {pop up menu starts blank, value} of cell "F17" of T, {false, "x"})

			-- Numeral systems.
			set value of range "E15:E16" of T to {255, -5}
			set format of range "E15:E16" of T to numeral system
			my check("numeral system", {numeral base, base places, twos complement, formatted value} of cell "E15" of T, {10, 0, false, "255"})
			set numeral base of range "E15:E16" of T to 16
			set base places of range "E15:E16" of T to 4
			my check("hexadecimal", formatted value of range "E15:E16" of T, {{"00FF"}, {"-0005"}})
			set twos complement of range "E15:E16" of T to true
			my check("two's complement", {twos complement of cell "E16" of T, formatted value of cell "E16" of T, value of cell "E16" of T}, {true, "FFFFFFFB", -5.0})
			set numeral base of cell "E16" of T to 10
			try
				set twos complement of cell "E16" of T to true
				error "Tables test, two's complement in base 10: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			try
				set numeral base of cell "E16" of T to 37
				error "Tables test, base 37: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			my check("not a numeral system", numeral base of cell "B2" of T, missing value)
			repeat 5 times
				remove row 13 of T
			end repeat
			my check("no custom format", custom format name of cell "B2" of T, missing value)

			-- Hidden rows and columns.
			set hidden of row 10 of T to true
			set hidden of column 6 of T to true
			my check("hidden", {hidden of row 10 of T, hidden of row 9 of T, hidden of column 6 of T, name of rows of T whose hidden is true}, {true, false, true, {"10"}})
			-- Formats pass over the cells of hidden rows and columns, as the
			-- inspector does with cells selected across them; values reach them.
			set value of range "F9:F11" of T to {"x", "y", "z"}
			set value of range "D9:D11" of T to {1, 2, 3}
			set italic of range "D9:D11" of T to true
			my check("formatting passes over hidden rows", italic of cells of range "D9:D11" of T, {true, false, true})
			repeat with way in {"italic", "format", "border", "highlight rule", "text"}
				set way to contents of way
				try
					if way is "italic" then set italic of cell "D10" of T to true
					if way is "format" then set format of range "F9:F11" of T to currency
					if way is "border" then set top border of cell "D10" of T to {stroke width:2}
					if way is "highlight rule" then make new highlight rule at end of highlight rules of cell "D10" of T with properties {condition:number greater than, value:0}
					if way is "text" then set bold of object text of cell "D10" of T to true
					error "Tables test, " & way & " of hidden cells: no error" number 9999
				on error message number n
					if n is 9999 then error message
					my check(way & " of hidden cells", message contains "hidden", true)
				end try
			end repeat
			set hidden of row 10 of T to false
			set format of cell "D10" of T to currency
			set hidden of row 10 of T to true
			set value of cell "D10" of T to missing value
			my check("a cell of a hidden row emptied", {value of cell "D10" of T, format of cell "D10" of T}, {missing value, currency})
			set value of cell "D10" of T to 2
			clear range "D9:F11" of T
			my check("hidden cells cleared", {value of cells of range "D9:D11" of T, value of cells of range "F9:F11" of T, format of cell "D10" of T}, {{missing value, missing value, missing value}, {missing value, missing value, missing value}, currency})
			set value of range "E9:E11" of T to {1, 2, 3}
			set value of range "E9:E11" of T to missing value
			my check("hidden cells set to missing value", value of cells of range "E9:E11" of T, {missing value, missing value, missing value})
			set italic of range "D9:D11" of T to false
			set hidden of row 10 of T to false
			set hidden of column 6 of T to false
			set format of cell "D10" of T to automatic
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
			my check("no comment author", comment author of cell "B2" of T, missing value)

			-- Under a scripting author a new comment is by it; one that is changed keeps its author.
			set theAuthor to author name of application "Numbers"
			set comment of cell "B2" of T to "By the user"
			try
				set scripting author of application "Numbers" to "Scripting Author Test"
				set comment of cell "C3" of T to "By the script"
				set comment of cell "B2" of T to "By the user, changed"
				my check("comment authors", {comment author of cell "B2" of T, comment author of cell "C3" of T}, {theAuthor, "Scripting Author Test"})
				set scripting author of application "Numbers" to missing value
			on error message number n
				set scripting author of application "Numbers" to missing value
				error message number n
			end try
			set comment of cell "D4" of T to "By the user again"
			my check("comment author after", {comment author of cell "D4" of T, author name of application "Numbers"}, {theAuthor, theAuthor})
			set comment of cell "B2" of T to missing value
			set comment of cell "C3" of T to missing value
			set comment of cell "D4" of T to missing value
			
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
			-- The numbers of rows, columns and headers, in whatever order they come.
			tell sheet 1 of D to make new table with properties {name:"One", row count:2, column count:1, header column count:0, header row count:0}
			set T2 to table "One" of sheet 1 of D
			my check("one-column table", {row count, column count, header column count, header row count} of T2, {2, 1, 0, 0})
			set properties of T2 to {header column count:3, column count:5, header row count:2, footer row count:1, row count:6}
			my check("more headers and rows at once", {row count, column count, header column count, header row count, footer row count} of T2, {6, 5, 3, 2, 1})
			set properties of T2 to {row count:2, footer row count:0, header row count:1, column count:2, header column count:1}
			my check("fewer headers and rows at once", {row count, column count, header column count, header row count, footer row count} of T2, {2, 2, 1, 1, 0})
			try
				set properties of T2 to {column count:1, header column count:2}
				error "Tables test, more header columns than columns: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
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
			-- The row of a cell, deleted, is that row.
			tell T to make new row at after row 2 with data {"gone"}
			delete row of cell "A3" of T
			my check("the row of a cell deleted", {row count of T, value of cell "B2" of T, value of cell "A3" of T is "gone"}, {n + 1, 12.5, false})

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
			-- As Sort Descending in the column's menu: charts and formulas keep the cells they refer to, which show
			-- the rows now there; a cell's comment goes with its row.
			delete S
			tell sheet 1 of D to make new table with properties {name:"Sorted", row count:4, column count:3, header row count:1, header column count:1}
			set S to table "Sorted" of sheet 1 of D
			set format of row 1 of S to text
			set value of range "A1:C4" of S to {{"Item", "Jan", "Feb"}, {"Alpha", 1, 2}, {"Beta", 5, 6}, {"Gamma", 9, 10}}
			set comment of cell "B2" of S to "on Alpha"
			tell sheet 1 of D to set sortChart to make new chart with data (range "A2:C2" of S) with properties {chart type:line chart}
			tell sheet 1 of D to set refTable to make new table with properties {name:"Refers", row count:2, column count:2, header row count:0, header column count:0}
			set value of cell "A1" of refTable to "=Sorted::A2"
			sort S by column 2 of S direction descending
			my check("sorted", value of column 1 of S, {"Item", "Gamma", "Beta", "Alpha"})
			my check("a chart keeps its cells", {values reference of series 1 of sortChart, name of series 1 of sortChart, values of series 1 of sortChart}, {get range "B2:C2" of S, "Gamma", {9, 10}})
			my check("a formula keeps its cell", {formula of cell "A1" of refTable, value of cell "A1" of refTable}, {"=Sorted::A2", "Gamma"})
			my check("a comment goes with its row", {comment of cell "B4" of S, comment of cell "B2" of S}, {"on Alpha", missing value})
			delete sortChart
			delete refTable
			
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
			-- A range of cells isn't deleted, by its name or as the cell range of a table.
			repeat with i from 1 to 2
				try
					if i is 1 then delete range "A1:B2" of S
					if i is 2 then delete cell range of S
					error "Tables test, range deleted: no error" number 9999
				on error message number n
					if n is 9999 then error message
					if message does not contain "delete its rows or columns" then error "Tables test, range deleted " & i & ": " & message
				end try
			end repeat
			my check("nothing was deleted for a range", {row count of S, column count of S}, {10, 5})
			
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

			-- The rest of the Table inspector, on a table of its own.
			tell sheet 1 of D to make new table with properties {name:"Options", row count:6, column count:4}
			set O to table "Options" of sheet 1 of D
			set selection range of O to range "D6" of O
			set value of cell "B3" of O to "x"
			my check("an outline to begin with", outline of O is not missing value, true)
			set outline of O to {stroke color:{65535, 0, 0}, stroke width:2, stroke type:solid}
			set theOutline to outline of O
			my check("outline", {stroke color of theOutline, stroke width of theOutline, stroke type of theOutline}, {{65535, 0, 0}, 2.0, solid})
			set name outlined of O to true
			my check("name outlined", name outlined of O, true)
			set outline of O to missing value
			my check("no outline", {outline of O, name outlined of O}, {missing value, false})
			set outline of O to {stroke width:1, stroke type:long dash}
			my check("outline back", {stroke width, stroke type, stroke color} of (get outline of O), {1.0, long dash, {65535, 0, 0}})
			set horizontal gridlines of O to false
			set vertical gridlines of O to false
			set header row gridlines of O to false
			set header column gridlines of O to false
			set footer row gridlines of O to false
			my check("no gridlines", {horizontal gridlines, vertical gridlines, header row gridlines, header column gridlines, footer row gridlines} of O, {false, false, false, false, false})
			set vertical gridlines of O to true
			set header row gridlines of O to true
			my check("some gridlines", {horizontal gridlines, vertical gridlines, header row gridlines, header column gridlines, footer row gridlines} of O, {false, true, true, false, false})
			set alternating row color of O to {0, 0, 65535}
			set alternating rows of O to true
			my check("alternating row color", {alternating row color, alternating rows} of O, {{0, 0, 65535}, true})
			set auto fit rows of O to false
			my check("rows don't fit", auto fit rows of O, false)
			set auto fit rows of O to true
			my check("rows fit", auto fit rows of O, true)
			set font name of O to "Georgia"
			my check("table font", {font name of O, font name of cell "B3" of O}, {"Georgia", "Georgia"})
			set size0 to font size of O
			set font size of O to size0 * 1.5
			my near("table font size", font size of O, size0 * 1.5)
			my near("font size of a cell", font size of cell "B3" of O, size0 * 1.5)
			set header rows repeated of O to false
			my check("header rows repeated", {header rows repeated of O, header columns repeated of O}, {false, true})
			set header rows repeated of O to true
			set header columns repeated of O to false
			my check("header columns repeated", {header rows repeated of O, header columns repeated of O}, {true, false})
			set p to properties of O
			my check("options in properties", {horizontal gridlines of p, font name of p, auto fit rows of p}, {false, "Georgia", true})
			my check("selection after the options", name of selection range of O, "D6:D6")
			-- The Table Styles of the inspector.
			my check("table style to begin with", table style of O, 1)
			set headerFill to background color of cell "B1" of O
			set table style of O to 3
			my check("table style", {table style of O, background color of cell "B1" of O is headerFill}, {3, false})
			try
				set table style of O to 7
				error "Tables test, table style 7: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			set table style of O to 1
			my check("table style back", table style of O, 1)
			my check("left to right", right to left of O, false)
			set right to left of O to true
			my check("right to left", right to left of O, true)
			set right to left of O to false
			-- Resize Row and Column to Fit Content.
			set height of row 4 of O to 60
			set width of column 3 of O to 200
			set value of cell "C2" of O to "a few words"
			set emptyWidth to width of column 4 of O
			fit height rows 3 thru 4 of O
			set fitted to height of rows 3 thru 4 of O
			my check("rows fitted", {item 1 of fitted < 40, item 2 of fitted < 40}, {true, true})
			fit width columns 2 thru 3 of O
			set fitted to width of columns 2 thru 3 of O
			my check("columns fitted", {item 2 of fitted < 200, item 2 of fitted > item 1 of fitted}, {true, true})
			set width of column 3 of O to 200
			fit width every column of O
			my check("every column fitted", {width of column 3 of O < 200, width of column 4 of O}, {true, emptyWidth})
			set height of row 4 of O to 60
			fit height O
			my check("a table fitted", height of row 4 of O < 40, true)
			my check("selection after fitting", name of selection range of O, "D6:D6")
			set fitSheet to make new sheet at end of sheets of D
			set value of cell "B2" of table 1 of fitSheet to "x"
			set height of row 3 of table 1 of fitSheet to 60
			set active sheet of D to sheet 1 of D
			set selection range of O to range "D6" of O
			fit width column 2 of table 1 of fitSheet
			fit height row 3 of table 1 of fitSheet
			my check("fitted on a sheet that isn't showing", {name of active sheet of D, name of selection range of O}, {name of sheet 1 of D, "D6:D6"})
			set active sheet of D to fitSheet
			my check("what was fitted there", {width of column 2 of table 1 of fitSheet < 30, height of row 3 of table 1 of fitSheet < 30}, {true, true})
			set active sheet of D to sheet 1 of D
			delete fitSheet
			set selection range of O to range "D6" of O
			set value of cell "C2" of O to missing value
			try
				fit width {}
				error "Tables test, fit nothing: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try

			-- Merged ranges are elements of a table, in order from the top.
			merge range "C4:D5" of O
			merge range "B2:C2" of O
			merge range "B4:B5" of O
			my check("merged ranges in order", name of merged ranges of O, {"B2:C2", "B4:B5", "C4:D5"})
			my check("items of merged ranges", name of items 1 thru 2 of merged ranges of O, {"B2:C2", "B4:B5"})
			my check("merged ranges 2 thru 3", name of merged ranges 2 thru 3 of O, {"B4:B5", "C4:D5"})
			my check("merged ranges whose", name of merged ranges of O whose name contains "4", {"B4:B5", "C4:D5"})
			my check("first merged range whose", name of first merged range of O whose name ends with "5", "B4:B5")
			my check("every merged range", {count of every merged range of O, count merged ranges of O}, {3, 3})
			my check("merged range by name", name of merged range "c4:d5" of O, "C4:D5")
			my check("last items of merged ranges", name of items -2 thru -1 of merged ranges of O, {"B4:B5", "C4:D5"})
			my check("items of rows", name of items 2 thru 3 of rows of O, {"2", "3"})
			try
				get items 2 thru 4 of merged ranges of O
				error "Tables test, too many items of merged ranges: no error" number 9999
			on error message number n
				if n is not -1719 then error "Tables test, too many items of merged ranges: " & n & ", " & message
			end try
			my check("a merged range is a range", value of merged range 1 of O, {{missing value, missing value}})
			delete table "Options" of sheet 1 of D

			-- Conditional highlighting: the rules of a range, as the inspector shows them.
			tell sheet 1 of D to make new table with properties {name:"Highlights", row count:8, column count:5}
			set H to table "Highlights" of sheet 1 of D
			set selection range of H to range "E8" of H
			set value of range "B2:B6" of H to {{5}, {50}, {150}, {500}, {1000}}
			set R to range "B2:B6" of H
			my check("no highlight rules", count of highlight rules of R, 0)
			set h1 to make new highlight rule at end of highlight rules of R with properties {condition:number greater than, value:100, highlight style:green fill}
			my check("highlight rule", {condition of h1, value of h1, second value of h1, unit of h1, highlight style of h1}, {number greater than, 100, missing value, missing value, green fill})
			my check("a preset's look", {bold of h1, italic of h1, background color of h1 is not missing value}, {false, false, true})
			set h2 to make new highlight rule at end of highlight rules of R with properties {condition:number between, value:1, second value:10, bold:true, text color:{65535, 0, 0}}
			my check("custom look", {highlight style of h2, bold of h2, text color of h2, background color of h2}, {custom, true, {65535, 0, 0}, missing value})
			my check("rules of a cell of the range", count of highlight rules of cell "B4" of H, 2)
			my check("rules of a cell outside", count of highlight rules of cell "C4" of H, 0)
			set p to properties of h2
			my check("highlight rule properties", {class of p, condition of p, value of p, second value of p, bold of p}, {highlight rule, number between, 1, 10, true})
			set h3 to make new highlight rule at end of highlight rules of R with properties {condition:text containing, value:"abc"}
			my check("text condition", {value of h3, highlight style of h3}, {"abc", green fill})
			set value of h3 to "xyz"
			set condition of h3 to text starting with
			my check("text condition changed", {condition of h3, value of h3}, {text starting with, "xyz"})
			set properties of h3 to {condition:number less than, value:cell "D2" of H, highlight style:blue fill}
			set v to value of h3
			my check("a cell as value", {condition of h3, name of v, highlight style of h3}, {number less than, "D2", blue fill})
			set italic of h3 to true
			my check("a preset made custom", {highlight style of h3, italic of h3}, {custom, true})
			set underline type of h3 to single underline
			set strikethrough type of h3 to single strikethrough
			my check("lines", {underline type of h3, strikethrough type of h3}, {single underline, single strikethrough})
			set background color of h3 to missing value
			my check("no fill", background color of h3, missing value)
			set aDay to my makeDate(2014, 3, 3, 0, 0)
			set h4 to make new highlight rule at end of highlight rules of R with properties {condition:date before, value:aDay}
			my check("date condition", {value of h4, unit of h4}, {aDay, missing value})
			set properties of h4 to {condition:date between, value:2, second value:4, unit:calendar months, ago:true}
			my check("relative dates", {value of h4, second value of h4, unit of h4, ago of h4}, {2, 4, calendar months, true})
			set h5 to make new highlight rule at end of highlight rules of R with properties {condition:number in top, value:15}
			my check("in top", {unit of h5, value of h5}, {ranked values, 15})
			set unit of h5 to percent
			my check("in top percent", {unit of h5, value of h5}, {percent, 15})
			set h6 to make new highlight rule at end of highlight rules of R with properties {condition:duration greater than, value:5400}
			my check("duration condition", {condition of h6, value of h6}, {duration greater than, 5400})
			make new highlight rule at beginning of highlight rules of R with properties {condition:cell blank}
			my check("rule at beginning", {condition of highlight rules of R}, {{cell blank, number greater than, number between, number less than, date between, number in top, duration greater than}})
			delete highlight rule 1 of R
			delete (highlight rules of R whose condition is number in top)
			my check("delete rules", count of highlight rules of R, 5)
			make new highlight rule at end of highlight rules of range "C2" of H with properties {condition:cell not blank}
			my check("rules of a range are those of its cells", count of highlight rules of range "B2:C6" of H, 6)
			repeat with kind in {{number equal to, 1}, {number not equal to, 2}, {number greater than or equal to, 3}, {number less than or equal to, 4}, {text equal to, "a"}, {text not equal to, "b"}, {text ending with, "c"}, {text not containing, "d"}, {duration not equal to, 60}, {duration less than, 120}}
				set hr to make new highlight rule at end of highlight rules of range "D3" of H with properties {condition:item 1 of kind, value:item 2 of kind}
				my check("condition " & item 1 of kind, {condition of hr, value of hr}, contents of kind)
			end repeat
			repeat with kind in {number above average, number below average, date today, date yesterday, date tomorrow, duration above average, duration below average, cell blank, cell not blank}
				set hr to make new highlight rule at end of highlight rules of range "D4" of H with properties {condition:kind}
				my check("condition " & kind, {condition of hr, value of hr}, {contents of kind, missing value})
			end repeat
			-- A cell named with $, as in a formula, keeps its column, its row or both
			-- (Preserve Column and Preserve Row of the inspector); without, each cell of
			-- the range compares with the cell as far from it as the first is from the cell given.
			repeat with kind in {{"A2", {4, 2}}, {"$A$2", {2, 1}}, {"A$2", {2, 2}}, {"$A2", {4, 1}}}
				set hr to make new highlight rule at end of highlight rules of range "C6:D8" of H with properties {condition:number greater than, value:cell (item 1 of kind) of H}
				set c to value of highlight rule 1 of range "D8" of H
				my check("cell " & item 1 of kind & " from another cell", {address of row of c, address of column of c}, item 2 of kind)
				-- What is read gives the same rule again.
				set value of hr to (get value of hr)
				set c to value of highlight rule 1 of range "D8" of H
				my check("cell " & item 1 of kind & " read and set again", {address of row of c, address of column of c}, item 2 of kind)
				delete every highlight rule of range "C6:D8" of H
			end repeat
			try
				make new highlight rule at end of highlight rules of R with properties {condition:number between, value:1}
				error "Tables test, between without a second value: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			try
				make new highlight rule at end of highlight rules of R with properties {condition:text containing, value:5}
				error "Tables test, text condition with a number: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			delete every highlight rule of R
			my check("clear all rules", count of highlight rules of R, 0)
			my check("selection after highlighting", name of selection range of H, "E8:E8")
			delete table "Highlights" of sheet 1 of D

			-- The text of a cell as rich text: formatting of part of it, links and paragraphs.
			tell sheet 1 of D to make new table with properties {name:"Text", row count:6, column count:4}
			set X to table "Text" of sheet 1 of D
			set selection range of X to range "D6" of X
			set value of cell "B2" of X to "hello brave world"
			my check("cell text", {object text of cell "B2" of X as text, count of words of object text of cell "B2" of X}, {"hello brave world", 3})
			set bold of word 2 of object text of cell "B2" of X to true
			set properties of word 3 of object text of cell "B2" of X to {italic:true, color:{0, 0, 65535}}
			set link of word 1 of object text of cell "B2" of X to "http://example.com/"
			my check("value of a rich text cell", value of cell "B2" of X, "hello brave world")
			set theRuns to {}
			repeat with theRun in attribute runs of object text of cell "B2" of X
				set theRuns to theRuns & {{contents of (theRun as text), bold of theRun, italic of theRun}}
			end repeat
			my check("attribute runs of a cell", theRuns, {{"hello", false, false}, {" ", false, false}, {"brave", true, false}, {" ", false, false}, {"world", false, true}})
			my check("formatting of part of a cell", {bold of word 1 of object text of cell "B2" of X, color of word 3 of object text of cell "B2" of X, link of word 1 of object text of cell "B2" of X, link of word 2 of object text of cell "B2" of X}, {false, {0, 0, 65535}, "http://example.com/", missing value})
			set object text of cell "B3" of X to "first paragraph" & return & "second paragraph"
			set size of paragraph 2 of object text of cell "B3" of X to 20
			my check("paragraphs in a cell", {count of paragraphs of object text of cell "B3" of X, size of paragraph 2 of object text of cell "B3" of X, size of paragraph 1 of object text of cell "B3" of X is not 20}, {2, 20, true})
			my check("value of a cell with paragraphs", paragraphs of (get value of cell "B3" of X), {"first paragraph", "second paragraph"})
			set object text of cell "B4" of X to "one" & (character id 8232) & "two"
			my check("a line break in a cell", {count of paragraphs of object text of cell "B4" of X, value of cell "B4" of X}, {1, "one" & (character id 8232) & "two"})
			-- A link on part of text that is all alike.
			set value of cell "B5" of X to "see the example site"
			set link of words 3 thru 4 of object text of cell "B5" of X to "https://example.com/"
			my check("link on part of plain text", {link of attribute runs of object text of cell "B5" of X, value of cell "B5" of X}, {{missing value, "https://example.com/"}, "see the example site"})
			set link of words 3 thru 4 of object text of cell "B5" of X to missing value
			my check("link on part of the text removed", link of attribute runs of object text of cell "B5" of X, {missing value})
			make new word at end of object text of cell "B2" of X with data " again"
			delete word 1 of object text of cell "B2" of X
			my check("make and delete in a cell", value of cell "B2" of X, " brave world again")
			my check("formatting kept", {bold of word 1 of object text of cell "B2" of X, italic of word 2 of object text of cell "B2" of X}, {true, true})
			set object text of cell "C2" of X to "12"
			my check("plain text goes in as typed", {value of cell "C2" of X, class of (get value of cell "C2" of X)}, {12, real})
			set object text of cell "C3" of X to "plain"
			my check("plain text", {value of cell "C3" of X, count of attribute runs of object text of cell "C3" of X}, {"plain", 1})
			-- Formatting all of the text formats the cell, and a number stays one.
			set bold of object text of cell "C2" of X to true
			set color of object text of cell "C2" of X to {65535, 0, 0}
			my check("formatting of all of a cell", {bold of cell "C2" of X, text color of cell "C2" of X, class of (get value of cell "C2" of X)}, {true, {65535, 0, 0}, real})
			-- A paragraph style for all of the text is the cell's; a character style makes rich text.
			set paragraph style of object text of cell "C4" of X to "Title"
			my check("paragraph style of a cell", {name of paragraph style of object text of cell "C4" of X, font size of cell "C4" of X}, {"Title", 30.0})
			set value of cell "C5" of X to "styled"
			set character style of object text of cell "C5" of X to "Italic"
			my check("character style of a cell", {name of character style of object text of cell "C5" of X, value of cell "C5" of X}, {"Italic", "styled"})
			my check("selection after cell text", name of selection range of X, "D6:D6")
			set locked of X to true
			try
				set bold of word 1 of object text of cell "C3" of X to true
				error "Tables test, text of a cell of a locked table: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			set locked of X to false
			my check("locked table unchanged", bold of word 1 of object text of cell "C3" of X, false)
			delete table "Text" of sheet 1 of D

			-- Custom formats, made from format codes, given to cells, changed and deleted.
			set W to make new custom format at D with properties {name:"Weight", format code:"0.0 \"kg\""}
			my check("custom format", {name of W, format of W, format code of W}, {"Weight", number, "0.0\" kg\""})
			make new custom format at D with properties {name:"Sizes", format code:"[=1]\"one\";[=2]\"two\";[=3]\"three\";[>=1000]#,##0.0,\"K\";0.0"}
			make new custom format at D with properties {name:"Due", format code:"\"Due \"yyyy-mm-dd"}
			make new custom format at D with properties {name:"Greeting", format code:"\"Hello, \"@\"!\""}
			set N to make new custom format at D with properties {format code:"000-00-0000"}
			make new custom format at D with properties {name:"Small", format code:"0.00E+00\" m\""}
			my check("custom format kinds", {format of custom format "Due" of D, format of custom format "Greeting" of D, name of N}, {date and time, text, "Custom Format"})
			my check("custom format of rules", format code of custom format "Sizes" of D, "[=1]\"one\";[=2]\"two\";[=3]\"three\";[>=1000]#,##0.0,\"K\";0.0")
			set value of range "H2:H7" of T to {{12.34}, {2}, {12345}, {7}, {123456789}, {0.00123}}
			set custom format name of cell "H2" of T to "Weight"
			set custom format name of range "H3:H5" of T to "Sizes"
			set custom format name of cell "H6" of T to name of N
			set custom format name of cell "H7" of T to "Small"
			set value of cell "H8" of T to "Ann"
			set custom format name of cell "H8" of T to "Greeting"
			set value of cell "H9" of T to my makeDate(2014, 3, 4, 0, 0)
			set custom format name of cell "H9" of T to "Due"
			my check("custom formats shown", formatted value of range "H2:H9" of T, {{"12.3 kg"}, {"two"}, {"12.3K"}, {"7.0"}, {"123-45-6789"}, {"1.23E-03 m"}, {"Hello, Ann!"}, {"Due 2014-03-04"}})
			my check("format of a custom format", {format of cell "H2" of T, custom format name of cell "H2" of T}, {missing value, "Weight"})
			set format code of W to "0.00\" g\""
			set name of W to "Grams"
			my check("custom format changed", {formatted value of cell "H2" of T, custom format name of cell "H2" of T}, {"12.34 g", "Grams"})
			try
				set format code of custom format "Grams" of D to "yyyy"
				error "Tables test, custom format changing kind: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			try
				make new custom format at D with properties {name:"Grams", format code:"0"}
				error "Tables test, custom format name taken: no error" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			delete custom format "Grams" of D
			delete custom format "Greeting" of D
			my check("custom format deleted", {name of every custom format of D, formatted value of cell "H2" of T, formatted value of cell "H8" of T}, {{"Sizes", "Due", "Custom Format", "Small"}, "12.34", "Ann"})
			-- A comment a script gives a cell opens no popover (closing the window with one open crashed).
			set comment of cell "H2" of T to "Checked"
			my check("comment without popover", comment of cell "H2" of T, "Checked")

		on error message number n
			close D saving no
			error message number n
		end try
		close D saving no
	end using terms from
end tell
return "OK"
