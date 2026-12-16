-- Exercises the terminology of Drawables.sdef in Numbers: fill, stroke,
-- shadow, shape types, line ends, text layout, stacking order, groups,
-- duplicate, images; then what is particular to items on a sheet: tables and
-- charts as items, the size of a table, and the position, size and rotation
-- of items, on the sheet that is showing and on one that isn't. Then what
-- Numbers shares with Pages: image adjustments, masks and Instant Alpha, text
-- that overflows, connection lines, combined shapes, the styles of items,
-- comments and placeholders on items, and the borders, shadow, tabs, lists
-- and misspelled words of the text of items and cells. Makes its own
-- document and closes it without saving. Returns "OK", or raises an error
-- that names the check that failed.

-- A small picture to place, made from one of the system's.
property imagePath : missing value

on check(what, actual, expected)
	if actual is not expected then error "Drawables test failed: " & what
end check

-- Colors come back within a rounding of what was set.
on checkColor(what, actual, expected)
	if actual is missing value then error "Drawables test failed: " & what & " (no color)"
	repeat with i from 1 to 3
		set difference to (item i of actual) - (item i of expected)
		if difference < -2 or difference > 2 then error "Drawables test failed: " & what
	end repeat
end checkColor

on checkNear(what, actual, expected)
	if actual < expected - 0.01 or actual > expected + 0.01 then error "Drawables test failed: " & what
end checkNear

on checkSameFile(what, aFile, aPath)
	try
		do shell script "cmp " & quoted form of POSIX path of aFile & " " & quoted form of aPath
	on error
		error "Drawables test failed: " & what
	end try
end checkSameFile

-- Each item reached as iWork item n has the properties of its own kind (a table its name and column count, a
-- shape its text inset and columns, which a table's column count shares a code with), read and set as when it is
-- reached by that kind.
on checkAsItems(theContainer)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theItems to iWork items of theContainer
			repeat with i from 1 to count of theItems
				set theItem to item i of theItems
				set asItem to a reference to iWork item i of theContainer
				set theClass to class of theItem
				my check("properties of an iWork item", class of (get properties of asItem), theClass)
				if theClass is table then
					set {theName, theColumns} to {name, column count} of theItem
					my check("table as an iWork item", {name, column count, row count, value of cell "A1"} of asItem, {theName, theColumns, row count of theItem, value of cell "A1" of theItem})
					set name of asItem to "As an item"
					set column count of asItem to theColumns + 1
					my check("table set as an iWork item", {name, column count} of theItem, {"As an item", theColumns + 1})
					set column count of theItem to theColumns
					set name of theItem to theName
				else if theClass is chart then
					set showing to legend showing of theItem
					my check("chart as an iWork item", {chart type, legend showing} of asItem, {chart type of theItem, showing})
					set legend showing of asItem to not showing
					my check("chart set as an iWork item", legend showing of theItem, not showing)
					set legend showing of theItem to showing
				else if theClass is shape or theClass is text item then
					set inset to text inset of theItem
					my check("text of an iWork item", {text inset, column count} of asItem, {inset, column count of theItem})
					set text inset of asItem to inset + 1
					my checkNear("text set as an iWork item", text inset of theItem, inset + 1)
					set text inset of theItem to inset
				else if theClass is image then
					set theExposure to exposure of theItem
					my check("image as an iWork item", {file name, exposure, natural size} of asItem, {file name of theItem, theExposure, natural size of theItem})
					set exposure of asItem to 5
					my checkNear("image set as an iWork item", exposure of theItem, 5)
					set exposure of theItem to theExposure
				else if theClass is line then
					set theOffset to start offset of theItem
					my check("line as an iWork item", {connection kind, start offset, connected from} of asItem, {connection kind of theItem, theOffset, connected from of theItem})
				end if
			end repeat
		end using terms from
	end tell
end checkAsItems

on run
	set imagePath to POSIX path of (path to temporary items) & "Drawables Test.jpg"
	do shell script "sips -s format jpeg -Z 400 '/Library/Desktop Pictures/Zebras.jpg' --out " & quoted form of imagePath
	tell application "Numbers"
		set theDocument to make new document
		try
			my testItems(theDocument)
			my testTablesAndCharts(theDocument)
			my testGeometry(theDocument)
			my testImagesAndText(theDocument)
			my testLinesAndStyles(theDocument)
			my testTextOfItemsAndCells(theDocument)
			my testQuiet(theDocument, imagePath)
		on error message number errorNumber
			close theDocument saving no
			error message number errorNumber
		end try
		close theDocument saving no
	end tell
	return "OK"
end run

-- Making, resizing, turning, moving and locking items, on the sheet shown or another, leaves the active sheet and
-- the selection where they were.
on testQuiet(theDocument, imagePath)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to make new sheet at end of sheets of theDocument
			set other to make new sheet at end of sheets of theDocument
			set active sheet of theDocument to theSheet
			tell theSheet to make new table with properties {row count:5, column count:5}
			set selection of theDocument to range "B2:C3" of table 1 of theSheet
			set theSelection to selection of theDocument
			repeat with theContainer in {theSheet, other}
				tell theContainer
					set s1 to make new shape with properties {position:{100, 300}, width:90, height:60}
					make new text item with properties {object text:"Hi", position:{300, 300}, width:150}
					make new image with properties {file:POSIX file imagePath, position:{60, 420}, width:100}
					make new line with properties {start point:{10, 600}, end point:{200, 620}}
					make new line
					make new table with properties {row count:3, column count:3, position:{40, 650}}
					make new chart with properties {position:{300, 450}, width:200}
					set s2 to make new shape with properties {position:{400, 600}}
					make new line with properties {connected from:s1, connected to:s2}
					set theGroup to make new group at theContainer with data {s1, s2}
					move every iWork item of theGroup to theContainer
				end tell
				my check("selection kept: making", {selection of theDocument, active sheet of theDocument}, {theSelection, theSheet})
				set theShape to shape 1 of theContainer
				set width of theShape to 120
				set height of theShape to 80
				set rotation of theShape to 30
				set position of theShape to {110, 310}
				set locked of theShape to true
				set locked of theShape to false
				set properties of theShape to {width:100, height:70, rotation:0, position:{100, 300}}
				duplicate theShape
				my check("selection kept: changes", {selection of theDocument, active sheet of theDocument}, {theSelection, theSheet})
				my check("changed", {width, height, rotation, position} of theShape, {100, 70, 0, {100, 300}})
			end repeat
			delete other
			delete theSheet
		end using terms from
	end tell
end testQuiet

on testItems(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to sheet 1 of theDocument
			-- A new document comes with a table.
			delete every table of theSheet
			set theShape to make new shape at theSheet with properties {position:{100, 100}, width:200, height:100, shape type:rounded rectangle, fill color:{0, 65535, 0}, stroke type:short dash, stroke width:2}
			my check("make shape returns a shape", class of theShape, shape)
			my check("make with shape type", shape type of theShape, rounded rectangle)
			my checkColor("make with fill color", fill color of theShape, {0, 65535, 0})
			my check("make with stroke type", stroke type of theShape, short dash)
			my checkNear("make with stroke width", stroke width of theShape, 2)
		
			-- Fill
			set fill color of theShape to {65535, 0, 0}
			my checkColor("fill color", fill color of theShape, {65535, 0, 0})
			my check("color fill type", background fill type of theShape, color fill)
			my check("no gradient", {start color of theShape, end color of theShape, color angle of theShape}, {missing value, missing value, missing value})
			set fill color of theShape to missing value
			my check("no fill", fill color of theShape, missing value)
			my check("no fill type", background fill type of theShape, no fill)
			set start color of theShape to {65535, 65535, 0}
			set end color of theShape to {0, 0, 65535}
			set color angle of theShape to 45
			my checkColor("start color", start color of theShape, {65535, 65535, 0})
			my checkColor("end color", end color of theShape, {0, 0, 65535})
			my checkNear("color angle", color angle of theShape, 45)
			my check("gradient fill type", background fill type of theShape, gradient fill)
			my check("gradient has no fill color", fill color of theShape, missing value)
			try
				set color angle of theShape to 400
				error "Drawables test failed: color angle out of range accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try

			-- The fill of cells and charts: advanced gradients and images, and the kind of fill.
			set gradient stops of theShape to {{color:{65535, 0, 0}, location:0}, {color:{65535, 65535, 0}, location:40, midpoint:30}, {color:{0, 0, 65535}, location:100, opacity:50}}
			my check("advanced gradient", {background fill type of theShape, gradient type of theShape, count of gradient stops of theShape}, {advanced gradient fill, linear, 3})
			my check("stop", {location, midpoint, opacity} of item 2 of (get gradient stops of theShape), {40.0, 30.0, 100})
			my check("stop opacity", opacity of item 3 of (get gradient stops of theShape), 50)
			set gradient type of theShape to radial
			my check("radial gradient", gradient type of theShape, radial)
			set fill image of theShape to POSIX file "/Library/Desktop Pictures/Galaxy.jpg"
			my check("image fill", {background fill type of theShape, image fill type of theShape, image scale of theShape, image tint color of theShape}, {image fill, scale fill, missing value, missing value})
			set theFillImage to fill image of theShape
			-- iWork keeps a smaller copy of a large picture, named after it.
			my check("fill image file", (POSIX path of theFillImage) contains "/Galaxy", true)
			set image fill type of theShape to tile
			set image scale of theShape to 50
			set image tint color of theShape to {0, 65535, 0}
			set image tint opacity of theShape to 40
			my check("advanced image fill", {background fill type of theShape, image fill type of theShape, image scale of theShape, image tint opacity of theShape}, {advanced image fill, tile, 50, 40})
			my checkColor("image tint color", image tint color of theShape, {0, 65535, 0})
			set background fill type of theShape to color fill
			my check("back to a color", {background fill type of theShape, fill image of theShape, gradient stops of theShape}, {color fill, missing value, missing value})
			set background fill type of theShape to no fill
			my check("no fill again", {background fill type of theShape, fill color of theShape}, {no fill, missing value})
			try
				set image scale of theShape to 50
				error "Drawables test failed: image scale without an image accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			set theTextItem to make new text item at theSheet with properties {object text:"Filled"}
			set gradient stops of theTextItem to {{color:{65535, 0, 0}}, {color:{0, 0, 65535}}}
			my check("text item gradient", {background fill type of theTextItem, location of item 2 of (get gradient stops of theTextItem)}, {advanced gradient fill, 100.0})
			delete theTextItem
		
			-- Stroke
			repeat with aType in {solid, short dash, medium dash, long dash, round dash, calligraphy, chalk, dry brush, feathered brush, pen, no stroke}
				set stroke type of theShape to aType
				my check("stroke type", stroke type of theShape, contents of aType)
			end repeat
			my check("no stroke width", stroke width of theShape, 0.0)
			my check("no stroke color", stroke color of theShape, missing value)
			set stroke color of theShape to {0, 0, 65535}
			my check("stroke color makes a stroke", stroke type of theShape, solid)
			my checkColor("stroke color", stroke color of theShape, {0, 0, 65535})
			set stroke width of theShape to 3.5
			my checkNear("stroke width", stroke width of theShape, 3.5)
			set stroke type of theShape to long dash
			my checkNear("stroke width kept", stroke width of theShape, 3.5)
			my checkColor("stroke color kept", stroke color of theShape, {0, 0, 65535})
			set stroke width of theShape to 0
			my check("stroke width 0", stroke type of theShape, no stroke)
			set stroke color of theShape to {0, 0, 65535}
			set stroke color of theShape to missing value
			my check("no stroke color takes the stroke away", {stroke type of theShape, stroke color of theShape}, {no stroke, missing value})
			try
				set stroke width of theShape to -1
				error "Drawables test failed: negative stroke width accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				set stroke type of theShape to picture frame
				error "Drawables test failed: picture frame accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
		
			-- Shadow
			set shadow of theShape to true
			set shadow angle of theShape to 90
			set shadow blur of theShape to 7
			set shadow offset of theShape to 12
			set shadow opacity of theShape to 50
			set shadow color of theShape to {0, 65535, 0}
			my check("shadow", shadow of theShape, true)
			my checkNear("shadow angle", shadow angle of theShape, 90)
			my checkNear("shadow blur", shadow blur of theShape, 7)
			my checkNear("shadow offset", shadow offset of theShape, 12)
			my checkNear("shadow opacity", shadow opacity of theShape, 50)
			my checkColor("shadow color", shadow color of theShape, {0, 65535, 0})
			set shadow of theShape to false
			my check("no shadow", shadow of theShape, false)
			my checkNear("shadow offset kept", shadow offset of theShape, 12)
			try
				set shadow opacity of theShape to 150
				error "Drawables test failed: shadow opacity out of range accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
		
			-- Kinds of shape
			my checkNear("corner radius", corner radius of theShape, 15)
			set corner radius of theShape to 30
			my checkNear("corner radius set", corner radius of theShape, 30)
			my check("no point count", point count of theShape, missing value)
			repeat with aType in {plain rectangle, oval, triangle, right triangle, diamond, arrow, double arrow, quote, callout, polygon, star, rounded rectangle}
				set shape type of theShape to aType
				my check("shape type", shape type of theShape, contents of aType)
				my check("shape keeps its size", {width of theShape, height of theShape}, {200, 100})
			end repeat
			set shape type of theShape to star
			my check("star points", point count of theShape, 5)
			set point count of theShape to 8
			my check("star points set", point count of theShape, 8)
			my check("star has no corner radius", corner radius of theShape, missing value)
			set shape type of theShape to polygon
			set point count of theShape to 6
			my check("polygon sides", point count of theShape, 6)
			try
				set corner radius of theShape to 5
				error "Drawables test failed: corner radius of a polygon accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				set point count of theShape to 99
				error "Drawables test failed: 99 sides accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			-- Custom is Make Editable: the outline becomes points to edit.
			set shape type of theShape to custom
			if shape type of theShape is not custom then error "Drawables test failed: shape not made editable"
			set shape type of theShape to callout
			set corner radius of theShape to 8
			my checkNear("callout corner radius", corner radius of theShape, 8)
		
			-- Text layout, on a shape and on a text item
			set theText to make new text item at theSheet with properties {object text:"Hello", vertical alignment:bottom}
			my check("make text item", class of theText, text item)
			my check("make with vertical alignment", vertical alignment of theText, bottom)
			try
				delete paragraph 9 of object text of theText
				error "Drawables test failed: delete a paragraph that isn't there" number 9999
			on error message number n
				if n is 9999 then error message
				my check("delete a paragraph that isn't there", {n, message contains "paragraph 9"}, {-1719, true})
			end try
			repeat with anItem in {theShape, theText}
				set anItem to contents of anItem
				repeat with anAlignment in {top, center, bottom}
					set vertical alignment of anItem to anAlignment
					my check("vertical alignment", vertical alignment of anItem, contents of anAlignment)
				end repeat
				set text inset of anItem to 10
				my checkNear("text inset", text inset of anItem, 10)
				set column count of anItem to 2
				my check("column count", column count of anItem, 2)
				set column count of anItem to 1
				set shrink text to fit of anItem to true
				my check("shrink text to fit", shrink text to fit of anItem, true)
				set shrink text to fit of anItem to false
				my check("shrink text to fit off", shrink text to fit of anItem, false)
				set constrain proportions of anItem to true
				my check("constrain proportions", constrain proportions of anItem, true)
				set constrain proportions of anItem to false
				my check("constrain proportions off", constrain proportions of anItem, false)
			end repeat
			set fill color of theText to {65535, 0, 65535}
			my checkColor("text item fill color", fill color of theText, {65535, 0, 65535})
			set stroke type of theText to solid
			my check("text item stroke", stroke type of theText, solid)
			set shadow of theText to true
			my check("text item shadow", shadow of theText, true)
			try
				set column count of theText to 0
				error "Drawables test failed: column count 0 accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
		
			-- Flipping
			set flipped horizontally of theShape to true
			my check("flipped", flipped horizontally of theShape, true)
			set flipped horizontally of theShape to false
			my check("not flipped", flipped horizontally of theShape, false)
		
			-- Lines
			set theLine to make new line at theSheet with properties {start point:{50, 400}, end point:{300, 450}, head endpoint type:filled arrow, stroke width:4, stroke color:{65535, 0, 0}}
			my check("make line", class of theLine, line)
			my check("line points", {start point of theLine, end point of theLine}, {{50, 400}, {300, 450}})
			my check("make with head endpoint", head endpoint type of theLine, filled arrow)
			my check("tail endpoint", tail endpoint type of theLine, no endpoint)
			my checkNear("line stroke width", stroke width of theLine, 4)
			repeat with anEnd in {simple arrow, filled arrow, open arrow, inverted arrow, filled circle, open circle, filled square, open square, filled diamond, perpendicular line, no endpoint}
				set head endpoint type of theLine to anEnd
				set tail endpoint type of theLine to anEnd
				my check("head endpoint type", head endpoint type of theLine, contents of anEnd)
				my check("tail endpoint type", tail endpoint type of theLine, contents of anEnd)
			end repeat
			set stroke type of theLine to round dash
			my check("line stroke type", stroke type of theLine, round dash)
			set shadow of theLine to true
			my check("line shadow", shadow of theLine, true)
		
			-- Images
			set theImage to make new image at theSheet with properties {file:POSIX file (my imagePath), position:{500, 300}, width:200}
			my check("make image", class of theImage, image)
			set naturalSize to natural size of theImage
			if (count of naturalSize) is not 2 or item 1 of naturalSize ≤ 0 or item 2 of naturalSize ≤ 0 then error "Drawables test failed: natural size"
			my check("image file name", file name of theImage, "Drawables Test.jpg")
			set imageFile to file of theImage
			my checkSameFile("image file is a copy of the original", imageFile, my imagePath)
			set stroke type of theImage to solid
			set stroke width of theImage to 5
			set stroke color of theImage to {65535, 65535, 65535}
			my check("image stroke type", stroke type of theImage, solid)
			my checkNear("image stroke width", stroke width of theImage, 5)
			set shadow of theImage to true
			set shadow offset of theImage to 9
			my checkNear("image shadow offset", shadow offset of theImage, 9)
			set flipped horizontally of theImage to true
			my check("image flipped", flipped horizontally of theImage, true)
			set constrain proportions of theImage to false
			my check("image constrain proportions", constrain proportions of theImage, false)
		
			-- properties, for every kind of item
			set theTable to make new table at theSheet
			set theChart to make new chart at theSheet
			repeat with anItem in iWork items of theSheet
				set theProperties to properties of anItem
				my check("properties has class", class of theProperties, class of anItem)
			end repeat
			set theProperties to properties of theShape
			my check("properties of shape", {shape type of theProperties, class of theProperties}, {callout, shape})
			set theProperties to properties of theLine
			my check("properties of line", stroke type of theProperties, round dash)
			set theProperties to properties of theImage
			my check("properties of image", file name of theProperties, "Drawables Test.jpg")
			set theProperties to properties of theTable
			my check("properties of table", {constrain proportions of theProperties, class of theProperties}, {constrain proportions of theTable, table})
			set theProperties to properties of theChart
			my check("properties of chart", class of theProperties, chart)
			my checkAsItems(theSheet)
			delete theChart
			delete theTable
		
			-- Stacking order: the items are shape, text item, line, image.
			my check("order", class of iWork items of theSheet, {shape, text item, line, image})
			set moved to move shape 1 of theSheet to end of theSheet
			my check("move to end", class of iWork items of theSheet, {text item, line, image, shape})
			my check("move result", class of moved, shape)
			move shape 1 of theSheet to beginning of theSheet
			my check("move to beginning", class of iWork items of theSheet, {shape, text item, line, image})
			move shape 1 of theSheet to after line 1 of theSheet
			my check("move to after", class of iWork items of theSheet, {text item, line, shape, image})
			move image 1 of theSheet to before line 1 of theSheet
			my check("move to before", class of iWork items of theSheet, {text item, image, line, shape})
			move iWork item 4 of theSheet to before iWork item 2 of theSheet
			my check("move by index", class of iWork items of theSheet, {text item, shape, image, line})
		
			-- duplicate
			set theCopy to duplicate shape 1 of theSheet
			my check("duplicate", class of theCopy, shape)
			my check("duplicate count", count of shapes of theSheet, 2)
			my check("duplicate is alike", {shape type of theCopy, position of theCopy}, {callout, position of shape 1 of theSheet})
			set theCopy to duplicate shape 1 of theSheet with properties {position:{600, 50}, shape type:oval}
			my check("duplicate with properties", {shape type of theCopy, position of theCopy}, {oval, {600, 50}})
			delete shape 3 of theSheet
			delete shape 2 of theSheet
			my check("delete", count of shapes of theSheet, 1)
		
			-- Groups
			set theGroup to make new group at theSheet with data {shape 1 of theSheet, image 1 of theSheet}
			my check("make group", class of theGroup, group)
			my check("group items", class of iWork items of theGroup, {shape, image})
			my check("the group is where its frontmost item was", class of iWork items of theSheet, {text item, group, line})
			set theProperties to properties of theGroup
			my check("properties of group", class of theProperties, group)
			set fill color of shape 1 of theGroup to {0, 65535, 65535}
			my checkColor("fill color in a group", fill color of shape 1 of theGroup, {0, 65535, 65535})
			set stroke width of image 1 of theGroup to 2
			my checkNear("stroke width in a group", stroke width of image 1 of theGroup, 2)
			move image 1 of theGroup to beginning of theGroup
			my check("move in a group", class of iWork items of theGroup, {image, shape})
			try
				move image 1 of theGroup to end of theSheet
				error "Drawables test failed: moving one item out of a group accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				make new group at theSheet with data {line 1 of theSheet}
				error "Drawables test failed: group of one item accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			my check("group constrain proportions", constrain proportions of theGroup, true)
			move every iWork item of theGroup to beginning of theSheet
			my check("ungroup", class of iWork items of theSheet, {image, shape, text item, line})
			my check("no groups", count of groups of theSheet, 0)
		
			-- Locked items refuse changes.
			set theShape to shape 1 of theSheet
			set locked of theShape to true
			try
				set fill color of theShape to {0, 0, 0}
				error "Drawables test failed: fill color of a locked item set"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				move theShape to end of theSheet
				error "Drawables test failed: locked item moved"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				make new group at theSheet with data {theShape, line 1 of theSheet}
				error "Drawables test failed: locked item grouped"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			my checkColor("locked item unchanged", fill color of theShape, {0, 65535, 65535})
			set locked of theShape to false
		
		end using terms from
	end tell
end testItems

on testTablesAndCharts(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to make new sheet at end of sheets of theDocument
			delete every table of theSheet
			set theTable to make new table at theSheet with properties {name:"Stock", position:{40, 60}, row count:4, column count:3, width:300, height:200}
			my check("make table with size and position", {position of theTable, width of theTable, height of theTable}, {{40, 60}, 300, 200})
			set theChart to make new chart at theSheet with properties {position:{400, 60}, width:240, height:180}
			my check("make chart with size and position", {position of theChart, width of theChart, height of theChart}, {{400, 60}, 240, 180})
			set theShape to make new shape at theSheet with properties {position:{40, 300}, width:80, height:50}
			
			-- The size of a table is that of its columns and rows.
			set width of theTable to 450
			my check("table width", {width of theTable, height of theTable}, {450, 200})
			set height of theTable to 120
			my check("table height leaves the width", {width of theTable, height of theTable}, {450, 120})
			set width of column 1 of theTable to 50
			set width of theTable to 300
			my check("table width after a column's", width of theTable, 300)
			my check("columns keep their proportions", (width of column 2 of theTable) > 2 * (width of column 1 of theTable), true)
			set hidden of row 2 of theTable to true
			set height of theTable to 90
			my check("table height with a hidden row", height of theTable, 90)
			set hidden of row 2 of theTable to false
			my check("the hidden row kept its height", height of theTable > 90, true)
			-- A row is never lower than its text.
			set height of theTable to 8
			my check("table height has a minimum", height of theTable > 8, true)
			try
				set width of theTable to 1
				error "Drawables test failed: table width 1 accepted"
			on error message number errorNumber
				if errorNumber is not -1700 then error message number errorNumber
			end try
			set position of theTable to {60, 80}
			my check("table position", position of theTable, {60, 80})
			set position of theChart to {420, 90}
			my check("chart position", {position of theChart, width of theChart, height of theChart}, {{420, 90}, 240, 180})
			
			-- Tables and charts in the stacking order.
			my check("order", class of iWork items of theSheet, {table, chart, shape})
			set moved to move theTable to end of theSheet
			my check("move table to front", class of iWork items of theSheet, {chart, shape, table})
			my check("move table result", {class of moved, name of moved}, {table, "Stock"})
			move chart 1 of theSheet to after shape 1 of theSheet
			my check("move chart", class of iWork items of theSheet, {shape, chart, table})
			move table 1 of theSheet to beginning of theSheet
			my check("move table to back", class of iWork items of theSheet, {table, shape, chart})
			
			-- Copies.
			set value of cell 1 of row 2 of theTable to "kept"
			set theCopy to duplicate theTable
			my check("duplicate table", {class of theCopy, count of tables of theSheet}, {table, 2})
			my check("the copy has a name of its own", (name of theCopy is not "Stock") and (name of theCopy is not ""), true)
			my check("the copy has the cells", value of cell 1 of row 2 of theCopy, "kept")
			my check("the copy is alike", {position of theCopy, width of theCopy}, {position of theTable, width of theTable})
			set theCopy to duplicate theTable with properties {position:{500, 400}, name:"Spare"}
			my check("duplicate table with properties", {name of theCopy, position of theCopy}, {"Spare", {500, 400}})
			set chartCopy to duplicate chart 1 of theSheet with properties {position:{40, 500}}
			my check("duplicate chart", {class of chartCopy, count of charts of theSheet, position of chartCopy}, {chart, 2, {40, 500}})
			set otherSheet to make new sheet at end of sheets of theDocument
			set theCopy to duplicate table "Stock" of theSheet to otherSheet
			my check("duplicate table to another sheet", {class of theCopy, count of tables of otherSheet, count of tables of theSheet}, {table, 2, 3})
			delete otherSheet
			delete chart 2 of theSheet
			delete table "Spare" of theSheet
			my check("delete", {count of charts of theSheet, count of tables of theSheet}, {1, 2})
			
			-- A locked table keeps its size.
			set locked of theTable to true
			try
				set width of theTable to 500
				error "Drawables test failed: width of a locked table set"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			set locked of theTable to false
		end using terms from
	end tell
end testTablesAndCharts

-- The position, size and rotation of every item of a sheet, groups' too.
on geometryOf(theContainer)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theGeometry to {}
			repeat with anItem in iWork items of theContainer
				set anItem to contents of anItem
				set end of theGeometry to {position of anItem, width of anItem, height of anItem}
				if class of anItem is in {shape, image, line, text item, group} then set end of theGeometry to rotation of anItem
				if class of anItem is group then set end of theGeometry to my geometryOf(anItem)
			end repeat
			return theGeometry
		end using terms from
	end tell
end geometryOf

on testGeometry(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set firstSheet to sheet 1 of theDocument
			set theSheet to make new sheet at end of sheets of theDocument
			delete every table of theSheet
			
			-- Size, rotation and position are set in that order, whatever the order they are given in.
			set theShape to make new shape at theSheet with properties {rotation:30, position:{100, 100}, height:60, width:120}
			my check("make shape", {position of theShape, width of theShape, height of theShape, rotation of theShape}, {{100, 100}, 120, 60, 30})
			set theImage to make new image at theSheet with properties {position:{300, 100}, rotation:45, file:POSIX file (my imagePath), width:100}
			my check("make image", {position of theImage, width of theImage, rotation of theImage}, {{300, 100}, 100, 45})
			set theText to make new text item at theSheet with properties {object text:"Some text", position:{500, 100}}
			my check("make text item", position of theText, {500, 100})
			set theLine to make new line at theSheet with properties {start point:{100, 300}, end point:{200, 350}}
			my check("line position", {position of theLine, start point of theLine}, {{100, 300}, {100, 300}})
			set theTable to make new table at theSheet with properties {position:{300, 300}, row count:3, column count:2}
			
			-- Position is that of the box around the item, and is set as it is read.
			repeat with anItem in iWork items of theSheet
				set anItem to contents of anItem
				set position of anItem to {222, 333}
				my check("position of " & (class of anItem as text), position of anItem, {222, 333})
			end repeat
			set position of theShape to {100, 100}
			set position of theImage to {300, 100}
			set position of theText to {500, 100}
			set position of theLine to {100, 300}
			set position of theTable to {300, 300}
			my check("line moved", {start point of theLine, end point of theLine}, {{100, 300}, {200, 350}})
			set rotation of theShape to 0
			set position of theShape to {100, 100}
			set rotation of theShape to 90
			my check("rotation", {rotation of theShape, width of theShape, height of theShape}, {90, 120, 60})
			my check("rotation is about the middle", position of theShape, {130, 70})
			set rotation of theShape to 0
			my check("no rotation", {position of theShape, rotation of theShape}, {{100, 100}, 0})
			set rotation of theLine to 90
			my check("rotation of a line", rotation of theLine, 90)
			set rotation of theText to 180
			my check("rotation of a text item", rotation of theText, 180)
			set rotation of theShape to 30
			set position of theShape to {100, 100}
			
			-- Items of a group are placed on the sheet like any other.
			set otherShape to make new shape at theSheet with properties {position:{150, 150}, width:50, height:50, shape type:star}
			set theGroup to make new group at theSheet with data {theShape, otherShape, theImage}
			my check("items of a group stay where they are", {position of shape 1 of theGroup, position of shape 2 of theGroup, position of image 1 of theGroup}, {{100, 100}, {150, 150}, {300, 100}})
			set rotation of theGroup to 20
			my check("group rotation", {rotation of theGroup, rotation of shape 1 of theGroup, rotation of shape 2 of theGroup}, {20, 50, 20})
			set position of theGroup to {80, 90}
			my check("group position", position of theGroup, {80, 90})
			my check("the group is around its items", height of theGroup < 250, true)
			set position of shape 2 of theGroup to {60, 400}
			my check("position of an item of a group", position of shape 2 of theGroup, {60, 400})
			my check("the group grows around its items", height of theGroup > 250, true)
			
			-- Reading is the same, and changes nothing, when the sheet isn't the one in the window.
			tell theSheet to make new chart with properties {position:{500, 400}}
			set shown to my geometryOf(theSheet)
			set active sheet of theDocument to firstSheet
			set sizeOfTable to {width of table 1 of theSheet, height of table 1 of theSheet, position of table 1 of theSheet}
			my check("a table's geometry doesn't show its sheet", name of active sheet of theDocument, name of firstSheet)
			set oldPosition to position of line 1 of theSheet
			set rotation of line 1 of theSheet to 0
			set position of line 1 of theSheet to {110, 310}
			set width of table 1 of theSheet to 250
			my check("setting position, rotation and table size doesn't show the sheet", name of active sheet of theDocument, name of firstSheet)
			my check("set on a sheet that isn't showing", {position of line 1 of theSheet, rotation of line 1 of theSheet, width of table 1 of theSheet}, {{110, 310}, 0, 250})
			set rotation of line 1 of theSheet to 90
			set position of line 1 of theSheet to oldPosition
			set width of table 1 of theSheet to (item 1 of sizeOfTable)
			set notShown to my geometryOf(theSheet)
			set active sheet of theDocument to theSheet
			my check("geometry of a sheet that isn't showing", notShown, shown)
			my check("geometry again", my geometryOf(theSheet), shown)
			
			-- The ends of a line, and several properties at once, on a sheet that isn't showing: the sheet shown and the selection stay as they are.
			set newLine to make new line at theSheet with properties {start point:{400, 500}, end point:{500, 550}}
			set newShape to make new shape at theSheet with properties {position:{400, 600}, width:40, height:40}
			set active sheet of theDocument to firstSheet
			set here to make new table at firstSheet with properties {name:"Here", row count:3, column count:3}
			set selection range of here to range "B2:B2" of here
			my check("ends of a line on a sheet that isn't showing", {start point of newLine, end point of newLine}, {{400, 500}, {500, 550}})
			set start point of newLine to {410, 520}
			set end point of newLine to {520, 600}
			my check("ends set on a sheet that isn't showing", {start point of newLine, end point of newLine}, {{410, 520}, {520, 600}})
			set properties of newLine to {start point:{400, 500}, end point:{500, 550}}
			my check("ends set together", {start point of newLine, end point of newLine}, {{400, 500}, {500, 550}})
			set properties of newShape to {position:{420, 620}}
			my check("set properties: position", position of newShape, {420, 620})
			set properties of newShape to {width:60, height:70, rotation:0}
			my check("set properties: size", {position of newShape, width of newShape, height of newShape}, {{420, 620}, 60, 70})
			set properties of newShape to {opacity:50, position:{400, 600}, width:40}
			my check("set properties: size, position and others", {position of newShape, width of newShape, height of newShape, opacity of newShape}, {{400, 600}, 40, 70, 50})
			my check("the sheet shown and the selection stay", {name of active sheet of theDocument, name of selection range of here}, {name of firstSheet, "B2:B2"})

			-- Making items on a sheet that isn't showing doesn't show it, and leaves the selection as it is.
			set countBefore to count iWork items of theSheet
			set made to {}
			set end of made to make new shape at theSheet with properties {position:{600, 500}, width:30, height:30}
			set end of made to make new text item at theSheet with properties {object text:"Not shown", position:{600, 550}}
			set end of made to make new line at theSheet with properties {start point:{600, 600}, end point:{650, 620}}
			set end of made to make new image at theSheet with properties {file:POSIX file (my imagePath), position:{600, 650}, width:50}
			set end of made to make new table at theSheet with properties {name:"Not shown", row count:2, column count:2, position:{700, 500}}
			set end of made to make new chart at theSheet with properties {position:{700, 650}}
			set end of made to make new shape at end of shapes of theSheet with properties {position:{650, 500}, width:30, height:30}
			tell theSheet to set end of made to make new text item with properties {object text:"Told", position:{650, 550}}
			my check("the sheet shown and the selection stay when items are made on another sheet", {name of active sheet of theDocument, name of selection range of here}, {name of firstSheet, "B2:B2"})
			my check("items made on a sheet that isn't showing", (count iWork items of theSheet) - countBefore, count made)
			my check("an item made on a sheet that isn't showing is on it", {object text of item 2 of made, name of item 5 of made, exists table "Not shown" of theSheet}, {"Not shown", "Not shown", true})
			my check("where an item made on a sheet that isn't showing is", position of item 1 of made, {600, 500})
			set grouped to make new group at theSheet with data {item 1 of made, item 7 of made}
			my check("a group made on a sheet that isn't showing", {count iWork items of grouped, name of active sheet of theDocument, name of selection range of here}, {2, name of firstSheet, "B2:B2"})
			delete grouped
			-- (Last first: the items are known by their place among the sheet's.)
			delete item 8 of made
			repeat with i from 6 to 2 by -1
				delete item i of made
			end repeat
			my check("deleting on a sheet that isn't showing", {count iWork items of theSheet, name of active sheet of theDocument, name of selection range of here}, {countBefore, name of firstSheet, "B2:B2"})
			delete here
			delete newLine
			delete newShape
		end using terms from
	end tell
end testGeometry

-- Format > Image (Adjust Image, Edit Mask, Instant Alpha, Define as Media Placeholder),
-- and text that doesn't fit its shape.
on testImagesAndText(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to make new sheet at end of sheets of theDocument
			delete every table of theSheet
			set theImage to make new image at theSheet with properties {file:POSIX file (my imagePath), position:{100, 100}}
			my check("no adjustments", {exposure, saturation, enhanced} of theImage, {0.0, 0.0, false})
			set exposure of theImage to 50
			set saturation of theImage to -30
			set enhanced of theImage to true
			my check("adjustments", {exposure, saturation, enhanced} of theImage, {50.0, -30.0, true})
			set {imagePosition, imageWidth} to {position of theImage, width of theImage}
			set mask frame of theImage to {20, 10, 100, 40}
			my check("masked", {mask frame of theImage, mask shape of theImage, position of theImage, width of theImage}, {{20.0, 10.0, 100.0, 40.0}, plain rectangle, {(item 1 of imagePosition) + 20, (item 2 of imagePosition) + 10}, 100})
			set mask shape of theImage to oval
			my check("mask shape", {mask shape of theImage, mask frame of theImage}, {oval, {20.0, 10.0, 100.0, 40.0}})
			set mask frame of theImage to missing value
			my check("unmasked", {mask frame of theImage, position of theImage, width of theImage}, {missing value, imagePosition, imageWidth})
			my check("no instant alpha", instant alpha of theImage, false)
			try
				set instant alpha of theImage to true
				error "Drawables test failed: instant alpha applied" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			set instant alpha of theImage to false
			set placeholder of theImage to true
			my check("media placeholder", placeholder of theImage, true)
			set placeholder of theImage to false
			my check("not a media placeholder", placeholder of theImage, false)
			-- A text box grows with its text, in Numbers; a shape doesn't.
			set theText to make new text item at theSheet with properties {object text:"One" & linefeed & "Two" & linefeed & "Three" & linefeed & "Four", position:{350, 100}, width:150, height:40}
			my check("a text box grows to fit", {text overflows of theText, (height of theText) > 40}, {false, true})
			set theShape to make new shape at theSheet with properties {position:{350, 300}, width:60, height:30, object text:"Words that go on and on and on and on and on and on and on"}
			my check("a shape's text overflows", text overflows of theShape, true)
			set height of theShape to 400
			my check("a shape's text fits", text overflows of theShape, false)
			delete theSheet
		end using terms from
	end tell
end testImagesAndText

-- Connection lines, combined shapes, the styles of items, and comments on items.
on testLinesAndStyles(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to make new sheet at end of sheets of theDocument
			delete every table of theSheet
			set S1 to make new shape at theSheet with properties {position:{100, 300}, width:100, height:100}
			set S2 to make new shape at theSheet with properties {position:{350, 500}, width:100, height:100}
			set C to make new line at theSheet with properties {connected from:S1, connected to:S2}
			my check("connection line", {connection kind of C, start point of C, end point of C, (connected from of C) = S1, (connected to of C) = S2}, {straight connection, {200, 390}, {350, 510}, true, true})
			set connection kind of C to corner connection
			my check("corner connection", connection kind of C, corner connection)
			set theStart to start point of C
			set connected from of C to missing value
			my check("let go of", {connected from of C, start point of C}, {missing value, theStart})
			set plainLine to make new line at theSheet with properties {start point:{50, 700}, end point:{300, 720}}
			try
				set connected from of plainLine to S1
				error "Drawables test failed: a line not made to connect connected" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			set rearShape to make new shape at theSheet with properties {position:{500, 100}, width:100, height:100}
			set frontShape to make new shape at theSheet with properties {position:{550, 150}, width:100, height:100}
			set countBefore to count shapes of theSheet
			set theShape to unite shapes {rearShape, frontShape}
			my check("united shapes", {(count shapes of theSheet) - countBefore, position of theShape, width of theShape, shape type of theShape}, {-1, {500, 100}, 150, custom})
			set theShape to intersect shapes {theShape, make new shape at theSheet with properties {position:{500, 100}, width:50, height:50}}
			my check("intersected shapes", {position of theShape, width of theShape, shape type of theShape}, {{500, 100}, 50, plain rectangle})
			set theStar to make new shape at theSheet with properties {position:{700, 300}, width:100, height:100, shape type:star}
			set shape type of theStar to custom
			my check("made editable", {shape type of theStar, position of theStar}, {custom, {700, 300}})
			-- Item styles: the Style tab.
			my check("first style", item style of S1, 1)
			set item style of S2 to 3
			my check("style chosen", item style of S2, 3)
			set opacity of S1 to 50
			set n to create item style S1
			my check("style created", {n, item style of S1}, {7, 7})
			delete item style S1
			my check("style deleted", {item style of S1, opacity of S1}, {1, 50})
			set theText to make new text item at theSheet with properties {position:{300, 100}, width:120, height:60, object text:"Default"}
			set opacity of theText to 70
			define default text box theText
			set newText to make new text item at theSheet with properties {position:{300, 200}, width:120, height:60}
			my check("default text box", opacity of newText, 70)
			-- One comment for an item, as the Comment button makes; none for a table.
			set theComment to make new comment at S2 with properties {text:"Look here"}
			my check("comment on an item", {text of theComment, count comments of S2, text of comment 1 of S2}, {"Look here", 1, "Look here"})
			try
				make new comment at S2 with properties {text:"Again"}
				error "Drawables test failed: a second comment on an item" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			set theTable to make new table at theSheet with properties {row count:2, column count:2, position:{600, 600}}
			-- The refusal says where a table's comments are: on its cells.
			try
				make new comment at theTable with properties {text:"Table"}
				error "Drawables test failed: a comment on a table" number 9999
			on error message number n
				if n is 9999 then error message
				my check("a table's comments are on its cells", message contains "cells", true)
			end try
			try
				make new comment at cell "B2" of theTable with properties {text:"Cell"}
				error "Drawables test failed: a comment made at a cell" number 9999
			on error message number n
				if n is 9999 then error message
				my check("a cell's comment is set", message contains "comment of the cell", true)
			end try
			my check("no comment made", comment of cell "B2" of theTable, missing value)
			delete comment 1 of S2
			my check("comment deleted", count comments of S2, 0)
			delete theSheet
		end using terms from
	end tell
end testLinesAndStyles

-- Paragraph borders, character shadow, tabs, lists, misspelled words and placeholder text,
-- in the text of a text box and of a cell.
on testTextOfItemsAndCells(theDocument)
	tell application "Numbers"
		using terms from script "Numbers Scripting"
			set theSheet to make new sheet at end of sheets of theDocument
			set theTable to table 1 of theSheet
			set theText to make new text item at theSheet with properties {position:{400, 300}, width:200, height:40, object text:"Thsi is a tset"}
			set value of cell "B2" of theTable to "Thsi is a tset"
			repeat with holder in {theText, cell "B2" of theTable}
				set holder to contents of holder
				tell object text of holder
					set paragraph border type to solid
					set paragraph border position to box around
					set paragraph border width to 2
					set shadow to true
					set shadow angle to 45
					set default tab spacing to 50
					set decimal tab character to ","
					my check("text formatting of " & (class of holder as text), {paragraph border type, paragraph border position, paragraph border width, shadow, shadow angle, default tab spacing, decimal tab character}, {solid, box around, 2.0, true, 45.0, 50.0, ","})
					my check("misspelled words of " & (class of holder as text), {count misspelled words, (get misspelled words) as list}, {2, {"Thsi", "tset"}})
					set misspelled word 1 to "This"
					my check("misspelled word replaced in " & (class of holder as text), {(get it) as text, count misspelled words}, {"This is a tset", 1})
				end tell
				set list style of object text of holder to list style "Numbered" of theDocument
				set list number start of object text of holder to 3
				my check("list of " & (class of holder as text), {name of list style of object text of holder, list number start of object text of holder}, {"Numbered", 3})
			end repeat
			my check("the cell keeps its value", value of cell "B2" of theTable, "This is a tset")
			-- Define as Text Placeholder: for shapes and text boxes, not cells, as in the window.
			set placeholder of words 3 thru 4 of object text of theText to true
			my check("placeholder text", {placeholder of object text of theText, count placeholder texts of object text of theText, (placeholder text 1 of object text of theText) as text}, {false, 1, "a tset"})
			set placeholder of object text of theText to true
			my check("all placeholder text", placeholder of object text of theText, true)
			set placeholder of object text of theText to false
			my check("no placeholder text", count placeholder texts of object text of theText, 0)
			set placeholder of words 1 thru 2 of object text of theText to true
			delete placeholder text 1 of object text of theText
			my check("placeholder text deleted", (object text of theText) as text, " a tset")
			try
				set placeholder of object text of cell "B2" of theTable to true
				error "Drawables test failed: placeholder text in a cell" number 9999
			on error message number n
				if n is 9999 then error message
			end try
			delete theSheet
		end using terms from
	end tell
end testTextOfItemsAndCells
