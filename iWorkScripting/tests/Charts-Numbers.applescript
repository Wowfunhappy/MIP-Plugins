-- Exercises the terminology of Charts.sdef in Numbers, where a chart shows
-- cells of tables: making charts of every type from a range, reading and
-- setting the cells they show, their data, title, legend, axes and series.
-- Makes its own document and closes it without saving.
-- Returns "OK", or raises an error that names the check that failed.

on check(what, actual, expected)
	if actual is not expected then error "Charts test failed: " & what
end check

on checkNear(what, actual, expected)
	if actual is missing value then error "Charts test failed: " & what & " (no value)"
	if actual < expected - 0.6 or actual > expected + 0.6 then error "Charts test failed: " & what
end checkNear

-- Colors come back within a rounding of what was set.
on checkColor(what, actual, expected)
	if actual is missing value then error "Charts test failed: " & what & " (no color)"
	repeat with i from 1 to 3
		set difference to (item i of actual) - (item i of expected)
		if difference < -2 or difference > 2 then error "Charts test failed: " & what
	end repeat
end checkColor

on run
	tell application "Numbers"
		set theDocument to make new document
		try
			my setUp(theDocument)
			my testTypes(theDocument)
			my testCells(theDocument)
			my testData(theDocument)
			my testMaking(theDocument)
			my testLooks(theDocument)
			my testItems(theDocument)
			my testErrors(theDocument)
		on error message number errorNumber
			close theDocument saving no
			error message number errorNumber
		end try
		close theDocument saving no
	end tell
	return "OK"
end run

-- Two tables to chart: "Sales" on the first sheet, with a header row and a
-- header column, and "Costs" on a second sheet.
on setUp(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theTable to table 1 of sheet 1 of theDocument
			set name of theTable to "Sales"
			set row count of theTable to 5
			set column count of theTable to 4
			set value of cell range of theTable to {{"", "Q1", "Q2", "Q3"}, {"North", 1, 2, 3}, {"South", 4, 5, 6}, {"East", 7, 8, 9}, {"West", 10, 11, 12}}
			make new sheet at end of sheets of theDocument with properties {name:"More"}
			set otherTable to table 1 of sheet 2 of theDocument
			set name of otherTable to "Costs"
			set row count of otherTable to 5
			set column count of otherTable to 3
			set value of cell range of otherTable to {{"", "Rent", "Pay"}, {"a", 100, 200}, {"b", 300, 400}, {"c", 500, 600}, {"d", 700, 800}}
			set active sheet of theDocument to sheet 1 of theDocument
		end using terms from
	end tell
end setUp

-- Every type of chart can be made of the cells of a table and described in
-- full, and a chart can be changed into every type without losing its cells.
on testTypes(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to sheet 1 of theDocument
			set theTable to table 1 of theSheet
			set theKinds to {column chart, stacked column chart, bar chart, stacked bar chart, area chart, stacked area chart, line chart, pie chart, scatter chart, mixed chart, two axis chart, bubble chart, interactive column chart, interactive bar chart, interactive scatter chart, interactive bubble chart, three D column chart, three D stacked column chart, three D bar chart, three D stacked bar chart, three D area chart, three D stacked area chart, three D line chart, three D pie chart}
			repeat with aKind in theKinds
				set theKind to contents of aKind
				tell theSheet to set theChart to make new chart with data range "A1:D5" of theTable with properties {chart type:theKind}
				my check("chart type of a new chart", chart type of theChart, theKind)
				set theProperties to properties of theChart
				my check("properties of a new chart", {class of theProperties, chart type of theProperties}, {chart, theKind})
				set seriesProperties to properties of every series of theChart
				my check("series of a new chart", (count of seriesProperties) > 0, true)
				if value axis of theChart is not missing value then
					set axisProperties to properties of value axis of theChart
					set axisProperties to properties of category axis of theChart
				end if
				if second value axis of theChart is not missing value then set axisProperties to properties of second value axis of theChart
				-- The chart shows the cells, cut the way Numbers cuts them for the type.
				if theKind is pie chart or theKind is three D pie chart then
					my check("wedges are rows", {group by of theChart, name of every series of theChart}, {chart row, {"North", "South", "East", "West"}})
					my check("cells of a wedge", {values reference of series 2 of theChart, name reference of series 2 of theChart}, {get range "B3:D3" of theTable, get cell "A3" of theTable})
				else if theKind is in {scatter chart, interactive scatter chart} then
					my check("scatter series", {group by of theChart, shared x values of theChart, name of every series of theChart}, {chart column, true, {"Q2", "Q3"}})
					my check("cells of a scatter series", {x values reference of series 2 of theChart, values reference of series 2 of theChart}, {get range "B2:B5" of theTable, get range "D2:D5" of theTable})
					-- An interactive chart has the values of the set of data it is showing.
					if theKind is scatter chart then my check("values of a scatter series", {x values of series 2 of theChart, values of series 2 of theChart}, {{1, 4, 7, 10}, {3, 6, 9, 12}})
				else if theKind is in {bubble chart, interactive bubble chart} then
					my check("bubble series", {group by of theChart, count of series of theChart}, {chart column, 1})
					my check("cells of a bubble series", {x values reference of series 1 of theChart, values reference of series 1 of theChart, size values reference of series 1 of theChart}, {get range "B2:B5" of theTable, get range "C2:C5" of theTable, get range "D2:D5" of theTable})
				else
					my check("series are columns", {group by of theChart, name of every series of theChart}, {chart column, {"Q1", "Q2", "Q3"}})
					my check("data of a new chart", {row names of theChart, column names of theChart, data of theChart}, {{"North", "South", "East", "West"}, {"Q1", "Q2", "Q3"}, {{1, 2, 3}, {4, 5, 6}, {7, 8, 9}, {10, 11, 12}}})
					my check("cells of a series", {values reference of series 2 of theChart, name reference of series 2 of theChart, x values reference of series 2 of theChart, size values reference of series 2 of theChart}, {get range "C2:C5" of theTable, get cell "C1" of theTable, missing value, missing value})
					my check("cells of the category labels", category labels reference of theChart, get range "A2:A5" of theTable)
				end if
				if theKind is in {interactive column chart, interactive bar chart, interactive scatter chart, interactive bubble chart} then
					my check("current data set", current data set of theChart, 1)
				else
					my check("no current data set", current data set of theChart, missing value)
				end if
				delete theChart
			end repeat
			my check("charts deleted", count of charts of theSheet, 0)

			tell theSheet to set theChart to make new chart with data range "A1:D5" of theTable with properties {group by:chart row}
			repeat with aKind in theKinds
				set chart type of theChart to contents of aKind
				my check("chart type set", chart type of theChart, contents of aKind)
				my check("cells kept by a change of type", {group by of theChart, data of theChart}, {chart row, {{1, 2, 3}, {4, 5, 6}, {7, 8, 9}, {10, 11, 12}}})
				my check("names kept by a change of type", {row names of theChart, column names of theChart}, {{"North", "South", "East", "West"}, {"Q1", "Q2", "Q3"}})
				set theProperties to properties of theChart
				set seriesProperties to properties of every series of theChart
			end repeat
			delete theChart
		end using terms from
	end tell
end testTypes

-- Which cells a chart shows, and giving it others.
on testCells(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to sheet 1 of theDocument
			set theTable to table 1 of theSheet
			set otherTable to table 1 of sheet 2 of theDocument
			tell theSheet to set theChart to make new chart with data range "A1:D5" of theTable

			-- The references are real ones.
			set theCells to values reference of series 3 of theChart
			my check("class of a reference", class of theCells, range)
			my check("a reference can be used", {name of theCells, value of theCells}, {"D2:D5", {{3}, {6}, {9}, {12}}})
			my check("the cell of a name", value of (name reference of series 3 of theChart), "Q3")
			my check("the cells of the labels", value of (category labels reference of theChart), {{"North"}, {"South"}, {"East"}, {"West"}})

			-- The chart follows the table.
			set value of cell "D3" of theTable to 60
			set value of cell "D1" of theTable to "Third"
			set value of cell "A5" of theTable to "Far West"
			my check("values follow the cells", values of series 3 of theChart, {3, 60, 9, 12})
			my check("names follow the cells", {name of series 3 of theChart, column names of theChart, row names of theChart}, {"Third", {"Q1", "Q2", "Third"}, {"North", "South", "East", "Far West"}})
			set value of cell "D3" of theTable to 6
			set value of cell "D1" of theTable to "Q3"
			set value of cell "A5" of theTable to "West"
			-- All the body cells of a column: the series grows with the table.
			set row count of theTable to 6
			set value of cell "D6" of theTable to 15
			my check("a series of a whole column grows", {values of series 3 of theChart, values reference of series 3 of theChart}, {{3, 6, 9, 12, 15}, get range "D2:D6" of theTable})
			delete row 6 of theTable
			my check("and shrinks with it", {values of series 3 of theChart, values reference of series 3 of theChart}, {{3, 6, 9, 12}, get range "D2:D5" of theTable})

			-- Series that are rows.
			set group by of theChart to chart row
			my check("grouped by row", {group by of theChart, name of every series of theChart}, {chart row, {"North", "South", "East", "West"}})
			my check("cells of a row series", {values reference of series 2 of theChart, name reference of series 2 of theChart, category labels reference of theChart}, {get range "B3:D3" of theTable, get cell "A3" of theTable, get range "B1:D1" of theTable})
			my check("data is as the table has it", {row names of theChart, column names of theChart, data of theChart}, {{"North", "South", "East", "West"}, {"Q1", "Q2", "Q3"}, {{1, 2, 3}, {4, 5, 6}, {7, 8, 9}, {10, 11, 12}}})
			set group by of theChart to chart column
			my check("grouped by column again", {group by of theChart, values reference of series 2 of theChart}, {chart column, get range "C2:C5" of theTable})

			-- A series of another table, on another sheet.
			set values reference of series 3 of theChart to range "C2:C5" of otherTable
			set name reference of series 3 of theChart to cell "C1" of otherTable
			my check("series of another table", {name of series 3 of theChart, values of series 3 of theChart}, {"Pay", {200, 400, 600, 800}})
			my check("cells of another table", {values reference of series 3 of theChart, name reference of series 3 of theChart}, {get range "C2:C5" of otherTable, get cell "C1" of otherTable})
			my check("the other series are unchanged", {values reference of series 1 of theChart, values of series 2 of theChart}, {get range "B2:B5" of theTable, {2, 5, 8, 11}})
			my check("data of two tables", data of theChart, {{1, 2, 200}, {4, 5, 400}, {7, 8, 600}, {10, 11, 800}})

			-- Cells that are apart.
			set values reference of series 1 of theChart to {range "B2:B3" of theTable, range "D4:D5" of theTable}
			my check("ranges that are apart", {values reference of series 1 of theChart, values of series 1 of theChart}, {{get range "B2:B3" of theTable, get range "D4:D5" of theTable}, {1, 4, 9, 12}})
			-- A column of a table is all its body cells.
			set values reference of series 1 of theChart to column "B" of theTable
			my check("a column", {values reference of series 1 of theChart, values of series 1 of theChart}, {get range "B2:B5" of theTable, {1, 4, 7, 10}})
			-- Part of a column stays that part; the series has nothing for the last category.
			set values reference of series 1 of theChart to range "B2:B4" of theTable
			my check("part of a column", {values reference of series 1 of theChart, values of series 1 of theChart}, {get range "B2:B4" of theTable, {1, 4, 7, missing value}})
			set values reference of series 1 of theChart to range "B2:B5" of theTable

			-- The labels of the categories.
			set category labels reference of theChart to range "A2:A5" of otherTable
			my check("category labels of another table", {category labels reference of theChart, row names of theChart}, {get range "A2:A5" of otherTable, {"a", "b", "c", "d"}})
			set category labels reference of theChart to {cell "A2" of theTable, cell "A3" of theTable, range "A4:A5" of otherTable}
			my check("category labels of two tables", {category labels reference of theChart, row names of theChart}, {{get range "A2:A3" of theTable, get range "A4:A5" of otherTable}, {"North", "South", "c", "d"}})
			try
				set category labels reference of theChart to range "A2:A3" of theTable
				error "Charts test failed: too few category labels accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			set category labels reference of theChart to range "A2:A5" of theTable

			-- A name of the chart's own.
			set name reference of series 3 of theChart to missing value
			my check("name no longer a cell's", {name of series 3 of theChart, name reference of series 3 of theChart}, {"Pay", missing value})
			set name of series 2 of theChart to "Second"
			my check("name set", {name of series 2 of theChart, name reference of series 2 of theChart, value of cell "C1" of theTable}, {"Second", missing value, "Q2"})
			set name reference of series 2 of theChart to cell "C1" of theTable
			my check("name a cell's again", {name of series 2 of theChart, name reference of series 2 of theChart}, {"Q2", get cell "C1" of theTable})
			try
				set name reference of series 2 of theChart to range "B1:C1" of theTable
				error "Charts test failed: a range accepted for a name"
			on error message number errorNumber
				if errorNumber is not -1700 then error message number errorNumber
			end try
			try
				set values reference of series 2 of theChart to "Sales::C2:C5"
				error "Charts test failed: text accepted for cells"
			on error message number errorNumber
				if errorNumber is not -1700 then error message number errorNumber
			end try
			try
				set values reference of series 2 of theChart to {range "C2:C3" of theTable, range "C4:C5" of otherTable}
				error "Charts test failed: one series of two tables accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			my check("nothing changed by the errors", {values reference of series 2 of theChart, name of series 2 of theChart}, {get range "C2:C5" of theTable, "Q2"})

			-- Scatter and bubble charts: x values and sizes.
			set data of theChart to range "A1:D5" of theTable
			set chart type of theChart to scatter chart
			set x values reference of series 1 of theChart to range "B2:B5" of otherTable
			my check("shared x values of another table", {x values of series 1 of theChart, x values of series 2 of theChart, x values reference of series 2 of theChart}, {{100, 300, 500, 700}, {100, 300, 500, 700}, get range "B2:B5" of otherTable})
			set shared x values of theChart to false
			my check("separate x values", {shared x values of theChart, count of series of theChart, x values reference of series 1 of theChart, values reference of series 1 of theChart}, {false, 1, get range "B2:B5" of otherTable, get range "C2:C5" of theTable})
			set shared x values of theChart to true
			set chart type of theChart to bubble chart
			set size values reference of series 1 of theChart to range "C2:C5" of otherTable
			my check("sizes of another table", {size values of series 1 of theChart, size values reference of series 1 of theChart}, {{200, 400, 600, 800}, get range "C2:C5" of otherTable})
			delete theChart
		end using terms from
	end tell
end testCells

-- The data of a chart are the cells' values; setting them changes the cells.
on testData(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to sheet 1 of theDocument
			set theTable to table 1 of theSheet
			set otherTable to table 1 of sheet 2 of theDocument
			tell theSheet to set theChart to make new chart with data range "B2:C3" of theTable
			my check("data of part of a table", {group by of theChart, row names of theChart, column names of theChart, data of theChart}, {chart column, {"North", "South"}, {"Q1", "Q2"}, {{1, 2}, {4, 5}}})
			my check("cells of part of a table", {values reference of series 2 of theChart, name reference of series 2 of theChart, category labels reference of theChart}, {get range "C2:C3" of theTable, get cell "C1" of theTable, get range "A2:A3" of theTable})

			set data of theChart to {{21, 22}, {missing value, 24.5}}
			my check("data set", data of theChart, {{21, 22}, {missing value, 24.5}})
			my check("data written to the cells", value of range "B2:D3" of theTable, {{21, 22, 3}, {missing value, 24.5, 6}})
			set row names of theChart to {"N", "S"}
			set column names of theChart to {"First", "Second"}
			my check("names set", {row names of theChart, column names of theChart, name of every series of theChart}, {{"N", "S"}, {"First", "Second"}, {"First", "Second"}})
			my check("names written to the cells", {value of range "A2:A3" of theTable, value of range "B1:C1" of theTable}, {{{"N"}, {"S"}}, {{"First", "Second"}}})
			-- The same when the series are rows.
			set group by of theChart to chart row
			set data of theChart to {{1, 2}, {4, 5}}
			set row names of theChart to {"North", "South"}
			set column names of theChart to {"Q1", "Q2"}
			my check("data set by row", {name of every series of theChart, row names of theChart, column names of theChart, data of theChart}, {{"North", "South"}, {"North", "South"}, {"Q1", "Q2"}, {{1, 2}, {4, 5}}})
			my check("table as it was", value of cell range of theTable, {{missing value, "Q1", "Q2", "Q3"}, {"North", 1, 2, 3}, {"South", 4, 5, 6}, {"East", 7, 8, 9}, {"West", 10, 11, 12}})
			-- A name of the chart's own is changed in the chart.
			set name reference of series 1 of theChart to missing value
			set row names of theChart to {"Up", "Down"}
			my check("own name set with the others", {row names of theChart, value of range "A2:A3" of theTable, name reference of series 1 of theChart}, {{"Up", "Down"}, {{"North"}, {"Down"}}, missing value})
			set value of cell "A3" of theTable to "South"

			-- Data of another size is for other cells.
			try
				set data of theChart to {{1, 2, 3}, {4, 5, 6}}
				error "Charts test failed: data of another size accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				set row names of theChart to {"a", "b", "c"}
				error "Charts test failed: too many row names accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try

			-- Other cells for the whole chart.
			set data of theChart to range "A1:C5" of otherTable
			my check("chart of other cells", {group by of theChart, row names of theChart, column names of theChart, data of theChart}, {chart row, {"a", "b", "c", "d"}, {"Rent", "Pay"}, {{100, 200}, {300, 400}, {500, 600}, {700, 800}}})
			my check("cells of the chart of other cells", {values reference of series 4 of theChart, name reference of series 4 of theChart, category labels reference of theChart}, {get range "B5:C5" of otherTable, get cell "A5" of otherTable, get range "B1:C1" of otherTable})
			-- Ranges that are apart, of one table.
			set group by of theChart to chart column
			set data of theChart to {range "A1:B5" of theTable, range "D1:D5" of theTable}
			my check("chart of ranges that are apart", {column names of theChart, data of theChart}, {{"Q1", "Q3"}, {{1, 3}, {4, 6}, {7, 9}, {10, 12}}})
			try
				set data of theChart to {range "B2:B5" of theTable, range "B2:B5" of otherTable}
				error "Charts test failed: ranges of two tables accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try

			-- A hidden row isn't charted, and then the data can't be set here.
			set data of theChart to range "A1:D5" of theTable
			set hidden of row 3 of theTable to true
			my check("hidden row", {row names of theChart, values of series 1 of theChart}, {{"North", "East", "West"}, {1, 7, 10}})
			try
				set data of theChart to {{1, 2, 3}, {7, 8, 9}, {10, 11, 12}}
				error "Charts test failed: data accepted with a row hidden"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			set hidden of row 3 of theTable to false
			my check("row shown again", values of series 1 of theChart, {1, 4, 7, 10})
			my check("table unchanged", value of range "B2:D5" of theTable, {{1, 2, 3}, {4, 5, 6}, {7, 8, 9}, {10, 11, 12}})
			delete theChart
		end using terms from
	end tell
end testData

on testMaking(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to sheet 1 of theDocument
			set theTable to table 1 of theSheet
			set otherSheet to sheet 2 of theDocument
			-- make … at, with everything at once.
			set theChart to make new chart at theSheet with data range "A1:C4" of theTable with properties {chart type:line chart, group by:chart row, title:"Made", title showing:true, legend showing:true, position:{50, 300}, width:400, height:300}
			my check("class of a new chart", class of theChart, chart)
			my check("made with type", chart type of theChart, line chart)
			my check("made of cells", {group by of theChart, row names of theChart, column names of theChart, data of theChart}, {chart row, {"North", "South", "East"}, {"Q1", "Q2"}, {{1, 2}, {4, 5}, {7, 8}}})
			my check("made with title", {title of theChart, title showing of theChart, legend showing of theChart}, {"Made", true, true})
			my check("made at position", position of theChart, {50, 300})
			my check("made with size", {width of theChart, height of theChart}, {400, 300})
			my check("chart is of the sheet", count of charts of theSheet, 1)

			-- at end, in a document's sheet by its place, and of ranges that are apart.
			set secondChart to make new chart at end of sheet 1 of theDocument with data {range "A1:A5" of theTable, range "C1:D5" of theTable} with properties {chart type:pie chart, group by:chart column}
			my check("made at end", {chart type of secondChart, group by of secondChart, name of every series of secondChart, values of series 1 of secondChart}, {pie chart, chart column, {"Q2", "Q3"}, {2, 5, 8, 11}})
			-- A row of a table.
			tell theSheet to set thirdChart to make new chart with data row 3 of theTable
			my check("made of a row", {group by of thirdChart, name of every series of thirdChart, values of series 1 of thirdChart, column names of thirdChart}, {chart row, {"South"}, {4, 5, 6}, {"Q1", "Q2", "Q3"}})

			-- Without cells: a chart of sample data, until it is given cells.
			tell theSheet to set plainChart to make new chart with properties {chart type:area chart}
			my check("a plain new chart", {chart type of plainChart, count of series of plainChart, values reference of series 1 of plainChart, name reference of series 1 of plainChart, category labels reference of plainChart}, {area chart, 2, missing value, missing value, missing value})
			set theProperties to properties of plainChart
			set sampleData to data of plainChart
			my check("sample data", {count of sampleData, count of row names of plainChart}, {2, 2})
			try
				set data of plainChart to sampleData
				error "Charts test failed: data accepted by a chart without cells"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				set values reference of series 1 of plainChart to range "B2:B5" of theTable
				error "Charts test failed: cells of a series accepted by a chart without cells"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			set data of plainChart to range "A1:D5" of theTable
			my check("sample data replaced by cells", {group by of plainChart, column names of plainChart, values reference of series 1 of plainChart}, {chart column, {"Q1", "Q2", "Q3"}, get range "B2:B5" of theTable})

			-- With data of its own: a table is made for it.
			my check("tables before", name of tables of otherSheet, {"Costs"})
			tell otherSheet to set ownChart to make new chart with data {{1, 2, 3}, {4, missing value, 6}} with properties {chart type:bar chart, row names:{"r1", "r2"}, column names:{"c1", "c2", "c3"}}
			my check("made with data of its own", {chart type of ownChart, group by of ownChart, row names of ownChart, column names of ownChart, data of ownChart}, {bar chart, chart row, {"r1", "r2"}, {"c1", "c2", "c3"}, {{1, 2, 3}, {4, missing value, 6}}})
			my check("a table was made", count of tables of otherSheet, 2)
			set newTable to table 2 of otherSheet
			my check("the table of the data", {row count of newTable, column count of newTable, header row count of newTable, header column count of newTable, value of cell range of newTable}, {3, 4, 1, 1, {{missing value, "c1", "c2", "c3"}, {"r1", 1, 2, 3}, {"r2", 4, missing value, 6}}})
			my check("the chart shows the table", {values reference of series 2 of ownChart, name reference of series 2 of ownChart, category labels reference of ownChart}, {get range "B3:D3" of newTable, get cell "A3" of newTable, get range "B1:D1" of newTable})
			set value of cell "C3" of newTable to 5
			my check("and follows it", values of series 2 of ownChart, {4, 5, 6})
			set otherChart to make new chart at otherSheet with properties {data:{{1, 2}, {3, 4}}, group by:chart column}
			my check("made with a data property", {group by of otherChart, data of otherChart, count of series of otherChart, count of tables of otherSheet}, {chart column, {{1, 2}, {3, 4}}, 2, 3})
			delete otherChart
			delete ownChart
			delete table 3 of otherSheet
			delete table 2 of otherSheet

			-- Cells and data of its own can't both be given.
			try
				tell theSheet to make new chart with data range "A1:D5" of theTable with properties {row names:{"a", "b"}}
				error "Charts test failed: names accepted with cells"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				tell theSheet to make new chart with properties {row names:{"a", "b"}}
				error "Charts test failed: names accepted without data"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				tell theSheet to make new chart with data {range "A1:D5" of theTable, range "A1:C5" of table 1 of otherSheet}
				error "Charts test failed: cells of two tables accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			my check("nothing made by the errors", {count of charts of theSheet, count of tables of theSheet}, {4, 1})
			delete every chart of theSheet
			my check("no charts", count of charts of theSheet, 0)
		end using terms from
	end tell
end testMaking

-- Title, legend, axes and the looks of series, on a chart of table cells.
on testLooks(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to sheet 1 of theDocument
			set theTable to table 1 of theSheet
			tell theSheet to set theChart to make new chart with data range "A1:D5" of theTable with properties {position:{50, 300}, width:500, height:350}
			set title of theChart to "Sales"
			set title showing of theChart to true
			my check("title", {title of theChart, title showing of theChart}, {"Sales", true})
			set legend showing of theChart to true
			set legend position of theChart to {120, 320}
			set legend width of theChart to 300
			set legend height of theChart to 40
			my check("legend position", legend position of theChart, {120, 320})
			my checkNear("legend width", legend width of theChart, 300)
			my checkNear("legend height", legend height of theChart, 40)
			set legend showing of theChart to false
			my check("legend hidden", legend showing of theChart, false)
			set properties of theChart to {title:"Both", title showing:true, legend showing:true, border showing:true, bar gap:20, set gap:80, background color:{65535, 65535, 0}}
			my check("set properties", {title of theChart, title showing of theChart, legend showing of theChart, border showing of theChart, bar gap of theChart, set gap of theChart}, {"Both", true, true, true, 20.0, 80.0})
			my checkColor("background color", background color of theChart, {65535, 65535, 0})
			set chart style of theChart to 2
			my check("chart style", chart style of theChart, 2)
			set font name of theChart to "Georgia"
			my check("font name", font name of theChart, "Georgia")

			set theAxis to value axis of theChart
			set minimum value of theAxis to -5
			set maximum value of theAxis to 20
			set major steps of theAxis to 5
			set title of theAxis to "Units"
			set title showing of theAxis to true
			set decimal places of theAxis to 1
			set suffix of theAxis to " m"
			my check("value axis", {minimum value of theAxis, maximum value of theAxis, major steps of theAxis, title of theAxis, title showing of theAxis, decimal places of theAxis, suffix of theAxis}, {-5.0, 20.0, 5, "Units", true, 1, " m"})
			set properties of category axis of theChart to {title:"Regions", title showing:true, gridlines showing:true}
			my check("category axis", {title of category axis of theChart, title showing of category axis of theChart, gridlines showing of category axis of theChart}, {"Regions", true, true})

			tell series 2 of theChart
				set fill color to {65535, 0, 0}
				set stroke color to {0, 0, 65535}
				set stroke width to 3
				set value labels showing to true
				set decimal places to 1
				set prefix to "~"
			end tell
			set theSeries to series 2 of theChart
			my check("series by name", index of series "Q2" of theChart, 2)
			my checkColor("series fill color", fill color of theSeries, {65535, 0, 0})
			my checkColor("series stroke color", stroke color of theSeries, {0, 0, 65535})
			my check("series looks", {stroke width of theSeries, value labels showing of theSeries, decimal places of theSeries, prefix of theSeries}, {3.0, true, 1, "~"})
			my check("the series still shows its cells", {name of theSeries, values of theSeries, values reference of theSeries}, {"Q2", {2, 5, 8, 11}, get range "C2:C5" of theTable})

			set chart type of theChart to two axis chart
			set series type of series 1 of theChart to area chart
			set series type of series 3 of theChart to line chart
			set on second value axis of series 2 of theChart to false
			set on second value axis of series 3 of theChart to true
			tell series 3 of theChart
				set symbol type to diamond symbol
				set symbol size to 20
				set connection to curved connection
			end tell
			my check("series types", {series type of every series of theChart, on second value axis of every series of theChart}, {{area chart, column chart, line chart}, {false, false, true}})
			my check("symbols", {symbol type of series 3 of theChart, symbol size of series 3 of theChart, connection of series 3 of theChart}, {diamond symbol, 20.0, curved connection})
			set scale type of second value axis of theChart to logarithmic scale
			my check("second value axis", scale type of second value axis of theChart, logarithmic scale)

			set chart type of theChart to pie chart
			set wedge explosion of series 2 of theChart to 25
			my checkNear("wedge explosion", wedge explosion of series 2 of theChart, 25)
			set chart type of theChart to interactive column chart
			set current data set of theChart to 3
			my check("current data set", {current data set of theChart, values of series 2 of theChart}, {3, {8}})
			my check("data of an interactive chart", data of theChart, {{1, 2, 3}, {4, 5, 6}, {7, 8, 9}, {10, 11, 12}})
			delete theChart
		end using terms from
	end tell
end testLooks

-- The standard commands for items keep a chart's cells.
on testItems(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to sheet 1 of theDocument
			set theTable to table 1 of theSheet
			set otherSheet to sheet 2 of theDocument
			tell theSheet to set theChart to make new chart with data range "A1:D5" of theTable with properties {chart type:line chart, position:{50, 300}}
			set theCopy to duplicate theChart with properties {position:{50, 700}}
			my check("duplicate", {class of theCopy, chart type of theCopy, position of theCopy, count of charts of theSheet}, {chart, line chart, {50, 700}, 2})
			my check("the copy shows the same cells", {values reference of series 1 of theCopy, name reference of series 1 of theCopy, category labels reference of theCopy}, {get range "B2:B5" of theTable, get cell "B1" of theTable, get range "A2:A5" of theTable})
			set farCopy to duplicate theChart to otherSheet
			my check("duplicate to another sheet", {count of charts of otherSheet, values reference of series 2 of farCopy}, {1, get range "C2:C5" of theTable})
			set value of cell "C2" of theTable to 20
			my check("the copies follow the table", {values of series 2 of theCopy, values of series 2 of farCopy, values of series 2 of theChart}, {{20, 5, 8, 11}, {20, 5, 8, 11}, {20, 5, 8, 11}})
			set value of cell "C2" of theTable to 2

			my check("order", class of iWork items of theSheet, {table, chart, chart})
			move chart 2 of theSheet to beginning of theSheet
			my check("move to the back", {class of iWork items of theSheet, position of chart 1 of theSheet}, {{chart, table, chart}, {50, 700}})
			move chart 1 of theSheet to end of theSheet
			my check("move to the front", class of iWork items of theSheet, {table, chart, chart})

			-- A locked chart keeps its cells.
			set locked of theChart to true
			try
				set values reference of series 1 of theChart to range "C2:C5" of theTable
				error "Charts test failed: cells of a locked chart changed"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				set data of theChart to range "A1:C5" of theTable
				error "Charts test failed: data of a locked chart changed"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			my check("locked chart unchanged", {count of series of theChart, values reference of series 1 of theChart}, {3, get range "B2:B5" of theTable})
			set locked of theChart to false

			delete farCopy
			delete every chart of theSheet
			my check("delete", {count of charts of theSheet, count of charts of otherSheet, count of tables of theSheet}, {0, 0, 1})
		end using terms from
	end tell
end testItems

on testErrors(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to sheet 1 of theDocument
			set theTable to table 1 of theSheet
			tell theSheet to set theChart to make new chart with data range "A1:D5" of theTable
			try
				set data of theChart to "nothing"
				error "Charts test failed: text accepted as data"
			on error message number errorNumber
				if errorNumber is not -1700 then error message number errorNumber
			end try
			try
				set data of theChart to {{1, "two", 3}, {4, 5, 6}, {7, 8, 9}, {10, 11, 12}}
				error "Charts test failed: text accepted as a value"
			on error message number errorNumber
				if errorNumber is not -1700 then error message number errorNumber
			end try
			try
				set category labels reference of theChart to missing value
				error "Charts test failed: no cells accepted for the category labels"
			on error message number errorNumber
				if errorNumber is not -1700 then error message number errorNumber
			end try
			try
				set x values reference of series 1 of theChart to range "B2:B5" of theTable
				error "Charts test failed: x values accepted by a column chart"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				tell theSheet to make new chart with data {{1, 2}, {3}}
				error "Charts test failed: ragged data accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			-- The data of a locked table stays as it is.
			set locked of theTable to true
			try
				set data of theChart to {{0, 0, 0}, {0, 0, 0}, {0, 0, 0}, {0, 0, 0}}
				error "Charts test failed: data written to a locked table"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			set locked of theTable to false
			my check("unchanged by the errors", {count of charts of theSheet, count of tables of theSheet, data of theChart}, {1, 1, {{1, 2, 3}, {4, 5, 6}, {7, 8, 9}, {10, 11, 12}}})

			-- A chart whose table is deleted is one without cells again.
			tell theSheet to set spareTable to make new table with properties {row count:3, column count:3}
			set value of cell range of spareTable to {{"", "x", "y"}, {"p", 1, 2}, {"q", 3, 4}}
			tell theSheet to set spareChart to make new chart with data cell range of spareTable
			my check("chart of a whole table", {row names of spareChart, column names of spareChart, data of spareChart}, {{"p", "q"}, {"x", "y"}, {{1, 2}, {3, 4}}})
			delete spareTable
			set theProperties to properties of spareChart
			set seriesProperties to properties of every series of spareChart
			my check("chart of a deleted table", {values reference of series 1 of spareChart, category labels reference of spareChart}, {missing value, missing value})
			delete spareChart
			delete theChart
		end using terms from
	end tell
end testErrors
