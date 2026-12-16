-- Exercises the terminology of Charts.sdef in Numbers, where a chart shows
-- cells of tables: making charts of every type from a range, reading and
-- setting the cells they show, their data, title, legend, axes and series,
-- trendlines and error bars, label formats, fonts, 3D scenes, adding and
-- removing series, the options of the Axis, Series and Chart panes, the
-- gradient and image fills of series, backgrounds, legends and data symbols,
-- Chart Colors, the textures of series, and opacities.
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
			my testFrames(theDocument)
			my testFills(theDocument)
			my testChartColors(theDocument)
			my testTrendlines(theDocument)
			my testFormats(theDocument)
			my testFonts(theDocument)
			my testThreeD(theDocument)
			my testAddingSeries(theDocument)
			my testItems(theDocument)
			my testAxisOptions(theDocument)
			my testSeriesOptions(theDocument)
			my testChartOptions(theDocument)
			my testErrors(theDocument)
		on error message number errorNumber
			close theDocument saving no
			error message number errorNumber
		end try
		close theDocument saving no
	end tell
	my testCustomFormats()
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

			-- A header row and a footer row give a chart no values (the Chart menu makes a chart of sample data of
			-- them): no chart is made of them. A footer row by itself is charted, as in the window.
			set footer row count of theTable to 1
			set chartCount to count of charts of theSheet
			try
				tell theSheet to make new chart with data {range "A1:D1" of theTable, range "A5:D5" of theTable}
				error "Charts test failed: a chart of a header and a footer row made" number 9999
			on error message number errorNumber
				if errorNumber is 9999 then error message
				my check("a header and a footer row refused", {errorNumber, message contains "no values", count of charts of theSheet}, {-10000, true, chartCount})
			end try
			try
				set data of theChart to {range "A1:D1" of theTable, range "A5:D5" of theTable}
				error "Charts test failed: a header and a footer row charted" number 9999
			on error message number errorNumber
				if errorNumber is 9999 then error message
			end try
			set data of theChart to range "A5:D5" of theTable
			set group by of theChart to chart row
			my check("a footer row charted", {name of every series of theChart, values of series 1 of theChart}, {{"West"}, {10, 11, 12}})
			set group by of theChart to chart column
			set footer row count of theTable to 0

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

-- A chart's position, width and height are those of the Arrange inspector:
-- its frame, legend and all, wherever the legend is and whichever sheet is
-- shown. A pie keeps its proportions, and grows. A chart with data of its own
-- can be made on a sheet without tables.
on testFrames(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set firstSheet to active sheet of theDocument
			set shownSheet to make new sheet at end of sheets of theDocument with properties {name:"Frames shown"}
			set otherSheet to make new sheet at end of sheets of theDocument with properties {name:"Frames"}
			set active sheet of theDocument to shownSheet
			set frames to {}
			repeat with theSheet in {shownSheet, otherSheet}
				tell theSheet to set theChart to make new chart with properties {chart type:column chart, row names:{"a", "b"}, column names:{"x", "y"}, data:{{1, 2}, {3, 4}}, title showing:true}
				set width of theChart to 400
				set height of theChart to 300
				set position of theChart to {0, 900}
				set legend position of theChart to {420, 920}
				set theWidth to legend width of theChart
				my checkNear("frame with the legend beside", width of theChart, 420 + theWidth)
				set end of frames to {position, width, height} of theChart
				set legend position of theChart to {20, 860}
				my check("frame with the legend above", {position of theChart, width of theChart}, {{0, 860}, 400})
				delete theChart
			end repeat
			my check("frame on the sheet shown and another", item 1 of frames, item 2 of frames)
			my check("sheet shown", active sheet of theDocument, shownSheet)

			tell shownSheet to set thePie to make new chart with properties {chart type:pie chart, row names:{"a", "b"}, column names:{"x"}, data:{{1}, {3}}}
			set {oldWidth, oldHeight} to {width, height} of thePie
			set width of thePie to oldWidth * 1.5
			my checkNear("pie grows in proportion", height of thePie, oldHeight * 1.5)
			delete thePie

			delete every table of otherSheet
			set active sheet of theDocument to otherSheet
			tell otherSheet to set theChart to make new chart with properties {chart type:bar chart, row names:{"a", "b"}, column names:{"x"}, data:{{1}, {2}}}
			my check("chart with data on a sheet without tables", {count of charts of otherSheet, count of tables of otherSheet}, {1, 1})
			set active sheet of theDocument to firstSheet
			delete otherSheet
			delete shownSheet
		end using terms from
	end tell
end testFrames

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

-- Trendlines and error bars, as the Series inspector has them.
-- Charts have the fill properties of cells: every series, the background of
-- the whole chart, and the fills of the plot area, the legend and the data
-- symbols of a series (chart fill objects). A kind set in the Fill menu's
-- way comes from the theme, or for the plot area is white, or white to
-- black.
on testFills(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to sheet 1 of theDocument
			set theTable to table 1 of theSheet
			tell theSheet to set theChart to make new chart with data range "A1:D5" of theTable
			set theSeries to series 1 of theChart

			-- Series: kinds, advanced gradients, gradients and images.
			set background fill type of theSeries to advanced gradient fill
			my check("series kind from the menu", {background fill type of theSeries, count of (get gradient stops of theSeries), gradient type of theSeries}, {advanced gradient fill, 2, linear})
			set gradient stops of theSeries to {{color:{65535, 0, 0}, location:0}, {color:{65535, 65535, 0}, location:40, midpoint:30}, {color:{0, 0, 65535}, location:100, opacity:50}}
			set theStops to gradient stops of theSeries
			my check("series gradient stops", {count of theStops, location of item 2 of theStops, midpoint of item 2 of theStops, opacity of item 3 of theStops}, {3, 40.0, 30.0, 50})
			my checkColor("series stop color", color of item 2 of theStops, {65535, 65535, 0})
			set gradient type of theSeries to radial
			my check("series radial gradient", {gradient type of theSeries, background fill type of theSeries, count of (get gradient stops of theSeries)}, {radial, advanced gradient fill, 3})
			-- The stops of a series, as a script reads them.
			set gradient stops of theSeries to gradient stops of theSeries
			my check("gradient stops copied", {count of (get gradient stops of theSeries), location of item 2 of (get gradient stops of theSeries)}, {3, 40.0})
			set color angle of series 2 of theChart to 45
			set start color of series 2 of theChart to {0, 65535, 0}
			my check("series gradient", {background fill type of series 2 of theChart, color angle of series 2 of theChart}, {gradient fill, 45.0})
			my checkColor("series start color", start color of series 2 of theChart, {0, 65535, 0})
			set fill image of series 3 of theChart to POSIX file "/Library/Desktop Pictures/Galaxy.jpg"
			my check("series image", {background fill type of series 3 of theChart, image fill type of series 3 of theChart, image scale of series 3 of theChart, fill color of series 3 of theChart}, {image fill, scale fill, missing value, missing value})
			set image fill type of series 3 of theChart to tile
			set image scale of series 3 of theChart to 25
			set image tint color of series 3 of theChart to {0, 0, 65535}
			set image tint opacity of series 3 of theChart to 40
			set fill image of series 3 of theChart to POSIX file "/Library/Desktop Pictures/Beach.jpg"
			my check("series image replaced", {background fill type of series 3 of theChart, image fill type of series 3 of theChart, image scale of series 3 of theChart, image tint opacity of series 3 of theChart}, {advanced image fill, tile, 25, 40})
			my checkColor("series image tint", image tint color of series 3 of theChart, {0, 0, 65535})
			set fill color of series 3 of theChart to {65535, 0, 0}
			my check("series color again", {background fill type of series 3 of theChart, fill image of series 3 of theChart, gradient stops of series 3 of theChart}, {color fill, missing value, missing value})
			try
				set image scale of series 3 of theChart to 50
				error "Charts test failed: an image scale without an image accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			set theProperties to properties of theSeries
			my check("fills in the properties of a series", {background fill type of theProperties, gradient type of theProperties}, {advanced gradient fill, radial})

			-- The background of the whole chart.
			my check("no chart background", {background fill type of theChart, background color of theChart}, {no fill, missing value})
			set gradient stops of theChart to {{color:{65535, 65535, 0}}, {color:{0, 65535, 65535}}}
			my check("chart background gradient", {background fill type of theChart, background color of theChart, location of item 2 of (get gradient stops of theChart)}, {advanced gradient fill, missing value, 100.0})
			set background color of theChart to {0, 65535, 0}
			my check("chart background color", background fill type of theChart, color fill)
			set background fill type of theChart to no fill
			my check("chart background removed", {background fill type of theChart, background color of theChart}, {no fill, missing value})

			-- The plot area: the Background of the Chart pane.
			set thePlotArea to plot area fill of theChart
			my check("plot area fill", {class of thePlotArea, background fill type of thePlotArea, fill color of thePlotArea}, {chart fill, no fill, missing value})
			set background fill type of thePlotArea to gradient fill
			my check("plot area gradient from the menu", background fill type of thePlotArea, gradient fill)
			my checkColor("plot area gradient start", start color of thePlotArea, {65535, 65535, 65535})
			my checkColor("plot area gradient end", end color of thePlotArea, {0, 0, 0})
			set gradient type of thePlotArea to radial
			my check("plot area radial", {background fill type of thePlotArea, gradient type of thePlotArea}, {advanced gradient fill, radial})
			set fill color of thePlotArea to {0, 0, 65535}
			my check("plot area color", {background fill type of thePlotArea, class of (get properties of thePlotArea)}, {color fill, chart fill})
			my checkColor("plot area fill color", fill color of thePlotArea, {0, 0, 65535})

			-- The legend.
			set theLegend to legend fill of theChart
			set fill image of theLegend to POSIX file "/Library/Desktop Pictures/Galaxy.jpg"
			set image fill type of theLegend to scale fit
			my check("legend image", {background fill type of theLegend, image fill type of theLegend, legend background color of theChart}, {image fill, scale fit, missing value})
			set legend background color of theChart to {65535, 0, 0}
			my check("legend color", background fill type of theLegend, color fill)
			my checkColor("legend fill color", fill color of theLegend, {65535, 0, 0})
			set fill color of theLegend to missing value
			my check("legend fill removed", {background fill type of theLegend, legend background color of theChart}, {no fill, missing value})

			-- Data symbols: their own fill, or the colors of the series.
			my check("no symbols, no symbol fill", {symbol fill of theSeries, symbol fill source of theSeries}, {missing value, missing value})
			set chart type of theChart to line chart
			set theSymbols to symbol fill of theSeries
			set gradient stops of theSymbols to {{color:{0, 0, 0}}, {color:{65535, 0, 0}}}
			my check("symbol fill", {background fill type of theSymbols, symbol fill source of theSeries}, {advanced gradient fill, own fill})
			set symbol fill source of theSeries to series stroke color
			my check("symbols of the stroke color", {symbol fill source of theSeries, background fill type of theSymbols}, {series stroke color, advanced gradient fill})
			set fill color of theSymbols to {0, 65535, 0}
			my check("symbols of their own fill again", {symbol fill source of theSeries, background fill type of theSymbols}, {own fill, color fill})
			try
				set symbol fill source of theSeries to series fill color
				error "Charts test failed: a line series' fill color used for its symbols"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try

			-- A 3D chart: no gradients for its series, no plot area.
			set chart type of theChart to three D column chart
			my check("3D chart fills", {plot area fill of theChart, background fill type of series 2 of theChart}, {missing value, missing value})
			try
				set start color of series 2 of theChart to {0, 65535, 0}
				error "Charts test failed: a gradient accepted by a 3D series"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			set background fill type of series 2 of theChart to image fill
			my check("3D series image", background fill type of series 2 of theChart, image fill)
			delete theChart
		end using terms from
	end tell
end testFills

-- Chart Colors: a set of colors, images or textures for all the series at
-- once, each tab of the menu a property of its own, read back by name. The
-- textures of a series, by set and index. The opacity of the plot area, the
-- legend and a series.
on testChartColors(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to sheet 1 of theDocument
			set theTable to table 1 of theSheet
			tell theSheet to set theChart to make new chart with data range "A1:D5" of theTable

			-- Chart Colors, by name and by index in their tab.
			set chart colors of theChart to "Classic"
			my check("chart colors", {chart colors of theChart, chart images of theChart, chart textures of theChart, background fill type of series 3 of theChart}, {"Classic", missing value, missing value, color fill})
			set chart images of theChart to 2
			my check("chart images by index", {chart colors of theChart, chart images of theChart, background fill type of series 1 of theChart}, {missing value, "Construction Paper", image fill})
			set chart textures of theChart to "spectrum"
			my check("chart textures as images in 2D", {chart colors of theChart, chart textures of theChart, background fill type of series 2 of theChart, texture of series 2 of theChart}, {missing value, "Spectrum", image fill, missing value})
			set chart colors of theChart to "Spectrum"
			my check("colors of the same name", {chart colors of theChart, chart textures of theChart}, {"Spectrum", missing value})
			set fill color of series 2 of theChart to {0, 0, 0}
			my check("chart colors no longer", chart colors of theChart, missing value)
			try
				set chart images of theChart to "Classic"
				error "Charts test failed: a set of images named after colors accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				set chart colors of theChart to 13
				error "Charts test failed: a set of colors past the last accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try

			-- The texture of a series, 2D or 3D.
			set texture of series 2 of theChart to "Marble"
			my check("texture of a 2D series", {texture of series 2 of theChart, texture index of series 2 of theChart, background fill type of series 2 of theChart, fill color of series 2 of theChart}, {"Marble", 2, missing value, missing value})
			set texture index of series 2 of theChart to 5
			my check("texture index", {texture of series 2 of theChart, texture index of series 2 of theChart}, {"Marble", 5})
			set texture of series 2 of theChart to 2
			my check("texture set by index, keeping the texture's index", {texture of series 2 of theChart, texture index of series 2 of theChart}, {"Wood", 5})
			set chart type of theChart to three D column chart
			set chart textures of theChart to "Slate"
			my check("chart textures in 3D", {chart textures of theChart, texture of series 3 of theChart, texture index of series 3 of theChart, background fill type of series 3 of theChart}, {"Slate", "Slate", 3, missing value})
			set fill color of series 1 of theChart to {65535, 0, 0}
			my check("no texture", {texture of series 1 of theChart, texture index of series 1 of theChart, chart textures of theChart}, {missing value, missing value, missing value})
			set texture index of series 1 of theChart to 4
			my check("texture from the chart style's set", {texture index of series 1 of theChart, texture of series 1 of theChart is missing value}, {4, false})
			try
				set texture index of series 1 of theChart to 7
				error "Charts test failed: a texture past the last of its set accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			set theProperties to properties of series 3 of theChart
			my check("textures in the properties of a series", {texture of theProperties, texture index of theProperties}, {"Slate", 3})

			-- Opacities.
			my check("no plot area opacity in 3D", plot area opacity of theChart, missing value)
			try
				set plot area opacity of theChart to 50
				error "Charts test failed: a plot area opacity of a 3D chart accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			set chart type of theChart to column chart
			my check("opacities at first", {plot area opacity of theChart, legend opacity of theChart, opacity of series 1 of theChart}, {100, 100, 100})
			set plot area opacity of theChart to 40
			set legend opacity of theChart to 55
			set opacity of series 1 of theChart to 70
			my check("opacities", {plot area opacity of theChart, legend opacity of theChart, opacity of series 1 of theChart, opacity of series 2 of theChart}, {40, 55, 70, 100})
			set theProperties to properties of theChart
			my check("opacities in the properties of a chart", {plot area opacity of theProperties, legend opacity of theProperties}, {40, 55})
			try
				set legend opacity of theChart to 120
				error "Charts test failed: an opacity over 100 accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			delete theChart
		end using terms from
	end tell
end testChartColors

on testTrendlines(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to sheet 1 of theDocument
			set theTable to table 1 of theSheet
			tell theSheet to set theChart to make new chart with data range "A1:D5" of theTable
			set theSeries to series 1 of theChart
			my check("no trendline or error bars at first", {trendline of theSeries, error bars of theSeries, x error bars of theSeries, x error bar kind of theSeries}, {no trendline, no error bars, missing value, missing value})
			tell theSeries
				set trendline to polynomial trendline
				set trendline order to 3
				set trendline equation showing to true
				set trendline r squared showing to true
				set trendline name to "Fit"
				set trendline name showing to true
				set trendline color to {65535, 0, 0}
				set trendline width to 2
				set trendline stroke type to short dash
			end tell
			my check("trendline", {trendline of theSeries, trendline order of theSeries, trendline equation showing of theSeries, trendline r squared showing of theSeries, trendline name of theSeries, trendline name showing of theSeries, trendline width of theSeries, trendline stroke type of theSeries}, {polynomial trendline, 3, true, true, "Fit", true, 2.0, short dash})
			my checkColor("trendline color", trendline color of theSeries, {65535, 0, 0})
			set trendline equation font of theSeries to {font size:8, italic:true}
			set trendline r squared font of theSeries to {bold:true}
			my check("trendline fonts", {font size of (get trendline equation font of theSeries), italic of (get trendline equation font of theSeries), bold of (get trendline r squared font of theSeries)}, {8.0, true, true})
			set trendline of theSeries to moving average
			set trendline period of theSeries to 3
			my check("moving average", {trendline of theSeries, trendline period of theSeries}, {moving average, 3})
			try
				set trendline period of theSeries to 9
				error "Charts test failed: a period longer than the series accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				set trendline order of theSeries to 7
				error "Charts test failed: an order of 7 accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			set trendline name of theSeries to missing value
			set trendline of theSeries to no trendline
			my check("trendline removed", {trendline of theSeries, trendline name of theSeries}, {no trendline, missing value})

			tell theSeries
				set error bars to positive only
				set error bar kind to percentage
				set error bar percentage to 12
				set error bar fixed value to 2
				set error bar deviations to 1.5
				set error bar color to {0, 0, 65535}
				set error bar width to 2
				set error bar stroke type to medium dash
			end tell
			my check("error bars", {error bars of theSeries, error bar kind of theSeries, error bar percentage of theSeries, error bar fixed value of theSeries, error bar deviations of theSeries, error bar width of theSeries, error bar stroke type of theSeries}, {positive only, percentage, 12.0, 2.0, 1.5, 2.0, medium dash})
			my checkColor("error bar color", error bar color of theSeries, {0, 0, 65535})
			set error bar kind of theSeries to custom values
			set positive errors reference of theSeries to range "D2:D5" of theTable
			set negative errors reference of series 2 of theChart to range "B2:B5" of theTable
			my check("custom error bars", {error bar kind of theSeries, positive errors reference of theSeries, negative errors reference of theSeries, negative errors reference of series 2 of theChart}, {custom values, get range "D2:D5" of theTable, missing value, get range "B2:B5" of theTable})
			set positive errors reference of theSeries to missing value
			my check("custom error bars removed", positive errors reference of theSeries, missing value)
			try
				set x error bars of theSeries to positive and negative
				error "Charts test failed: x error bars accepted by a column chart"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			set error bars of theSeries to no error bars
			my check("error bars removed", error bars of theSeries, no error bars)

			set chart type of theChart to scatter chart
			tell series 1 of theChart
				set x error bars to negative only
				set x error bar kind to standard error
				set x error bar width to 3
			end tell
			my check("x error bars", {x error bars of series 1 of theChart, x error bar kind of series 1 of theChart, x error bar width of series 1 of theChart}, {negative only, standard error, 3.0})

			set chart type of theChart to pie chart
			my check("no trendline for a pie", {trendline of series 1 of theChart, error bars of series 1 of theChart}, {missing value, missing value})
			try
				set trendline of series 1 of theChart to linear trendline
				error "Charts test failed: a trendline accepted by a pie chart"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			delete theChart
		end using terms from
	end tell
end testTrendlines

-- The formats of the labels of an axis and of the value labels of a series.
on testFormats(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to sheet 1 of theDocument
			set theTable to table 1 of theSheet
			tell theSheet to set theChart to make new chart with data range "A1:D5" of theTable
			set theAxis to value axis of theChart
			my check("labels in the data's format", {format of theAxis, currency code of theAxis, fraction accuracy of theAxis, largest duration unit of theAxis}, {automatic, missing value, missing value, missing value})
			set currency code of theAxis to "EUR"
			set accounting style of theAxis to true
			set negative style of theAxis to parentheses
			set decimal places of theAxis to 2
			my check("currency", {format of theAxis, currency code of theAxis, accounting style of theAxis, negative style of theAxis, decimal places of theAxis}, {currency, "EUR", true, parentheses, 2})
			try
				set negative style of theAxis to red text
				error "Charts test failed: red negative numbers accepted by a chart"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				set currency code of theAxis to "XYZ1"
				error "Charts test failed: a bad currency code accepted"
			on error message number errorNumber
				if errorNumber is not -1700 then error message number errorNumber
			end try
			set fraction accuracy of theAxis to quarters
			my check("fraction", {format of theAxis, fraction accuracy of theAxis, currency code of theAxis}, {fraction, quarters, missing value})
			set format of theAxis to percent
			set negative style of theAxis to parentheses
			my check("percent", {format of theAxis, negative style of theAxis}, {percent, parentheses})
			set format of theAxis to scientific
			my check("scientific", format of theAxis, scientific)
			set largest duration unit of theAxis to duration days
			set smallest duration unit of theAxis to duration minutes
			set duration style of theAxis to long unit labels
			my check("duration", {format of theAxis, largest duration unit of theAxis, smallest duration unit of theAxis, duration style of theAxis, automatic duration units of theAxis}, {duration, duration days, duration minutes, long unit labels, false})
			try
				set largest duration unit of theAxis to duration milliseconds
				error "Charts test failed: a largest unit below the smallest accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			set date format of theAxis to "d MMM y"
			set time format of theAxis to missing value
			my check("date and time", {format of theAxis, date format of theAxis, time format of theAxis}, {date and time, "d MMM y", missing value})
			set format of theAxis to number
			my check("number", {format of theAxis, date format of theAxis}, {number, missing value})
			set format of theAxis to automatic
			my check("automatic", format of theAxis, automatic)
			set axis line showing of theAxis to true
			my check("axis line", axis line showing of theAxis, true)
			set axis line showing of theAxis to false
			my check("no axis line", axis line showing of theAxis, false)
			my check("hidden data left out at first", hidden data included of theChart, false)
			set hidden data included of theChart to true
			my check("hidden data included", hidden data included of theChart, true)
			try
				set format of theAxis to checkbox
				error "Charts test failed: a checkbox format accepted by a chart"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try

			set theSeries to series 2 of theChart
			set value labels showing of theSeries to true
			set format of theSeries to currency
			set currency code of theSeries to "JPY"
			my check("value labels' format", {format of theSeries, currency code of theSeries}, {currency, "JPY"})
			set format of theSeries to automatic
			my check("value labels' format reset", {format of theSeries, currency code of theSeries}, {automatic, missing value})
			delete theChart
		end using terms from
	end tell
end testFormats

-- The look of the text of a chart, and its size.
on testFonts(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to sheet 1 of theDocument
			set theTable to table 1 of theSheet
			tell theSheet to set theChart to make new chart with data range "A1:D5" of theTable
			set theAxis to value axis of theChart
			set titleFont to title font of theChart
			my check("a chart font", {class of font size of titleFont, class of bold of titleFont, class of font name of titleFont}, {real, boolean, text})
			set title font of theChart to {font size:24, bold:true, text color:{0, 32768, 0}, alignment:left}
			set titleFont to title font of theChart
			my check("title font", {font size of titleFont, bold of titleFont, alignment of titleFont, italic of titleFont}, {24.0, true, left, false})
			my checkColor("title color", text color of titleFont, {0, 32768, 0})
			set legend font of theChart to {italic:true, underline type:single underline, strikethrough type:single strikethrough}
			set legendFont to legend font of theChart
			my check("legend font", {italic of legendFont, underline type of legendFont, strikethrough type of legendFont, bold of legendFont}, {true, single underline, single strikethrough, false})
			set labels font of theAxis to {font name:"Georgia", character background color:{65535, 65535, 0}}
			set labelsFont to labels font of theAxis
			my check("labels font", font name of labelsFont, "Georgia")
			my checkColor("labels background", character background color of labelsFont, {65535, 65535, 0})
			set labels font of theAxis to {character background color:missing value}
			my check("labels background removed", character background color of (get labels font of theAxis), missing value)
			set title font of theAxis to {font size:9}
			my check("axis title font", font size of (get title font of theAxis), 9.0)
			set value labels font of series 1 of theChart to {font size:7}
			my check("value labels font", font size of (get value labels font of series 1 of theChart), 7.0)
			-- The size of the chart's text scales all of it alike.
			set legendSize to font size of theChart
			set font size of theChart to legendSize * 1.5
			my checkNear("font size", font size of theChart, legendSize * 1.5)
			my checkNear("title scaled", font size of (get title font of theChart), 36)
			my checkNear("value labels scaled", font size of (get value labels font of series 1 of theChart), 10.5)
			try
				set title font of theChart to {font name:"No Such Font Name"}
				error "Charts test failed: a missing font accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				set title font of theChart to "big"
				error "Charts test failed: text accepted as a chart font"
			on error message number errorNumber
				if errorNumber is not -1700 then error message number errorNumber
			end try
			delete theChart
		end using terms from
	end tell
end testFonts

-- The 3D Scene of the Chart inspector.
on testThreeD(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to sheet 1 of theDocument
			set theTable to table 1 of theSheet
			tell theSheet to set flatChart to make new chart with data range "A1:D5" of theTable
			my check("no 3D for a flat chart", {depth of flatChart, x rotation of flatChart, lighting of flatChart, bar shape of flatChart, depth gap of flatChart, beveled edges of flatChart}, {missing value, missing value, missing value, missing value, missing value, false})
			try
				set depth of flatChart to 50
				error "Charts test failed: depth accepted by a flat chart"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			delete flatChart

			tell theSheet to set theChart to make new chart with data range "A1:D5" of theTable with properties {chart type:three D column chart}
			set theScene to {depth of theChart, x rotation of theChart, lighting of theChart, bar shape of theChart}
			my check("3D chart", {class of item 1 of theScene, class of item 2 of theScene, class of item 3 of theScene, item 4 of theScene}, {real, real, constant, rectangle shape})
			set depth of theChart to 50
			set x rotation of theChart to 25
			set y rotation of theChart to -30
			set lighting of theChart to glossy
			set depth gap of theChart to 40
			my checkNear("depth", depth of theChart, 50)
			my check("3D scene", {x rotation of theChart, y rotation of theChart, lighting of theChart, depth gap of theChart}, {25.0, -30.0, glossy, 40.0})
			try
				set x rotation of theChart to 60
				error "Charts test failed: a rotation beyond the chart type's accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				set beveled edges of theChart to true
				error "Charts test failed: beveled edges accepted by a 3D column chart"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			set bar shape of theChart to cylinder shape
			my check("cylinders", bar shape of theChart, cylinder shape)
			try
				set depth of theChart to 20
				error "Charts test failed: depth accepted for cylinders"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			set chart type of theChart to three D stacked column chart
			set beveled edges of theChart to true
			my check("beveled edges", beveled edges of theChart, true)
			set chart type of theChart to three D pie chart
			my check("no bar shape for a pie", bar shape of theChart, missing value)
			delete theChart
		end using terms from
	end tell
end testThreeD

-- Adding and removing series, as Edit Data References does.
on testAddingSeries(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to sheet 1 of theDocument
			set theTable to table 1 of theSheet
			tell theSheet to set theChart to make new chart with data range "A1:C5" of theTable
			my check("two series", name of every series of theChart, {"Q1", "Q2"})
			set newSeries to make new series at end of series of theChart with properties {values reference:range "D2:D5" of theTable, fill color:{65535, 0, 0}, trendline:linear trendline}
			my check("new series", {count of series of theChart, index of newSeries, name of series 3 of theChart, values of series 3 of theChart, name reference of series 3 of theChart, trendline of series 3 of theChart}, {3, 3, "Q3", {3, 6, 9, 12}, get cell "D1" of theTable, linear trendline})
			my checkColor("new series' fill", fill color of series 3 of theChart, {65535, 0, 0})
			set positive errors reference of series 2 of theChart to range "B2:B5" of theTable
			delete series 1 of theChart
			my check("series deleted", {name of every series of theChart, values reference of series 1 of theChart, positive errors reference of series 1 of theChart, positive errors reference of series 2 of theChart}, {{"Q2", "Q3"}, get range "C2:C5" of theTable, get range "B2:B5" of theTable, missing value})
			try
				make new series at end of series of theChart
				error "Charts test failed: a series without cells made"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				make new series at end of series of theChart with properties {values reference:range "D2:D5" of theTable, values:{1, 2, 3, 4}}
				error "Charts test failed: a series with values of its own made in Numbers"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				delete every series of theChart
				error "Charts test failed: every series deleted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				set values of series 1 of theChart to {1, 2, 3, 4}
				error "Charts test failed: values set apart from the cells"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			my check("unchanged by the errors", name of every series of theChart, {"Q2", "Q3"})
			delete theChart

			-- The series of a scatter chart share their x values, or have their own.
			tell theSheet to set theChart to make new chart with data range "A1:C5" of theTable with properties {chart type:scatter chart}
			make new series at end of series of theChart with properties {values reference:range "D2:D5" of theTable}
			my check("scatter series added", {count of series of theChart, x values reference of series 2 of theChart, values reference of series 2 of theChart}, {2, get range "B2:B5" of theTable, get range "D2:D5" of theTable})
			delete series 1 of theChart
			my check("scatter series deleted", {count of series of theChart, x values reference of series 1 of theChart, values reference of series 1 of theChart}, {1, get range "B2:B5" of theTable, get range "D2:D5" of theTable})
			set shared x values of theChart to false
			try
				make new series at end of series of theChart with properties {values reference:range "C2:C5" of theTable}
				error "Charts test failed: a scatter series without x values made"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			make new series at end of series of theChart with properties {x values reference:range "D2:D5" of theTable, values reference:range "C2:C5" of theTable}
			my check("scatter series with x values", {x values reference of last series of theChart, values reference of last series of theChart}, {get range "D2:D5" of theTable, get range "C2:C5" of theTable})
			delete theChart
		end using terms from
	end tell
end testAddingSeries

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

-- The Axis inspector's tick marks, label angle and category labels, the
-- options of value axes, and the lines of gridlines; the shadow of text.
on testAxisOptions(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to sheet 1 of theDocument
			set theTable to table 1 of theSheet
			tell theSheet to set theChart to make new chart with data range "A1:D5" of theTable
			set theAxis to value axis of theChart
			set categoryAxis to category axis of theChart
			my check("no tick marks at first", {tick marks of theAxis, minor tick marks showing of theAxis}, {no tick marks, false})
			repeat with placement in {inside, centered, outside, no tick marks}
				set tick marks of theAxis to contents of placement
				my check("tick marks", tick marks of theAxis, contents of placement)
			end repeat
			set tick marks of categoryAxis to outside
			set minor tick marks showing of theAxis to true
			my check("tick marks of both axes", {tick marks of categoryAxis, minor tick marks showing of theAxis}, {outside, true})

			my check("horizontal labels", label angle of categoryAxis, 0.0)
			set label angle of categoryAxis to 45
			set label angle of theAxis to 270
			my check("label angle", {label angle of categoryAxis, label angle of theAxis}, {45.0, 270.0})
			set label angle of theAxis to 360
			my check("a whole turn is horizontal", label angle of theAxis, 0.0)
			try
				set label angle of theAxis to 400
				error "Charts test failed: label angle of 400 accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try

			my check("category labels at first", {label interval of categoryAxis, last label showing of categoryAxis, plotted to edges of categoryAxis, series names showing of categoryAxis}, {missing value, false, true, false})
			set label interval of categoryAxis to 2
			set last label showing of categoryAxis to true
			set plotted to edges of categoryAxis to false
			set series names showing of categoryAxis to true
			my check("category labels", {label interval of categoryAxis, last label showing of categoryAxis, plotted to edges of categoryAxis, series names showing of categoryAxis}, {2, true, false, true})
			set label interval of categoryAxis to missing value
			my check("labels fit in", label interval of categoryAxis, missing value)
			set label interval of categoryAxis to 1
			my check("all labels", label interval of categoryAxis, 1)
			my check("no category options on a value axis", {label interval of theAxis, last label showing of theAxis, plotted to edges of theAxis, series names showing of theAxis}, {missing value, missing value, missing value, missing value})
			try
				set label interval of theAxis to 3
				error "Charts test failed: label interval accepted by a value axis"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try

			my check("value axis options at first", {minimum label showing of theAxis, decades of theAxis, label location of theAxis}, {true, 2, missing value})
			set minimum label showing of theAxis to false
			set decades of theAxis to 4
			my check("value axis options", {minimum label showing of theAxis, decades of theAxis}, {false, 4})
			my check("no value options on a category axis", {minimum label showing of categoryAxis, decades of categoryAxis}, {missing value, missing value})
			try
				set decades of theAxis to 11
				error "Charts test failed: 11 decades accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				set label location of theAxis to left
				error "Charts test failed: label location accepted by a flat chart"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try

			set gridline color of theAxis to {65535, 0, 0}
			set gridline width of theAxis to 2
			set gridline stroke type of theAxis to long dash
			my checkColor("gridline color", gridline color of theAxis, {65535, 0, 0})
			my check("gridlines", {gridline width of theAxis, gridline stroke type of theAxis}, {2.0, long dash})
			set minor gridline width of theAxis to 1.5
			set minor gridline stroke type of theAxis to solid
			set minor gridline color of theAxis to {0, 0, 65535}
			my checkColor("minor gridline color", minor gridline color of theAxis, {0, 0, 65535})
			my check("minor gridlines", {minor gridline width of theAxis, minor gridline stroke type of theAxis}, {1.5, solid})

			set theFont to labels font of theAxis
			my check("no text shadow at first", text shadow of theFont, missing value)
			set labels font of theAxis to {text shadow:{shadow angle:45, shadow blur:2, shadow offset:3, shadow opacity:50, shadow color:{0, 0, 65535}}}
			set theFont to labels font of theAxis
			set theShadow to text shadow of theFont
			my check("text shadow", my shadowOf(theShadow), {45.0, 2.0, 3.0, 50.0})
			my checkColor("text shadow color", shadow color of theShadow, {0, 0, 65535})
			set title font of theChart to {text shadow:{shadow blur:4}}
			set theFont to title font of theChart
			my check("a new text shadow", my shadowOf(text shadow of theFont), {315.0, 4.0, 6.0, 75.0})
			set labels font of theAxis to {text shadow:missing value}
			set theFont to labels font of theAxis
			my check("text shadow removed", text shadow of theFont, missing value)
			delete theChart

			tell theSheet to set theChart to make new chart with data range "A1:D5" of theTable with properties {chart type:three D column chart}
			my check("3D label location", label location of value axis of theChart, automatic)
			set label location of value axis of theChart to right
			my check("3D label location set", label location of value axis of theChart, right)
			try
				set label location of value axis of theChart to top
				error "Charts test failed: labels at the top of a vertical axis"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			set gridline width of value axis of theChart to 2
			my check("3D gridlines", gridline width of value axis of theChart, 2.0)
			set chart type of theChart to three D bar chart
			set label location of value axis of theChart to top
			my check("3D bar label location", label location of value axis of theChart, top)
			delete theChart
		end using terms from
	end tell
end testAxisOptions

-- The Series inspector's value label places and options, pie and bubble
-- options, the line around symbols, and the shadows of series, trendlines
-- and error bars.
on testSeriesOptions(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to sheet 1 of theDocument
			set theTable to table 1 of theSheet
			tell theSheet to set theChart to make new chart with data range "A1:D5" of theTable
			set theSeries to series 1 of theChart
			my check("column labels at the top", value label position of theSeries, top)
			repeat with position in {outside, center, bottom, top}
				set value label position of theSeries to contents of position
				my check("column label position", value label position of theSeries, contents of position)
			end repeat
			try
				set value label position of theSeries to top left
				error "Charts test failed: labels at the top left of a column"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			my check("no scatter, pie or bubble options", {value labels axis of theSeries, value labels in front of theSeries, name showing of theSeries, label distance of theSeries, bubble sizing of theSeries, negative bubbles showing of theSeries, symbol stroke type of theSeries}, {missing value, missing value, missing value, missing value, missing value, missing value, missing value})

			my check("no shadow at first", shadow of theSeries, false)
			set shadow of theSeries to true
			my check("the inspector's shadow", {shadow of theSeries, shadow angle of theSeries, shadow blur of theSeries, shadow offset of theSeries, shadow opacity of theSeries}, {true, 315.0, 10.0, 6.0, 75.0})
			set shadow angle of theSeries to 90
			set shadow color of theSeries to {0, 65535, 0}
			my check("shadow angle", shadow angle of theSeries, 90.0)
			my checkColor("shadow color", shadow color of theSeries, {0, 65535, 0})
			set shadow of theSeries to false
			my check("shadow removed", shadow of theSeries, false)
			set shadow opacity of series 2 of theChart to 40
			my check("a shadow by its opacity", {shadow of series 2 of theChart, shadow opacity of series 2 of theChart}, {true, 40.0})
			try
				set shadow opacity of theSeries to 140
				error "Charts test failed: shadow opacity of 140 accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try

			set trendline of theSeries to linear trendline
			set trendline shadow of theSeries to {shadow blur:5, shadow angle:200}
			my check("trendline shadow", my shadowOf(trendline shadow of theSeries), {200.0, 5.0, 2.0, 25.0})
			set trendline shadow of theSeries to missing value
			my check("trendline shadow removed", trendline shadow of theSeries, missing value)
			my check("no error bar shadow", error bar shadow of theSeries, missing value)
			set error bar shadow of theSeries to {shadow opacity:50}
			my check("error bar shadow", my shadowOf(error bar shadow of theSeries), {315.0, 10.0, 6.0, 50.0})

			set chart type of theChart to bar chart
			my check("bar labels at the end", value label position of theSeries, right)
			set value label position of theSeries to left
			my check("bar labels at the start", value label position of theSeries, left)

			set chart type of theChart to pie chart
			my check("pie options", {value label position of theSeries, name showing of theSeries, label distance of theSeries}, {inside, false, 67.0})
			set value label position of theSeries to outside
			set name showing of theSeries to true
			set label distance of theSeries to 150
			my check("pie options set", {value label position of theSeries, name showing of theSeries, label distance of theSeries}, {outside, true, 150.0})
			try
				set label distance of theSeries to 10
				error "Charts test failed: label distance of 10 accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				set value label position of theSeries to top
				error "Charts test failed: labels at the top of a wedge"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try

			set chart type of theChart to scatter chart
			set theSeries to series 1 of theChart
			my check("scatter options", {value label position of theSeries, value labels axis of theSeries, name showing of theSeries, value labels in front of theSeries}, {bottom, y axis, false, missing value})
			set value label position of theSeries to top right
			set value labels axis of theSeries to x and y axes
			set name showing of theSeries to true
			my check("scatter options set", {value label position of theSeries, value labels axis of theSeries, name showing of theSeries}, {top right, x and y axes, true})
			try
				set value labels axis of theSeries to size axis
				error "Charts test failed: bubble sizes shown by a scatter series"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			set symbol stroke width of theSeries to 3
			set symbol stroke color of theSeries to {0, 0, 65535}
			my check("symbol stroke", {symbol stroke width of theSeries, symbol stroke type of theSeries}, {3.0, solid})
			my checkColor("symbol stroke color", symbol stroke color of theSeries, {0, 0, 65535})
			set symbol stroke color of theSeries to missing value
			my check("symbol stroke taken away by no color", {symbol stroke color of theSeries, symbol stroke type of theSeries}, {missing value, no stroke})
			set symbol stroke color of theSeries to {0, 0, 65535}

			set chart type of theChart to bubble chart
			set theSeries to series 1 of theChart
			my check("bubble options", {bubble sizing of theSeries, negative bubbles showing of theSeries, value labels in front of theSeries, value labels axis of theSeries}, {bubble area, false, true, size axis})
			set bubble sizing of theSeries to bubble diameter
			set negative bubbles showing of theSeries to true
			set value labels in front of theSeries to false
			set value labels axis of theSeries to x axis
			my check("bubble options set", {bubble sizing of theSeries, negative bubbles showing of theSeries, value labels in front of theSeries, value labels axis of theSeries}, {bubble diameter, true, false, x axis})

			set chart type of theChart to three D column chart
			try
				set shadow offset of series 1 of theChart to 4
				error "Charts test failed: shadow offset accepted by a 3D chart"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			delete theChart
		end using terms from
	end tell
end testSeriesOptions

-- The chart's border, shadows, pie rotation, legend and the options of
-- interactive charts.
on testChartOptions(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to sheet 1 of theDocument
			set theTable to table 1 of theSheet
			tell theSheet to set theChart to make new chart with data range "A1:D5" of theTable
			my check("no border", {border showing of theChart, stroke color of theChart, stroke width of theChart, stroke type of theChart}, {false, missing value, 0.0, no stroke})
			set stroke width of theChart to 2
			my check("a border by its width", {border showing of theChart, stroke width of theChart, stroke type of theChart}, {true, 2.0, solid})
			set stroke type of theChart to long dash
			set stroke color of theChart to {65535, 0, 0}
			my check("border line", stroke type of theChart, long dash)
			my checkColor("border color", stroke color of theChart, {65535, 0, 0})
			set stroke width of theChart to 0
			my check("border hidden", {border showing of theChart, stroke width of theChart}, {false, 0.0})
			set stroke color of theChart to {0, 0, 0}
			set stroke color of theChart to missing value
			my check("border hidden by no color", {border showing of theChart, stroke color of theChart, stroke type of theChart}, {false, missing value, no stroke})

			my check("individual shadows", grouped shadows of theChart, false)
			set grouped shadows of theChart to true
			my check("grouped shadows", grouped shadows of theChart, true)
			my check("no pie or interactive options", {pie rotation of theChart, data set name location of theChart, control type of theChart, data set name font of theChart}, {missing value, missing value, missing value, missing value})
			try
				set pie rotation of theChart to 45
				error "Charts test failed: pie rotation accepted by a column chart"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try

			my check("legend without a line", {legend stroke width of theChart, legend stroke type of theChart, legend background color of theChart, legend shadow of theChart}, {0.0, no stroke, missing value, missing value})
			set legend stroke width of theChart to 1.5
			set legend stroke color of theChart to {0, 0, 65535}
			set legend background color of theChart to {65535, 65535, 0}
			set legend shadow of theChart to {shadow angle:45}
			my check("legend looks", {legend stroke width of theChart, legend stroke type of theChart, my shadowOf(legend shadow of theChart)}, {1.5, solid, {45.0, 10.0, 6.0, 75.0}})
			my checkColor("legend stroke color", legend stroke color of theChart, {0, 0, 65535})
			my checkColor("legend background color", legend background color of theChart, {65535, 65535, 0})
			set legend background color of theChart to missing value
			set legend shadow of theChart to missing value
			set legend stroke color of theChart to missing value
			my check("legend line taken away by no color", {legend stroke color of theChart, legend stroke type of theChart}, {missing value, no stroke})
			my check("legend looks removed", {legend stroke width of theChart, legend background color of theChart, legend shadow of theChart}, {0.0, missing value, missing value})

			set chart type of theChart to pie chart
			my check("pie rotation", pie rotation of theChart, 0.0)
			set pie rotation of theChart to 90
			my check("pie rotated", pie rotation of theChart, 90.0)
			set pie rotation of theChart to 360
			my check("pie turned back", pie rotation of theChart, 0.0)

			set chart type of theChart to interactive column chart
			my check("interactive options", {data set name location of theChart, control type of theChart}, {bottom, slider and buttons})
			set data set name location of theChart to top
			set control type of theChart to buttons only
			set data set name font of theChart to {font size:14, bold:true}
			set theFont to data set name font of theChart
			my check("interactive options set", {data set name location of theChart, control type of theChart, font size of theFont, bold of theFont}, {top, buttons only, 14.0, true})
			delete theChart
		end using terms from
	end tell
end testChartOptions

-- A custom format of the document (here those of a workbook from Excel)
-- for the labels of an axis or a series.
on testCustomFormats()
	set folderPath to POSIX path of (path to temporary items) & "Charts Test Workbook/"
	set workbookPath to POSIX path of (path to temporary items) & "Charts Test.xlsx"
	do shell script "rm -rf " & quoted form of folderPath & "; mkdir -p " & quoted form of (folderPath & "_rels") & " " & quoted form of (folderPath & "xl/_rels") & " " & quoted form of (folderPath & "xl/worksheets")
	my writeFile(folderPath & "[Content_Types].xml", "<?xml version='1.0' encoding='UTF-8'?><Types xmlns='http://schemas.openxmlformats.org/package/2006/content-types'><Default Extension='rels' ContentType='application/vnd.openxmlformats-package.relationships+xml'/><Default Extension='xml' ContentType='application/xml'/><Override PartName='/xl/workbook.xml' ContentType='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml'/><Override PartName='/xl/worksheets/sheet1.xml' ContentType='application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml'/><Override PartName='/xl/styles.xml' ContentType='application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml'/></Types>")
	my writeFile(folderPath & "_rels/.rels", "<?xml version='1.0' encoding='UTF-8'?><Relationships xmlns='http://schemas.openxmlformats.org/package/2006/relationships'><Relationship Id='rId1' Type='http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument' Target='xl/workbook.xml'/></Relationships>")
	my writeFile(folderPath & "xl/workbook.xml", "<?xml version='1.0' encoding='UTF-8'?><workbook xmlns='http://schemas.openxmlformats.org/spreadsheetml/2006/main' xmlns:r='http://schemas.openxmlformats.org/officeDocument/2006/relationships'><sheets><sheet name='Sheet1' sheetId='1' r:id='rId1'/></sheets></workbook>")
	my writeFile(folderPath & "xl/_rels/workbook.xml.rels", "<?xml version='1.0' encoding='UTF-8'?><Relationships xmlns='http://schemas.openxmlformats.org/package/2006/relationships'><Relationship Id='rId1' Type='http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet' Target='worksheets/sheet1.xml'/><Relationship Id='rId2' Type='http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles' Target='styles.xml'/></Relationships>")
	my writeFile(folderPath & "xl/styles.xml", "<?xml version='1.0' encoding='UTF-8'?><styleSheet xmlns='http://schemas.openxmlformats.org/spreadsheetml/2006/main'><numFmts count='2'><numFmt numFmtId='164' formatCode='0.0\" kg\"'/><numFmt numFmtId='165' formatCode='yyyy\" year \"mm'/></numFmts><fonts count='1'><font><sz val='11'/><name val='Calibri'/></font></fonts><fills count='1'><fill><patternFill patternType='none'/></fill></fills><borders count='1'><border/></borders><cellStyleXfs count='1'><xf numFmtId='0' fontId='0' fillId='0' borderId='0'/></cellStyleXfs><cellXfs count='3'><xf numFmtId='0' fontId='0' fillId='0' borderId='0' xfId='0'/><xf numFmtId='164' fontId='0' fillId='0' borderId='0' xfId='0' applyNumberFormat='1'/><xf numFmtId='165' fontId='0' fillId='0' borderId='0' xfId='0' applyNumberFormat='1'/></cellXfs></styleSheet>")
	my writeFile(folderPath & "xl/worksheets/sheet1.xml", "<?xml version='1.0' encoding='UTF-8'?><worksheet xmlns='http://schemas.openxmlformats.org/spreadsheetml/2006/main'><sheetData><row r='1'><c r='A1' s='1'><v>1.5</v></c><c r='B1' s='1'><v>2.5</v></c><c r='C1' s='2'><v>40000</v></c></row><row r='2'><c r='A2' s='1'><v>3</v></c><c r='B2' s='1'><v>4</v></c><c r='C2' s='2'><v>41000</v></c></row></sheetData></worksheet>")
	do shell script "cd " & quoted form of folderPath & " && rm -f " & quoted form of workbookPath & " && zip -q -X -r " & quoted form of workbookPath & " '[Content_Types].xml' _rels xl && rm -rf " & quoted form of folderPath
	set workbookFile to POSIX file workbookPath
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theDocument to open workbookFile
			try
				set theTable to table 1 of sheet 1 of theDocument
				tell sheet 1 of theDocument to set theChart to make new chart with data range "A1:B2" of theTable
				set theAxis to value axis of theChart
				set theSeries to series 1 of theChart
				my check("no custom format at first", {custom format name of theAxis, custom format name of theSeries}, {missing value, missing value})
				set prefix of theAxis to "~"
				set custom format name of theAxis to "Custom Format 1"
				set custom format name of theSeries to "Custom Format 1"
				my check("custom format", {custom format name of theAxis, format of theAxis, prefix of theAxis, custom format name of theSeries, format of theSeries}, {"Custom Format 1", missing value, "~", "Custom Format 1", missing value})
				try
					set custom format name of theAxis to "Custom Format 3"
					error "Charts test failed: a format for dates accepted by labels of numbers"
				on error message number errorNumber
					if errorNumber is not -10000 then error message number errorNumber
				end try
				try
					set custom format name of theAxis to "No Such Format"
					error "Charts test failed: a missing custom format accepted"
				on error message number errorNumber
					if errorNumber is not -10000 then error message number errorNumber
				end try
				set format of theAxis to number
				my check("custom format replaced", {custom format name of theAxis, format of theAxis}, {missing value, number})
				tell sheet 1 of theDocument to set dateChart to make new chart with data range "C1:C2" of theTable
				set custom format name of value axis of dateChart to "Custom Format 3"
				my check("custom format for dates", custom format name of value axis of dateChart, "Custom Format 3")
				-- The same formats in cells.
				my check("custom format of a cell", {custom format name of cell "A1" of theTable, custom format name of cell "C1" of theTable, formatted value of cell "A1" of theTable}, {"Custom Format 1", "Custom Format 3", "1.5 kg"})
				set value of cell "D1" of theTable to 2
				set custom format name of cell "D1" of theTable to "Custom Format 1"
				my check("custom format given to a cell", {custom format name of cell "D1" of theTable, formatted value of cell "D1" of theTable, value of cell "D1" of theTable}, {"Custom Format 1", "2.0 kg", 2.0})
				try
					set custom format name of cell "D1" of theTable to "No Such Format"
					error "Charts test failed: a missing custom format accepted for a cell"
				on error message number errorNumber
					if errorNumber is not -10000 then error message number errorNumber
				end try
			on error message number errorNumber
				close theDocument saving no
				do shell script "rm -f " & quoted form of workbookPath
				error message number errorNumber
			end try
			close theDocument saving no
		end using terms from
	end tell
	do shell script "rm -f " & quoted form of workbookPath
end testCustomFormats

-- The angle, blur, offset and opacity of a chart shadow record.
on shadowOf(theShadow)
	using terms from script "Numbers Scripting"
		return {shadow angle of theShadow, shadow blur of theShadow, shadow offset of theShadow, shadow opacity of theShadow}
	end using terms from
end shadowOf

on writeFile(thePath, theText)
	set theFile to open for access POSIX file thePath with write permission
	try
		set eof of theFile to 0
		write theText to theFile as «class utf8»
	on error message number errorNumber
		close access theFile
		error message number errorNumber
	end try
	close access theFile
end writeFile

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
