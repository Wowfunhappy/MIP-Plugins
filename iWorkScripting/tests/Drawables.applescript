-- Exercises the terminology of Drawables.sdef in Keynote: fill, stroke,
-- shadow, shape types, line ends, text layout, stacking order, groups,
-- duplicate, images; adjustments, masks and Instant Alpha, media
-- placeholders, text overflow and Shrink Text to Fit, connection lines, shape
-- operations, item styles, the default text box and comments on items. Makes
-- its own document and closes it without saving.
-- Returns "OK", or raises an error that names the check that failed.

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
	tell application "Keynote"
		using terms from script "Keynote Scripting"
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
	tell application "Keynote"
		set theDocument to make new document
		try
			my testItems(theDocument)
			my testMoreItems(theDocument)
			my testQuiet(theDocument, imagePath)
		on error message number errorNumber
			close theDocument saving no
			error message number errorNumber
		end try
		close theDocument saving no
	end tell
	return "OK"
end run

-- Making, resizing, turning, moving and locking items, on the slide shown, another or a master slide, leaves the
-- current slide and the selection where they were.
on testQuiet(theDocument, imagePath)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to make new slide at end of slides of theDocument
			set other to make new slide at end of slides of theDocument
			set current slide of theDocument to theSlide
			set theSelection to selection of theDocument
			repeat with theContainer in {theSlide, other, base slide of other}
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
				my check("selection kept: making", {selection of theDocument, current slide of theDocument}, {theSelection, theSlide})
				set theShape to last shape of theContainer
				set width of theShape to 120
				set height of theShape to 80
				set rotation of theShape to 30
				set position of theShape to {110, 310}
				set locked of theShape to true
				set locked of theShape to false
				set properties of theShape to {width:100, height:70, rotation:0, position:{100, 300}}
				duplicate theShape
				my check("selection kept: changes", {selection of theDocument, current slide of theDocument}, {theSelection, theSlide})
				my check("changed", {width, height, rotation, position} of theShape, {100, 70, 0, {100, 300}})
			end repeat

			-- Deleting items, on the slide shown or another, leaves the current slide and the selection as they were;
			-- a deleted item that was selected is just no longer selected.
			tell theSlide
				set kept to make new shape with properties {position:{500, 100}}
				set gone to make new shape with properties {position:{600, 100}}
			end tell
			set selection of theDocument to {kept, gone}
			delete last shape of other
			delete every line of base slide of other
			my check("selection kept: deleting elsewhere", {selection of theDocument, current slide of theDocument}, {{kept, gone}, theSlide})
			delete gone
			my check("selection kept: deleting", {selection of theDocument, current slide of theDocument}, {{kept}, theSlide})
			delete kept
			my check("selection kept: deleting what is selected", current slide of theDocument, theSlide)
		end using terms from
	end tell
end testQuiet

on testItems(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to slide 1 of theDocument
			set theShape to make new shape at theSlide with properties {position:{100, 100}, width:200, height:100, shape type:rounded rectangle, fill color:{0, 65535, 0}, stroke type:short dash, stroke width:2}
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
			set theTextItem to make new text item at theSlide with properties {object text:"Filled"}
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
			set theText to make new text item at theSlide with properties {object text:"Hello", vertical alignment:bottom}
			my check("make text item", class of theText, text item)
			my check("make with vertical alignment", vertical alignment of theText, bottom)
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
			set theLine to make new line at theSlide with properties {start point:{50, 400}, end point:{300, 450}, head endpoint type:filled arrow, stroke width:4, stroke color:{65535, 0, 0}}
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
			set theImage to make new image at theSlide with properties {file:POSIX file (my imagePath), position:{500, 300}, width:200}
			my check("make image", class of theImage, image)
			set naturalSize to natural size of theImage
			if (count of naturalSize) is not 2 or item 1 of naturalSize ≤ 0 or item 2 of naturalSize ≤ 0 then error "Drawables test failed: natural size"
			my check("image file name", file name of theImage, "Drawables Test.jpg")
			-- an image is made from its file name as from its file
			set otherImage to make new image at theSlide with properties {file name:POSIX file (my imagePath), position:{600, 300}}
			my check("make image from a file name", {class of otherImage, file name of otherImage, position of otherImage}, {image, "Drawables Test.jpg", {600, 300}})
			delete otherImage
			repeat with theProperties in {{file:POSIX file "/nonexistent/picture.jpg"}, {file name:POSIX file "/nonexistent/picture.jpg"}}
				try
					make new image at theSlide with properties (contents of theProperties)
					error "Drawables test failed: image made from a file that isn't there"
				on error message number errorNumber
					if errorNumber is not -43 then error message number errorNumber
				end try
			end repeat
			my check("one image", count of images of theSlide, 1)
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
			set theTable to make new table at theSlide
			set theChart to make new chart at theSlide
			repeat with anItem in iWork items of theSlide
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
			-- The properties of one item, given to another: those that can't be set (class, parent, the file of
			-- an image) and those that are missing value for both are passed over, a style goes first.
			set theCopy to make new shape at theSlide
			set properties of theCopy to properties of theShape
			my check("properties of another item", {shape type, width, height, position, opacity, object text, background fill type} of theCopy, {shape type, width, height, position, opacity, object text, background fill type} of theShape)
			delete theCopy
			set theCopy to make new shape at theSlide
			set properties of theCopy to (get properties of theShape)
			my check("properties of another item, as a record", {shape type, width, height, position, opacity, object text, background fill type} of theCopy, {shape type, width, height, position, opacity, object text, background fill type} of theShape)
			delete theCopy
			set theProperties to properties of theImage
			set properties of theImage to theProperties
			my check("properties of an image, given back", {file name, position, width} of theImage, {file name, position, width} of theProperties)
			set properties of theLine to properties of theLine
			my check("properties of a line, given back", stroke type of theLine, round dash)
			-- The ends of a line that isn't selected, one at a time and both at once.
			set otherLine to make new line at theSlide with properties {start point:{100, 200}, end point:{300, 400}}
			set start point of otherLine to {120, 220}
			set end point of otherLine to {320, 260}
			my check("ends of a line set", {start point, end point} of otherLine, {{120, 220}, {320, 260}})
			set properties of otherLine to {start point:{100, 100}, end point:{300, 100}}
			my check("ends of a line set together", {start point, end point} of otherLine, {{100, 100}, {300, 100}})
			set properties of otherLine to properties of theLine
			my check("a line made like another", {start point, end point, stroke type} of otherLine, {start point, end point, stroke type} of theLine)
			-- Items of several kinds: each is given what it has.
			set mixedText to make new text item at theSlide with properties {object text:"Before"}
			set opacity of theImage to 60
			set opacity of mixedText to 60
			set properties of every iWork item of theSlide whose opacity is 60 to {object text:"After", opacity:70}
			my check("items of several kinds", {object text of mixedText as text, opacity of mixedText, opacity of theImage}, {"After", 70, 70})
			set opacity of theImage to 100
			delete mixedText
			-- An image's properties given to a shape: those it has.
			set theCopy to make new shape at theSlide
			set properties of theCopy to properties of theImage
			my check("a shape made like an image", {width, height, opacity} of theCopy, {width, height, opacity} of theImage)
			set properties of theCopy to (get properties of theImage)
			my check("a shape made like an image, as a record", class of theCopy, shape)
			delete theCopy
			delete otherLine
			my checkAsItems(theSlide)
			delete theChart
			delete theTable
		
			-- Stacking order: the items are title, body, shape, text item, line, image.
			my check("order", class of iWork items of theSlide, {text item, text item, shape, text item, line, image})
			set moved to move shape 1 of theSlide to end of theSlide
			my check("move to end", class of iWork items of theSlide, {text item, text item, text item, line, image, shape})
			my check("move result", class of moved, shape)
			move shape 1 of theSlide to beginning of theSlide
			my check("move to beginning", class of iWork items of theSlide, {shape, text item, text item, text item, line, image})
			move shape 1 of theSlide to after line 1 of theSlide
			my check("move to after", class of iWork items of theSlide, {text item, text item, text item, line, shape, image})
			move image 1 of theSlide to before line 1 of theSlide
			my check("move to before", class of iWork items of theSlide, {text item, text item, text item, image, line, shape})
			move iWork item 6 of theSlide to before iWork item 4 of theSlide
			my check("move by index", class of iWork items of theSlide, {text item, text item, text item, shape, image, line})
		
			-- duplicate
			set theCopy to duplicate shape 1 of theSlide
			my check("duplicate", class of theCopy, shape)
			my check("duplicate count", count of shapes of theSlide, 2)
			my check("duplicate is alike", {shape type of theCopy, position of theCopy}, {callout, position of shape 1 of theSlide})
			set theCopy to duplicate shape 1 of theSlide with properties {position:{600, 50}, shape type:oval}
			my check("duplicate with properties", {shape type of theCopy, position of theCopy}, {oval, {600, 50}})
			delete shape 3 of theSlide
			delete shape 2 of theSlide
			my check("delete", count of shapes of theSlide, 1)
		
			-- Groups
			set theGroup to make new group at theSlide with data {shape 1 of theSlide, image 1 of theSlide}
			my check("make group", class of theGroup, group)
			my check("group items", class of iWork items of theGroup, {shape, image})
			my check("items of a group reached as an item", class of iWork items of iWork item 4 of theSlide, {shape, image})
			my check("item of a group reached as an item", iWork item 2 of iWork item 4 of theSlide, image 1 of theGroup)
			my check("other items have none", count of iWork items of iWork item 5 of theSlide, 0)
			my check("the group is where its frontmost item was", class of iWork items of theSlide, {text item, text item, text item, group, line})
			set theProperties to properties of theGroup
			my check("properties of group", class of theProperties, group)
			set fill color of shape 1 of theGroup to {0, 65535, 65535}
			my checkColor("fill color in a group", fill color of shape 1 of theGroup, {0, 65535, 65535})
			set stroke width of image 1 of theGroup to 2
			my checkNear("stroke width in a group", stroke width of image 1 of theGroup, 2)
			move image 1 of theGroup to beginning of theGroup
			my check("move in a group", class of iWork items of theGroup, {image, shape})
			try
				move image 1 of theGroup to end of theSlide
				error "Drawables test failed: moving one item out of a group accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				make new group at theSlide with data {line 1 of theSlide}
				error "Drawables test failed: group of one item accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			my check("group constrain proportions", constrain proportions of theGroup, true)
			move every iWork item of theGroup to beginning of theSlide
			my check("ungroup", class of iWork items of theSlide, {image, shape, text item, text item, text item, line})
			my check("no groups", count of groups of theSlide, 0)
		
			-- Locked items refuse changes.
			set theShape to shape 1 of theSlide
			set object text of theShape to "Locked"
			set textSize to size of object text of theShape
			set locked of theShape to true
			try
				set fill color of theShape to {0, 0, 0}
				error "Drawables test failed: fill color of a locked item set"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				move theShape to end of theSlide
				error "Drawables test failed: locked item moved"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				make new group at theSlide with data {theShape, line 1 of theSlide}
				error "Drawables test failed: locked item grouped"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				delete theShape
				error "Drawables test failed: locked item deleted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				set size of object text of theShape to textSize + 10
				error "Drawables test failed: text of a locked item formatted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				delete word 1 of object text of theShape
				error "Drawables test failed: text of a locked item deleted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				make new word at end of object text of theShape with data " more"
				error "Drawables test failed: text made in a locked item"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			my check("text of locked item unchanged", {object text of theShape, size of object text of theShape}, {"Locked", textSize})
			my checkColor("locked item unchanged", fill color of theShape, {0, 65535, 65535})
			set locked of theShape to false
		
			-- The title of the slide, and the title placeholder of its master.
			set theTitle to default title item of theSlide
			set fill color of theTitle to {65535, 65535, 0}
			my checkColor("title fill color", fill color of theTitle, {65535, 65535, 0})
			set vertical alignment of theTitle to top
			my check("title vertical alignment", vertical alignment of theTitle, top)
			set stroke type of theTitle to solid
			my check("title stroke", stroke type of theTitle, solid)
			set theMaster to base slide of theSlide
			set masterTitle to default title item of theMaster
			set shadow of masterTitle to true
			my check("master title shadow", shadow of masterTitle, true)
			set shadow of masterTitle to false
			set fill color of masterTitle to {0, 0, 65535}
			my checkColor("master title fill color", fill color of masterTitle, {0, 0, 65535})
			set fill color of masterTitle to missing value
			my check("master title no fill", fill color of masterTitle, missing value)
		end using terms from
	end tell
end testItems

-- The adjustments, mask and Instant Alpha of a picture, text that doesn't
-- fit, connection lines, combined shapes, the styles of the Style tab, the
-- default text box and the comment of an item.
on testMoreItems(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to make new slide at end of slides of theDocument with properties {base slide:master slide "Blank" of theDocument}
			set selection of theDocument to theSlide

			-- Adjust Image
			set theImage to make new image at theSlide with properties {file:POSIX file imagePath, position:{100, 100}}
			my check("adjustments of a new image", {exposure, saturation, contrast, highlights, shadows, sharpness, noise reduction, temperature, tint, black level, white level, enhanced} of theImage, {0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 100.0, false})
			set exposure of theImage to 50
			set white level of theImage to 90
			set enhanced of theImage to true
			my check("adjust image", {exposure, white level, enhanced} of theImage, {50.0, 90.0, true})
			set properties of theImage to {exposure:0, white level:100, enhanced:false}
			my check("adjustments set back", {exposure, white level, enhanced} of theImage, {0.0, 100.0, false})

			-- Mask
			set {imageWidth, imageHeight} to {width, height} of theImage
			my check("no mask", mask frame of theImage, missing value)
			set mask frame of theImage to {20, 10, 100, 40}
			my check("mask", {mask frame, position, width, height} of theImage, {{20.0, 10.0, 100.0, 40.0}, {120, 110}, 100, 40})
			set mask shape of theImage to oval
			my check("mask shape", mask shape of theImage, oval)
			-- The corners of a rounded rectangle mask, as the handle at its corner sets them while the mask is edited.
			my check("no corner radius for an oval", mask corner radius of theImage, missing value)
			try
				set mask corner radius of theImage to 5
				error "Drawables test failed: corner radius of an oval mask" number 9999
			on error message number errorNumber
				if errorNumber is 9999 then error message
			end try
			set mask shape of theImage to rounded rectangle
			my check("corner radius of a rounded mask", class of (get mask corner radius of theImage), real)
			set mask corner radius of theImage to 12
			my check("corner radius", {mask corner radius, mask shape, mask frame} of theImage, {12.0, rounded rectangle, {20.0, 10.0, 100.0, 40.0}})
			try
				set mask corner radius of theImage to 500
				error "Drawables test failed: corner radius past the middle of the mask" number 9999
			on error message number errorNumber
				if errorNumber is 9999 then error message
				my check("corner radius past the middle refused", message contains "between 0 and", true)
			end try
			set mask frame of theImage to missing value
			my check("unmask", {mask frame, position, width, height} of theImage, {missing value, {100, 100}, imageWidth, imageHeight})

			-- Instant Alpha is read, and taken away; it is applied by hand.
			my check("no Instant Alpha", instant alpha of theImage, false)
			set instant alpha of theImage to false
			try
				set instant alpha of theImage to true
				error "Drawables test failed: Instant Alpha applied by a script"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try

			-- A media placeholder on a slide
			my check("not a placeholder", {placeholder, placeholder tag} of theImage, {false, missing value})
			set placeholder of theImage to true
			my check("media placeholder", placeholder of theImage, true)
			set placeholder of theImage to false
			my check("media placeholder undone", placeholder of theImage, false)
			delete theImage

			-- Text that doesn't fit
			set theShape to make new shape at theSlide with properties {position:{350, 400}, width:150, height:40, object text:"One" & return & "Two" & return & "Three" & return & "Four" & return & "Five"}
			my check("text overflows", text overflows of theShape, true)
			set object text of theShape to "One"
			my check("text fits", text overflows of theShape, false)
			delete theShape

			-- Connection lines
			set shape1 to make new shape at theSlide with properties {position:{100, 300}, width:100, height:100}
			set shape2 to make new shape at theSlide with properties {position:{350, 500}, width:100, height:100}
			set theLine to make new line at theSlide with properties {connected from:shape1, connected to:shape2}
			my check("connection line", {connected from, connected to, connection kind, start offset, end offset} of theLine, {shape1, shape2, straight connection, 0.0, 0.0})
			set connection kind of theLine to corner connection
			set end offset of theLine to 20
			my check("connection kind and offset", {connection kind, end offset} of theLine, {corner connection, 20.0})
			set position of shape2 to {600, 500}
			my check("connection line follows", item 1 of (get end point of theLine) > 500, true)
			set connected from of theLine to missing value
			my check("let go of an item", {connected from, connected to} of theLine, {missing value, shape2})
			delete theLine

			-- Shape operations
			set position of shape2 to {150, 320}
			set theUnion to unite shapes {shape1, shape2}
			my check("unite shapes", {count of shapes of theSlide, position of theUnion, width of theUnion, height of theUnion, shape type of theUnion}, {1, {100, 300}, 150, 120, custom})
			delete theUnion
			set shape3 to make new shape at theSlide with properties {position:{700, 100}, width:100, height:100, shape type:star}
			set shape type of shape3 to custom
			my check("make editable", shape type of shape3, custom)

			-- Styles of the Style tab
			my check("first style", item style of shape3, 1)
			set item style of shape3 to 3
			my check("apply style", item style of shape3, 3)
			set opacity of shape3 to 50
			set newStyle to create item style shape3
			my check("create style", {newStyle, item style of shape3}, {7, 7})
			set opacity of shape3 to 40
			my check("redefine style", redefine item style shape3, 7)
			delete item style shape3
			my check("delete style", item style of shape3, 1)

			-- The default text box
			set theText to make new text item at theSlide with properties {position:{300, 600}, width:120, height:60, object text:"Default"}
			set opacity of theText to 70
			define default text box theText
			set newText to make new text item at theSlide with properties {position:{500, 600}, width:120, height:60}
			my check("default text box", opacity of newText, 70)
			set opacity of newText to 100
			define default text box newText

			-- The comment of an item
			make new comment at shape3 with properties {text:"On the star"}
			my check("comment of an item", text of every comment of shape3, {"On the star"})

			-- Pages' text fit and wrap alpha aren't Keynote's.
			try
				get «class IWtF» of shape3
				error "Drawables test failed: text fit in Keynote"
			on error message number errorNumber
				if errorNumber is not -1728 then error message number errorNumber
			end try
			try
				get «class IWwA» of shape3
				error "Drawables test failed: wrap alpha in Keynote"
			on error message number errorNumber
				if errorNumber is not -1728 then error message number errorNumber
			end try

			-- Shrink Text to Fit, on for the title and body of a slide, and how small it shows the text.
			set box to make new shape at theSlide with properties {position:{100, 100}, width:120, height:40, object text:"Words that go on and on and on and on and on and on and on"}
			my check("text not shrunk", {shrinking text to fit, text scale} of box, {false, 100.0})
			set shrinking text to fit of box to true
			my check("text shrunk to fit", {shrinking text to fit of box, text scale of box < 100}, {true, true})
			set shrinking text to fit of box to false
			my check("text no longer shrunk", {shrinking text to fit, text scale} of box, {false, 100.0})
			set titleSlide to make new slide at end of slides of theDocument with properties {base slide:master slide "Title & Bullets" of theDocument}
			my check("a title shrinks its text", {shrinking text to fit, text scale} of default title item of titleSlide, {true, 100.0})
			delete titleSlide
			delete theSlide
		end using terms from
	end tell
end testMoreItems
