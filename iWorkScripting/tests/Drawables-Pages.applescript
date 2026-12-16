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

-- Each item reached as iWork item n has the properties of its own kind (a table its name and column count, a
-- shape its text inset and columns, which a table's column count shares a code with), read and set as when it is
-- reached by that kind.
on checkAsItems(theContainer)
	tell application "Pages"
		using terms from script "Pages Scripting"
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
	repeat with part in {"quiet", "shadows", "combining", "styles", "connections", "media"}
		tell application "Pages" to set theDocument to make new document
		try
			if contents of part is "quiet" then my testQuiet(theDocument, imagePath)
			if contents of part is "shadows" then my testShadowKinds(theDocument)
			if contents of part is "combining" then my testCombining(theDocument)
			if contents of part is "styles" then my testItemStyles(theDocument)
			if contents of part is "connections" then my testConnectionLines(theDocument)
			if contents of part is "media" then my testMedia(theDocument)
		on error message number errorNumber
			tell application "Pages" to close theDocument saving no
			error message number errorNumber
		end try
		tell application "Pages" to close theDocument saving no
	end repeat
	return "OK"
end run

-- Making, resizing, turning, moving and locking items leaves the selection where it was, as the window shows it.
on testQuiet(theDocument, imagePath)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set body text of theDocument to "Hello world. This is some text." & linefeed & "Second paragraph here."
			set selection of theDocument to characters 7 thru 11 of body text of theDocument
			set theSelection to selection of theDocument
			tell page 1 of theDocument
				set s1 to make new shape with properties {position:{100, 300}, width:90, height:60}
				my check("selection kept: shape", selection of theDocument, theSelection)
				make new text item with properties {object text:"Hi", position:{300, 300}, width:150}
				my check("selection kept: text item", selection of theDocument, theSelection)
				make new image with properties {file:POSIX file imagePath, position:{60, 420}, width:100}
				my check("selection kept: image", selection of theDocument, theSelection)
				make new line with properties {start point:{10, 600}, end point:{200, 620}}
				make new line
				my check("selection kept: lines", selection of theDocument, theSelection)
				make new table with properties {row count:3, column count:3, position:{40, 650}}
				my check("selection kept: table", selection of theDocument, theSelection)
				make new chart with properties {position:{300, 450}, width:200}
				my check("selection kept: chart", selection of theDocument, theSelection)
				set s2 to make new shape with properties {position:{400, 600}}
				make new line with properties {connected from:s1, connected to:s2}
				my check("selection kept: connection line", selection of theDocument, theSelection)
				set theGroup to make new group at page 1 of theDocument with data {s1, s2}
				my check("selection kept: group", selection of theDocument, theSelection)
				move every iWork item of theGroup to page 1 of theDocument
			end tell
			set theShape to shape 1 of page 1 of theDocument
			set width of theShape to 120
			set height of theShape to 80
			set rotation of theShape to 30
			set position of theShape to {110, 310}
			set locked of theShape to true
			set locked of theShape to false
			set properties of theShape to {width:100, height:70, rotation:0, position:{100, 300}}
			duplicate theShape
			my check("selection kept: changes", selection of theDocument, theSelection)
			my check("changed", {width, height, rotation, position} of theShape, {100, 70, 0, {100, 300}})
			-- Deleting items leaves the selection as it was, of text or of items; a deleted item that was selected is
			-- just no longer selected.
			delete last chart of page 1 of theDocument
			delete every line of page 1 of theDocument
			my check("selection kept: deleting", selection of theDocument, theSelection)
			tell page 1 of theDocument
				set kept to make new shape with properties {position:{400, 100}}
				set gone to make new shape with properties {position:{450, 150}}
			end tell
			set selection of theDocument to {kept, gone}
			delete last table of page 1 of theDocument
			my check("selection kept: deleting another item", selection of theDocument, {kept, gone})
			delete gone
			my check("selection kept: deleting a selected item", selection of theDocument, {kept})
			delete kept
			set selection of theDocument to theSelection
			-- Properties of the selected items, directly.
			set selection of theDocument to {theShape, shape 2 of page 1 of theDocument}
			set opacity of (selection of theDocument) to 40
			my check("opacity of the selected items", {opacity of (selection of theDocument), opacity of theShape}, {{40, 40}, 40})
			set selection of theDocument to {theShape}
			set width of (selection of theDocument) to 90
			my check("width of the selected item", {width of (selection of theDocument), width of theShape}, {90, 90})
		end using terms from
	end tell
end testQuiet

-- The error that a check wanted: any but the one a check raises itself.
on refusedAll(what, message)
	if message starts with "Drawables test failed" then error message
end refusedAll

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
					-- (Its legend is above the body, where a new chart has it, in the frame of 360 by 240.)
					set legend position of c to {(item 1 of spot) + 20, (item 2 of spot) + 246}
					-- (A chart that grows may go on to the next page, and takes its legend with it.)
					set newSpot to position of c
					my checkPoint("legend of an inline chart set", legend position of c, {(item 1 of newSpot) + 20, (item 2 of newSpot) + 246})
					my check("the chart is around its legend", {height of c > 240, height of c < 280}, {true, true})
					-- On the body, and anywhere on it, the legend is where it was put, and the chart is its body, which keeps its size.
					set legend position of c to {(item 1 of newSpot) + 30, (item 2 of newSpot) + 20}
					set bodyHeight to height of c
					my check("inline chart with its legend back in it", {position of c, width of c, bodyHeight < 240, bodyHeight > 200}, {newSpot, 360, true, true})
					my checkPoint("legend back in an inline chart", legend position of c, {(item 1 of newSpot) + 30, (item 2 of newSpot) + 20})
					set legend position of c to {(item 1 of newSpot) + 10, (item 2 of newSpot) + 150}
					my check("inline chart with its legend lower in it", {position of c, width of c, height of c}, {newSpot, 360, bodyHeight})
					my checkPoint("legend lower in an inline chart", legend position of c, {(item 1 of newSpot) + 10, (item 2 of newSpot) + 150})
					-- The chart begins where its line does: its legend can't go above it, or to its left, and nothing changes.
					repeat with badSpot in {{300, 10}, {(item 1 of newSpot) + 10, (item 2 of newSpot) - 30}, {(item 1 of newSpot) - 30, (item 2 of newSpot) + 10}}
						try
							set legend position of c to contents of badSpot
							error "Drawables test failed: the legend of an inline chart put at " & (item 1 of badSpot) & ", " & (item 2 of badSpot) number 9999
						on error message number errorNumber
							if errorNumber is 9999 then error message
						end try
						my check("inline chart with a legend refused", {position of c, width of c, height of c}, {newSpot, 360, bodyHeight})
						my checkPoint("legend of an inline chart kept", legend position of c, {(item 1 of newSpot) + 10, (item 2 of newSpot) + 150})
					end repeat
					-- A pie in the text keeps its proportions, made at a size and resized, as the inspector keeps them.
					set thePie to make new chart at after word 1 of paragraph 1 of body text of D with properties {chart type:pie chart, width:200, height:200}
					set {pieWidth, pieHeight} to {width of thePie, height of thePie}
					my check("inline pie made", {placement of thePie, constrain proportions of thePie, pieWidth, pieHeight > 150, pieHeight < 250}, {inline, true, 200, true, true})
					set width of thePie to 300
					my check("inline pie made wider", {width of thePie, (height of thePie) - pieHeight * 1.5 < 1, pieHeight * 1.5 - (height of thePie) < 1}, {300, true, true})
					set height of thePie to round (pieHeight / 2)
					my check("inline pie made lower", {(width of thePie) - 100 < 2, 100 - (width of thePie) < 2}, {true, true})
					delete thePie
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
			set theTextItem to make new text item at thePage with properties {object text:"Filled"}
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
			-- Text that doesn't fit (the clipping indicator)
			set overflowing to make new text item at thePage with properties {object text:"One" & linefeed & "Two" & linefeed & "Three" & linefeed & "Four" & linefeed & "Five" & linefeed & "Six", position:{350, 600}, width:150, height:40}
			my check("text overflows", {text overflows of overflowing, text overflows of theText}, {true, false})
			set height of overflowing to 200
			my check("text fits when the item is taller", text overflows of overflowing, false)
			set height of overflowing to 40
			set shrink text to fit of overflowing to true
			my check("text fits when it shrinks", text overflows of overflowing, false)
			set shrink text to fit of overflowing to false
			set object text of overflowing to ""
			my check("no text, no overflow", text overflows of overflowing, false)
			set object text of theShape to "Words that go on and on and on and on and on and on and on and on and on and on and on and on and on and on"
			set {oldWidth, oldHeight} to {width of theShape, height of theShape}
			set width of theShape to 60
			set height of theShape to 30
			my check("a shape's text overflows", text overflows of theShape, true)
			set width of theShape to oldWidth
			set height of theShape to oldHeight
			set object text of theShape to ""
			my check("text overflows is in properties", text overflows of (get properties of overflowing), false)
			delete overflowing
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
			set flipped horizontally of theImage to false

			-- Mask (crop)
			set {imagePosition, imageWidth, imageHeight} to {position of theImage, width of theImage, height of theImage}
			my check("no mask", {mask frame of theImage, mask shape of theImage}, {missing value, missing value})
			set mask frame of theImage to {20, 10, 100, 40}
			my check("masked", {mask frame of theImage, mask shape of theImage}, {{20.0, 10.0, 100.0, 40.0}, plain rectangle})
			my check("a masked image is where its mask is", {position of theImage, width of theImage, height of theImage}, {{(item 1 of imagePosition) + 20, (item 2 of imagePosition) + 10}, 100, 40})
			set mask shape of theImage to oval
			my check("mask shape", {mask shape of theImage, mask frame of theImage}, {oval, {20.0, 10.0, 100.0, 40.0}})
			set mask frame of theImage to {0, 0, 50, 50}
			my check("mask moved, keeping its shape", {mask shape of theImage, mask frame of theImage}, {oval, {0.0, 0.0, 50.0, 50.0}})
			repeat with aFrame in {{0, 0, 0, 10}, {1000, 1000, 50, 50}, {1, 2, 3}, "x"}
				try
					set mask frame of theImage to contents of aFrame
					error "Drawables test failed: mask frame accepted"
				on error message number errorNumber
					if message starts with "Drawables test failed" then error message number errorNumber
				end try
			end repeat
			try
				set mask shape of theImage to custom
				error "Drawables test failed: custom mask shape accepted"
			on error message number errorNumber
				if errorNumber is not -10000 then error message number errorNumber
			end try
			my check("mask kept", mask frame of theImage, {0.0, 0.0, 50.0, 50.0})
			my check("mask in properties", mask shape of (get properties of theImage), oval)
			set mask frame of theImage to missing value
			my check("unmasked", {mask frame of theImage, mask shape of theImage, position of theImage, width of theImage, height of theImage}, {missing value, missing value, imagePosition, imageWidth, imageHeight})
			set mask shape of theImage to star
			my check("masked with a shape", {mask shape of theImage, items 1 thru 3 of (get mask frame of theImage)}, {star, {0.0, 0.0, imageWidth as real}})
			my checkPoint("over the whole image", {item 4 of (get mask frame of theImage), 0}, {imageHeight, 0})
			set mask shape of theImage to missing value
			my check("unmasked again", mask frame of theImage, missing value)

			-- Adjustments (the Image inspector and the Adjust Image window)
			my check("no adjustments", {exposure, saturation, contrast, highlights, shadows, sharpness, noise reduction, temperature, tint, black level, white level, enhanced} of theImage, {0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 100.0, false})
			set exposure of theImage to 50
			set saturation of theImage to -30
			set contrast of theImage to 20
			set highlights of theImage to -10
			set shadows of theImage to 15
			set sharpness of theImage to 40
			set noise reduction of theImage to 25
			set temperature of theImage to -60
			set tint of theImage to 5
			set black level of theImage to 10
			set white level of theImage to 90
			set enhanced of theImage to true
			my check("adjustments", {exposure, saturation, contrast, highlights, shadows, sharpness, noise reduction, temperature, tint, black level, white level, enhanced} of theImage, {50.0, -30.0, 20.0, -10.0, 15.0, 40.0, 25.0, -60.0, 5.0, 10.0, 90.0, true})
			try
				set white level of theImage to 5
				error "Drawables test failed: white level below the black level accepted"
			on error msg
				if msg starts with "Drawables test failed" then error msg
			end try
			try
				set exposure of theImage to 101
				error "Drawables test failed: exposure of 101 accepted"
			on error msg
				if msg starts with "Drawables test failed" then error msg
			end try
			set exposure of theImage to 0
			set saturation of theImage to 0
			set contrast of theImage to 0
			set highlights of theImage to 0
			set shadows of theImage to 0
			set sharpness of theImage to 0
			set noise reduction of theImage to 0
			set temperature of theImage to 0
			set tint of theImage to 0
			set black level of theImage to 0
			set white level of theImage to 100
			set enhanced of theImage to false
			my check("adjustments back", {exposure, saturation, contrast, highlights, shadows, sharpness, noise reduction, temperature, tint, black level, white level, enhanced} of theImage, {0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 100.0, false})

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
			my checkAsItems(thePage)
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

-- The kinds of shadow of the Shadow popup: drop, contact and curved.
on testShadowKinds(theDocument)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set thePage to page 1 of theDocument
			set theShape to make new shape at thePage with properties {position:{100, 300}, width:100, height:100}
			set shadow kind of theShape to contact shadow
			my check("contact shadow", {shadow kind of theShape, shadow of theShape, shadow curve of theShape}, {contact shadow, true, missing value})
			set shadow perspective of theShape to 20
			my checkNear("shadow perspective", shadow perspective of theShape, 20)
			try
				set shadow perspective of theShape to 50
				error "Drawables test failed: shadow perspective of 50 accepted"
			on error message
				my refusedAll("", message)
			end try
			set shadow kind of theShape to curved shadow
			my check("curved shadow", {shadow kind of theShape, shadow perspective of theShape}, {curved shadow, missing value})
			set shadow curve of theShape to -40
			my checkNear("shadow curve", shadow curve of theShape, -40)
			try
				set shadow perspective of theShape to 10
				error "Drawables test failed: perspective of a curved shadow accepted"
			on error message
				my refusedAll("", message)
			end try
			set shadow kind of theShape to drop shadow
			my check("drop shadow", {shadow kind of theShape, shadow curve of theShape, shadow perspective of theShape, shadow kind of (get properties of theShape)}, {drop shadow, missing value, missing value, drop shadow})
			set theText to make new text item at thePage with properties {position:{300, 300}, width:100, height:60}
			set shadow kind of theText to curved shadow
			my check("curved shadow of a text item", shadow kind of theText, curved shadow)
		end using terms from
	end tell
end testShadowKinds

-- Format > Shapes and Lines: Unite, Intersect, Subtract and Exclude, and Make Editable (a custom shape).
on testCombining(theDocument)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set thePage to page 1 of theDocument
			set results to {}
			repeat with operation in {"unite", "intersect", "subtract", "exclude"}
				set rearShape to make new shape at thePage with properties {position:{100, 100}, width:100, height:100, opacity:50}
				set frontShape to make new shape at thePage with properties {position:{150, 150}, width:100, height:100}
				set operation to contents of operation
				if operation is "unite" then set theShape to unite shapes {rearShape, frontShape}
				if operation is "intersect" then set theShape to intersect shapes {rearShape, frontShape}
				if operation is "subtract" then set theShape to subtract shapes {rearShape, frontShape}
				if operation is "exclude" then set theShape to exclude shapes {rearShape, frontShape}
				set end of results to {count shapes of thePage, position of theShape, width of theShape, height of theShape, shape type of theShape, opacity of theShape}
				delete every shape of thePage
			end repeat
			-- Two squares that overlap in a square leave a square.
			my check("combined shapes", results, {{1, {100, 100}, 150, 150, custom, 50}, {1, {150, 150}, 50, 50, plain rectangle, 50}, {1, {100, 100}, 100, 100, custom, 50}, {1, {100, 100}, 150, 150, custom, 50}})
			-- Named through the document or through the page, alike.
			set rearShape to make new shape at thePage with properties {position:{100, 100}, width:100, height:100}
			make new shape at thePage with properties {position:{150, 150}, width:100, height:100, shape type:oval}
			unite shapes {shape 1 of thePage, shape 2 of theDocument}
			my check("combined, named two ways", count shapes of thePage, 1)
			try
				unite shapes {shape 1 of thePage}
				error "Drawables test failed: one shape combined"
			on error message
				my refusedAll("", message)
			end try
			set theLine to make new line at thePage with properties {start point:{10, 10}, end point:{90, 90}}
			try
				unite shapes {shape 1 of thePage, theLine}
				error "Drawables test failed: a line combined"
			on error message
				my refusedAll("", message)
			end try
			set theShape to make new shape at thePage with properties {position:{300, 300}, width:100, height:100, shape type:star}
			set shape type of theShape to custom
			-- The outline stays where it was; its points are now there to edit.
			my check("made editable", {shape type of theShape, position of theShape}, {custom, {300, 300}})
		end using terms from
	end tell
end testCombining

-- The styles at the top of the Style tab: choosing one, Create Style, Redefine Style from Selection,
-- Delete Style, and Set as Default Text Box Appearance.
on testItemStyles(theDocument)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set thePage to page 1 of theDocument
			set S1 to make new shape at thePage with properties {position:{100, 300}, width:100, height:100}
			set S2 to make new shape at thePage with properties {position:{250, 300}, width:100, height:100}
			set theText to make new text item at thePage with properties {position:{300, 100}, width:120, height:60}
			set theLine to make new line at thePage with properties {start point:{50, 600}, end point:{300, 650}}
			my check("first styles", {item style of S1, item style of theText, item style of theLine}, {1, missing value, 1})
			set item style of S2 to 3
			set item style of theLine to 2
			my check("styles chosen", {item style of S2, item style of theLine, item style of (get properties of S2)}, {3, 2, 3})
			try
				set item style of S1 to 9
				error "Drawables test failed: style 9 of 6 accepted"
			on error message
				my refusedAll("", message)
			end try
			set opacity of S1 to 50
			my check("style overridden", item style of S1, 1)
			set n to create item style S1
			my check("style created", {n, item style of S1, opacity of S1}, {7, 7, 50})
			set item style of S2 to 7
			set opacity of S1 to 40
			my check("style redefined", {redefine item style S1, opacity of S2}, {7, 40})
			set opacity of S1 to 30
			redefine item style S1 updating other items false
			my check("style redefined for new items", {opacity of S1, opacity of S2}, {30, 40})
			delete item style S1
			-- The items keep their look, and fall back on the first style.
			my check("style deleted", {item style of S1, item style of S2, opacity of S1, opacity of S2}, {1, 1, 30, 40})
			try
				delete item style theText
				error "Drawables test failed: deleted a style an item hasn't"
			on error message
				my refusedAll("", message)
			end try
			set opacity of theText to 70
			set object text of theText to "Default"
			define default text box theText
			set newText to make new text item at thePage with properties {position:{300, 450}, width:120, height:60}
			my check("default text box", opacity of newText, 70)
			try
				define default text box S1
				error "Drawables test failed: a shape without text made the default text box"
			on error message
				my refusedAll("", message)
			end try
		end using terms from
	end tell
end testItemStyles

-- Connection lines (Insert > Line > Connection Line): their ends, their kind and their offsets.
on testConnectionLines(theDocument)
	tell application "Pages"
		using terms from script "Pages Scripting"
			-- Without body text, so that it can have a page to connect across.
			set document body of theDocument to false
			set thePage to page 1 of theDocument
			set S1 to make new shape at thePage with properties {position:{100, 300}, width:100, height:100}
			set S2 to make new shape at thePage with properties {position:{350, 500}, width:100, height:100}
			set S3 to make new shape at thePage with properties {position:{400, 150}, width:80, height:80}
			set plainLine to make new line at thePage with properties {start point:{50, 700}, end point:{300, 720}}
			set C to make new line at thePage with properties {connected from:S1, connected to:S2}
			my check("connection line", {connection kind of C, start point of C, end point of C, start offset of C, end offset of C}, {straight connection, {200, 390}, {350, 510}, 0.0, 0.0})
			my check("connected", {(connected from of C) = S1, (connected to of C) = S2, connected from of plainLine, connection kind of plainLine}, {true, true, missing value, missing value})
			set connection kind of C to curved connection
			my check("curved", connection kind of C, curved connection)
			set connection kind of C to corner connection
			my check("corner", connection kind of C, corner connection)
			set connection kind of C to straight connection
			set connected to of C to S3
			my check("connected elsewhere", {(connected to of C) = S3, start point of C, end point of C}, {true, {200, 322}, {400, 212}})
			set end offset of C to 20
			my checkNear("end offset", end offset of C, 20)
			set theEnd to end point of C
			set position of S3 to {450, 50}
			my check("following its item", (end point of C) is not theEnd, true)
			set theStart to start point of C
			set connected from of C to missing value
			my check("let go of, where it was", {connected from of C, start point of C}, {missing value, theStart})
			try
				set connected from of plainLine to S1
				error "Drawables test failed: a line not made to connect connected"
			on error message
				my refusedAll("", message)
			end try
			try
				set connected from of C to plainLine
				error "Drawables test failed: connected to a line"
			on error message
				my refusedAll("", message)
			end try
			set C2 to make new line at thePage with properties {connected from:shape 2 of theDocument, connected to:S3, connection kind:corner connection}
			my check("made with a kind, named through the document", {connection kind of C2, (connected from of C2) = S2}, {corner connection, true})
			set secondPage to make new page at end of pages of theDocument
			set S4 to make new shape at secondPage with properties {position:{100, 100}, width:50, height:50}
			try
				make new line at thePage with properties {connected from:S1, connected to:S4}
				error "Drawables test failed: connected across pages"
			on error message
				my refusedAll("", message)
			end try
		end using terms from
	end tell
end testConnectionLines

-- Movies and sound made from files, and Instant Alpha, which a script can only take away.
on testMedia(theDocument)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set thePage to page 1 of theDocument
			set theMovie to make new movie at thePage with properties {file name:POSIX file "/System/Library/Compositions/Fish.mov", position:{100, 100}, width:200}
			my check("movie", {class of theMovie, position of theMovie, width of theMovie, count movies of theDocument, item style of theMovie}, {movie, {100, 100}, 200, 1, 1})
			set theSound to make new audio clip at thePage with properties {file name:POSIX file "/System/Library/Sounds/Glass.aiff", position:{100, 400}}
			my check("sound", {class of theSound, count audio clips of theDocument}, {audio clip, 1})
			-- reached as iWork items, as by their kinds
			set movie volume of theMovie to 60
			set clip volume of theSound to 40
			set theClasses to class of iWork items of thePage
			repeat with i from 1 to count of theClasses
				if item i of theClasses is movie then my check("movie as an iWork item", movie volume of iWork item i of thePage, 60)
				if item i of theClasses is audio clip then my check("audio clip as an iWork item", clip volume of iWork item i of thePage, 40)
			end repeat
			try
				make new movie at thePage with properties {file name:POSIX file "/etc/hosts"}
				error "Drawables test failed: a movie made of text"
			on error message
				my refusedAll("", message)
			end try
			try
				make new audio clip at thePage with properties {file name:POSIX file "/System/Library/Compositions/Fish.mov"}
				error "Drawables test failed: a sound made of a movie"
			on error message
				my refusedAll("", message)
			end try
			set theImage to make new image at thePage with properties {file:POSIX file imagePath, position:{300, 400}}
			my check("no instant alpha", instant alpha of theImage, false)
			try
				set instant alpha of theImage to true
				error "Drawables test failed: instant alpha applied"
			on error message
				my refusedAll("", message)
			end try
			set instant alpha of theImage to false
		end using terms from
	end tell
end testMedia
