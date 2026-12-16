-- Exercises the terminology of Drawables.sdef in Pages: fill, stroke,
-- shadow, shape types, line ends, text layout, stacking order, groups,
-- duplicate, images, on the pages of a document with body text and of one
-- without. Makes its own documents and closes them without saving.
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

-- Points read back within a point of what was set: a chart in the text isn't at a whole point.
on checkPoint(what, actual, expected)
	repeat with i from 1 to 2
		set difference to (item i of actual) - (item i of expected)
		if difference < -1 or difference > 1 then error "Drawables test failed: " & what
	end repeat
end checkPoint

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
	tell application "Pages"
		set theDocument to make new document
		try
			my testItems(theDocument)
		on error message number errorNumber
			close theDocument saving no
			error message number errorNumber
		end try
		close theDocument saving no
	end tell
	my testLaterPages(true)
	my testLaterPages(false)
	my testMakingFails()
	return "OK"
end run

-- Every kind of item made on the first and on the third page, of a document
-- with body text and of one without: each is where it was put, read through
-- its page or through the document, also after the document has been saved,
-- closed and opened again, when no page but the first has been shown.
on testLaterPages(hasBody)
	set f to POSIX path of (path to temporary items) & "Drawables Test Pages.pages"
	do shell script "rm -rf " & quoted form of f
	set theFile to POSIX file f
	set theImage to POSIX file imagePath
	tell application "Pages"
		using terms from script "Pages Scripting"
			set D to make new document
			try
				if hasBody then
					set t to ""
					repeat with i from 1 to 120
						set t to t & "Paragraph " & i & " of the text, long enough to fill some of the line." & linefeed
					end repeat
					set body text of D to t
				else
					set document body of D to false
					make new page at end of pages of D
					make new page at end of pages of D
				end if
				my check("three pages", (count of pages of D) ≥ 3, true)
				repeat with n in {1, 3}
					tell page n of D
						make new shape with properties {position:{100, 100}, width:60, height:40}
						make new text item with properties {position:{200, 100}, width:120, height:50, object text:"Hi"}
						make new line with properties {start point:{50, 250}, end point:{150, 250}}
						make new image with properties {file:theImage, position:{330, 100}, width:80}
						make new table with properties {position:{72, 300}, row count:2, column count:2}
						make new chart with properties {position:{72, 400}, width:300, height:200}
						set s1 to make new shape with properties {position:{400, 400}, width:60, height:40}
						set s2 to make new shape with properties {position:{480, 420}, width:60, height:40}
						make new group with data {s1, s2}
					end tell
					my checkPage("made on page " & n, page n of D)
				end repeat
				my check("items of the document", {count of shapes of D, count of tables of D, count of charts of D, count of groups of D}, {2, 2, 2, 2})
				my check("the table of the third page, by the document", {position of table 2 of D, width of table 2 of D}, {{72, 300}, width of table 1 of page 3 of D})

				-- Geometry set on a page that the window isn't showing.
				tell page 3 of D
					set position of table 1 to {80, 310}
					set position of chart 1 to {80, 420}
					set position of shape 1 to {120, 130}
					set rotation of shape 1 to 90
					my check("moved on the third page", {position of table 1, position of chart 1, rotation of shape 1, width of shape 1, height of shape 1}, {{80, 310}, {80, 420}, 90, 60, 40})
					set rotation of shape 1 to 0
					set position of shape 1 to {100, 100}
					set position of table 1 to {72, 300}
					set position of chart 1 to {72, 400}
					-- The legend is on the page, as the chart is, and sits in it.
					set legendSpot to legend position of chart 1
					my check("legend of a chart on the third page", {(item 1 of legendSpot) ≥ 72, (item 1 of legendSpot) < 372, (item 2 of legendSpot) ≥ 400, (item 2 of legendSpot) < 600}, {true, true, true, true})
					set legend position of chart 1 to {(item 1 of legendSpot) + 20, item 2 of legendSpot}
					my check("legend moved on the third page", {legend position of chart 1, position of chart 1}, {{(item 1 of legendSpot) + 20, item 2 of legendSpot}, {72, 400}})
					set legend position of chart 1 to legendSpot
				end tell
				set legendOffset to {(item 1 of legendSpot) - 72, (item 2 of legendSpot) - 400}

				save D in theFile
				close document 1 saving no
				set D to open theFile
				-- From the last page to the first, before anything has been shown.
				my checkPage("read on page 3 after opening", page 3 of D)
				my checkPage("read on page 1 after opening", page 1 of D)
				if hasBody then
					-- In the text, an item is measured where the text has put it.
					set placement of chart 1 of page 3 of D to inline
					set c to last chart of D
					my check("chart made inline", {placement of c, width of c, height of c, class of (get character offset of c)}, {inline, 300, 200, integer})
					set spot to position of c
					my check("position of an inline chart", {(item 1 of spot) ≥ 72, (item 2 of spot) ≥ 72}, {true, true})
					-- Its legend is on the page too, where it is in a chart fixed on the page.
					my checkPoint("legend of an inline chart", legend position of c, {(item 1 of spot) + (item 1 of legendOffset), (item 2 of spot) + (item 2 of legendOffset)})
					set width of c to 360
					set height of c to 240
					my check("inline chart resized", {width of c, height of c}, {360, 240})
					set spot to position of c
					set legend position of c to {(item 1 of spot) + 20, (item 2 of spot) + 246}
					-- (A chart that grows may go on to the next page, and takes its legend with it.)
					set newSpot to position of c
					my checkPoint("legend of an inline chart set", legend position of c, {(item 1 of newSpot) + 20, (item 2 of newSpot) + 246})
					my check("the chart is around its legend", {height of c > 240, height of c < 280}, {true, true})
				end if
			on error message number errorNumber
				close document 1 saving no
				do shell script "rm -rf " & quoted form of f
				error message number errorNumber
			end try
			close document 1 saving no
		end using terms from
	end tell
	do shell script "rm -rf " & quoted form of f
end testLaterPages

on checkPage(what, thePage)
	tell application "Pages"
		using terms from script "Pages Scripting"
			tell thePage
				my check(what & ": count", {count of shapes, count of text items, count of lines, count of images, count of tables, count of charts, count of groups}, {1, 1, 1, 1, 1, 1, 1})
				my check(what & ": shape", {position of shape 1, width of shape 1, height of shape 1, rotation of shape 1}, {{100, 100}, 60, 40, 0})
				my check(what & ": text item", {position of text item 1, width of text item 1}, {{200, 100}, 120})
				my check(what & ": line", {start point of line 1, end point of line 1, position of line 1, width of line 1}, {{50, 250}, {150, 250}, {50, 250}, 100})
				my check(what & ": image", {position of image 1, width of image 1}, {{330, 100}, 80})
				my check(what & ": table", {position of table 1, (width of table 1) > 100, (height of table 1) > 20}, {{72, 300}, true, true})
				my check(what & ": chart", {position of chart 1, width of chart 1, height of chart 1}, {{72, 400}, 300, 200})
				my check(what & ": group", {position of group 1, width of group 1, height of group 1, position of shape 1 of group 1, position of shape 2 of group 1}, {{400, 400}, 140, 60, {400, 400}, {480, 420}})
			end tell
		end using terms from
	end tell
end checkPage

-- A "make" that can't make its item says so, and an image's file can be replaced.
on testMakingFails()
	set theImage to POSIX file imagePath
	set otherPath to POSIX path of (path to temporary items) & "Drawables Test 2.jpg"
	do shell script "sips -s format jpeg -Z 300 '/Library/Desktop Pictures/Beach.jpg' --out " & quoted form of otherPath
	set otherImage to POSIX file otherPath
	set noImage to POSIX file "/nonexistent/Drawables Test.png"
	set notAnImage to POSIX file "/etc/hosts"
	tell application "Pages"
		using terms from script "Pages Scripting"
			set D to make new document
			try
				repeat with aFile in {noImage, notAnImage}
					try
						tell page 1 of D to make new image with properties {file:aFile}
						error "Drawables test failed: image made from " & POSIX path of aFile number 9999
					on error message number errorNumber
						if errorNumber is 9999 then error message
						my check("the error names the file", message contains POSIX path of aFile, true)
					end try
				end repeat
				try
					tell page 1 of D to make new image
					error "Drawables test failed: image made from nothing" number 9999
				on error message number errorNumber
					if errorNumber is 9999 then error message
				end try
				my check("no image made", count of images of D, 0)

				tell page 1 of D to set theImage1 to make new image with properties {file:theImage, position:{100, 100}, width:200}
				set h to height of theImage1
				my check("file name of a new image", file name of theImage1, "Drawables Test.jpg")
				set file name of theImage1 to otherImage
				my check("image replaced", {file name of theImage1, position of theImage1, width of theImage1, height of theImage1, count of images of D}, {"Drawables Test 2.jpg", {100, 100}, 200, h, 1})
				try
					set file name of theImage1 to noImage
					error "Drawables test failed: image replaced by a file that isn't there" number 9999
				on error message number errorNumber
					if errorNumber is 9999 then error message
				end try
				my check("image kept", file name of theImage1, "Drawables Test 2.jpg")
			on error message number errorNumber
				close D saving no
				error message number errorNumber
			end try
			close D saving no
		end using terms from
	end tell
	do shell script "rm -f " & quoted form of otherPath
end testMakingFails

on testItems(theDocument)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set thePage to page 1 of theDocument
			set theShape to make new shape at thePage with properties {position:{100, 100}, width:200, height:100, shape type:rounded rectangle, fill color:{0, 65535, 0}, stroke type:short dash, stroke width:2}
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
			set theText to make new text item at thePage with properties {object text:"Hello", vertical alignment:bottom}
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
			set theLine to make new line at thePage with properties {start point:{50, 400}, end point:{300, 450}, head endpoint type:filled arrow, stroke width:4, stroke color:{65535, 0, 0}}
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
			set theImage to make new image at thePage with properties {file:POSIX file (my imagePath), position:{500, 300}, width:200}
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
			set theTable to make new table at thePage
			set theChart to make new chart at thePage
			repeat with anItem in iWork items of thePage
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
			
			-- Position, size and rotation set together, and with other properties.
			set theProps to {position of theShape, width of theShape, height of theShape, opacity of theShape}
			set properties of theShape to {width:80, height:90}
			my check("set properties: size", {width of theShape, height of theShape}, {80, 90})
			set properties of theShape to {position:{200, 210}, width:60, opacity:50}
			my check("set properties: position, size and others", {position of theShape, width of theShape, height of theShape, opacity of theShape}, {{200, 210}, 60, 90, 50})
			set properties of theShape to {position:item 1 of theProps, width:item 2 of theProps, height:item 3 of theProps, opacity:item 4 of theProps}
			my check("set properties back", {position of theShape, width of theShape, height of theShape, opacity of theShape}, theProps)
		
			-- Stacking order: the items are shape, text item, line, image.
			my check("order", class of iWork items of thePage, {shape, text item, line, image})
			set moved to move shape 1 of thePage to end of thePage
			my check("move to end", class of iWork items of thePage, {text item, line, image, shape})
			my check("move result", class of moved, shape)
			move shape 1 of thePage to beginning of thePage
			my check("move to beginning", class of iWork items of thePage, {shape, text item, line, image})
			move shape 1 of thePage to after line 1 of thePage
			my check("move to after", class of iWork items of thePage, {text item, line, shape, image})
			move image 1 of thePage to before line 1 of thePage
			my check("move to before", class of iWork items of thePage, {text item, image, line, shape})
			move iWork item 4 of thePage to before iWork item 2 of thePage
			my check("move by index", class of iWork items of thePage, {text item, shape, image, line})
		
			-- duplicate
			set theCopy to duplicate shape 1 of thePage
			my check("duplicate", class of theCopy, shape)
			my check("duplicate count", count of shapes of thePage, 2)
			my check("duplicate is alike", {shape type of theCopy, position of theCopy}, {callout, position of shape 1 of thePage})
			set theCopy to duplicate shape 1 of thePage with properties {position:{600, 50}, shape type:oval}
			my check("duplicate with properties", {shape type of theCopy, position of theCopy}, {oval, {600, 50}})
			delete shape 3 of thePage
			delete shape 2 of thePage
			my check("delete", count of shapes of thePage, 1)
		
			-- Groups
			set theGroup to make new group at thePage with data {shape 1 of thePage, image 1 of thePage}
			my check("make group", class of theGroup, group)
			my check("group items", class of iWork items of theGroup, {shape, image})
			my check("the group is where its frontmost item was", class of iWork items of thePage, {text item, group, line})
			set theProperties to properties of theGroup
			my check("properties of group", class of theProperties, group)
			set fill color of shape 1 of theGroup to {0, 65535, 65535}
			my checkColor("fill color in a group", fill color of shape 1 of theGroup, {0, 65535, 65535})
			set stroke width of image 1 of theGroup to 2
			my checkNear("stroke width in a group", stroke width of image 1 of theGroup, 2)
			move image 1 of theGroup to beginning of theGroup
			my check("move in a group", class of iWork items of theGroup, {image, shape})
			try
				move image 1 of theGroup to end of thePage
				error "Drawables test failed: moving one item out of a group accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				make new group at thePage with data {line 1 of thePage}
				error "Drawables test failed: group of one item accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			my check("group constrain proportions", constrain proportions of theGroup, true)
			move every iWork item of theGroup to beginning of thePage
			my check("ungroup", class of iWork items of thePage, {image, shape, text item, line})
			my check("no groups", count of groups of thePage, 0)
		
			-- Locked items refuse changes.
			set theShape to shape 1 of thePage
			set locked of theShape to true
			try
				set fill color of theShape to {0, 0, 0}
				error "Drawables test failed: fill color of a locked item set"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				move theShape to end of thePage
				error "Drawables test failed: locked item moved"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			try
				make new group at thePage with data {theShape, line 1 of thePage}
				error "Drawables test failed: locked item grouped"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			my checkColor("locked item unchanged", fill color of theShape, {0, 65535, 65535})
			set locked of theShape to false
		
			
			-- What is particular to Pages: the items of a page are items of the document too, some
			-- are anchored in the text, and a document can have pages of its own.
			set body text of theDocument to "Some text" & linefeed & "More text"
			set theShape to shape 1 of theDocument
			my check("items of the document", {count of iWork items of theDocument, class of iWork items of theDocument}, {count of iWork items of thePage, class of iWork items of thePage})
			set fill color of shape 1 of theDocument to {1000, 2000, 3000}
			my checkColor("fill color by way of the document", fill color of shape 1 of thePage, {1000, 2000, 3000})
			set theCopy to duplicate shape 1 of theDocument with properties {position:{400, 500}, shape type:oval}
			my check("duplicate an item of the document", {class of theCopy, position of theCopy, shape type of theCopy, count of shapes of thePage}, {shape, {400, 500}, oval, 2})
			set placement of shape 1 of theDocument to moving
			set theCopy to duplicate shape 1 of thePage with properties {position:{40, 50}}
			my check("the copy of an anchored item floats", {position of theCopy, placement of theCopy, placement of every shape of thePage}, {{40, 50}, fixed, {moving, fixed, fixed}})
			move shape 1 of thePage to end of thePage
			my check("move an anchored item", {placement of last shape of thePage, class of last iWork item of thePage}, {moving, shape})
			move last shape of thePage to beginning of thePage
			my check("move an anchored item back", placement of every shape of thePage, {moving, fixed, fixed})
			set theGroup to make new group at thePage with data {shape 2 of thePage, shape 3 of thePage}
			my check("group on a page", {class of theGroup, count of shapes of theGroup, placement of theGroup, count of shapes of thePage}, {group, 2, fixed, 1})
			set placement of theGroup to moving
			my check("anchored group", {placement of group 1 of thePage, class of (get properties of group 1 of thePage)}, {moving, group})
			set placement of group 1 of thePage to fixed
			move every iWork item of group 1 of thePage to end of thePage
			my check("ungroup on a page", {count of groups of thePage, count of shapes of thePage}, {0, 3})
			delete every shape of thePage
			my check("shapes deleted", count of shapes of theDocument, 0)
			
			-- Without body text: items on a second page.
			delete every iWork item of thePage
			set document body of theDocument to false
			set secondPage to make new page at end of pages of theDocument
			set theShape to make new shape at secondPage with properties {position:{100, 120}, width:150, height:90, fill color:{0, 0, 65535}}
			set theLine to make new line at secondPage with properties {start point:{30, 40}, end point:{130, 140}}
			my check("items on a second page", {class of iWork items of secondPage, count of iWork items of thePage, position of theShape, start point of theLine, end point of theLine}, {{shape, line}, 0, {100, 120}, {30, 40}, {130, 140}})
			set start point of theLine to {50, 60}
			my check("line on a second page", {start point of theLine, end point of theLine}, {{50, 60}, {130, 140}})
			set theCopy to duplicate theShape
			my check("duplicate on a second page", {class of iWork items of secondPage, position of theCopy, count of iWork items of thePage}, {{shape, line, shape}, {100, 120}, 0})
			set theCopy to duplicate theShape to thePage with properties {position:{10, 20}}
			my check("duplicate to another page", {class of iWork items of thePage, position of shape 1 of thePage}, {{shape}, {10, 20}})
			move line 1 of secondPage to beginning of secondPage
			my check("move on a second page", class of iWork items of secondPage, {line, shape, shape})
			set theGroup to make new group at secondPage with data {shape 1 of secondPage, shape 2 of secondPage}
			my check("group on a second page", {class of iWork items of secondPage, count of iWork items of thePage}, {{line, group}, 1})
			move every iWork item of theGroup to end of secondPage
			my check("ungroup on a second page", class of iWork items of secondPage, {line, shape, shape})
			try
				move shape 1 of secondPage to end of thePage
				error "Drawables test failed: moving an item to another page accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
		end using terms from
	end tell
end testItems
