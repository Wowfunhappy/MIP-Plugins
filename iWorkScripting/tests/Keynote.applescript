-- Exercises the terminology of the Keynote Additions suite: references to
-- placeholders, slides (order, outline, backgrounds, transitions, current
-- slide), master slides (their layout, guides and tagged placeholders, and
-- Reapply Master), builds and motion paths, comments on slides, links,
-- movies and sound (Optimize Movies for iOS), export, the presentation type,
-- the soundtrack and the recording, the exit password, the size of the
-- slides and the variants of themes, and the selection; and, in Keynote, the
-- formatting of text that Text.sdef adds. Makes its own documents and closes
-- them without saving.
-- Returns "OK", or raises an error that names the check that failed.

property imagePath : missing value
property moviePath : "/System/Library/Compositions/Fish.mov"
property soundPath : "/System/Library/Sounds/Glass.aiff"

on check(what, actual, expected)
	if actual is not expected then error "Keynote test failed: " & what
end check

on checkColor(what, actual, expected)
	if actual is missing value then error "Keynote test failed: " & what & " (no color)"
	repeat with i from 1 to 3
		set difference to (item i of actual) - (item i of expected)
		if difference < -2 or difference > 2 then error "Keynote test failed: " & what
	end repeat
end checkColor

on checkImageFile(what, aFile)
	try
		do shell script "sips -g pixelWidth " & quoted form of POSIX path of aFile
	on error
		error "Keynote test failed: " & what
	end try
end checkImageFile

on checkSameFile(what, aFile, thePath)
	try
		do shell script "cmp " & quoted form of POSIX path of aFile & " " & quoted form of thePath
	on error
		error "Keynote test failed: " & what
	end try
end checkSameFile

-- The command is to fail, and with an error of the plugin's or of Cocoa's.
on checkFailed(what, errorNumber)
	if errorNumber is not in {-10000, -1700, -1728, -1715} then error "Keynote test failed: " & what & " (error " & errorNumber & ")"
end checkFailed

on run
	set imagePath to POSIX path of (path to temporary items) & "Keynote Test.jpg"
	do shell script "sips -s format jpeg -Z 400 '/Library/Desktop Pictures/Zebras.jpg' --out " & quoted form of imagePath
	tell application "Keynote"
		set wasFrontmost to frontmost
		set theDocument to make new document
		try
			my testPlaceholders(theDocument)
			my testSlides(theDocument)
			my testSlidesInView(theDocument)
			my testBackgrounds(theDocument)
			my testMasters(theDocument)
			my testLayout(theDocument)
			my testBuilds(theDocument)
			my testComments(theDocument)
			my testLinks(theDocument)
			my testMedia(theDocument)
			my testNotes(theDocument)
			my testExport(theDocument)
			my testPresentation(theDocument)
			my testSelection(theDocument)
			my testGeometry(theDocument)
			my testText(theDocument)
			my testSize()
			my testFileMenu()
			if frontmost and not wasFrontmost then error "Keynote test failed: Keynote came to the front"
		on error message number errorNumber
			close theDocument saving no
			error message number errorNumber
		end try
		close theDocument saving no
	end tell
	return "OK"
end run

-- An item that is a placeholder is referred to like any other item.
on testPlaceholders(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to slide 1 of theDocument
			set base slide of theSlide to master slide "Title & Bullets" of theDocument
			my check("item 1 is text item 1", (get iWork item 1 of theSlide), text item 1 of theSlide)
			my check("item 2 is text item 2", (get iWork item 2 of theSlide), text item 2 of theSlide)
			my check("every item", (get every iWork item of theSlide), {text item 1 of theSlide, text item 2 of theSlide})
			set theItem to (get iWork item 1 of theSlide)
			set theProperties to properties of theItem
			-- (one record, of which this is the class; not a list of two)
			my check("properties of a placeholder", class of theProperties, text item)
			set object text of theItem to "The title"
			my check("placeholder is the title", object text of default title item of theSlide, "The title")
			my check("default title item", (get default title item of theSlide), default title item of theSlide)
			my check("default body item resolves", width of default body item of theSlide, width of text item 2 of theSlide)
			my check("a placeholder is a text item", {class of default title item of theSlide, class of default body item of theSlide}, {text item, text item})
			try
				delete default body item of theSlide
				error "Keynote test failed: default body item deleted"
			on error message number errorNumber
				my checkFailed("default body item deleted", errorNumber)
				if message does not contain "body showing" then error "Keynote test failed: deleting the default body item doesn't say what to do"
			end try
			my check("default body item kept", count of iWork items of theSlide, 2)
			try
				delete text item 1 of theSlide
				error "Keynote test failed: title deleted as a text item"
			on error message number errorNumber
				my checkFailed("title deleted as a text item", errorNumber)
				if message does not contain "title showing" then error "Keynote test failed: deleting the title as a text item doesn't say what to do"
			end try
			tell theSlide to make new shape
			try
				delete every iWork item of theSlide
				error "Keynote test failed: every item deleted with the placeholders"
			on error message number errorNumber
				my checkFailed("every item deleted with the placeholders", errorNumber)
			end try
			my check("placeholders kept", {title showing, body showing, count of iWork items} of theSlide, {true, true, 3})
			delete shape 1 of theSlide
			set slide number showing of theSlide to true
			try
				delete text item 3 of theSlide
				error "Keynote test failed: slide number deleted"
			on error message number errorNumber
				my checkFailed("slide number deleted", errorNumber)
				if message does not contain "slide number showing" then error "Keynote test failed: deleting the slide number doesn't say what to do"
			end try
			set slide number showing of theSlide to false
			my check("shrink text to fit of a placeholder", shrink text to fit of default body item of theSlide, true)
			set hiddenBody to make new slide at end of slides of theDocument with properties {base slide:master slide "Title - Center" of theDocument}
			try
				set object text of default body item of hiddenBody to "Hidden text"
				error "Keynote test failed: text put in a placeholder that isn't shown"
			on error message number errorNumber
				my checkFailed("text put in a placeholder that isn't shown", errorNumber)
			end try
			my check("hidden placeholder unchanged", {body showing of hiddenBody, object text of default body item of hiddenBody}, {false, ""})
			delete hiddenBody
			set theMaster to master slide "Title & Bullets" of theDocument
			my check("master placeholders", (get every iWork item of theMaster), {text item 1 of theMaster, text item 2 of theMaster})
			my check("master placeholder geometry", position of text item 1 of theMaster, position of text item 1 of theSlide)
		end using terms from
	end tell
end testPlaceholders

on testSlides(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set slide2 to make new slide at end of slides of theDocument with properties {base slide:master slide "Blank" of theDocument}
			tell theDocument to set slide3 to make new slide at after slide 2 with properties {base slide:master slide "Quote" of theDocument}
			make new slide at beginning of slides of theDocument with properties {base slide:master slide "Photo" of theDocument}
			my check("make slides", name of base slide of every slide of theDocument, {"Photo", "Title & Bullets", "Blank", "Quote"})

			-- move
			set moved to move slide 1 of theDocument to after slide 3 of theDocument
			my check("move after", name of base slide of every slide of theDocument, {"Title & Bullets", "Blank", "Photo", "Quote"})
			my check("move answers with the slide", moved, slide 3 of theDocument)
			move slide 4 of theDocument to beginning of slides of theDocument
			my check("move to beginning", name of base slide of every slide of theDocument, {"Quote", "Title & Bullets", "Blank", "Photo"})
			move slide 1 of theDocument to before slide 4 of theDocument
			my check("move before", name of base slide of every slide of theDocument, {"Title & Bullets", "Blank", "Quote", "Photo"})
			move slide 2 of theDocument to end of slides of theDocument
			my check("move to end", name of base slide of every slide of theDocument, {"Title & Bullets", "Quote", "Photo", "Blank"})
			my check("the title went along", object text of default title item of slide 1 of theDocument, "The title")

			-- duplicate
			set theCopy to duplicate slide 1 of theDocument to end of slides of theDocument
			my check("duplicate answers with the copy", theCopy, slide 5 of theDocument)
			my check("duplicate", object text of default title item of slide 5 of theDocument, "The title")
			delete slide 5 of theDocument
			my check("delete slide", count of slides of theDocument, 4)

			-- outline
			my check("indent levels", indent level of every slide of theDocument, {1, 1, 1, 1})
			set indent level of slide 2 of theDocument to 2
			set indent level of slide 3 of theDocument to 3
			my check("indent", indent level of every slide of theDocument, {1, 2, 3, 1})
			set indent level of slide 2 of theDocument to 1
			my check("a slide goes out with the slides under it", indent level of every slide of theDocument, {1, 1, 2, 1})
			try
				set indent level of slide 1 of theDocument to 2
				error "Keynote test failed: first slide indented"
			on error message number errorNumber
				my checkFailed("first slide indented", errorNumber)
			end try
			try
				set indent level of slide 4 of theDocument to 4
				error "Keynote test failed: slide indented two levels"
			on error message number errorNumber
				my checkFailed("slide indented two levels", errorNumber)
			end try
			move slide 3 of theDocument to end of slides of theDocument
			my check("a slide moved to the end is at the first level", indent level of every slide of theDocument, {1, 1, 1, 1})
			my check("order after outline", name of base slide of every slide of theDocument, {"Title & Bullets", "Quote", "Blank", "Photo"})

			-- a collapsed slide takes the slides indented under it when it moves
			set indent level of slide 3 of theDocument to 2
			my check("not collapsed", collapsed of every slide of theDocument, {false, false, false, false})
			set collapsed of slide 2 of theDocument to true
			my check("collapsed", {collapsed of slide 2 of theDocument, collapsed of master slide 1 of theDocument}, {true, missing value})
			move slide 2 of theDocument to after slide 4 of theDocument
			my check("a collapsed slide moved with its group", {name of base slide of every slide of theDocument, indent level of every slide of theDocument}, {{"Title & Bullets", "Photo", "Quote", "Blank"}, {1, 1, 1, 2}})
			move slide 3 of theDocument to beginning of slides of theDocument
			my check("moved before the others with its group", {name of base slide of every slide of theDocument, indent level of every slide of theDocument}, {{"Quote", "Blank", "Title & Bullets", "Photo"}, {1, 2, 1, 1}})
			set collapsed of slide 1 of theDocument to false
			move slide 1 of theDocument to end of slides of theDocument
			my check("a slide that isn't collapsed moved alone", {name of base slide of every slide of theDocument, indent level of every slide of theDocument}, {{"Blank", "Title & Bullets", "Photo", "Quote"}, {1, 1, 1, 1}})
			try
				set collapsed of slide 1 of theDocument to true
				error "Keynote test failed: slide without a group collapsed"
			on error message number errorNumber
				my checkFailed("slide without a group collapsed", errorNumber)
			end try
			move slide 4 of theDocument to after slide 2 of theDocument
			move slide 1 of theDocument to after slide 3 of theDocument
			my check("order after groups", name of base slide of every slide of theDocument, {"Title & Bullets", "Quote", "Blank", "Photo"})

			-- A new slide after an indented one is on its level, as New Slide puts it; after a slide with slides
			-- indented under it, it is the first of them.
			set indent level of slide 4 of theDocument to 2
			set made to make new slide at end of slides of theDocument
			my check("new slide after an indented one", indent level of every slide of theDocument, {1, 1, 1, 2, 2})
			delete made
			set made to make new slide at after slide 3 of theDocument
			my check("new slide after one with slides under it", indent level of every slide of theDocument, {1, 1, 1, 2, 2})
			delete made
			set made to make new slide at after slide 4 of theDocument
			my check("new slide after the last", indent level of every slide of theDocument, {1, 1, 1, 2, 2})
			delete made
			set indent level of slide 4 of theDocument to 1
			my check("outline back", {count of slides of theDocument, indent level of every slide of theDocument}, {4, {1, 1, 1, 1}})

			-- skipped, slide number
			set skipped of slide 2 of theDocument to true
			my check("skipped", skipped of every slide of theDocument, {false, true, false, false})
			my check("slide number is the index, skipped or not", slide number of every slide of theDocument, {1, 2, 3, 4})
			set skipped of slide 2 of theDocument to false
			my check("slide number not showing", slide number showing of slide 1 of theDocument, false)
			set slide number showing of slide 1 of theDocument to true
			my check("slide number showing", slide number showing of every slide of theDocument, {true, false, false, false})
			set slide number showing of slide 1 of theDocument to false
			my check("slide number hidden again", count of iWork items of slide 1 of theDocument, 2)

			-- base slide
			set base slide of slide 3 of theDocument to master slide "Title - Center" of theDocument
			my check("change master", name of base slide of slide 3 of theDocument, "Title - Center")
			set base slide of slide 3 of theDocument to master slide "Blank" of theDocument
			try
				set base slide of slide 3 of theDocument to master slide "No Such Master" of theDocument
				error "Keynote test failed: master slide that isn't there"
			on error message number errorNumber
				if errorNumber is not -10006 then my checkFailed("master slide that isn't there", errorNumber)
				if message does not contain "There is no master slide named" then error "Keynote test failed: master slide that isn't there isn't named"
			end try
			my check("master unchanged", name of base slide of slide 3 of theDocument, "Blank")

			-- transitions: a duration given with an effect is the duration
			set transition properties of slide 2 of theDocument to {transition effect:dissolve, transition duration:1.0}
			my check("transition", {transition effect, transition duration} of (get transition properties of slide 2 of theDocument), {dissolve, 1.0})
			set transition properties of slide 2 of theDocument to {transition effect:magic move, transition duration:1.0, transition delay:0.0}
			my check("transition duration equal to the slide's", {transition effect, transition duration} of (get transition properties of slide 2 of theDocument), {magic move, 1.0})

			-- the options of the transition
			set theSlide to slide 2 of theDocument
			set text matching of theSlide to "by word"
			set fade unmatched objects of theSlide to false
			set transition acceleration of theSlide to "ease out"
			my check("magic move options", {text matching, fade unmatched objects, transition acceleration, transition direction} of theSlide, {"By Word", false, "Ease Out", missing value})
			try
				set transition direction of theSlide to "Left to Right"
				error "Keynote test failed: direction of magic move"
			on error message number errorNumber
				my checkFailed("direction of magic move", errorNumber)
			end try
			set transition properties of theSlide to {transition effect:push}
			set transition direction of theSlide to "left to right"
			my check("transition direction", {transition direction, text matching} of theSlide, {"Left to Right", missing value})
			try
				set transition direction of theSlide to "Nowhere"
				error "Keynote test failed: unknown transition direction"
			on error message number errorNumber
				my checkFailed("unknown transition direction", errorNumber)
				if message does not contain "Top to Bottom" then error "Keynote test failed: unknown transition direction doesn't list the directions"
			end try
			set transition properties of theSlide to {transition effect:fade through color}
			set transition color of theSlide to {65535, 0, 0}
			my checkColor("transition color", transition color of theSlide, {65535, 0, 0})
			set transition properties of theSlide to {transition effect:twist}
			set twistiness of theSlide to 7.5
			my check("twistiness", twistiness of theSlide, 7.5)
			set transition properties of theSlide to {transition effect:cube}
			set transition bounce of theSlide to true
			my check("transition bounce", transition bounce of theSlide, true)
			try
				set twistiness of theSlide to 20
				error "Keynote test failed: twistiness of a cube"
			on error message number errorNumber
				my checkFailed("twistiness of a cube", errorNumber)
			end try
			my check("master slides have no transition", transition direction of master slide 1 of theDocument, missing value)
			set transition properties of slide 2 of theDocument to {transition effect:no transition effect}

			-- current slide
			set current slide of theDocument to slide 3 of theDocument
			my check("current slide", current slide of theDocument, slide 3 of theDocument)
			set current slide of theDocument to slide 1 of theDocument
			my check("current slide back", current slide of theDocument, slide 1 of theDocument)
			try
				set current slide of theDocument to master slide 1 of theDocument
				error "Keynote test failed: master slide as current slide"
			on error message number errorNumber
				my checkFailed("master slide as current slide", errorNumber)
			end try

			-- properties
			set theProperties to properties of slide 1 of theDocument
			my check("slide properties", {class, indent level, slide number showing, skipped, slide number} of theProperties, {slide, 1, false, false, 1})
			set theProperties to properties of theDocument
			my check("document properties", current slide of theProperties, slide 1 of theDocument)
		end using terms from
	end tell
end testSlides

-- Making, duplicating, moving, deleting, skipping, indenting and collapsing slides leaves the slide shown and the slides
-- selected as they were (the Quote and Blank slides here, whatever their places), unless the slide shown is deleted:
-- the window then shows the slide that Delete in the navigator leaves it on. A slide with no slides under it isn't
-- collapsed.
on testSlidesInView(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			my check("slides to start with", name of base slide of every slide of theDocument, {"Title & Bullets", "Quote", "Blank", "Photo"})
			set selection of theDocument to {slide 2 of theDocument, slide 3 of theDocument}
			my checkInView("selected", theDocument)
			make new slide at end of slides of theDocument with properties {base slide:master slide "Photo" of theDocument}
			my checkInView("making a slide", theDocument)
			make new slide at after slide 1 of theDocument with properties {base slide:master slide "Title & Bullets" of theDocument}
			my checkInView("making a slide before them", theDocument)
			duplicate slide 1 of theDocument to end of slides of theDocument
			my checkInView("duplicating a slide", theDocument)
			move slide 1 of theDocument to end of slides of theDocument
			my checkInView("moving a slide", theDocument)
			move slide 7 of theDocument to beginning of slides of theDocument
			my check("slides made", name of base slide of every slide of theDocument, {"Title & Bullets", "Title & Bullets", "Quote", "Blank", "Photo", "Photo", "Title & Bullets"})
			set skipped of slide 7 of theDocument to true
			my checkInView("skipping a slide", theDocument)
			set skipped of slide 7 of theDocument to false
			set indent level of slide 7 of theDocument to 2
			my checkInView("indenting a slide", theDocument)
			set collapsed of slide 6 of theDocument to true
			my checkInView("collapsing a slide", theDocument)
			set collapsed of slide 6 of theDocument to false
			my checkInView("expanding a slide", theDocument)
			-- The slide under a collapsed one deleted: nothing is under it, and nothing collapsed.
			set collapsed of slide 6 of theDocument to true
			delete slide 7 of theDocument
			my check("no slides under it, not collapsed", {count of slides of theDocument, collapsed of slide 6 of theDocument}, {6, false})
			set collapsed of slide 6 of theDocument to false
			my checkInView("deleting a slide", theDocument)
			delete slide 6 of theDocument
			delete slide 2 of theDocument
			my checkInView("deleting slides", theDocument)
			my check("slides back", name of base slide of every slide of theDocument, {"Title & Bullets", "Quote", "Blank", "Photo"})

			-- The slide shown, deleted: the next slide is shown, or the one before the last.
			make new slide at end of slides of theDocument with properties {base slide:master slide "Blank" of theDocument}
			set current slide of theDocument to slide 5 of theDocument
			delete slide 5 of theDocument
			my check("the last slide shown, deleted", {count of slides of theDocument, current slide of theDocument}, {4, slide 4 of theDocument})
			make new slide at after slide 1 of theDocument with properties {base slide:master slide "Blank" of theDocument}
			set current slide of theDocument to slide 2 of theDocument
			delete slide 2 of theDocument
			my check("a slide shown, deleted", {count of slides of theDocument, current slide of theDocument}, {4, slide 2 of theDocument})

			-- The current slide is the slide shown: delete, duplicate and move act on it.
			make new slide at after slide 1 of theDocument with properties {base slide:master slide "Blank" of theDocument}
			set current slide of theDocument to slide 2 of theDocument
			delete current slide of theDocument
			my check("the current slide deleted", {count of slides of theDocument, current slide of theDocument, name of base slide of every slide of theDocument}, {4, slide 2 of theDocument, {"Title & Bullets", "Quote", "Blank", "Photo"}})
			duplicate current slide of theDocument
			my check("the current slide duplicated", {count of slides of theDocument, name of base slide of every slide of theDocument, current slide of theDocument}, {5, {"Title & Bullets", "Quote", "Blank", "Photo", "Quote"}, slide 2 of theDocument})
			delete slide 5 of theDocument
			move current slide of theDocument to end of slides of theDocument
			my check("the current slide moved", {name of base slide of every slide of theDocument, current slide of theDocument}, {{"Title & Bullets", "Blank", "Photo", "Quote"}, slide 4 of theDocument})
			move current slide of theDocument to after slide 1 of theDocument
			my check("the current slide moved back", {name of base slide of every slide of theDocument, current slide of theDocument}, {{"Title & Bullets", "Quote", "Blank", "Photo"}, slide 2 of theDocument})
			-- What a slide uses isn't deleted with it, and the master isn't deleted for it.
			set masterCount to count of master slides of theDocument
			try
				delete base slide of slide 2 of theDocument
				error "Keynote test failed: base slide deleted"
			on error message number errorNumber
				my checkFailed("base slide deleted", errorNumber)
				if message does not contain "set it to another master slide" then error "Keynote test failed: deleting the base slide doesn't say what to do"
			end try
			try
				delete document theme of theDocument
				error "Keynote test failed: document theme deleted"
			on error message number errorNumber
				my checkFailed("document theme deleted", errorNumber)
				if message does not contain "set it to another theme" then error "Keynote test failed: deleting the document theme doesn't say what to do"
			end try
			try
				delete master slide 1 of theDocument
				error "Keynote test failed: master slide deleted"
			on error message number errorNumber
				my check("master slide deleted", {errorNumber, message}, {-10003, "A master slide can’t be deleted."})
			end try
			try
				delete theme 1
				error "Keynote test failed: theme deleted"
			on error message number errorNumber
				my check("theme deleted", {errorNumber, message}, {-10003, "A theme can’t be deleted."})
			end try
			my check("nothing deleted for them", {count of slides of theDocument, name of base slide of slide 2 of theDocument, count of master slides of theDocument}, {4, "Quote", masterCount})
			set current slide of theDocument to slide 1 of theDocument
		end using terms from
	end tell
end testSlidesInView

on checkInView(what, theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set selected to {}
			repeat with theSlide in (get selection of theDocument)
				set end of selected to name of base slide of theSlide
			end repeat
			my check("slides kept in view: " & what, {selected, name of base slide of current slide of theDocument}, {{"Quote", "Blank"}, "Blank"})
		end using terms from
	end tell
end checkInView

on testBackgrounds(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to slide 3 of theDocument
			set theMaster to master slide "Blank" of theDocument
			set masterColor to fill color of theMaster
			my check("slide has its master's background", fill color of theSlide, masterColor)
			my check("color fill type", background fill type of theSlide, color fill)
			set fill color of theSlide to {65535, 0, 0}
			my checkColor("fill color", fill color of theSlide, {65535, 0, 0})
			my check("master unchanged", fill color of theMaster, masterColor)
			my check("no gradient", {start color of theSlide, end color of theSlide, color angle of theSlide}, {missing value, missing value, missing value})

			set start color of theSlide to {0, 0, 65535}
			my check("gradient fill type", background fill type of theSlide, gradient fill)
			my checkColor("start color", start color of theSlide, {0, 0, 65535})
			my checkColor("end color is the old color", end color of theSlide, {65535, 0, 0})
			set end color of theSlide to {0, 65535, 0}
			set color angle of theSlide to 45
			my checkColor("end color", end color of theSlide, {0, 65535, 0})
			my check("color angle", color angle of theSlide, 45.0)
			my check("gradient has no fill color", fill color of theSlide, missing value)
			try
				set color angle of theSlide to 400
				error "Keynote test failed: color angle out of range accepted"
			on error message number errorNumber
				my checkFailed("color angle out of range", errorNumber)
			end try

			set fill image of theSlide to POSIX file imagePath
			my check("image fill type", background fill type of theSlide, image fill)
			set theFile to fill image of theSlide
			if theFile is missing value then error "Keynote test failed: fill image"
			my checkImageFile("fill image is an image", theFile)
			my check("image has no fill color", fill color of theSlide, missing value)
			try
				set fill image of theSlide to POSIX file "/etc/hosts"
				error "Keynote test failed: a text file as fill image"
			on error message number errorNumber
				my checkFailed("text file as fill image", errorNumber)
			end try
			set image fill type of theSlide to tile
			set image scale of theSlide to 50
			set image tint color of theSlide to {0, 65535, 0}
			my check("advanced image background", {background fill type of theSlide, image fill type of theSlide, image scale of theSlide, image tint opacity of theSlide}, {advanced image fill, tile, 50, 50})
			set gradient stops of theSlide to {{color:{65535, 0, 0}, location:0}, {color:{0, 0, 65535}, location:100, opacity:50}}
			my check("advanced gradient background", {background fill type of theSlide, gradient type of theSlide, opacity of item 2 of (get gradient stops of theSlide)}, {advanced gradient fill, linear, 50})
			set background fill type of theSlide to color fill
			my check("background fill type set", background fill type of theSlide, color fill)
			try
				set background fill type of theSlide to no fill
				error "Keynote test failed: a slide without a background"
			on error message number errorNumber
				my checkFailed("no fill for a slide", errorNumber)
			end try
			set fill image of theSlide to POSIX file imagePath

			set fill color of theSlide to missing value
			my check("back to the master's background", fill color of theSlide, masterColor)
			my check("no fill image", fill image of theSlide, missing value)

			-- a master's background is that of its slides
			set fill color of theMaster to {0, 30000, 0}
			my checkColor("master fill color", fill color of theMaster, {0, 30000, 0})
			my checkColor("slide follows its master", fill color of theSlide, {0, 30000, 0})
			set fill color of theMaster to masterColor
			set theProperties to properties of theSlide
			my check("slide properties with background", fill color of theProperties, masterColor)
		end using terms from
	end tell
end testBackgrounds

on testMasters(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theMaster to master slide "Blank" of theDocument
			set theProperties to properties of theMaster
			my check("master properties", {class, name, skipped, base slide, presenter notes, transition properties} of theProperties, {master slide, "Blank", false, missing value, missing value, missing value})

			-- rename
			set name of theMaster to "Empty"
			my check("rename master", name of base slide of slide 3 of theDocument, "Empty")
			try
				set name of master slide "Empty" of theDocument to "Quote"
				error "Keynote test failed: two masters with one name"
			on error message number errorNumber
				my checkFailed("two masters with one name", errorNumber)
			end try
			set name of master slide "Empty" of theDocument to "Blank"
			set theMaster to master slide "Blank" of theDocument

			-- items of a master
			set itemCount to count of iWork items of current slide of theDocument
			tell theMaster to set theShape to make new shape with properties {position:{10, 10}, width:50, height:60}
			my check("make on master", theShape, shape 1 of theMaster)
			my check("nothing made on the current slide", count of iWork items of current slide of theDocument, itemCount)
			my check("master shape geometry", {position, width, height} of shape 1 of theMaster, {{10, 10}, 50, 60})
			set width of shape 1 of theMaster to 80
			set position of shape 1 of theMaster to {30, 40}
			my check("master shape resized and moved", {position, width, height} of shape 1 of theMaster, {{30, 40}, 80, 60})
			set fill color of shape 1 of theMaster to {65535, 0, 0}
			my checkColor("master shape fill", fill color of shape 1 of theMaster, {65535, 0, 0})
			my check("slides don't count their master's items", count of iWork items of slide 3 of theDocument, 0)
			-- made, sized and locked in the document, without the window
			-- going to the master slide: what is selected stays selected
			tell slide 1 of theDocument to set selectedShape to make new shape
			set selection of theDocument to selectedShape
			tell theMaster
				set theImage to make new image with properties {file:POSIX file imagePath}
				set theTable to make new table with properties {row count:2, column count:2}
				set theLine to make new line
			end tell
			my check("items made on master", {count of images of theMaster, count of tables of theMaster, count of lines of theMaster}, {1, 1, 1})
			set {imageWidth, imageHeight} to {width, height} of theImage
			set width of theImage to imageWidth * 2
			my check("master image keeps its proportions", height of theImage, imageHeight * 2)
			set height of shape 1 of theMaster to 90
			set locked of shape 1 of theMaster to true
			my check("master shape sized and locked", {width, height, locked} of shape 1 of theMaster, {80, 90, true})
			set locked of shape 1 of theMaster to false
			my check("selection kept by changes to master", selection of theDocument, {selectedShape})
			delete theImage
			delete theTable
			delete theLine
			delete selectedShape
			delete shape 1 of theMaster
			my check("delete on master", count of shapes of theMaster, 0)
			try
				delete text item 1 of master slide "Title & Bullets" of theDocument
				error "Keynote test failed: master placeholder deleted"
			on error message number errorNumber
				my checkFailed("master placeholder deleted", errorNumber)
			end try
			my check("current slide kept", current slide of theDocument, slide 1 of theDocument)
		end using terms from
	end tell
end testMasters

-- The Master Slide Layout inspector, the guides of slides and master slides,
-- placeholders defined on master slides and their tags, and Reapply Master.
on testLayout(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set shownSlide to current slide of theDocument
			set theMaster to master slide "Title & Bullets" of theDocument
			my check("master layout", {title showing, body showing, slide number showing, object placeholder showing, layering allowed} of theMaster, {true, true, false, false, false})
			set object placeholder showing of theMaster to true
			set layering allowed of theMaster to true
			set title showing of theMaster to false
			my check("set master layout", {title showing, object placeholder showing, layering allowed} of theMaster, {false, true, true})
			set theProperties to properties of theMaster
			my check("master layout properties", {object placeholder showing of theProperties, layering allowed of theProperties}, {true, true})
			set title showing of theMaster to true
			set object placeholder showing of theMaster to false
			set layering allowed of theMaster to false
			my check("master layout set back", {title showing, object placeholder showing, layering allowed} of theMaster, {true, false, false})

			-- guides
			set theSlide to make new slide at end of slides of theDocument with properties {base slide:theMaster}
			set current slide of theDocument to shownSlide
			my check("no guides", {horizontal guides, vertical guides} of theSlide, {{}, {}})
			set horizontal guides of theSlide to {250.5, 100}
			set vertical guides of theSlide to {300}
			my check("set guides", {horizontal guides, vertical guides} of theSlide, {{100.0, 250.5}, {300.0}})
			set horizontal guides of theSlide to {250.5}
			my check("guides taken away", {horizontal guides, vertical guides} of theSlide, {{250.5}, {300.0}})
			set vertical guides of theSlide to {}
			my check("no vertical guides", vertical guides of theSlide, {})
			set masterGuides to vertical guides of theMaster
			set vertical guides of theMaster to masterGuides & {512}
			my check("guides of a master", count of vertical guides of theMaster, (count of masterGuides) + 1)
			set vertical guides of theMaster to masterGuides
			my check("guides of a master set back", vertical guides of theMaster, masterGuides)
			-- The guides of another slide, as a script reads them.
			set vertical guides of theSlide to masterGuides & {512}
			set horizontal guides of theMaster to horizontal guides of theSlide
			set vertical guides of theSlide to vertical guides of theMaster
			my check("guides copied", {horizontal guides of theMaster, vertical guides of theSlide}, {horizontal guides of theSlide, masterGuides})
			set horizontal guides of theMaster to {}
			try
				set horizontal guides of theSlide to {"top"}
				error "Keynote test failed: a guide that isn't a number"
			on error message number errorNumber
				my checkFailed("a guide that isn't a number", errorNumber)
			end try

			-- Reapply Master
			set titlePosition to position of default title item of theSlide
			set position of default title item of theSlide to {5, 5}
			set position of default body item of theSlide to {5, 300}
			reapply master {default title item of theSlide}
			my check("reapply master to an item", {position of default title item of theSlide, position of default body item of theSlide}, {titlePosition, {5, 300}})
			reapply master theSlide
			my check("reapply master to a slide", position of default body item of theSlide, position of default body item of theMaster)
			try
				reapply master theMaster
				error "Keynote test failed: master reapplied to a master"
			on error message number errorNumber
				my checkFailed("master reapplied to a master", errorNumber)
			end try
			my check("current slide kept by reapply", current slide of theDocument, shownSlide)

			-- placeholders and their tags
			set quoteMaster to master slide "Quote" of theDocument
			set quoteSlide to make new slide at end of slides of theDocument with properties {base slide:quoteMaster}
			set current slide of theDocument to shownSlide
			set masterTags to placeholder tag of every text item of quoteMaster
			my check("placeholders of a master", {count of masterTags, placeholder of every text item of quoteMaster}, {2, {true, true}})
			my check("placeholders of a slide", {placeholder tag of every text item of quoteSlide, placeholder of every text item of quoteSlide}, {masterTags, {true, true}})
			my check("title and body aren't tagged", {placeholder tag, placeholder} of default title item of theSlide, {missing value, false})
			set placeholder tag of text item 1 of quoteMaster to "Quotation"
			my check("rename a tag", {placeholder tag of text item 1 of quoteMaster, placeholder tag of text item 1 of quoteSlide}, {"Quotation", "Quotation"})
			try
				set placeholder tag of text item 1 of quoteMaster to item 2 of masterTags
				error "Keynote test failed: a tag used twice"
			on error message number errorNumber
				my checkFailed("a tag used twice", errorNumber)
			end try
			set placeholder tag of text item 1 of quoteMaster to item 1 of masterTags
			my check("tag set back", placeholder tag of every text item of quoteSlide, masterTags)
			try
				set placeholder tag of text item 1 of quoteSlide to "Mine"
				error "Keynote test failed: tag set on a slide"
			on error message number errorNumber
				my checkFailed("tag set on a slide", errorNumber)
			end try
			try
				set placeholder of text item 1 of quoteSlide to false
				error "Keynote test failed: text placeholder undone on a slide"
			on error message number errorNumber
				my checkFailed("text placeholder undone on a slide", errorNumber)
			end try
			tell theMaster to set theShape to make new shape with properties {position:{50, 50}, width:80, height:80}
			my check("an ordinary item", {placeholder, placeholder tag} of theShape, {false, missing value})
			set placeholder of theShape to true
			my check("define as text placeholder", {placeholder, placeholder tag} of theShape, {true, "Text"})
			set placeholder tag of theShape to "Box"
			my check("tag of a new placeholder", placeholder tag of theShape, "Box")
			set placeholder tag of theShape to missing value
			my check("tag taken away", {placeholder, placeholder tag} of theShape, {false, missing value})
			set placeholder tag of theShape to "Box"
			my check("defined by its tag", {placeholder, placeholder tag} of theShape, {true, "Box"})
			set placeholder of theShape to false
			tell theMaster to set theImage to make new image with properties {file:POSIX file imagePath}
			set placeholder of theImage to true
			my check("define as media placeholder", {placeholder, placeholder tag} of theImage, {true, "Media"})
			set placeholder of theImage to false
			my check("media placeholder undone", {placeholder, placeholder tag} of theImage, {false, missing value})
			tell theMaster to set theTable to make new table with properties {row count:2, column count:2}
			try
				set placeholder of theTable to true
				error "Keynote test failed: a table made a placeholder"
			on error message number errorNumber
				my checkFailed("a table made a placeholder", errorNumber)
			end try
			delete theTable
			delete theImage
			delete theShape
			delete quoteSlide
			delete theSlide
			my check("current slide kept", current slide of theDocument, shownSlide)
		end using terms from
	end tell
end testLayout

on testBuilds(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to slide 3 of theDocument
			tell theSlide
				set shape1 to make new shape with properties {position:{100, 100}, width:100, height:100}
				set shape2 to make new shape with properties {position:{300, 100}, width:300, height:100, object text:"one" & return & "two"}
			end tell
			my check("no builds", count of builds of theSlide, 0)

			-- make
			set build1 to make new build at theSlide with properties {target:shape1, effect:"Dissolve"}
			my check("make build", build1, build 1 of theSlide)
			my check("build defaults", {kind, effect, trigger, delivery, index} of build 1 of theSlide, {build in, "Dissolve", on click, "All at Once", 1})
			my check("build target", target of build 1 of theSlide, shape 1 of theSlide)
			make new build at end of builds of theSlide with properties {target:shape2, kind:build in, effect:"move in", build duration:2.5, build delay:0.5, trigger:after previous build, delivery:"By Paragraph"}
			my check("make with properties", {kind, effect, build duration, build delay, trigger, delivery, index} of build 2 of theSlide, {build in, "Move In", 2.5, 0.5, after previous build, "By Paragraph", 2})
			make new build at theSlide with properties {target:shape1, kind:build out}
			my check("build out default effect", {kind, effect} of build 3 of theSlide, {build out, "Disappear"})
			tell theSlide to make new build with properties {target:shape1, kind:action, effect:"Pop"}
			my check("action build", {kind, effect} of build 4 of theSlide, {action, "Pop"})
			my check("effects in order", effect of every build of theSlide, {"Dissolve", "Move In", "Disappear", "Pop"})
			set theProperties to properties of build 2 of theSlide
			my check("build properties", {class, effect, target} of theProperties, {build, "Move In", shape 2 of theSlide})
			-- Of several slides: a list for each slide.
			set buildsBefore to count of builds of theSlide
			set firstNew to (count of slides of theDocument) + 1
			repeat 2 times
				set otherSlide to make new slide at end of theDocument
				tell otherSlide to make new build with properties {target:(make new shape), effect:"Dissolve"}
			end repeat
			delete every build of slides firstNew thru (firstNew + 1) of theDocument
			my check("builds of several slides deleted", {count of builds of slide firstNew of theDocument, count of builds of slide (firstNew + 1) of theDocument, count of builds of theSlide}, {0, 0, buildsBefore})
			delete slides firstNew thru (firstNew + 1) of theDocument

			-- errors
			try
				make new build at theSlide with properties {target:shape1, effect:"Nonsense"}
				error "Keynote test failed: unknown effect accepted"
			on error message number errorNumber
				my checkFailed("unknown effect", errorNumber)
				if message does not contain "Dissolve" then error "Keynote test failed: unknown effect doesn't list the effects"
			end try
			try
				make new build at theSlide with properties {target:shape1, kind:action}
				error "Keynote test failed: action without effect accepted"
			on error message number errorNumber
				if errorNumber is not -1701 then my checkFailed("action without effect", errorNumber)
			end try
			try
				make new build at theSlide with properties {effect:"Dissolve"}
				error "Keynote test failed: build without target accepted"
			on error message number errorNumber
				my checkFailed("build without target", errorNumber)
			end try
			try
				make new build at theSlide with properties {target:shape 1 of slide 1 of theDocument}
				error "Keynote test failed: target on another slide accepted"
			on error message number errorNumber
				my checkFailed("target on another slide", errorNumber)
			end try
			try
				make new build at theSlide with properties {target:shape1, effect:"Pop"}
				error "Keynote test failed: second build in accepted"
			on error message number errorNumber
				my checkFailed("second build in", errorNumber)
			end try
			try
				make new build at theSlide with properties {target:shape2, kind:build out, effect:"Dissolve", delivery:"By Row"}
				error "Keynote test failed: a shape delivered by row"
			on error message number errorNumber
				my checkFailed("make a build delivered by row", errorNumber)
			end try
			my check("failed makes made nothing", count of builds of theSlide, 4)

			-- set
			set effect of build 1 of theSlide to "Wipe"
			set build duration of build 1 of theSlide to 3
			set build delay of build 1 of theSlide to 1.5
			my check("set effect, duration, delay", {effect, build duration, build delay} of build 1 of theSlide, {"Wipe", 3.0, 1.5})
			set trigger of build 2 of theSlide to with previous build
			my check("with previous build", trigger of build 2 of theSlide, with previous build)
			set trigger of build 2 of theSlide to on click
			my check("on click", trigger of build 2 of theSlide, on click)
			set trigger of build 1 of theSlide to after previous build
			my check("first build after the transition", trigger of build 1 of theSlide, after previous build)
			try
				set trigger of build 1 of theSlide to with previous build
				error "Keynote test failed: first build with previous build"
			on error message number errorNumber
				my checkFailed("first build with previous build", errorNumber)
			end try
			set delivery of build 2 of theSlide to "all at once"
			my check("delivery", delivery of build 2 of theSlide, "All at Once")
			try
				set delivery of build 1 of theSlide to "By Row"
				error "Keynote test failed: a shape delivered by row"
			on error message number errorNumber
				my checkFailed("a shape delivered by row", errorNumber)
			end try
			try
				set build duration of build 1 of theSlide to -1
				error "Keynote test failed: negative duration"
			on error message number errorNumber
				my checkFailed("negative duration", errorNumber)
			end try

			-- move
			set moved to move build 4 of theSlide to before build 2 of theSlide
			my check("move answers with the build", moved, build 2 of theSlide)
			my check("move before", effect of every build of theSlide, {"Wipe", "Pop", "Move In", "Disappear"})
			move build 3 of theSlide to beginning of builds of theSlide
			my check("move to beginning", effect of every build of theSlide, {"Move In", "Wipe", "Pop", "Disappear"})
			move build 1 of theSlide to end of builds of theSlide
			my check("move to end", effect of every build of theSlide, {"Wipe", "Pop", "Disappear", "Move In"})
			move build 4 of theSlide to after build 1 of theSlide
			my check("move after", effect of every build of theSlide, {"Wipe", "Move In", "Pop", "Disappear"})
			make new build at before build 1 of theSlide with properties {target:shape2, kind:action, effect:"Jiggle"}
			my check("make at a place", effect of every build of theSlide, {"Jiggle", "Wipe", "Move In", "Pop", "Disappear"})

			-- delete
			delete build 1 of theSlide
			my check("delete", effect of every build of theSlide, {"Wipe", "Move In", "Pop", "Disappear"})
			delete (every build of theSlide whose kind is action)
			my check("delete whose", effect of every build of theSlide, {"Wipe", "Move In", "Disappear"})
			delete every build of theSlide
			my check("delete every", count of builds of theSlide, 0)
			my check("master slides have no builds", count of builds of master slide 1 of theDocument, 0)

			-- the options of the effect
			make new build at theSlide with properties {target:shape1, effect:"Move In", direction:"top to bottom", bounce:false}
			my check("make with options", {direction, bounce, text delivery, text delivery order} of build 1 of theSlide, {"Top to Bottom", false, "By Object", missing value})
			my check("options the effect hasn't", {decay, repetitions, intensity, build scale, opacity, rotation angle, end position, motion path, acceleration, delivery start, delivery end} of build 1 of theSlide, {missing value, missing value, missing value, missing value, missing value, missing value, missing value, missing value, missing value, missing value, missing value})
			set direction of build 1 of theSlide to "Right to Left"
			set bounce of build 1 of theSlide to true
			set text delivery of build 1 of theSlide to "by word"
			set text delivery order of build 1 of theSlide to "From Center"
			my check("set options", {direction, bounce, text delivery, text delivery order} of build 1 of theSlide, {"Right to Left", true, "By Word", "From Center"})
			try
				set direction of build 1 of theSlide to "Nowhere"
				error "Keynote test failed: unknown direction"
			on error message number errorNumber
				my checkFailed("unknown direction", errorNumber)
				if message does not contain "Left to Right" then error "Keynote test failed: unknown direction doesn't list the directions"
			end try
			set text delivery of build 1 of theSlide to "By Object"
			try
				set text delivery order of build 1 of theSlide to "Random"
				error "Keynote test failed: order of text delivered by object"
			on error message number errorNumber
				my checkFailed("order of text delivered by object", errorNumber)
			end try
			make new build at theSlide with properties {target:shape1, kind:build out, effect:"Disappear"}
			my check("an effect without options", {direction, bounce, text delivery} of build 2 of theSlide, {missing value, missing value, missing value})
			try
				set bounce of build 2 of theSlide to true
				error "Keynote test failed: an option the effect hasn't"
			on error message number errorNumber
				my checkFailed("an option the effect hasn't", errorNumber)
			end try
			delete build 2 of theSlide
			make new build at theSlide with properties {target:shape1, kind:action, effect:"Rotate", direction:"Counterclockwise", rotation angle:720, acceleration:"ease in"}
			my check("rotate", {direction, rotation angle, acceleration} of build 2 of theSlide, {"Counterclockwise", 720.0, "Ease In"})
			make new build at theSlide with properties {target:shape1, kind:action, effect:"Scale", build scale:75}
			my check("scale", {build scale, acceleration} of build 3 of theSlide, {75.0, "Ease Both"})
			make new build at theSlide with properties {target:shape1, kind:action, effect:"Opacity", opacity:20}
			my check("opacity", opacity of build 4 of theSlide, 20.0)
			make new build at theSlide with properties {target:shape1, kind:action, effect:"Move", end position:{400, 300}}
			my check("move", end position of build 5 of theSlide, {400, 300})
			set end position of build 5 of theSlide to {350, 250}
			my check("set end position", end position of build 5 of theSlide, {350, 250})
			make new build at theSlide with properties {target:shape1, kind:action, effect:"Jiggle", intensity:"large"}
			my check("jiggle", intensity of build 6 of theSlide, "Large")
			make new build at theSlide with properties {target:shape1, kind:action, effect:"Bounce", repetitions:7, decay:false}
			my check("bounce", {repetitions, decay} of build 7 of theSlide, {7, false})
			make new build at theSlide with properties {target:shape1, kind:action, effect:"Pulse", build scale:150}
			my check("pulse", build scale of build 8 of theSlide, 150.0)
			repeat with theCase in {{"repetitions", 1000}, {"pulse", 99}, {"intensity", "huge"}, {"opacity", 120}}
				try
					if item 1 of theCase is "repetitions" then set repetitions of build 7 of theSlide to item 2 of theCase
					if item 1 of theCase is "pulse" then set build scale of build 8 of theSlide to item 2 of theCase
					if item 1 of theCase is "intensity" then set intensity of build 6 of theSlide to item 2 of theCase
					if item 1 of theCase is "opacity" then set opacity of build 4 of theSlide to item 2 of theCase
					error "Keynote test failed: " & item 1 of theCase & " out of range"
				on error message number errorNumber
					my checkFailed(item 1 of theCase & " out of range", errorNumber)
				end try
			end repeat
			delete (every build of theSlide whose kind is action)

			-- the path of a Move action, through points or from a line
			tell theSlide to set pathLine to make new line with properties {start point:{300, 300}, end point:{600, 500}}
			make new build at theSlide with properties {target:shape1, kind:action, effect:"Move"}
			my check("motion path", motion path of build 2 of theSlide, {{150, 150}, {300, 150}})
			set motion path of build 2 of theSlide to {{0, 0}, {100, 0}, {100, 100}}
			my check("motion path through points", {motion path, end position} of build 2 of theSlide, {{{150, 150}, {250, 150}, {250, 250}}, {200, 200}})
			set motion path of build 2 of theSlide to pathLine
			my check("motion path from a line", {motion path, end position} of build 2 of theSlide, {{{150, 150}, {450, 350}}, {400, 300}})
			my check("item stays for a motion path", position of shape1, {100, 100})
			try
				set motion path of build 2 of theSlide to {{1, 1}}
				error "Keynote test failed: motion path of one point"
			on error message number errorNumber
				my checkFailed("motion path of one point", errorNumber)
			end try
			try
				set motion path of build 1 of theSlide to pathLine
				error "Keynote test failed: motion path of a build in"
			on error message number errorNumber
				my checkFailed("motion path of a build in", errorNumber)
			end try
			-- Make Motion Path from Shape takes the item to the start of the path.
			tell theSlide to set shape3 to make new shape with properties {position:{700, 100}, width:50, height:50}
			make new build at theSlide with properties {target:shape3, kind:action, motion path:pathLine}
			my check("make with a motion path", {effect, motion path} of build 3 of theSlide, {"Move", {{300, 300}, {600, 500}}})
			my check("item moved to the start of the path", position of shape 3 of theSlide, {275, 275})
			delete (every build of theSlide whose kind is action)
			delete shape 3 of theSlide
			delete pathLine

			-- steps
			make new build at theSlide with properties {target:shape2, effect:"Dissolve", delivery:"By Paragraph"}
			my check("steps", {count of build steps of build 2 of theSlide, delivery start of build 2 of theSlide, delivery end of build 2 of theSlide}, {2, 1, 2})
			my check("steps of a build all at once", order of every build step of build 1 of theSlide, {1})
			my check("step properties", properties of build step 2 of build 2 of theSlide, {class:build step, index:2, trigger:on click, build delay:0.0, order:3})
			set trigger of build step 2 of build 2 of theSlide to after previous build
			set build delay of build step 2 of build 2 of theSlide to 1.5
			my check("set step", {trigger, build delay} of build step 2 of build 2 of theSlide, {after previous build, 1.5})
			my check("the first step is the build's", {trigger, build delay} of build 2 of theSlide, {on click, 0.0})
			set order of build step 1 of build 2 of theSlide to 1
			my check("step order", {effect of every build of theSlide, order of every build step of build 1 of theSlide}, {{"Dissolve", "Move In"}, {1, 3}})
			try
				set order of build step 2 of build 1 of theSlide to 1
				error "Keynote test failed: a step before the one before it"
			on error message number errorNumber
				my checkFailed("a step before the one before it", errorNumber)
			end try
			move build 2 of theSlide to beginning of builds of theSlide
			my check("move a build with its steps apart", {effect of every build of theSlide, order of every build step of build 2 of theSlide}, {{"Move In", "Dissolve"}, {2, 3}})
			set delivery start of build 2 of theSlide to 2
			my check("delivery start", {delivery start, delivery end, count of build steps} of build 2 of theSlide, {2, 2, 1})
			try
				set delivery end of build 2 of theSlide to 1
				error "Keynote test failed: delivery end before the start"
			on error message number errorNumber
				my checkFailed("delivery end before the start", errorNumber)
			end try
			delete every build of theSlide

			-- Moving a build keeps the steps of the others where they are and as they are: here those of a build by
			-- paragraph that starts at its second paragraph, around the step of another build.
			tell theSlide
				set textShape to make new shape with properties {position:{50, 400}, width:300, height:200, object text:"One" & return & "Two" & return & "Three"}
				set outShape to make new shape with properties {position:{400, 400}, width:100, height:100}
				set turnShape to make new shape with properties {position:{550, 400}, width:100, height:100}
			end tell
			make new build at theSlide with properties {target:textShape, effect:"Dissolve", delivery:"By Paragraph"}
			make new build at theSlide with properties {target:outShape, kind:build out, effect:"Dissolve"}
			make new build at theSlide with properties {target:turnShape, kind:action, effect:"Rotate"}
			set delivery start of build 1 of theSlide to 2
			set trigger of build step 2 of build 1 of theSlide to after previous build
			set build delay of build step 2 of build 1 of theSlide to 0.5
			set order of build step 1 of build 2 of theSlide to 2
			my check("steps around another build", order of every build step of every build of theSlide, {{1, 3}, {2}, {4}})
			move build 3 of theSlide to before build 1 of theSlide
			my check("a build moved before them", {effect of every build of theSlide, order of every build step of every build of theSlide}, {{"Rotate", "Dissolve", "Dissolve"}, {{1}, {2, 4}, {3}}})
			my check("their steps as they were", {trigger of every build step of build 2 of theSlide, build delay of every build step of build 2 of theSlide, delivery start of build 2 of theSlide}, {{on click, after previous build}, {0.0, 0.5}, 2})
			move build 1 of theSlide to end of builds of theSlide
			my check("a build moved after them", order of every build step of every build of theSlide, {{1, 3}, {2}, {4}})
			delete every build of theSlide
			delete turnShape
			delete outShape
			delete textShape
		end using terms from
	end tell
end testBuilds

on testComments(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to slide 3 of theDocument
			set itemCount to count of iWork items of theSlide
			set comment1 to make new comment at theSlide with properties {text:"First note"}
			my check("make comment", comment1, comment 1 of theSlide)
			tell theSlide to make new comment with properties {text:"Second", position:{300, 200}, width:150, height:90, author:"Someone Else"}
			make new comment at end of comments of theSlide
			my check("comments", text of every comment of theSlide, {"First note", "Second", ""})
			my check("comment geometry", {position, width, height, author} of comment 2 of theSlide, {{300, 200}, 150, 90, "Someone Else"})
			my check("comments aren't items", count of iWork items of theSlide, itemCount)
			set theProperties to properties of comment 1 of theSlide
			my check("comment properties", {class, position, width, highlighted text} of theProperties, {comment, {40, 40}, 200, missing value})
			set theDate to creation date of comment 1 of theSlide
			my check("creation date", class of theDate, date)
			if author of comment 1 of theSlide is "" then error "Keynote test failed: comment without author"

			set text of comment 3 of theSlide to "Third"
			set position of comment 1 of theSlide to {10, 20}
			set width of comment 1 of theSlide to 240
			set height of comment 1 of theSlide to 130
			my check("set comment", {text of comment 3 of theSlide, position of comment 1 of theSlide, width of comment 1 of theSlide, height of comment 1 of theSlide}, {"Third", {10, 20}, 240, 130})
			try
				set author of comment 1 of theSlide to "Nobody"
				error "Keynote test failed: author of a comment changed"
			on error message number errorNumber
				my checkFailed("author of a comment changed", errorNumber)
			end try
			try
				set width of comment 1 of theSlide to 2
				error "Keynote test failed: comment too narrow"
			on error message number errorNumber
				my checkFailed("comment too narrow", errorNumber)
			end try
			delete comment 2 of theSlide
			my check("delete comment", text of every comment of theSlide, {"First note", "Third"})
			delete every comment of theSlide
			my check("delete every comment", count of comments of theSlide, 0)
			-- Of every slide: a list for each slide.
			repeat with eachSlide in (get slides 1 thru 2 of theDocument)
				tell eachSlide to make new comment with properties {text:"To go"}
			end repeat
			delete every comment of every slide of theDocument
			my check("delete every comment of every slide", {count of comments of slide 1 of theDocument, count of comments of slide 2 of theDocument}, {0, 0})
			my check("items untouched", count of iWork items of theSlide, itemCount)

			-- An item has one comment at most, which isn't one of its slide's.
			tell theSlide to set theShape to make new shape
			set itemComment to make new comment at theShape with properties {text:"On the shape"}
			my check("make item comment", itemComment, comment 1 of theShape)
			my check("item comment", {text, position, highlighted text} of comment 1 of theShape, {"On the shape", missing value, missing value})
			my check("item comment isn't the slide's", count of comments of theSlide, 0)
			try
				make new comment at theShape with properties {text:"Again"}
				error "Keynote test failed: second comment on an item"
			on error message number errorNumber
				my checkFailed("second comment on an item", errorNumber)
			end try
			set text of comment 1 of theShape to "Changed"
			my check("set item comment", text of comment 1 of theShape, "Changed")
			tell theSlide to set theTable to make new table
			try
				make new comment at theTable with properties {text:"Cells have comments"}
				error "Keynote test failed: comment on a table"
			on error message number errorNumber
				my checkFailed("comment on a table", errorNumber)
				my check("a table's comments are on its cells", message contains "cells", true)
			end try
			delete theTable
			tell base slide of theSlide to set masterShape to make new shape
			make new comment at masterShape with properties {text:"On the master"}
			my check("comment on a master item", text of every comment of masterShape, {"On the master"})
			delete masterShape
			delete comment 1 of theShape
			my check("delete item comment", {count of comments of theShape, exists theShape}, {0, true})

			-- Under a scripting author, comments on the slide, on items and on text are by it.
			set theAuthor to author name
			make new comment at theSlide with properties {text:"By the user"}
			try
				set scripting author to "Scripting Author Test"
				make new comment at theSlide with properties {text:"By the script", position:{300, 40}}
				make new comment at theShape with properties {text:"On the shape"}
				set object text of theShape to "Some words"
				make new comment at word 2 of object text of theShape with properties {text:"On the text"}
				my check("comments under a scripting author", {author of every comment of theSlide, author of comment 1 of theShape, author of comment 1 of object text of theShape}, {{theAuthor, "Scripting Author Test"}, "Scripting Author Test", "Scripting Author Test"})
				set scripting author to missing value
			on error message number errorNumber
				set scripting author to missing value
				error message number errorNumber
			end try
			my check("author name kept", {author name, scripting author}, {theAuthor, missing value})
			delete every comment of theSlide
			delete theShape
		end using terms from
	end tell
end testComments

on testLinks(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to slide 3 of theDocument
			set theShape to shape 1 of theSlide
			my check("no link", link of theShape, missing value)
			repeat with aLink in {"http://www.apple.com/", "mailto:someone@example.com", "?slide=next", "?slide=previous", "?slide=first", "?slide=last", "?slide=2", "?action=retreat", "?action=exitpresentation"}
				set link of theShape to contents of aLink
				my check("item link " & aLink, link of theShape, contents of aLink)
			end repeat
			set link of theShape to "?slide=4"
			move slide 4 of theDocument to beginning of slides of theDocument
			my check("link follows its slide", link of shape 1 of slide 4 of theDocument, "?slide=1")
			move slide 1 of theDocument to end of slides of theDocument
			my check("link follows its slide back", link of shape 1 of slide 3 of theDocument, "?slide=4")
			try
				set link of theShape to "?slide=99"
				error "Keynote test failed: link to a slide that isn't there"
			on error message number errorNumber
				my checkFailed("link to a slide that isn't there", errorNumber)
			end try
			set theProperties to properties of theShape
			my check("link in properties", link of theProperties, "?slide=4")
			set link of theShape to missing value
			my check("link removed", link of theShape, missing value)

			-- text
			set object text of shape 2 of theSlide to "Go to the last slide or mail me"
			tell object text of shape 2 of theSlide
				set link of word 5 to "?slide=last"
				set link of word 6 to "?slide=2"
				set link of word 8 to "mailto:someone@example.com"
				set link of word 1 to "http://www.apple.com/"
				my check("text links", {link of word 5, link of word 6, link of word 8, link of word 1, link of word 2}, {"?slide=last", "?slide=2", "mailto:someone@example.com", "http://www.apple.com/", missing value})
				try
					set link of word 2 to "?slide=99"
					error "Keynote test failed: text link to a slide that isn't there"
				on error message number errorNumber
					my checkFailed("text link to a slide that isn't there", errorNumber)
				end try
				set link of word 6 to missing value
				my check("text link removed", link of word 6, missing value)
			end tell
		end using terms from
	end tell
end testLinks

on testMedia(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to slide 3 of theDocument
			set theMovie to make new movie at theSlide with properties {file name:POSIX file moviePath, position:{50, 300}, width:200, movie volume:40, repetition method:loop}
			my check("make movie", theMovie, movie 1 of theSlide)
			my check("movie properties", {file name, position, width, movie volume, repetition method} of movie 1 of theSlide, {"Fish.mov", {50, 300}, 200, 40, loop})
			set movie volume of movie 1 of theSlide to 70
			set repetition method of movie 1 of theSlide to loop back and forth
			my check("set movie", {movie volume, repetition method} of movie 1 of theSlide, {70, loop back and forth})
			tell theSlide to make new audio clip with properties {file name:POSIX file soundPath, clip volume:30}
			my check("make audio clip", {file name, clip volume, repetition method} of audio clip 1 of theSlide, {"Glass.aiff", 30, none})
			set clip volume of audio clip 1 of theSlide to 55
			my check("set clip volume", clip volume of audio clip 1 of theSlide, 55)
			-- reached as iWork items, as by their kinds
			set theClasses to class of iWork items of theSlide
			repeat with i from 1 to count of theClasses
				if item i of theClasses is movie then my check("movie as an iWork item", {movie volume, repetition method} of iWork item i of theSlide, {70, loop back and forth})
				if item i of theClasses is audio clip then my check("audio clip as an iWork item", clip volume of iWork item i of theSlide, 55)
			end repeat
			try
				make new movie at theSlide with properties {file name:POSIX file soundPath}
				error "Keynote test failed: a sound made into a movie"
			on error message number errorNumber
				my checkFailed("a sound made into a movie", errorNumber)
			end try
			try
				make new audio clip at theSlide with properties {file name:POSIX file "/etc/hosts"}
				error "Keynote test failed: a text file made into an audio clip"
			on error message number errorNumber
				my checkFailed("a text file made into an audio clip", errorNumber)
			end try
			try
				make new movie at theSlide
				error "Keynote test failed: a movie made from nothing"
			on error message number errorNumber
				if errorNumber is not -1701 then my checkFailed("a movie made from nothing", errorNumber)
			end try
			my check("media count", {count of movies of theSlide, count of audio clips of theSlide}, {1, 1})
			delete audio clip 1 of theSlide
			delete movie 1 of theSlide
			my check("media deleted", {count of movies of theSlide, count of audio clips of theSlide}, {0, 0})

			-- made from a file, like an image
			make new movie at theSlide with properties {file:POSIX file moviePath, width:100}
			make new audio clip at theSlide with properties {file:POSIX file soundPath}
			my check("made with file", {file name of movie 1 of theSlide, width of movie 1 of theSlide, file name of audio clip 1 of theSlide}, {"Fish.mov", 100, "Glass.aiff"})
			my checkSameFile("file of a movie", get file of movie 1 of theSlide, moviePath)
			my checkSameFile("file of an audio clip", get file of audio clip 1 of theSlide, soundPath)
			delete audio clip 1 of theSlide
			delete movie 1 of theSlide
		end using terms from
	end tell

	-- Optimize Movies for iOS: a ProRes movie is converted, one of H.264
	-- stays as it is.
	set proResPath to POSIX path of (path to temporary items) & "Keynote Test ProRes.mov"
	my makeProResMovie(proResPath)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to slide 3 of theDocument
			set theMovie to make new movie at theSlide with properties {file:POSIX file proResPath}
			my check("a ProRes movie", my movieSize(POSIX path of (get file of theMovie)), "640 480 apcn")
			optimize movies {theMovie}
			my check("optimize a movie", my movieSize(POSIX path of (get file of movie 1 of theSlide)) does not contain "apcn", true)
			delete movie 1 of theSlide
			make new movie at theSlide with properties {file:POSIX file proResPath}
			make new movie at theSlide with properties {file:POSIX file moviePath}
			optimize movies theDocument
			my check("optimize the movies of a document", {my movieSize(POSIX path of (get file of movie 1 of theSlide)) does not contain "apcn", name of (info for (get file of movie 2 of theSlide))}, {true, "Fish.mov"})
			try
				optimize movies {theSlide}
				error "Keynote test failed: a slide optimized"
			on error message number errorNumber
				my checkFailed("a slide optimized", errorNumber)
			end try
			delete every movie of theSlide
		end using terms from
	end tell
	do shell script "rm -f " & quoted form of proResPath
end testMedia

-- A second of Fish.mov, in ProRes.
on makeProResMovie(thePath)
	do shell script "rm -f " & quoted form of thePath & "; /usr/bin/python -c 'import sys, time
from AVFoundation import AVURLAsset, AVAssetExportSession
from Foundation import NSURL
asset = AVURLAsset.alloc().initWithURL_options_(NSURL.fileURLWithPath_(sys.argv[1]), None)
session = AVAssetExportSession.alloc().initWithAsset_presetName_(asset, \"AVAssetExportPresetAppleProRes422LPCM\")
session.setOutputURL_(NSURL.fileURLWithPath_(sys.argv[2]))
session.setOutputFileType_(\"com.apple.quicktime-movie\")
session.setTimeRange_(((0, 600, 1, 0), (600, 600, 1, 0)))
done = []
session.exportAsynchronouslyWithCompletionHandler_(lambda: done.append(1))
while not done: time.sleep(0.1)' " & quoted form of moviePath & " " & quoted form of thePath
end makeProResMovie

-- The presenter notes are rich text like any other.
on testNotes(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to slide 2 of theDocument
			set shownSlide to current slide of theDocument
			set selection of theDocument to {}
			set presenter notes of theSlide to "Hello notes" & return & "second paragraph"
			my check("paragraphs of notes", count of paragraphs of presenter notes of theSlide, 2)
			my check("paragraph of notes", (paragraph 2 of presenter notes of theSlide) as text, "second paragraph")
			set bold of word 1 of presenter notes of theSlide to true
			my check("formatting of notes", {bold of word 1 of presenter notes of theSlide, bold of word 2 of presenter notes of theSlide}, {true, false})
			make new paragraph at end of presenter notes of theSlide with data "third"
			my check("make paragraph in notes", {count of paragraphs of presenter notes of theSlide, (paragraph 3 of presenter notes of theSlide) as text}, {3, "third"})
			set word 1 of presenter notes of theSlide to "Goodbye"
			my check("set word of notes", (paragraph 1 of presenter notes of theSlide) as text, "Goodbye notes")
			my check("runs of notes", bold of attribute run 1 of presenter notes of theSlide, true)

			-- a range of words or paragraphs answers for each of its elements
			my check("property of a range of words", bold of words 1 thru 2 of presenter notes of theSlide, {true, false})
			my check("property of a range of paragraphs", length of paragraphs 1 thru 3 of presenter notes of theSlide, {13, 16, 5})
			set alignment of paragraph 2 of presenter notes of theSlide to right
			set theAlignments to alignment of paragraphs 1 thru 3 of presenter notes of theSlide
			my check("alignment of a range of paragraphs", {count of theAlignments, item 2 of theAlignments, item 1 of theAlignments is item 3 of theAlignments, item 1 of theAlignments is right}, {3, right, true, false})
			set theProperties to properties of paragraphs 1 thru 2 of presenter notes of theSlide
			my check("properties of a range of paragraphs", {class of theProperties, count of theProperties, length of item 2 of theProperties}, {list, 2, 16})
			my check("words of a range of paragraphs", words of paragraphs 1 thru 2 of presenter notes of theSlide, {{"Goodbye", "notes"}, {"second", "paragraph"}})
			my check("count of words of a range of paragraphs", count of words of paragraphs 1 thru 2 of presenter notes of theSlide, 4)
			-- and is set as one stretch, with what is between its elements
			set italic of words 1 thru 2 of paragraph 2 of presenter notes of theSlide to true
			my check("set a property of a range of words", {italic of words 1 thru 2 of paragraph 2 of presenter notes of theSlide, italic of character 7 of paragraph 2 of presenter notes of theSlide, italic of paragraph 3 of presenter notes of theSlide}, {{true, true}, true, false})

			-- a range of characters of the notes is one stretch of text
			my check("characters of notes", (get characters 9 thru 13 of presenter notes of theSlide), {"n", "o", "t", "e", "s"})
			set theRange to a reference to characters 9 thru 13 of presenter notes of theSlide
			my check("range of notes", {character offset of theRange, length of theRange}, {9, 5})
			set theProperties to properties of theRange
			my check("properties of a range of notes", {class of theProperties, length of theProperties}, {rich text, 5})
			my check("words of a range of notes", {words of theRange, count of words of theRange, count of characters of theRange}, {{"notes"}, 1, 5})
			set word 1 of theRange to "remarks"
			my check("set word of a range of notes", (paragraph 1 of presenter notes of theSlide) as text, "Goodbye remarks")
			set italic of characters 9 thru 15 of presenter notes of theSlide to true
			my check("format a range of notes", {italic of word 1 of presenter notes of theSlide, italic of word 2 of presenter notes of theSlide}, {false, true})
			make new paragraph at after characters 1 thru 7 of presenter notes of theSlide with data "inserted"
			my check("make after a range of notes", {count of paragraphs of presenter notes of theSlide, (paragraph 2 of presenter notes of theSlide) as text}, {5, "inserted"})
			delete characters 1 thru 7 of presenter notes of theSlide
			my check("delete a range of notes", {count of paragraphs of presenter notes of theSlide, (paragraph 1 of presenter notes of theSlide) as text, (paragraph 3 of presenter notes of theSlide) as text}, {5, "", " remarks"})
			-- the notes deleted: they are emptied, and the slide keeps them
			set savedNotes to presenter notes of theSlide
			set slideCount to count of slides of theDocument
			delete presenter notes of theSlide
			my check("delete the notes", {presenter notes of theSlide as text, count of slides of theDocument}, {"", slideCount})
			set presenter notes of theSlide to savedNotes

			-- changing text doesn't take the window to it
			my check("current slide kept by changes to notes", current slide of theDocument, shownSlide)
			my check("selection kept by changes to notes", selection of theDocument, {shownSlide})
			set selection of theDocument to word 2 of object text of shape 2 of slide 3 of theDocument
			set theText to selection of theDocument
			my check("text selected just after changes to notes", {character offset of theText, length of theText}, {4, 2})
		end using terms from
	end tell
end testNotes

-- Export takes the options of the Export panel: the presenter notes in a
-- PDF, the skipped slides in a PDF and in slide images; and those of the
-- Print panel: handouts, a grid or an outline, slide numbers, the date, a
-- range of slides.
on testExport(theDocument)
	set exportFolder to POSIX path of (path to temporary items) & "Keynote Test Export/"
	do shell script "rm -rf " & quoted form of exportFolder & "; mkdir -p " & quoted form of exportFolder
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set presenter notes of slide 1 of theDocument to "Notes to export"
			set skipped of slide 3 of theDocument to true
			export theDocument to POSIX file (exportFolder & "notes.pdf") as PDF with properties {export style:SlideWithNotes}
			export theDocument to POSIX file (exportFolder & "slides.pdf") as PDF with properties {export style:IndividualSlides}
			export theDocument to POSIX file (exportFolder & "all.pdf") as PDF with properties {export style:SlideWithNotes, skipped slides:true}
			export theDocument to POSIX file (exportFolder & "handouts.pdf") as PDF with properties {export style:Handouts, slides per page:2, presenter notes:true}
			export theDocument to POSIX file (exportFolder & "grid.pdf") as PDF with properties {export style:grid, slides per page:2, slide numbers:true, date:true}
			export theDocument to POSIX file (exportFolder & "outline.pdf") as PDF with properties {export style:Outline}
			export theDocument to POSIX file (exportFolder & "range.pdf") as PDF with properties {slide range:{1, 2}, PDF image quality:Best}
			export theDocument to POSIX file (exportFolder & "locked.pdf") as PDF with properties {export style:Handouts, password:"secret", password hint:"A word"}
			-- A folder is no file to write over.
			do shell script "mkdir -p " & quoted form of (exportFolder & "folder") & "; touch " & quoted form of (exportFolder & "folder/kept")
			try
				export theDocument to POSIX file (exportFolder & "folder") as PDF with properties {export style:Handouts}
				error "Keynote test failed: a printed PDF exported over a folder"
			on error message number errorNumber
				if message starts with "Keynote test failed" then error message
			end try
			my check("a folder kept", (do shell script "ls " & quoted form of (exportFolder & "folder")), "kept")
			try
				export theDocument to POSIX file (exportFolder & "five.pdf") as PDF with properties {export style:grid, slides per page:5}
				error "Keynote test failed: a grid of 5 slides per page exported"
			on error message number errorNumber
				my checkFailed("a grid of 5 slides per page exported", errorNumber)
			end try
			try
				export theDocument to POSIX file (exportFolder & "nine.pdf") as PDF with properties {slide range:{2, 9}}
				error "Keynote test failed: slides 2 to 9 of 4 exported"
			on error message number errorNumber
				my checkFailed("slides 2 to 9 of 4 exported", errorNumber)
			end try
			try
				export theDocument to POSIX file (exportFolder & "range.pptx") as Microsoft PowerPoint with properties {slide range:{1, 2}}
				error "Keynote test failed: PowerPoint of a range of slides"
			on error message number errorNumber
				my checkFailed("PowerPoint of a range of slides", errorNumber)
			end try
			export theDocument to POSIX file (exportFolder & "images") as slide images with properties {image format:PNG}
			export theDocument to POSIX file (exportFolder & "all images") as slide images with properties {image format:PNG, skipped slides:true}
			export theDocument to POSIX file (exportFolder & "two images") as slide images with properties {image format:PNG, slide range:{1, 2}}
			export theDocument to POSIX file (exportFolder & "small.m4v") as QuickTime movie with properties {movie format:small}
			export theDocument to POSIX file (exportFolder & "narrow.m4v") as QuickTime movie with properties {width:320}
			export theDocument to POSIX file (exportFolder & "low.mov") as QuickTime movie with properties {height:300, compression type:ProRes}
			set skipped of slide 3 of theDocument to false
			set presenter notes of slide 1 of theDocument to ""
		end using terms from
	end tell
	my check("PDF with notes", my pdfText(exportFolder & "notes.pdf"), "3 True")
	my check("PDF without notes", my pdfText(exportFolder & "slides.pdf"), "3 False")
	my check("PDF with skipped slides", my pdfText(exportFolder & "all.pdf"), "4 True")
	my check("handouts with notes, 2 slides a page", my pdfText(exportFolder & "handouts.pdf"), "2 True")
	my check("grid of 2 slides a page", my pdfText(exportFolder & "grid.pdf"), "2 False")
	my check("outline", my pdfText(exportFolder & "outline.pdf"), "1 False")
	my check("PDF of slides 1 to 2", my pdfText(exportFolder & "range.pdf"), "2 False")
	my check("PDF with a password", my pdfText(exportFolder & "locked.pdf"), "locked")
	my check("slide images", do shell script "ls " & quoted form of (exportFolder & "images") & " | wc -l | tr -d ' '", "3")
	my check("slide images with skipped slides", do shell script "ls " & quoted form of (exportFolder & "all images") & " | wc -l | tr -d ' '", "4")
	my check("images of slides 1 to 2", do shell script "ls " & quoted form of (exportFolder & "two images") & " | wc -l | tr -d ' '", "2")
	my check("small movie", my movieSize(exportFolder & "small.m4v"), "480 360")
	my check("movie 320 wide", my movieSize(exportFolder & "narrow.m4v"), "320 240")
	my check("ProRes movie 300 high", my movieSize(exportFolder & "low.mov"), "400 300 apcn")
	do shell script "rm -rf " & quoted form of exportFolder
end testExport

-- The Document inspector: the presentation type, the delays of a
-- self-playing slideshow, and the soundtrack.
on testPresentation(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			my check("presentation defaults", {presentation type, transition delay, build delay, soundtrack files, soundtrack playback} of theDocument, {normal, 5.0, 2.0, {}, off})
			set presentation type of theDocument to self playing
			set transition delay of theDocument to 3.5
			set build delay of theDocument to 1
			my check("self playing", {presentation type, transition delay, build delay} of theDocument, {self playing, 3.5, 1.0})
			set presentation type of theDocument to links only
			my check("links only", presentation type of theDocument, links only)
			try
				set build delay of theDocument to -1
				error "Keynote test failed: negative delay"
			on error message number errorNumber
				my checkFailed("negative delay", errorNumber)
			end try
			set soundtrack files of theDocument to {POSIX file soundPath, POSIX file "/System/Library/Sounds/Ping.aiff"}
			my check("soundtrack", {count of soundtrack files of theDocument, soundtrack playback of theDocument, soundtrack volume of theDocument}, {2, play once, 100})
			my checkSameFile("soundtrack file", item 1 of (get soundtrack files of theDocument), soundPath)
			set soundtrack playback of theDocument to loop
			set soundtrack volume of theDocument to 40
			my check("soundtrack options", {soundtrack playback, soundtrack volume} of theDocument, {loop, 40})
			try
				set soundtrack files of theDocument to {POSIX file imagePath}
				error "Keynote test failed: picture in the soundtrack"
			on error message number errorNumber
				my checkFailed("picture in the soundtrack", errorNumber)
			end try
			try
				set soundtrack volume of theDocument to 101
				error "Keynote test failed: soundtrack volume 101"
			on error message number errorNumber
				my checkFailed("soundtrack volume 101", errorNumber)
			end try
			set soundtrack files of theDocument to {}
			set presentation type of theDocument to normal
			my check("no soundtrack", {count of soundtrack files of theDocument, presentation type of theDocument}, {0, normal})

			-- Play > Clear Recording
			my check("not recorded", recorded of theDocument, false)
			set recorded of theDocument to false
			try
				set recorded of theDocument to true
				error "Keynote test failed: a recording made by a script"
			on error message number errorNumber
				my checkFailed("a recording made by a script", errorNumber)
			end try
		end using terms from
	end tell

	-- The exit password of slideshows (Preferences > Slideshow). One that is
	-- there already is left as it is; one made here is taken away again, as
	-- Keynote has no way to.
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set wasRequired to exit password required
			set hadPassword to true
			try
				set exit password required to true
			on error message number errorNumber
				my checkFailed("exit password required without a password", errorNumber)
				set hadPassword to false
			end try
			set exit password required to wasRequired
			try
				change exit password to ""
				error "Keynote test failed: empty exit password"
			on error message number errorNumber
				my checkFailed("empty exit password", errorNumber)
			end try
			if not hadPassword then change exit password to "Keynote Test"
			set exit password required to true
			my check("exit password required", exit password required, true)
			set exit password required to false
			my check("exit password not required", exit password required, false)
			set exit password required to wasRequired
		end using terms from
	end tell
	if not hadPassword then
		do shell script "sleep 2; defaults delete com.apple.iWork.Keynote KNPlaybackPresentationPasswordToExitHashUserDefaultsKey; defaults delete com.apple.iWork.Keynote KNPlaybackPresentationPasswordToExitSaltUserDefaultsKey"
		tell application "Keynote"
			using terms from script "Keynote Scripting"
				try
					set exit password required to true
					set exit password required to false
					error "Keynote test failed: exit password left behind"
				on error message number errorNumber
					my checkFailed("exit password left behind", errorNumber)
				end try
			end using terms from
		end tell
	end if
end testPresentation

-- The width and height of a movie's picture, and its compression if it
-- isn't H.264.
on movieSize(thePath)
	return do shell script "/usr/bin/python -c 'import sys
from AVFoundation import AVAsset, AVMediaTypeVideo
from Foundation import NSURL
track = AVAsset.assetWithURL_(NSURL.fileURLWithPath_(sys.argv[1])).tracksWithMediaType_(AVMediaTypeVideo)[0]
codec = \"apcn\" if \"apcn\" in str(track.formatDescriptions()[0]) else \"\"
print (\"%d %d %s\" % (track.naturalSize().width, track.naturalSize().height, codec)).strip()' " & quoted form of thePath
end movieSize

-- The number of pages of a PDF, and whether it shows the notes; or that it
-- is locked with a password.
on pdfText(thePath)
	return do shell script "/usr/bin/python -c 'import sys
from Quartz import PDFDocument
from Foundation import NSURL
d = PDFDocument.alloc().initWithURL_(NSURL.fileURLWithPath_(sys.argv[1]))
print \"locked\" if d.isLocked() else \"%d %s\" % (d.pageCount(), u\"Notes to export\" in d.string())' " & quoted form of thePath
end pdfText

on testSelection(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to slide 3 of theDocument
			set selection of theDocument to {slide 1 of theDocument, slide 2 of theDocument}
			my check("slides selected", selection of theDocument, {slide 1 of theDocument, slide 2 of theDocument})
			my check("last slide selected is current", current slide of theDocument, slide 2 of theDocument)
			set selection of theDocument to slide 4 of theDocument
			my check("one slide selected", selection of theDocument, {slide 4 of theDocument})

			set selection of theDocument to {shape 1 of theSlide, shape 2 of theSlide}
			my check("items selected", selection of theDocument, {shape 1 of theSlide, shape 2 of theSlide})
			my check("items' slide is current", current slide of theDocument, slide 3 of theDocument)
			set selection of theDocument to shape 2 of theSlide
			my check("one item selected", selection of theDocument, {shape 2 of theSlide})

			set object text of shape 2 of theSlide to "Hello wide world"
			set selection of theDocument to word 2 of object text of shape 2 of theSlide
			-- (a range of characters, which is one stretch of text)
			set theText to selection of theDocument
			my check("word selected", {character offset of theText, length of theText, words of theText, count of words of theText}, {7, 4, {"wide"}, 1})
			set theProperties to properties of theText
			my check("properties of selected text", {class of theProperties, character offset of theProperties}, {rich text, 7})
			set selection of theDocument to {}
			set selection of theDocument to theText
			my check("selected text selected again", selection of theDocument, theText)
			set selection of theDocument to words 2 thru 3 of object text of shape 2 of theSlide
			set theText to selection of theDocument
			my check("words selected", {character offset of theText, length of theText}, {7, 10})
			set selection of theDocument to character 7 of object text of shape 2 of theSlide
			my check("character selected", selection of theDocument, a reference to character 7 of object text of shape 2 of theSlide)
			set selection of theDocument to object text of shape 2 of theSlide
			set theText to selection of theDocument
			my check("all text selected", {class of theText, length of theText}, {rich text, 16})

			-- the selected text, changed by way of the reference to it
			set selection of theDocument to words 2 thru 3 of object text of shape 2 of theSlide
			set theText to selection of theDocument
			set bold of theText to true
			tell object text of shape 2 of theSlide
				my check("selected text formatted", {bold of words 1 thru 3, count of attribute runs}, {{false, true, true}, 2})
			end tell
			set word 1 of theText to "big"
			my check("word of selected text set", object text of shape 2 of theSlide, "Hello big world")
			my check("the slide's text is still selected", current slide of theDocument, theSlide)
			set selection of theDocument to word 2 of object text of shape 2 of theSlide
			set theText to selection of theDocument
			make new word at after theText with data "!"
			my check("made after selected text", object text of shape 2 of theSlide, "Hello big! world")
			set selection of theDocument to characters 7 thru 10 of object text of shape 2 of theSlide
			set theText to selection of theDocument
			delete theText
			my check("selected text deleted", object text of shape 2 of theSlide, "Hello  world")

			-- a range of words is one stretch to make text beside, and to delete
			make new word at before words 1 thru 2 of object text of shape 2 of theSlide with data "Oh "
			my check("made before a range of words", object text of shape 2 of theSlide, "Oh Hello  world")
			delete words 1 thru 2 of object text of shape 2 of theSlide
			my check("range of words deleted", object text of shape 2 of theSlide, "  world")

			set selection of theDocument to {}
			my check("nothing selected on the slide", selection of theDocument, {slide 3 of theDocument})

			tell theSlide to make new table with properties {row count:3, column count:3}
			set selection of theDocument to table 1 of theSlide
			my check("table selected", selection of theDocument, {table 1 of theSlide})
			set selection of theDocument to range "B2:C3" of table 1 of theSlide
			set theCells to selection of theDocument
			my check("cells selected", theCells, range "B2:C3" of table 1 of theSlide)

			-- Properties and elements of the selection, directly: as they are of what it refers to.
			set value of (selection of theDocument) to 9
			my check("value of the selection", {value of cell "B2" of table 1 of theSlide, value of cell "C3" of table 1 of theSlide, value of cell "A1" of table 1 of theSlide}, {9.0, 9.0, missing value})
			my check("cells of the selection", {count cells of (selection of theDocument), value of cell 1 of (selection of theDocument)}, {4, 9.0})
			set object text of shape 2 of theSlide to "Hello wide world"
			set selection of theDocument to words 2 thru 3 of object text of shape 2 of theSlide
			set italic of (selection of theDocument) to true
			my check("italic of the selection", {italic of (selection of theDocument), italic of word 1 of object text of shape 2 of theSlide, italic of word 3 of object text of shape 2 of theSlide}, {true, false, true})
			my check("words of the selection", {word 1 of (selection of theDocument), count words of (selection of theDocument)}, {"wide", 2})
			-- Selected text follows its text when a script changes the text before it or in it.
			set selection of theDocument to word 2 of object text of shape 2 of theSlide
			set word 1 of object text of shape 2 of theSlide to "Goodbye"
			my check("selection after a word set before it", {(get selection of theDocument) as text, character offset of (get selection of theDocument)}, {"wide", 9})
			set word 2 of object text of shape 2 of theSlide to "narrow"
			my check("selection with its word changed", (get selection of theDocument) as text, "narrow")
			delete word 1 of object text of shape 2 of theSlide
			my check("selection after a word deleted before it", {(get selection of theDocument) as text, character offset of (get selection of theDocument)}, {"narrow", 2})
			set presenter notes of theSlide to "One two three"
			set selection of theDocument to word 3 of presenter notes of theSlide
			set word 1 of presenter notes of theSlide to "Eleven"
			my check("selected notes after a word set before them", (get selection of theDocument) as text, "three")
			-- Just the insertion point, in the notes or on the slide: a place, which make takes.
			set selection of theDocument to after word 1 of presenter notes of theSlide
			set thePlace to selection of theDocument
			make new word at thePlace with data "!"
			my check("making text at the insertion point in notes", presenter notes of theSlide as text, "Eleven! two three")
			set selection of theDocument to beginning of presenter notes of theSlide
			set thePlace to selection of theDocument
			make new word at thePlace with data "Oh, "
			my check("the beginning of the notes", presenter notes of theSlide as text, "Oh, Eleven! two three")
			-- (the notes have the keyboard now; text on the slide takes it from them)
			set selection of theDocument to after word 1 of object text of shape 2 of theSlide
			set thePlace to selection of theDocument
			make new character at thePlace with data "?"
			my check("the insertion point on the slide after the notes", object text of shape 2 of theSlide as text, " narrow? world")
			set selection of theDocument to word 2 of presenter notes of theSlide
			set selection of theDocument to word 2 of object text of shape 2 of theSlide
			my check("text on the slide selected after the notes", (get selection of theDocument) as text, "world")
			set selection of theDocument to word 2 of presenter notes of theSlide
			set selection of theDocument to {}
			my check("nothing selected after the notes", selection of theDocument, {theSlide})
			set selection of theDocument to {shape 1 of theSlide, shape 2 of theSlide}
			set opacity of (selection of theDocument) to 40
			my check("opacity of the selected items", {opacity of (selection of theDocument), opacity of shape 1 of theSlide}, {{40, 40}, 40})
			set selection of theDocument to {shape 1 of theSlide}
			my check("one selected item", opacity of (selection of theDocument), 40)
			set opacity of shape 1 of theSlide to 100
			set opacity of shape 2 of theSlide to 100
			set selection of theDocument to {}
			delete table 1 of theSlide

			-- master slides and their items are selected as the window edits
			-- master slides; a slide is selected out of that mode again
			set theMaster to master slide "Title & Bullets" of theDocument
			set selection of theDocument to theMaster
			my check("master slide selected", selection of theDocument, {theMaster})
			set selection of theDocument to {text item 1 of theMaster, text item 2 of theMaster}
			my check("items of a master slide selected", selection of theDocument, {text item 1 of theMaster, text item 2 of theMaster})
			tell theMaster to set masterText to make new text item with properties {object text:"Hello master world"}
			set selection of theDocument to word 2 of object text of masterText
			set theText to selection of theDocument
			my check("text of a master slide selected", {character offset of theText, length of theText}, {7, 6})
			set selection of theDocument to {}
			my check("nothing selected on the master slide", selection of theDocument, {theMaster})
			delete masterText
			set selection of theDocument to slide 3 of theDocument
			my check("slide selected after master slides", {selection of theDocument, current slide of theDocument}, {{slide 3 of theDocument}, slide 3 of theDocument})
			try
				set selection of theDocument to {theMaster, slide 1 of theDocument}
				error "Keynote test failed: a master slide and a slide selected"
			on error message number errorNumber
				my checkFailed("a master slide and a slide selected", errorNumber)
			end try
			try
				set current slide of theDocument to theMaster
				error "Keynote test failed: a master slide made current"
			on error message number errorNumber
				my checkFailed("a master slide made current", errorNumber)
			end try

			-- notes are selected in the notes pane, which is shown for them
			-- if it is hidden
			set presenter notes of theSlide to "Some notes here"
			set selection of theDocument to word 2 of presenter notes of theSlide
			set theText to selection of theDocument
			my check("text of notes selected", {character offset of theText, length of theText, theText as text, current slide of theDocument}, {6, 5, "notes", theSlide})
			set bold of (selection of theDocument) to true
			my check("bold of the selected notes", {bold of word 1 of presenter notes of theSlide, bold of word 2 of presenter notes of theSlide}, {false, true})
			set selection of theDocument to slide 3 of theDocument
			set presenter notes of theSlide to ""
			try
				set selection of theDocument to {shape 1 of theSlide, text item 1 of slide 1 of theDocument}
				error "Keynote test failed: items of two slides selected"
			on error message number errorNumber
				my checkFailed("items of two slides selected", errorNumber)
			end try
			try
				set selection of theDocument to 5
				error "Keynote test failed: a number selected"
			on error message number errorNumber
				my checkFailed("a number selected", errorNumber)
			end try
			-- a selection kept from before an item was deleted names the item
			tell theSlide to make new shape
			set selection of theDocument to {shape 1 of theSlide, shape 3 of theSlide}
			set theSelection to selection of theDocument
			delete shape 3 of theSlide
			try
				set selection of theDocument to theSelection
				error "Keynote test failed: a deleted item selected"
			on error message number errorNumber
				if errorNumber is not -1719 or message does not contain "shape 3 of slide 3" then error "Keynote test failed: the deleted item isn't named (" & message & ")"
			end try
			set selection of theDocument to slide 1 of theDocument
			set theProperties to properties of theDocument
			my check("selection in document properties", selection of theProperties, {slide 1 of theDocument})
		end using terms from
	end tell
end testSelection

-- The geometry of items is the same read from a slide that the window
-- isn't showing, and reading it doesn't show the slide.
on testGeometry(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to slide 3 of theDocument
			tell theSlide
				make new text item with properties {object text:"Some text that grows", position:{300, 300}}
				make new image with properties {file:POSIX file imagePath, position:{500, 100}, width:200}
				make new chart with properties {position:{600, 300}}
				make new line with properties {start point:{500, 600}, end point:{200, 650}}
				make new group with data {shape 1, text item 1}
			end tell
			set current slide of theDocument to slide 1 of theDocument
			set away to my geometryOf(theSlide)
			my check("reading geometry doesn't change the slide", current slide of theDocument, slide 1 of theDocument)
			set current slide of theDocument to theSlide
			set shown to my geometryOf(theSlide)
			my check("geometry on a slide that isn't current", away, shown)
			set current slide of theDocument to slide 1 of theDocument
			my check("line ends on a slide that isn't current", {start point, end point} of line 1 of theSlide, {{500, 600}, {200, 650}})

			-- the frame of a photo is what its mask shows
			set photoSlide to make new slide at end of slides of theDocument with properties {base slide:master slide "Photo" of theDocument}
			set current slide of theDocument to slide 1 of theDocument
			set away to {position, width, height} of image 1 of photoSlide
			set current slide of theDocument to photoSlide
			my check("photo on a slide that isn't current", away, {position, width, height} of image 1 of photoSlide)
			set current slide of theDocument to slide 1 of theDocument
			delete photoSlide
		end using terms from
	end tell
end testGeometry

-- A wide presentation is made with the size of its slides, in the theme's
-- wide variant; a theme set later suits the size, which stays.
-- Text.sdef's formatting, in the text of a slide: character shadows, tabs,
-- paragraph borders, list styles and misspelled words.
on testText(theDocument)
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theSlide to make new slide at end of slides of theDocument with properties {base slide:master slide "Blank" of theDocument}
			set theItem to make new text item at theSlide with properties {position:{100, 50}, width:500, object text:"Hello brave new world" & return & "Price 12.50" & return & "Third"}
			tell object text of theItem
				set shadow of word 1 to true
				set shadow blur of word 1 to 4
				my check("character shadow", {shadow of word 1, shadow blur of word 1, shadow of word 2}, {true, 4.0, false})
				set default tab spacing of paragraph 2 to 50
				set decimal tab character of paragraph 2 to ","
				my check("tabs", {default tab spacing of paragraph 2, decimal tab character of paragraph 2}, {50.0, ","})
				set paragraph border type of paragraph 2 to solid
				my check("paragraph border", {paragraph border type, paragraph border position} of paragraph 2, {solid, rule below})
				set paragraph border position of paragraph 2 to box around
				my check("border around", paragraph border position of paragraph 2, box around)
				set paragraph border type of paragraph 2 to no stroke
				set list style of paragraph 3 to list style "Bullet" of theDocument
				my check("list style", name of list style of paragraph 3, "Bullet")
			end tell
			set styleNames to name of every list style of theDocument
			my check("list styles", {styleNames contains "None", styleNames contains "Bullet", styleNames contains "Numbered"}, {true, true, true})
			set object text of theItem to "Thsi is a tset."
			tell object text of theItem
				my check("misspelled words", count of misspelled words, 2)
				my check("suggestions", (get suggestions of misspelled word 2) contains "test", true)
				set misspelled word 1 to "This"
				my check("misspelled word replaced", paragraph 1 as text, "This is a tset.")
			end tell
			delete theSlide
		end using terms from
	end tell
end testText

on testSize()
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set theDocument to make new document with properties {document theme:theme "White", width:1920, height:1080}
			try
				set theSlide to make new slide at end of slides of theDocument with properties {base slide:master slide "Title & Bullets" of theDocument}
				my check("wide document", {width of theDocument, height of theDocument, name of document theme of theDocument, id of document theme of theDocument}, {1920, 1080, "White", "Application/White/Wide"})
				set {x, y} to position of default title item of theSlide
				set titleWidth to width of default title item of theSlide
				if x + titleWidth / 2 < 940 or x + titleWidth / 2 > 980 or titleWidth < 1500 then error "Keynote test failed: title of a wide slide"
				my check("wide theme by its id", id of theme id "Application/White/Wide", "Application/White/Wide")
				-- items made without a position go in the middle of the slide,
				-- whatever part of it the window shows
				set blankSlide to make new slide at end of slides of theDocument with properties {base slide:master slide "Blank" of theDocument}
				tell blankSlide
					set theShape to make new shape with properties {width:100, height:100}
					set theTable to make new table with properties {row count:3, column count:3}
					set theLine to make new line
				end tell
				my check("shape in the middle", position of theShape, {910, 490})
				set {x, y} to position of theTable
				if x < 0 or y < 0 or (x + (width of theTable) / 2 - 960) > 30 or (y + (height of theTable) / 2 - 540) > 30 then error "Keynote test failed: table in the middle"
				my check("line in the middle", {start point, end point} of theLine, {{910, 540}, {1010, 540}})
				set document theme of theDocument to theme "Black"
				my check("theme set to a wide document", {width of theDocument, height of theDocument, id of document theme of theDocument}, {1920, 1080, "Application/Black/Wide"})
				set properties of theDocument to {width:1024, height:768}
				my check("size set", {width, height} of theDocument, {1024, 768})
				set document theme of theDocument to theme "White"
				my check("standard theme for a standard size", id of document theme of theDocument, "Application/White/Standard")
				try
					set width of theDocument to 100
					error "Keynote test failed: width of 100"
				on error message number errorNumber
					if errorNumber is not -10006 then my checkFailed("width of 100", errorNumber)
				end try
				my check("size kept", {width, height} of theDocument, {1024, 768})
			on error message number errorNumber
				close theDocument saving no
				error message number errorNumber
			end try
			close theDocument saving no
		end using terms from
	end tell
end testSize

on geometryOf(theSlide)
	set theGeometry to {}
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			repeat with anItem in (get every iWork item of theSlide)
				set end of theGeometry to {class of anItem, position of anItem, width of anItem, height of anItem}
				if class of anItem is line then set end of theGeometry to {start point of anItem, end point of anItem}
			end repeat
			tell group 1 of theSlide
				repeat with anItem in (get every iWork item)
					set end of theGeometry to {class of anItem, position of anItem, width of anItem, height of anItem, rotation of anItem}
				end repeat
			end tell
		end using terms from
	end tell
	return theGeometry
end geometryOf

-- File > Set Password and Change Password, saved and encrypted; File >
-- Advanced > Reduce File Size; and File > Save Theme.
on testFileMenu()
	set f to POSIX path of (path to temporary items) & "Keynote Test Password.key"
	set t to POSIX path of (path to temporary items) & "Keynote Test.kth"
	do shell script "rm -rf " & quoted form of f & " " & quoted form of t
	tell application "Keynote"
		using terms from script "Keynote Scripting"
			set E to make new document
			try
				my check("no password", {password protected of E, password hint of E}, {false, missing value})
				change password E to "abc123" hint "letters and numbers"
				my check("password set", {password protected of E, password hint of E}, {true, "letters and numbers"})
				try
					change password E to "x"
					error "Keynote test failed: password changed without the old one" number 9999
				on error message number n
					if n is 9999 then error message
				end try
				try
					change password E to "x" old password "wrong"
					error "Keynote test failed: password changed with a wrong old one" number 9999
				on error message number n
					if n is 9999 then error message
				end try
				change password E to "def456" old password "abc123"
				my check("password changed, hint kept", {password protected of E, password hint of E}, {true, "letters and numbers"})
				save E in POSIX file f
				set E to document 1
				my check("saved encrypted", do shell script "cat " & quoted form of (f & "/.iwph"), "letters and numbers")
				remove password E old password "def456"
				my check("password removed", {password protected of E, password hint of E}, {false, missing value})
				save E
				my check("saved plain", do shell script "test -e " & quoted form of (f & "/.iwph") & " && echo encrypted || echo plain", "plain")

				-- A picture far bigger than it is shown.
				set I to make new image at slide 1 of E with properties {file:POSIX file "/Library/Desktop Pictures/Zebras.jpg", position:{100, 300}, width:120}
				set saved to reduce file size E
				if saved ≤ 0 then error "Keynote test failed: reduce file size: nothing saved"
				my check("reduced already", reduce file size E, 0)
				my check("image as it was", width of I, 120)

				set theFile to save theme E in POSIX file t
				my check("theme file", {POSIX path of theFile, (do shell script "test -d " & quoted form of t & " && echo yes")}, {t, "yes"})
				try
					save theme E in POSIX file f
					error "Keynote test failed: theme file without .kth" number 9999
				on error message number n
					if n is 9999 then error message
				end try
				try
					save theme E name "a/b"
					error "Keynote test failed: theme name with a slash" number 9999
				on error message number n
					if n is 9999 then error message
				end try
				set theTemplate to save theme E name "Keynote Test Theme"
				try
					my check("theme in the Theme Chooser", name of every theme whose name is "Keynote Test Theme", {"Keynote Test Theme"})
					try
						save theme E name "Keynote Test Theme"
						error "Keynote test failed: second theme of the same name" number 9999
					on error message number n
						if n is 9999 then error message
					end try
				on error message number n
					do shell script "rm -rf " & quoted form of POSIX path of theTemplate
					error message number n
				end try
				do shell script "rm -rf " & quoted form of POSIX path of theTemplate
			on error message number n
				close E saving no
				do shell script "rm -rf " & quoted form of f & " " & quoted form of t
				error message number n
			end try
			close E saving no
		end using terms from
	end tell
	do shell script "rm -rf " & quoted form of f & " " & quoted form of t
end testFileMenu
