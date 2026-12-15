-- Exercises the terminology of Drawables.sdef in Keynote: fill, stroke,
-- shadow, shape types, line ends, text layout, stacking order, groups,
-- duplicate, images. Makes its own document and closes it without saving.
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

on run
	set imagePath to POSIX path of (path to temporary items) & "Drawables Test.jpg"
	do shell script "sips -s format jpeg -Z 400 '/Library/Desktop Pictures/Zebras.jpg' --out " & quoted form of imagePath
	tell application "Keynote"
		set theDocument to make new document
		try
			my testItems(theDocument)
		on error message number errorNumber
			close theDocument saving no
			error message number errorNumber
		end try
		close theDocument saving no
	end tell
	return "OK"
end run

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
			try
				set shape type of theShape to custom
				error "Drawables test failed: custom shape type accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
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
