-- Exercises the terminology of Charts.sdef in Keynote: making charts of
-- every type, their data, title, legend, axes and series. Makes its own
-- document and closes it without saving.
-- Returns "OK", or raises an error that names the check that failed.

on check(what, actual, expected)
	if actual is not expected then error "Charts test failed: " & what
end check

on checkNear(what, actual, expected)
	if actual is missing value then error "Charts test failed: " & what & " (no value)"
	if actual < expected - 0.6 or actual > expected + 0.6 then error "Charts test failed: " & what
end checkNear

on checkAbout(what, actual, expected)
	if actual is missing value then error "Charts test failed: " & what & " (no value)"
	if actual < expected - 4 or actual > expected + 4 then error "Charts test failed: " & what
end checkAbout

-- Colors come back within a rounding of what was set.
on checkColor(what, actual, expected)
	if actual is missing value then error "Charts test failed: " & what & " (no color)"
	repeat with i from 1 to 3
		set difference to (item i of actual) - (item i of expected)
		if difference < -2 or difference > 2 then error "Charts test failed: " & what
	end repeat
end checkColor

on run
	tell application "Keynote"
		set theDocument to make new document
		try
			my testTypes(theDocument)
			my testData(theDocument)
			my testMaking(theDocument)
			my testTitleAndLegend(theDocument)
			my testAxes(theDocument)
			my testSeries(theDocument)
			my testLooks(theDocument)
			my testErrors(theDocument)
		on error message number errorNumber
			close theDocument saving no
			error message number errorNumber
		end try
		close theDocument saving no
	end tell
	return "OK"
end run

-- Every type of chart can be made, described in full, given data and
-- changed into every other type without losing the data.
on testTypes(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to slide 1 of theDocument
			set theKinds to {column chart, stacked column chart, bar chart, stacked bar chart, area chart, stacked area chart, line chart, pie chart, scatter chart, mixed chart, two axis chart, bubble chart, interactive column chart, interactive bar chart, interactive scatter chart, interactive bubble chart, three D column chart, three D stacked column chart, three D bar chart, three D stacked bar chart, three D area chart, three D stacked area chart, three D line chart, three D pie chart}
			repeat with aKind in theKinds
				set theKind to contents of aKind
				tell theSlide to set theChart to make new chart with properties {chart type:theKind}
				my check("chart type of a new chart", chart type of theChart, theKind)
				set theProperties to properties of theChart
				my check("properties of a new chart", chart type of theProperties, theKind)
				my check("class in properties", class of theProperties, chart)
				set seriesProperties to properties of every series of theChart
				my check("series of a new chart", (count of seriesProperties) > 0, true)
				if value axis of theChart is not missing value then
					set axisProperties to properties of value axis of theChart
					set axisProperties to properties of category axis of theChart
				end if
				if second value axis of theChart is not missing value then set axisProperties to properties of second value axis of theChart
				-- The sample data survives being read and set.
				set theData to data of theChart
				set data of theChart to theData
				my check("sample data round trip", data of theChart, theData)
				-- Made wider, a pie keeps its proportions, as the inspector and the
				-- handles keep them, and any other chart its height. (A 3D chart
				-- lands within a few points, in the inspector too.)
				set {oldWidth, oldHeight} to {width of theChart, height of theChart}
				set width of theChart to round (oldWidth * 1.25)
				my checkAbout("a chart made wider", width of theChart, oldWidth * 1.25)
				if theKind is in {pie chart, three D pie chart} then
					my check("a pie's proportions constrained", constrain proportions of theChart, true)
					my checkAbout("a pie made wider", height of theChart, oldHeight * 1.25)
				else
					my checkAbout("a chart made wider keeps its height", height of theChart, oldHeight)
				end if
				delete theChart
			end repeat
			my check("charts deleted", count of charts of theSlide, 0)

			-- series 2 of every chart: of each of them.
			tell theSlide
				make new chart with properties {row names:{"a", "b", "c"}, column names:{"x", "y"}, data:{{1, 2}, {3, 4}, {5, 6}}}
				make new chart with properties {row names:{"a", "b", "c"}, column names:{"x", "y"}, data:{{1, 2}, {3, 4}, {5, 6}}}
				set seriesBefore to count of series of chart 1
				delete series 2 of every chart
				my check("series of every chart deleted", {count of series of chart 1, count of series of chart 2}, {seriesBefore - 1, seriesBefore - 1})
				delete every chart
			end tell

			tell theSlide to set theChart to make new chart with properties {row names:{"a", "b"}, column names:{"x", "y", "z"}, data:{{1, 2, 3}, {4, 5, 6}}}
			repeat with aKind in theKinds
				set chart type of theChart to contents of aKind
				my check("chart type set", chart type of theChart, contents of aKind)
				my check("data kept by a change of type", data of theChart, {{1, 2, 3}, {4, 5, 6}})
				my check("names kept by a change of type", {row names of theChart, column names of theChart}, {{"a", "b"}, {"x", "y", "z"}})
				set theProperties to properties of theChart
				set seriesProperties to properties of every series of theChart
			end repeat
			-- A pie chart has neither kind of axis, a two axis chart all three.
			set chart type of theChart to pie chart
			my check("pie axes", {value axis of theChart, category axis of theChart, second value axis of theChart}, {missing value, missing value, missing value})
			set chart type of theChart to two axis chart
			my check("two axis chart axes", (second value axis of theChart) is missing value, false)
			set chart type of theChart to column chart
			my check("column chart axes", second value axis of theChart, missing value)
			delete theChart
		end using terms from
	end tell
end testTypes

on testData(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to slide 1 of theDocument
			tell theSlide to set theChart to make new chart

			-- Numbers stay what they were: integers, reals, dates, empty cells.
			set theDate to date "Monday, January 6, 2014 12:00:00 AM"
			set data of theChart to {{1, 2.5, missing value}, {-4, theDate, 1.0E+6}}
			set theData to data of theChart
			my check("data", theData, {{1, 2.5, missing value}, {-4, theDate, 1.0E+6}})
			my check("integer stays integer", class of item 1 of item 1 of theData, integer)
			my check("real stays real", class of item 2 of item 1 of theData, real)
			my check("date stays date", class of item 2 of item 2 of theData, date)
			my check("grid resized by data", {count of row names of theChart, count of column names of theChart}, {2, 3})

			-- Names resize the grid too.
			set row names of theChart to {"one", "two", "three"}
			set column names of theChart to {"a", "b"}
			my check("row names", row names of theChart, {"one", "two", "three"})
			my check("column names", column names of theChart, {"a", "b"})
			my check("data resized by names", data of theChart, {{1, 2.5}, {-4, theDate}, {missing value, missing value}})

			-- A plain list is one row; numbers will do as names.
			set data of theChart to {7, 8, 9}
			set column names of theChart to {2012, 2013, 2014}
			my check("one row of data", data of theChart, {{7, 8, 9}})
			my check("numbers as names", column names of theChart, {"2012", "2013", "2014"})
			my check("row name kept", row names of theChart, {"one"})

			-- Rows or columns as series.
			set data of theChart to {{1, 2, 3}, {4, 5, 6}}
			set row names of theChart to {"r1", "r2"}
			set column names of theChart to {"c1", "c2", "c3"}
			set group by of theChart to chart row
			my check("group by row", group by of theChart, chart row)
			my check("series are rows", name of every series of theChart, {"r1", "r2"})
			my check("values of a row series", values of series 2 of theChart, {4, 5, 6})
			set group by of theChart to chart column
			my check("group by column", group by of theChart, chart column)
			my check("series are columns", name of every series of theChart, {"c1", "c2", "c3"})
			my check("values of a column series", values of series 2 of theChart, {2, 5})
			my check("x values of a column series", x values of series 1 of theChart, missing value)
			my check("size values of a column series", size values of series 1 of theChart, missing value)
			my check("references of a chart with data of its own", {values reference of series 1 of theChart, name reference of series 1 of theChart, x values reference of series 1 of theChart, size values reference of series 1 of theChart, category labels reference of theChart}, {missing value, missing value, missing value, missing value, missing value})

			-- A scatter chart: x values shared by the series, or one set for each.
			set chart type of theChart to scatter chart
			set column names of theChart to {"X", "A", "B", "C"}
			set data of theChart to {{1, 10, 100, 5}, {2, 20, 200, 6}, {3, 30, 300, 7}}
			set group by of theChart to chart column
			set shared x values of theChart to true
			my check("shared x values", shared x values of theChart, true)
			my check("scatter series, shared x", name of every series of theChart, {"A", "B", "C"})
			my check("scatter x values", x values of series 2 of theChart, {1, 2, 3})
			my check("scatter y values", values of series 2 of theChart, {100, 200, 300})
			set shared x values of theChart to false
			my check("separate x values", shared x values of theChart, false)
			my check("scatter series, separate x", count of series of theChart, 2)
			my check("scatter x values, separate", x values of series 2 of theChart, {100, 200, 300})
			my check("scatter y values, separate", values of series 2 of theChart, {5, 6, 7})

			-- A bubble chart has sizes as well.
			set chart type of theChart to bubble chart
			set shared x values of theChart to true
			set column names of theChart to {"X", "Y", "Size"}
			set data of theChart to {{1, 2, 10}, {2, 4, 30}}
			my check("bubble series", count of series of theChart, 1)
			my check("bubble values", {x values of series 1 of theChart, values of series 1 of theChart, size values of series 1 of theChart}, {{1, 2}, {2, 4}, {10, 30}})

			-- An interactive chart shows one set of data at a time.
			set chart type of theChart to interactive column chart
			set group by of theChart to chart row
			set row names of theChart to {"r1", "r2"}
			set column names of theChart to {"2012", "2013", "2014"}
			set data of theChart to {{1, 2, 3}, {4, 5, 6}}
			set current data set of theChart to 3
			my check("current data set", current data set of theChart, 3)
			my check("values of the current data set", values of series 2 of theChart, {6})
			set chart type of theChart to column chart
			my check("current data set of another chart", current data set of theChart, missing value)

			-- A pie chart: each series is a wedge.
			set chart type of theChart to pie chart
			set group by of theChart to chart column
			my check("wedges", name of every series of theChart, {"2012", "2013", "2014"})
			-- The pie shows the first value of each.
			my check("values of a wedge", values of series 3 of theChart, {3, 6})
			delete theChart
		end using terms from
	end tell
end testData

on testMaking(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to slide 1 of theDocument
			-- make … at, with everything at once.
			set theChart to make new chart at theSlide with properties {chart type:line chart, row names:{"A", "B"}, column names:{"x", "y", "z"}, data:{{1, 2, 3}, {3, 2, 1}}, group by:chart row, title:"Made", title showing:true, legend showing:true, position:{50, 60}, width:400, height:300}
			my check("class of a new chart", class of theChart, chart)
			my check("made with type", chart type of theChart, line chart)
			my check("made with data", {row names of theChart, column names of theChart, data of theChart}, {{"A", "B"}, {"x", "y", "z"}, {{1, 2, 3}, {3, 2, 1}}})
			my check("made with title", {title of theChart, title showing of theChart, legend showing of theChart}, {"Made", true, true})
			my check("made at position", position of theChart, {50, 60})
			my check("made with size", {width of theChart, height of theChart}, {400, 300})
			my check("chart is of the slide", count of charts of theSlide, 1)

			-- make … at end, at beginning, and told to the slide.
			set secondChart to make new chart at end of theSlide with properties {chart type:pie chart}
			my check("made at end", chart type of secondChart, pie chart)
			tell theSlide to set thirdChart to make new chart
			my check("a plain new chart", chart type of thirdChart, column chart)
			my check("three charts", count of charts of theSlide, 3)

			-- with data: the grid.
			tell theSlide to set fourthChart to make new chart with data {{1, 2}, {3, 4}} with properties {chart type:area chart}
			my check("made with data parameter", {chart type of fourthChart, data of fourthChart}, {area chart, {{1, 2}, {3, 4}}})

			-- A chart of the cells of a table is for Numbers.
			tell theSlide to set theTable to make new table
			try
				tell theSlide to make new chart with data (range "A1:B2" of theTable)
				error "Charts test failed: chart of table cells accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			delete theTable

			-- The standard commands for items.
			set theCopy to duplicate theChart
			my check("duplicate", {class of theCopy, chart type of theCopy, data of theCopy}, {chart, line chart, {{1, 2, 3}, {3, 2, 1}}})
			my check("five charts", count of charts of theSlide, 5)
			delete every chart of theSlide
			my check("no charts", count of charts of theSlide, 0)
		end using terms from
	end tell
end testMaking

on testTitleAndLegend(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to slide 1 of theDocument
			tell theSlide to set theChart to make new chart with properties {position:{100, 150}, width:600, height:400}
			my check("title hidden at first", title showing of theChart, false)
			set title of theChart to "Sales"
			set title showing of theChart to true
			my check("title", {title of theChart, title showing of theChart}, {"Sales", true})
			set title showing of theChart to false
			my check("title hidden", {title of theChart, title showing of theChart}, {"Sales", false})

			set legend showing of theChart to true
			my check("legend showing", legend showing of theChart, true)
			set legend position of theChart to {120, 40}
			set legend width of theChart to 300
			set legend height of theChart to 60
			my check("legend position", legend position of theChart, {120, 40})
			my checkNear("legend width", legend width of theChart, 300)
			my checkNear("legend height", legend height of theChart, 60)
			set legend showing of theChart to false
			my check("legend hidden", legend showing of theChart, false)

			set properties of theChart to {title:"Both", title showing:true, legend showing:true}
			my check("set properties", {title of theChart, title showing of theChart, legend showing of theChart}, {"Both", true, true})
			delete theChart
		end using terms from
	end tell
end testTitleAndLegend

on testAxes(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to slide 1 of theDocument
			tell theSlide to set theChart to make new chart with properties {chart type:two axis chart, row names:{"a", "b"}, column names:{"x", "y", "z"}, data:{{1, 2, 3}, {400, 500, 600}}}
			set theAxis to value axis of theChart
			my check("class of an axis", class of theAxis, chart axis)
			my check("axis is of its chart", title of theAxis, title of value axis of theChart)

			-- The ends of the axis are the chart's to choose until they are set.
			my check("automatic minimum", minimum value of theAxis, missing value)
			my check("automatic maximum", maximum value of theAxis, missing value)
			set minimum value of theAxis to -5
			set maximum value of theAxis to 12.5
			my check("minimum", minimum value of theAxis, -5.0)
			my check("maximum", maximum value of theAxis, 12.5)
			set maximum value of theAxis to missing value
			my check("maximum automatic again", maximum value of theAxis, missing value)

			set major steps of theAxis to 5
			set minor steps of theAxis to 2
			my check("steps", {major steps of theAxis, minor steps of theAxis}, {5, 2})
			set title of theAxis to "Units"
			set title showing of theAxis to true
			my check("axis title", {title of theAxis, title showing of theAxis}, {"Units", true})
			set labels showing of theAxis to false
			my check("labels hidden", labels showing of theAxis, false)
			set labels showing of theAxis to true
			set gridlines showing of theAxis to false
			set minor gridlines showing of theAxis to true
			my check("gridlines", {gridlines showing of theAxis, minor gridlines showing of theAxis}, {false, true})

			-- The number format of the labels.
			my check("automatic decimal places", decimal places of theAxis, missing value)
			set decimal places of theAxis to 2
			set prefix of theAxis to "$"
			set suffix of theAxis to " m"
			set thousands separator of theAxis to true
			my check("label format", {decimal places of theAxis, prefix of theAxis, suffix of theAxis, thousands separator of theAxis}, {2, "$", " m", true})
			set decimal places of theAxis to missing value
			my check("decimal places automatic again", decimal places of theAxis, missing value)

			my check("linear scale", scale type of theAxis, linear scale)
			set scale type of second value axis of theChart to logarithmic scale
			my check("logarithmic scale", scale type of second value axis of theChart, logarithmic scale)
			my check("first axis unchanged", scale type of theAxis, linear scale)

			-- A category axis has a title and labels, but no scale.
			set theCategories to category axis of theChart
			set properties of theCategories to {title:"Letters", title showing:true, gridlines showing:true}
			my check("category axis", {title of theCategories, title showing of theCategories, gridlines showing of theCategories}, {"Letters", true, true})
			my check("category axis has no scale", {minimum value of theCategories, maximum value of theCategories, major steps of theCategories, scale type of theCategories}, {missing value, missing value, missing value, missing value})
			try
				set minimum value of theCategories to 1
				error "Charts test failed: minimum of a category axis accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try

			-- The x axis of a scatter chart is a value axis.
			set chart type of theChart to scatter chart
			set minimum value of category axis of theChart to 0
			set maximum value of category axis of theChart to 10
			my check("x axis of a scatter chart", {minimum value of category axis of theChart, maximum value of category axis of theChart}, {0.0, 10.0})

			-- A stacked chart can show each stack as 100%.
			set chart type of theChart to stacked bar chart
			set scale type of value axis of theChart to percentage scale
			my check("percentage scale", scale type of value axis of theChart, percentage scale)
			set chart type of theChart to column chart
			try
				set scale type of value axis of theChart to percentage scale
				error "Charts test failed: percentage scale accepted by a column chart"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			delete theChart
		end using terms from
	end tell
end testAxes

on testSeries(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to slide 1 of theDocument
			tell theSlide to set theChart to make new chart with properties {chart type:column chart, row names:{"North", "South", "West"}, column names:{"x", "y"}, data:{{1, 2}, {30, 40}, {5, 6}}, group by:chart row}
			my check("count of series", count of series of theChart, 3)
			my check("series by name", index of series "South" of theChart, 2)
			my check("last series", name of series -1 of theChart, "West")
			my check("class of a series", class of series 1 of theChart, series)
			my check("exists", {exists series 3 of theChart, exists series 4 of theChart}, {true, false})

			tell series 2 of theChart
				set name to "Sud"
				set fill color to {65535, 0, 0}
				set stroke color to {0, 0, 65535}
				set stroke width to 3
				set value labels showing to true
				set decimal places to 1
				set prefix to "~"
				set suffix to "%"
				set thousands separator to true
			end tell
			set theSeries to series 2 of theChart
			my check("series name", name of theSeries, "Sud")
			my check("series name is the row's", row names of theChart, {"North", "Sud", "West"})
			my checkColor("series fill color", fill color of theSeries, {65535, 0, 0})
			my checkColor("series stroke color", stroke color of theSeries, {0, 0, 65535})
			my check("series stroke width", stroke width of theSeries, 3.0)
			my check("value labels", value labels showing of theSeries, true)
			my check("value label format", {decimal places of theSeries, prefix of theSeries, suffix of theSeries, thousands separator of theSeries}, {1, "~", "%", true})
			my check("other series unchanged", value labels showing of series 1 of theChart, false)
			set stroke width of theSeries to 0
			my check("no stroke", {stroke width of theSeries, stroke color of theSeries}, {0.0, missing value})
			set fill color of theSeries to missing value
			my check("no fill", fill color of theSeries, missing value)
			my check("series type of a column chart", series type of theSeries, column chart)
			my check("no symbols on columns", {symbol type of theSeries, symbol size of theSeries, connection of theSeries, wedge explosion of theSeries}, {missing value, missing value, missing value, missing value})

			-- Mixed and two axis charts: a type and an axis for each series.
			set chart type of theChart to two axis chart
			set series type of series 1 of theChart to area chart
			set series type of series 2 of theChart to column chart
			set series type of series 3 of theChart to line chart
			my check("series types", series type of every series of theChart, {area chart, column chart, line chart})
			set on second value axis of series 1 of theChart to false
			set on second value axis of series 2 of theChart to true
			set on second value axis of series 3 of theChart to false
			my check("series axes", on second value axis of every series of theChart, {false, true, false})

			-- Lines and symbols.
			tell series 3 of theChart
				set symbol type to diamond symbol
				set symbol size to 20
				set connection to curved connection
				set stroke width to 4
			end tell
			my check("symbol", {symbol type of series 3 of theChart, symbol size of series 3 of theChart}, {diamond symbol, 20.0})
			my check("connection", connection of series 3 of theChart, curved connection)
			set symbol type of series 3 of theChart to no symbol
			my check("no symbol", symbol type of series 3 of theChart, no symbol)
			repeat with aSymbol in {circle symbol, triangle symbol, inverted triangle symbol, square symbol, diamond symbol, cross symbol, plus symbol}
				set symbol type of series 3 of theChart to contents of aSymbol
				my check("symbol types", symbol type of series 3 of theChart, contents of aSymbol)
			end repeat
			set connection of series 3 of theChart to straight connection
			my check("straight connection", connection of series 3 of theChart, straight connection)
			set chart type of theChart to column chart
			try
				set series type of series 1 of theChart to line chart
				error "Charts test failed: series type accepted by a column chart"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				set on second value axis of series 1 of theChart to true
				error "Charts test failed: second axis accepted by a column chart"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try

			-- A scatter series can do without its line.
			set chart type of theChart to scatter chart
			set connection of series 1 of theChart to straight connection
			my check("scatter line", connection of series 1 of theChart, straight connection)
			set connection of series 1 of theChart to no connection
			my check("scatter without line", connection of series 1 of theChart, no connection)

			-- Wedges of a pie.
			set chart type of theChart to pie chart
			set wedge explosion of series 2 of theChart to 25
			my check("wedge explosion", wedge explosion of every series of theChart, {0.0, 25.0, 0.0})
			set fill color of series 1 of theChart to {0, 40000, 0}
			my checkColor("wedge color", fill color of series 1 of theChart, {0, 40000, 0})
			set theProperties to properties of series 2 of theChart
			my check("properties of a series", {class of theProperties, wedge explosion of theProperties, series type of theProperties}, {series, 25.0, pie chart})
			delete theChart
		end using terms from
	end tell
end testSeries

on testLooks(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to slide 1 of theDocument
			tell theSlide to set theChart to make new chart
			my check("chart style of a new chart", chart style of theChart, 1)
			set chart style of theChart to 3
			my check("chart style", chart style of theChart, 3)
			set font name of theChart to "Georgia"
			my check("font name", font name of theChart, "Georgia")
			my check("no background", background color of theChart, missing value)
			set background color of theChart to {60000, 60000, 50000}
			my checkColor("background color", background color of theChart, {60000, 60000, 50000})
			set background color of theChart to missing value
			my check("background removed", background color of theChart, missing value)
			set border showing of theChart to true
			my check("border", border showing of theChart, true)
			set bar gap of theChart to 50
			set set gap of theChart to 120
			my check("gaps", {bar gap of theChart, set gap of theChart}, {50.0, 120.0})
			-- A style given to "make" comes before the looks given with it.
			tell theSlide to set secondChart to make new chart with properties {chart style:2, border showing:true, set gap:75}
			my check("made with style and looks", {chart style of secondChart, border showing of secondChart, set gap of secondChart}, {2, true, 75.0})
			delete secondChart
			delete theChart
		end using terms from
	end tell
end testLooks

on testErrors(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to slide 1 of theDocument
			tell theSlide to set theChart to make new chart with properties {row names:{"a", "b"}, column names:{"x", "y", "z"}, data:{{1, 2, 3}, {4, 5, 6}}}

			-- Data that isn't a grid of numbers changes nothing.
			repeat with badData in {{{1, 2}, {3}}, {}, {{}}, {{"x", 2}}, "text", {{1, {2}}}}
				try
					set data of theChart to contents of badData
					error "Charts test failed: bad data accepted"
				on error message number errorNumber
					if errorNumber is not -10000 and errorNumber is not -1700 then error message number errorNumber
				end try
			end repeat
			try
				set row names of theChart to {}
				error "Charts test failed: no row names accepted"
			on error message number errorNumber
				if errorNumber is not -1700 then error message number errorNumber
			end try
			my check("data unchanged by errors", {row names of theChart, column names of theChart, data of theChart}, {{"a", "b"}, {"x", "y", "z"}, {{1, 2, 3}, {4, 5, 6}}})

			-- A chart that can't be given its data isn't made.
			try
				tell theSlide to make new chart with properties {chart type:line chart, data:{{1}, {2, 3}}}
				error "Charts test failed: chart made with bad data"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			my check("no chart made with bad data", count of charts of theSlide, 1)

			repeat with badValue in {-1, 101}
				try
					set wedge explosion of series 1 of theChart to contents of badValue
					error "Charts test failed: bad wedge explosion accepted"
				on error message number errorNumber
					if errorNumber is not -10000 then error message number errorNumber
				end try
			end repeat
			try
				set chart style of theChart to 99
				error "Charts test failed: bad chart style accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				set font name of theChart to "No Such Font At All"
				error "Charts test failed: bad font accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				set current data set of theChart to 1
				error "Charts test failed: data set accepted by a column chart"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				set shared x values of theChart to true
				error "Charts test failed: shared x values accepted by a column chart"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try

			-- A locked chart keeps what it has.
			set locked of theChart to true
			try
				set data of theChart to {{9}}
				error "Charts test failed: data of a locked chart set"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				set name of series 1 of theChart to "locked"
				error "Charts test failed: series of a locked chart set"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				set title of value axis of theChart to "locked"
				error "Charts test failed: axis of a locked chart set"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			my check("locked chart unchanged", {data of theChart, name of series 1 of theChart}, {{{1, 2, 3}, {4, 5, 6}}, "a"})
			set locked of theChart to false
			delete theChart
		end using terms from
	end tell
end testErrors
