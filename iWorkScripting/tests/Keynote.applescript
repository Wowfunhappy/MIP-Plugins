-- Exercises the terminology of the Keynote Additions suite: references to
-- placeholders, slides (order, outline, backgrounds, transitions, current
-- slide), master slides, builds, comments on slides, links, movies and sound,
-- export, the size of the slides and the variants of themes, and the
-- selection. Makes its own documents and closes them without saving.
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
			my testBackgrounds(theDocument)
			my testMasters(theDocument)
			my testBuilds(theDocument)
			my testComments(theDocument)
			my testLinks(theDocument)
			my testMedia(theDocument)
			my testNotes(theDocument)
			my testExport(theDocument)
			my testSelection(theDocument)
			my testGeometry(theDocument)
			my testSize()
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
			my check("items untouched", count of iWork items of theSlide, itemCount)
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
		end using terms from
	end tell
end testMedia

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
-- PDF, the skipped slides in a PDF and in slide images.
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
			try
				export theDocument to POSIX file (exportFolder & "handouts.pdf") as PDF with properties {export style:Handouts}
				error "Keynote test failed: handouts exported"
			on error message number errorNumber
				my checkFailed("handouts exported", errorNumber)
			end try
			export theDocument to POSIX file (exportFolder & "images") as slide images with properties {image format:PNG}
			export theDocument to POSIX file (exportFolder & "all images") as slide images with properties {image format:PNG, skipped slides:true}
			set skipped of slide 3 of theDocument to false
			set presenter notes of slide 1 of theDocument to ""
		end using terms from
	end tell
	my check("PDF with notes", my pdfText(exportFolder & "notes.pdf"), "3 True")
	my check("PDF without notes", my pdfText(exportFolder & "slides.pdf"), "3 False")
	my check("PDF with skipped slides", my pdfText(exportFolder & "all.pdf"), "4 True")
	my check("slide images", do shell script "ls " & quoted form of (exportFolder & "images") & " | wc -l | tr -d ' '", "3")
	my check("slide images with skipped slides", do shell script "ls " & quoted form of (exportFolder & "all images") & " | wc -l | tr -d ' '", "4")
	do shell script "rm -rf " & quoted form of exportFolder
end testExport

-- The number of pages of a PDF, and whether it shows the notes.
on pdfText(thePath)
	return do shell script "/usr/bin/python -c 'import sys
from Quartz import PDFDocument
from Foundation import NSURL
d = PDFDocument.alloc().initWithURL_(NSURL.fileURLWithPath_(sys.argv[1]))
print d.pageCount(), u\"Notes to export\" in d.string()' " & quoted form of thePath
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
			delete table 1 of theSlide

			try
				set selection of theDocument to text item 1 of master slide 1 of theDocument
				error "Keynote test failed: item of a master slide selected"
			on error message number errorNumber
				my checkFailed("item of a master slide selected", errorNumber)
			end try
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
