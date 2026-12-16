-- Text: formatting, attribute runs, links, editing ranges, making text, named styles, lists, comments and misspelled words.
-- Runs in Pages; the same terms are in Keynote and Numbers.
-- Makes a document, checks everything of Text.sdef, closes the document without saving.
-- Returns "OK", or fails with an error that names the check.

on check(what, actual, expected)
	if actual is not expected then error "Text test, " & what & ": expected " & my show(expected) & " but got " & my show(actual)
end check

on show(x)
	try
		return "«" & (x as text) & "»"
	on error
		try
			set AppleScript's text item delimiters to ", "
			set t to "{" & (x as text) & "}"
			set AppleScript's text item delimiters to ""
			return t
		on error
			return "(a value that can't be shown)"
		end try
	end try
end show

-- The text of a reference to a range of characters, which is a list of them.
on joined(aRange)
	tell application "Pages" to set theCharacters to contents of aRange
	set AppleScript's text item delimiters to ""
	return theCharacters as text
end joined

on near(what, actual, expected)
	if actual is missing value or (actual - expected) > 0.01 or (expected - actual) > 0.01 then error "Text test, " & what & ": expected about " & expected & " but got " & my show(actual)
end near

-- An error that a check raises itself has number 9999; any other error is the refusal the check wanted.
on refused(what)
	error "Text test, " & what & ": no error" number 9999
end refused

-- Something that isn't there can't be got, set or deleted, and the error says which it is.
on notThere(what, message, n, element)
	if n is 9999 then error message
	my check(what, {n, message contains element}, {-1719, true})
end notThere

-- Each part has a document of its own, so that nothing is left over from the part before.
on run
	repeat with part from 1 to 10
		tell application "Pages" to set D to make new document
		try
			if part is 1 then my testCharacters(D)
			if part is 2 then my testParagraphs(D)
			if part is 3 then my testRuns(D)
			if part is 4 then my testEditing(D)
			if part is 5 then my testMaking(D)
			if part is 6 then my testStyles(D)
			if part is 7 then my testLists(D)
			if part is 8 then my testComments(D)
			if part is 9 then my testOtherText(D)
			if part is 10 then my testShadowTabsAndSpelling(D)
		on error message number n
			tell application "Pages" to close D saving no
			error message number n
		end try
		tell application "Pages" to close D saving no
	end repeat
	return "OK"
end run

on reset(D)
	tell application "Pages"
		set body text of D to "Hello brave new world" & linefeed & "Second paragraph here" & linefeed & "Third one"
	end tell
end reset

-- Character formatting: set, read back, and the characters beside it left alone.
on testCharacters(D)
	my reset(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			tell body text of D
				my check("classes", {class of it, class of paragraph 1, class of word 1, class of character 1, class of attribute run 1}, {rich text, paragraph, word, character, attribute run})

				set bold of word 2 to true
				set italic of word 3 to true
				set outline of word 4 to true
				my check("bold", {bold of word 1, bold of word 2, bold of word 3}, {false, true, false})
				my check("italic", {italic of word 2, italic of word 3, italic of word 4}, {false, true, false})
				my check("outline", {outline of word 3, outline of word 4}, {false, true})
				set bold of word 2 to false
				set italic of word 3 to false
				set outline of word 4 to false
				my check("bold, italic, outline off", {bold of word 2, italic of word 3, outline of word 4}, {false, false, false})

				repeat with k in {single underline, double underline, no underline}
					set underline type of word 2 to k
					my check("underline type", underline type of word 2, contents of k)
				end repeat
				repeat with k in {single strikethrough, double strikethrough, no strikethrough}
					set strikethrough type of word 2 to k
					my check("strikethrough type", strikethrough type of word 2, contents of k)
				end repeat
				repeat with k in {all caps, small caps, title case, normal capitalization}
					set capitalization type of word 2 to k
					my check("capitalization type", capitalization type of word 2, contents of k)
				end repeat
				repeat with k in {no ligatures, all ligatures, default ligatures}
					set ligatures of word 2 to k
					my check("ligatures", ligatures of word 2, contents of k)
				end repeat

				-- Colors come back exactly as they were set.
				my check("no underline color", underline color of word 2, missing value)
				set underline type of word 2 to single underline
				set underline color of word 2 to {65535, 0, 0}
				my check("underline color", underline color of word 2, {65535, 0, 0})
				set underline color of word 2 to missing value
				my check("underline color removed", underline color of word 2, missing value)
				my check("no strikethrough color", strikethrough color of word 2, missing value)
				set strikethrough color of word 2 to {0, 32768, 65535}
				my check("strikethrough color", strikethrough color of word 2, {0, 32768, 65535})
				set strikethrough color of word 2 to missing value
				my check("strikethrough color removed", strikethrough color of word 2, missing value)
				my check("no character background color", character background color of word 1, missing value)
				set character background color of word 1 to {65535, 65535, 0}
				my check("character background color", {character background color of word 1, character background color of word 2}, {{65535, 65535, 0}, missing value})
				set character background color of word 1 to missing value
				my check("character background color removed", character background color of word 1, missing value)
				repeat with c in {{65535, 0, 0}, {0, 65535, 0}, {0, 0, 65535}, {12345, 23456, 34567}, {65535, 65535, 65535}, {0, 0, 0}}
					set color of word 1 to c
					my check("color", color of word 1, contents of c)
				end repeat

				set superscript of word 2 to true
				my check("superscript", {superscript of word 2, subscript of word 2}, {true, false})
				set subscript of word 2 to true
				my check("subscript", {superscript of word 2, subscript of word 2}, {false, true})
				set superscript of word 2 to false
				my check("superscript off leaves subscript", subscript of word 2, true)
				set subscript of word 2 to false
				my check("subscript off", {superscript of word 2, subscript of word 2}, {false, false})
				-- Over text that isn't the same throughout: off where it is on, and the rest left alone.
				set superscript of word 4 to true
				set subscript of word 2 to true
				set superscript of paragraph 1 to false
				my check("superscript off over mixed text", {superscript of word 4, subscript of word 2}, {false, true})
				set subscript of paragraph 1 to false
				my check("subscript off over mixed text", subscript of word 2, false)
				set baseline shift of word 2 to 3.5
				my near("baseline shift", baseline shift of word 2, 3.5)
				set baseline shift of word 2 to -2
				my near("baseline shift down", baseline shift of word 2, -2)
				set baseline shift of word 2 to 0
				set tracking of word 2 to 25
				my near("tracking", tracking of word 2, 25)
				my near("tracking beside", tracking of word 1, 0)
				set tracking of word 2 to 0

				-- The three properties iWork has itself, with the others.
				set font of word 3 to "Courier"
				set size of word 3 to 18
				my check("font and size", {font of word 3, size of word 3, size of word 2}, {"Courier", 18, 11})

				-- Bad values.
				try
					set underline type of word 2 to all caps
					my refused("underline type that isn't one")
				on error message number n
					if n is 9999 then error message
				end try
				try
					set bold of word 2 to {1, 2}
					my refused("bold that isn't a boolean")
				on error message number n
					if n is 9999 then error message
				end try
				try
					set character background color of word 2 to 5
					my refused("color that isn't a color")
				on error message number n
					if n is 9999 then error message
				end try
				try
					set tracking of word 2 to "wide"
					my refused("tracking that isn't a number")
				on error message number n
					if n is 9999 then error message
				end try
				my check("unchanged by bad values", {underline type of word 2, bold of word 2, character background color of word 2}, {single underline, false, missing value})
			end tell
		end using terms from
	end tell
end testCharacters

-- Paragraph formatting belongs to whole paragraphs, whatever part of one is addressed.
on testParagraphs(D)
	my reset(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			tell body text of D
				my check("alignment at first", alignment of paragraph 1, auto align)
				repeat with a in {center, right, justify, left, auto align}
					set alignment of paragraph 2 to a
					my check("alignment", alignment of paragraph 2, contents of a)
				end repeat
				set alignment of word 2 of paragraph 2 to center
				my check("alignment through a word", {alignment of paragraph 1, alignment of paragraph 2, alignment of word 3 of paragraph 2, alignment of paragraph 3}, {auto align, center, center, auto align})

				set first line indent of paragraph 2 to 18
				set left indent of paragraph 2 to 36
				set right indent of paragraph 2 to 24.5
				set space before of paragraph 2 to 6
				set space after of paragraph 2 to 12
				my near("first line indent", first line indent of paragraph 2, 18)
				my near("left indent", left indent of paragraph 2, 36)
				my near("right indent", right indent of paragraph 2, 24.5)
				my near("space before", space before of paragraph 2, 6)
				my near("space after", space after of paragraph 2, 12)
				my near("space after beside", space after of paragraph 1, 0)

				my check("line spacing at first", {line spacing type of paragraph 3, line spacing of paragraph 3}, {relative, 1.0})
				set line spacing of paragraph 3 to 1.5
				my near("line spacing", line spacing of paragraph 3, 1.5)
				set line spacing type of paragraph 3 to at least
				my check("at least", {line spacing type of paragraph 3, line spacing of paragraph 3}, {at least, 12.0})
				set line spacing of paragraph 3 to 20
				my near("at least 20", line spacing of paragraph 3, 20)
				set line spacing type of paragraph 3 to exactly
				my check("exactly", {line spacing type of paragraph 3, line spacing of paragraph 3}, {exactly, 12.0})
				set line spacing type of paragraph 3 to inbetween
				my check("inbetween", {line spacing type of paragraph 3, line spacing of paragraph 3}, {inbetween, 0.0})
				set line spacing of paragraph 3 to 4
				my near("inbetween 4", line spacing of paragraph 3, 4)
				set line spacing type of paragraph 3 to relative
				my check("relative again", {line spacing type of paragraph 3, line spacing of paragraph 3}, {relative, 1.0})
				try
					set line spacing of paragraph 3 to -1
					my refused("negative line spacing")
				on error message number n
					if n is 9999 then error message
				end try

				my check("flags at first", {keep lines together, keep with next paragraph, start new page, prevent widows and orphans, remove hyphenation} of paragraph 1, {false, false, false, true, false})
				set keep lines together of paragraph 1 to true
				set keep with next paragraph of paragraph 1 to true
				set prevent widows and orphans of paragraph 1 to false
				set remove hyphenation of paragraph 1 to true
				set start new page of paragraph 3 to true
				my check("flags", {keep lines together, keep with next paragraph, start new page, prevent widows and orphans, remove hyphenation} of paragraph 1, {true, true, false, false, true})
				my check("start new page", {start new page of paragraph 2, start new page of paragraph 3}, {false, true})
				set keep lines together of paragraph 1 to false
				set keep with next paragraph of paragraph 1 to false
				set prevent widows and orphans of paragraph 1 to true
				set remove hyphenation of paragraph 1 to false
				set start new page of paragraph 3 to false
				my check("flags back", {keep lines together, keep with next paragraph, start new page, prevent widows and orphans, remove hyphenation} of paragraph 1, {false, false, false, true, false})

				my check("no paragraph background color", paragraph background color of paragraph 2, missing value)
				set paragraph background color of paragraph 2 to {0, 65535, 65535}
				my check("paragraph background color", {paragraph background color of paragraph 1, paragraph background color of paragraph 2}, {missing value, {0, 65535, 65535}})
				set paragraph background color of paragraph 2 to missing value
				my check("paragraph background color removed", paragraph background color of paragraph 2, missing value)

				-- Borders & Rules: a line below a paragraph unless placed otherwise.
				my check("no border", {paragraph border type, paragraph border color, paragraph border width, paragraph border position, paragraph border offset} of paragraph 2, {no stroke, missing value, 0.0, missing value, 0.0})
				set paragraph border type of paragraph 2 to solid
				my check("border", {paragraph border type, paragraph border color, paragraph border width, paragraph border position} of paragraph 2, {solid, {0, 0, 0}, 1.0, rule below})
				my check("border of that paragraph only", {paragraph border type of paragraph 1, paragraph border type of paragraph 3}, {no stroke, no stroke})
				set paragraph border position of paragraph 2 to box around
				set paragraph border color of paragraph 2 to {65535, 0, 0}
				set paragraph border width of paragraph 2 to 3
				set paragraph border offset of paragraph 2 to 4
				set paragraph border type of paragraph 2 to round dash
				my check("border changed", {paragraph border type, paragraph border color, paragraph border width, paragraph border position, paragraph border offset} of paragraph 2, {round dash, {65535, 0, 0}, 3.0, box around, 4.0})
				set paragraph border width of paragraph 2 to 0
				my check("border removed", {paragraph border type, paragraph border position} of paragraph 2, {no stroke, missing value})
				set paragraph border position of paragraph 3 to rules above and below
				my check("border by its position", {paragraph border type, paragraph border position, paragraph border width} of paragraph 3, {solid, rules above and below, 1.0})
				set paragraph border color of paragraph 3 to missing value
				my check("border removed by its color", paragraph border type of paragraph 3, no stroke)
				try
					set paragraph border type of paragraph 3 to chalk
					my refused("a brush stroke border")
				on error message number n
					if n is 9999 then error message
				end try
				try
					set paragraph border width of paragraph 3 to 101
					my refused("a border too wide")
				on error message number n
					if n is 9999 then error message
				end try

				-- A range of paragraphs in one command.
				set alignment of paragraphs 2 thru 3 to right
				my check("alignment of a range", alignment of every paragraph, {auto align, right, right})
				set space after of every paragraph to 3
				my check("space after of every paragraph", space after of every paragraph, {3.0, 3.0, 3.0})

				-- Paragraphs that differ keep what a change doesn't set.
				set paragraph border type of every paragraph to no stroke
				set paragraph border type of paragraph 2 to medium dash
				set paragraph border width of paragraph 2 to 3
				set paragraph border color of paragraphs 2 thru 3 to {0, 0, 65535}
				my check("border color over mixed paragraphs", {paragraph border type of paragraph 2, paragraph border width of paragraph 2, paragraph border type of paragraph 3, paragraph border color of paragraph 3}, {medium dash, 3.0, solid, {0, 0, 65535}})
				set paragraph border type of paragraph 1 to solid
				set paragraph border type of paragraph 2 to no stroke
				set paragraph border width of paragraphs 1 thru 3 to 0
				my check("no border over mixed paragraphs", paragraph border type of every paragraph, {no stroke, no stroke, no stroke})
				set line spacing type of every paragraph to relative
				set line spacing of paragraph 1 to 1.5
				set line spacing type of paragraph 2 to exactly
				set line spacing type of paragraphs 1 thru 2 to relative
				my check("line spacing type over mixed paragraphs", {line spacing of paragraph 1, line spacing type of paragraph 2, line spacing of paragraph 2}, {1.5, relative, 1.0})
				set line spacing type of paragraph 2 to exactly
				set line spacing of paragraph 2 to 20
				set line spacing of paragraphs 1 thru 2 to 2
				my check("line spacing over mixed paragraphs", {line spacing type of paragraph 1, line spacing of paragraph 1, line spacing type of paragraph 2, line spacing of paragraph 2}, {relative, 2.0, exactly, 2.0})
				set line spacing type of every paragraph to relative
				set line spacing of every paragraph to 1

				-- Everything at once.
				set p to properties of paragraph 2
				my check("properties of a paragraph", {class of p, alignment of p, left indent of p, bold of p, link of p, length of p, character offset of p, font of p, size of p, color of p}, {paragraph, right, 36.0, false, missing value, 21, 23, "Helvetica", 11, {0, 0, 0}})
				my check("properties name the styles", {name of paragraph style of p, name of list style of p, indent level of p}, {"Body", "None", 1})
				set p to properties of word 1
				my check("properties of a word", {class of p, length of p, character offset of p}, {word, 5, 1})
				set p to properties of character 7
				my check("properties of a character", {class of p, length of p, character offset of p}, {character, 1, 7})
				set p to properties of it
				my check("properties of the text", {class of p, length of p, character offset of p}, {rich text, 53, 1})
			end tell
		end using terms from
	end tell
end testParagraphs

-- Attribute runs, offsets and links.
on testRuns(D)
	my reset(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			tell body text of D
				my check("one run", {count of attribute runs, length of attribute run 1}, {1, 53})
				set bold of word 2 to true
				set color of word 1 of paragraph 2 to {65535, 0, 0}
				my check("runs", (get every attribute run), {"Hello ", "brave", " new world" & linefeed, "Second", " paragraph here" & linefeed & "Third one"})
				my check("run offsets", character offset of every attribute run, {1, 7, 12, 23, 29})
				my check("run lengths", length of every attribute run, {6, 5, 11, 6, 25})
				my check("run formatting", {bold of every attribute run, color of attribute run 4}, {{false, true, false, false, false}, {65535, 0, 0}})
				my check("run as text", (attribute run 2) as text, "brave")
				my check("runs of a paragraph", (get every attribute run of paragraph 2), {"Second", " paragraph here"})
				my check("run of a paragraph, offset", character offset of attribute run 2 of paragraph 2, 29)
				my check("a run by reference", bold of (get a reference to attribute run 2), true)
				set italic of attribute run 2 to true
				my check("set through a run", {italic of word 2, italic of word 3}, {true, false})
				my check("run properties", {class, bold, italic, length} of (get properties of attribute run 2), {attribute run, true, true, 5})

				-- Offsets and lengths of the other elements.
				my check("offsets of paragraphs", character offset of every paragraph, {1, 23, 45})
				my check("lengths of paragraphs", length of every paragraph, {21, 21, 9})
				my check("offset of a word in a paragraph", {character offset of word 2 of paragraph 2, length of word 2 of paragraph 2}, {30, 9})

				-- Links.
				my check("no link", link of word 2 of paragraph 2, missing value)
				set link of word 2 of paragraph 2 to "http://example.com/"
				my check("link", {link of word 2 of paragraph 2, link of word 1 of paragraph 2, link of word 3 of paragraph 2}, {"http://example.com/", missing value, missing value})
				my check("runs end at links", (get every attribute run of paragraph 2), {"Second", " ", "paragraph", " here"})
				my check("link of a run", link of attribute run 3 of paragraph 2, "http://example.com/")
				set link of word 2 of paragraph 2 to "mailto:someone@example.com"
				my check("link changed", link of word 2 of paragraph 2, "mailto:someone@example.com")
				my check("still one link", count of attribute runs of paragraph 2, 4)
				set link of word 2 of paragraph 2 to missing value
				my check("link removed", {link of word 2 of paragraph 2, word 2 of paragraph 2 as text}, {missing value, "paragraph"})
				set link of words 1 thru 2 of paragraph 3 to "http://example.com/two"
				my check("link over a range", {link of word 1 of paragraph 3, link of word 2 of paragraph 3}, {"http://example.com/two", "http://example.com/two"})
				set link of paragraph 3 to ""
				my check("link removed with an empty string", link of word 1 of paragraph 3, missing value)
				try
					set link of word 1 to "not a url at all"
					my refused("link that isn't a URL")
				on error message number n
					if n is 9999 then error message
				end try
				try
					set link of word 1 to 12
					my refused("link that isn't text")
				on error message number n
					if n is 9999 then error message
				end try
			end tell

			-- Runs end where the paragraph style changes: every run has one font and size.
			set body text of D to "A title" & linefeed & "A heading" & linefeed & "Body one" & linefeed & "Body two"
			tell body text of D
				set paragraph style of paragraph 1 to "Title"
				set paragraph style of paragraph 2 to "Heading"
				my check("runs by paragraph style", (get every attribute run), {"A title" & linefeed, "A heading" & linefeed, "Body one" & linefeed & "Body two"})
				my check("fonts of the runs", {font of every attribute run, size of every attribute run}, {{font of paragraph 1, font of paragraph 2, font of paragraph 3}, {size of paragraph 1, size of paragraph 2, size of paragraph 3}})
				if size of attribute run 1 is size of attribute run 3 then error "Text test, title and body sizes: the same"
			end tell
		end using terms from
	end tell
end testRuns

-- Ranges are replaced, deleted and formatted as one stretch of text.
on testEditing(D)
	my reset(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			tell body text of D
				set characters 1 thru 5 to "Howdy"
				my check("set characters", paragraph 1 as text, "Howdy brave new world")
				set words 2 thru 3 to "old"
				my check("set words", paragraph 1 as text, "Howdy old world")
				set word 1 to "Hi"
				my check("set a word", paragraph 1 as text, "Hi old world")
				set character 1 to "h"
				my check("set a character", paragraph 1 as text, "hi old world")
				set every word of paragraph 3 to "x"
				my check("set every word", paragraph 3 as text, "x x")
				set (every word of paragraph 2 whose it is "paragraph") to "line"
				my check("set words whose", paragraph 2 as text, "Second line here")
				set paragraph 3 to "Third one"
				my check("set a paragraph", {count of paragraphs, paragraph 3 as text}, {3, "Third one"})
				set word 2 of paragraph 3 to 12
				my check("set to a number", paragraph 3 as text, "Third 12")
				set word 2 of paragraph 3 to word 1 of paragraph 2
				my check("set to other text", paragraph 3 as text, "Third Second")
				try
					set word 1 to {1, 2}
					my refused("text set to a list")
				on error message number n
					if n is 9999 then error message
				end try

				set bold of characters 1 thru 6 to true
				my check("format a range of characters", {bold of character 6, bold of character 7}, {true, false})
				set italic of words 2 thru 3 of paragraph 2 to true
				my check("format a range of words", italic of every word of paragraph 2, {false, true, true})
				set color of paragraphs 2 thru 3 to {0, 0, 65535}
				my check("format a range of paragraphs", {color of paragraph 1, color of paragraph 2, color of word 2 of paragraph 3}, {{0, 0, 0}, {0, 0, 65535}, {0, 0, 65535}})

				delete words 2 thru 3 of paragraph 2
				my check("delete words", paragraph 2 as text, "Second ")
				delete character 7 of paragraph 2
				my check("delete a character", paragraph 2 as text, "Second")
				delete characters 1 thru 3 of paragraph 1
				my check("delete characters", paragraph 1 as text, "old world")
				delete paragraph 2
				my check("delete a paragraph with its break", (get every paragraph), {"old world", "Third Second"})
				delete paragraph 2
				my check("delete the last paragraph", {count of paragraphs, it as text}, {1, "old world"})
			end tell

			my reset(D)
			tell body text of D
				delete (every paragraph whose it contains "Second")
				my check("delete paragraphs whose", (get every paragraph), {"Hello brave new world", "Third one"})
				delete (every word of paragraph 1 whose it contains "e")
				my check("delete words whose", paragraph 1 as text, "   world")
				delete paragraphs 1 thru 2
				my check("delete every paragraph", {it as text, length}, {"", 0})
			end tell

			-- AppleScript's return ends a paragraph like a line feed.
			set body text of D to "One" & return & "Two"
			tell body text of D
				set paragraph 2 to "Deux" & return & "Trois"
				my check("returns in new text", (get every paragraph), {"One", "Deux", "Trois"})
				set word 1 of paragraph 1 to "Un" & return & linefeed & "Et"
				my check("return and line feed together", (get every paragraph), {"Un", "Et", "Deux", "Trois"})
				my check("no carriage returns", it as text, "Un" & linefeed & "Et" & linefeed & "Deux" & linefeed & "Trois")

				try
					delete paragraph 99
					my refused("delete a paragraph that isn't there")
				on error message number n
					my notThere("delete a paragraph that isn't there", message, n, "paragraph 99")
				end try
				try
					delete paragraphs 2 thru 99
					my refused("delete paragraphs that aren't there")
				on error message number n
					my notThere("delete paragraphs that aren't there", message, n, "paragraphs 2 thru 99")
				end try
				try
					delete word 99
					my refused("delete a word that isn't there")
				on error message number n
					my notThere("delete a word that isn't there", message, n, "word 99")
				end try
				try
					delete character 999 of paragraph 1
					my refused("delete a character that isn't there")
				on error message number n
					my notThere("delete a character that isn't there", message, n, "character 999")
				end try
				try
					delete attribute run 99
					my refused("delete an attribute run that isn't there")
				on error message number n
					my notThere("delete an attribute run that isn't there", message, n, "attribute run 99")
				end try
				try
					delete comment 9
					my refused("delete a comment that isn't there")
				on error message number n
					my notThere("delete a comment that isn't there", message, n, "comment 9")
				end try
				try
					set paragraph 99 to "x"
					my refused("set a paragraph that isn't there")
				on error message number n
					my notThere("set a paragraph that isn't there", message, n, "paragraph 99")
				end try
				try
					get word 99
					my refused("get a word that isn't there")
				on error message number n
					my notThere("get a word that isn't there", message, n, "word 99")
				end try
				-- Nothing that a whose clause picks out is nothing to delete.
				delete (every paragraph whose it is "None")
				my check("nothing deleted, and the text as it was", (get every paragraph), {"Un", "Et", "Deux", "Trois"})
			end tell
		end using terms from
	end tell
end testEditing

-- make new paragraph, word and character, wherever "at" points.
on testMaking(D)
	my reset(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			tell body text of D
				set p to make new paragraph at end with data "Appended" with properties {italic:true, alignment:right}
				my check("paragraph at end", {p as text, count of paragraphs, italic of paragraph 4, alignment of paragraph 4, alignment of paragraph 3, italic of paragraph 3}, {"Appended", 4, true, right, auto align, false})
				my check("reference to the new paragraph", class of p, paragraph)
				set p to make new paragraph at beginning with data "Title"
				my check("paragraph at beginning", {p as text, paragraph 1 as text, paragraph 2 as text, count of paragraphs}, {"Title", "Title", "Hello brave new world", 5})
				set p to make new paragraph at after paragraph 2 with data "After two" with properties {bold:true}
				my check("paragraph after", {p as text, paragraph 3 as text, bold of paragraph 3, bold of paragraph 2, bold of paragraph 4}, {"After two", "After two", true, false, false})
				set p to make new paragraph at before paragraph 2 with data "Before two"
				my check("paragraph before", {p as text, paragraph 2 as text, paragraph 3 as text}, {"Before two", "Before two", "Hello brave new world"})
				set p to make new paragraph at end of paragraph 1 with data "After title"
				my check("paragraph at end of a paragraph", {p as text, paragraph 1 as text, paragraph 2 as text}, {"After title", "Title", "After title"})
				set p to make new paragraph at beginning of paragraph 1 with data "Very first"
				my check("paragraph at beginning of a paragraph", {p as text, paragraph 1 as text, paragraph 2 as text}, {"Very first", "Very first", "Title"})
				set p to make new paragraph at after word 1 of paragraph 2 with data "Split"
				my check("paragraph after the last word of one", {paragraph 2 as text, p as text, paragraph 4 as text}, {"Title", "Split", "After title"})
				set p to make new paragraph at end
				my check("empty paragraph", {p as text, count of paragraphs, last paragraph as text}, {"", 11, ""})
				delete last paragraph
				my check("paragraphs", (get every paragraph), {"Very first", "Title", "Split", "After title", "Before two", "Hello brave new world", "After two", "Second paragraph here", "Third one", "Appended"})

				set w to make new word at after word 1 of paragraph 6 with data " there"
				my check("word after", {my joined(w), paragraph 6 as text}, {" there", "Hello there brave new world"})
				set w to make new word at before word 1 of paragraph 6 with data "Oh "
				my check("word before", {my joined(w), paragraph 6 as text}, {"Oh ", "Oh Hello there brave new world"})
				set w to make new word at end of paragraph 6 with data "!" with properties {bold:true}
				my check("word at end of a paragraph", {my joined(w), paragraph 6 as text, bold of last character of paragraph 6, bold of word 5 of paragraph 6}, {"!", "Oh Hello there brave new world!", true, false})
				set c to make new character at beginning of paragraph 6 with data "¡"
				my check("character at beginning", {c as text, character 1 of paragraph 6 as text}, {"¡", "¡"})
				set c to make new character at after character 1 of paragraph 6 with data ">" with properties {color:{65535, 0, 0}}
				my check("character with properties", {paragraph 6 as text, color of character 2 of paragraph 6, color of character 3 of paragraph 6}, {"¡>Oh Hello there brave new world!", {65535, 0, 0}, {0, 0, 0}})
				my check("the new character by its reference", color of c, {65535, 0, 0})
				try
					make new word at end with data {1, 2}
					my refused("word made from a list")
				on error message number n
					if n is 9999 then error message
				end try
			end tell
			-- With no "at", at the end of the text the command is sent to.
			tell body text of D to make new paragraph with data "Last of all"
			my check("paragraph made by the text", last paragraph of body text of D as text, "Last of all")
			make new paragraph at end of body text of D with data "From outside"
			my check("paragraph at end of body text", {last paragraph of body text of D as text, count of paragraphs of body text of D}, {"From outside", 12})
			-- In the middle of a paragraph, the new one splits it.
			set p to make new paragraph at after word 1 of paragraph 12 of body text of D with data "Split"
			my check("paragraph in the middle of one", {p as text, paragraphs 12 thru 14 of body text of D}, {"Split", {"From", "Split", " outside"}})
			-- Tab stops, a list of records set all at once.
			my check("no tab stops", tab stops of paragraph 1 of body text of D, {})
			set tab stops of paragraph 1 of body text of D to {{position:100}, {position:400, alignment:right, leader:"."}, {position:250.5, alignment:decimal}}
			my check("tab stops", {tab stops of paragraph 1 of body text of D, tab stops of paragraph 2 of body text of D}, {{{position:100.0, alignment:left}, {position:250.5, alignment:decimal}, {position:400.0, alignment:right, leader:"."}}, {}})
			my check("tab stops in the properties", tab stops of (get properties of paragraph 1 of body text of D), {{position:100.0, alignment:left}, {position:250.5, alignment:decimal}, {position:400.0, alignment:right, leader:"."}})
			set tab stops of paragraph 1 of body text of D to {{position:72, alignment:center}}
			my check("tab stops replaced", tab stops of paragraph 1 of body text of D, {{position:72.0, alignment:center}})
			-- Those of another paragraph, as a script reads them: a list of records.
			set tab stops of paragraph 2 of body text of D to tab stops of paragraph 1 of body text of D
			my check("tab stops copied", tab stops of paragraph 2 of body text of D, {{position:72.0, alignment:center}})
			set tab stops of paragraph 2 of body text of D to {}
			try
				set tab stops of paragraph 1 of body text of D to {{alignment:right}}
				my refused("tab stop without a position")
			on error message number n
				if n is 9999 then error message
			end try
			set tab stops of paragraph 1 of body text of D to {}
			my check("tab stops removed", tab stops of paragraph 1 of body text of D, {})
			set tab stops of paragraph style "Body" of D to {{position:300, leader:"."}}
			my check("tab stops of a style", {tab stops of paragraph style "Body" of D, tab stops of paragraph 2 of body text of D}, {{{position:300.0, alignment:left, leader:"."}}, {{position:300.0, alignment:left, leader:"."}}})
			set tab stops of paragraph style "Body" of D to {}

			-- An attribute run is made like a word: the text goes in as it is, with the properties given.
			set n to count of paragraphs of body text of D
			set r to make new attribute run at end of body text of D with data " and more" with properties {bold:true}
			my check("attribute run at end", {r as text, last paragraph of body text of D as text, count of paragraphs of body text of D, bold of last word of body text of D, bold of word 1 of last paragraph of body text of D}, {" and more", " outside and more", n, true, false})
			make new attribute run at before paragraph 1 of body text of D with data "Run: "
			my check("attribute run at the beginning", {(paragraph 1 of body text of D as text) starts with "Run: ", word 1 of body text of D as text, count of paragraphs of body text of D}, {true, "Run", n})
			-- A word or a run is its text: one without any is refused, and nothing is made.
			set textBefore to body text of D as text
			try
				make new word at end of body text of D
				my refused("a word without text")
			on error message number n
				if n is 9999 then error message
				my check("refusal names what to give", message contains "with data", true)
			end try
			my check("nothing made", body text of D as text, textBefore)
		end using terms from
	end tell
end testMaking

-- Named styles: of text, and as objects of the document.
on testStyles(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set body text of D to "Title here" & linefeed & "Body one" & linefeed & "Item A" & linefeed & "Item B" & linefeed & "Last"
			set paragraphNames to name of every paragraph style of D
			set characterNames to name of every character style of D
			set listNames to name of every list style of D
			repeat with n in {"Title", "Heading", "Body"}
				if paragraphNames does not contain n then error "Text test, paragraph styles: no " & n
			end repeat
			if characterNames does not contain "Emphasis" or item 1 of characterNames is not "None" then error "Text test, character styles: " & my show(characterNames)
			if listNames does not contain "Bullet" or listNames does not contain "Numbered" or item 1 of listNames is not "None" then error "Text test, list styles: " & my show(listNames)
			my check("counts", {count of paragraph styles of D, count of character styles of D, count of list styles of D}, {count of paragraphNames, count of characterNames, count of listNames})
			my check("style classes", {class of paragraph style "Body" of D, class of character style "Emphasis" of D, class of list style "Bullet" of D}, {paragraph style, character style, list style})
			my check("style by index", name of paragraph style 1 of D, item 1 of paragraphNames)
			my check("exists", {exists paragraph style "Body" of D, exists paragraph style "No such style" of D}, {true, false})

			tell body text of D
				my check("style of text at first", {name of paragraph style of paragraph 1, character style of word 1, name of list style of paragraph 1}, {"Body", missing value, "None"})
				set paragraph style of paragraph 1 to "Title"
				set paragraph style of paragraph 2 to paragraph style "Heading" of D
				my check("paragraph style", {name of paragraph style of paragraph 1, name of paragraph style of paragraph 2, name of paragraph style of paragraph 3}, {"Title", "Heading", "Body"})
				my check("paragraph style is a reference", paragraph style of paragraph 1, paragraph style "Title" of D)
				my check("text takes the style's look", {font of paragraph 1, size of paragraph 1}, {font of paragraph style "Title" of D, (size of paragraph style "Title" of D) as integer})
				set paragraph style of paragraphs 1 thru 2 to "Body"
				my check("paragraph style of a range", name of paragraph style of every paragraph, {"Body", "Body", "Body", "Body", "Body"})
				set character style of word 1 of paragraph 5 to "Emphasis"
				my check("character style", {name of character style of word 1 of paragraph 5, bold of word 1 of paragraph 5}, {"Emphasis", bold of character style "Emphasis" of D})
				set character style of word 1 of paragraph 5 to missing value
				my check("character style removed", name of character style of word 1 of paragraph 5, "None")
				set character style of word 1 of paragraph 5 to character style "Emphasis" of D
				set character style of word 1 of paragraph 5 to "None"
				my check("character style None", name of character style of word 1 of paragraph 5, "None")
				try
					set paragraph style of paragraph 1 to "No such style"
					my refused("paragraph style that doesn't exist")
				on error message number n
					if n is 9999 then error message
					my check("error number for a missing style", n, -10006)
				end try
				try
					set paragraph style of paragraph 1 to character style "Emphasis" of D
					my refused("paragraph style set to a character style")
				on error message number n
					if n is 9999 then error message
				end try
				try
					set character style of word 1 to list style "Bullet" of D
					my refused("character style set to a list style")
				on error message number n
					if n is 9999 then error message
				end try
			end tell

			-- A new paragraph style, made at the end of the document's.
			set s to make new paragraph style at end of paragraph styles of D with properties {name:"Quote", italic:true, left indent:36, size:14, color:{0, 0, 65535}, alignment:center}
			my check("make returns the style", {s, class of s, name of s}, {paragraph style "Quote" of D, paragraph style, "Quote"})
			my check("the new style is last", name of last paragraph style of D, "Quote")
			my check("properties given to make", {italic of s, left indent of s, size of s, color of s, alignment of s, bold of s}, {true, 36.0, 14.0, {0, 0, 65535}, center, false})
			set paragraph style of paragraph 5 of body text of D to s
			my check("text in the new style", {italic, left indent, size, color, alignment} of paragraph 5 of body text of D, {true, 36.0, 14, {0, 0, 65535}, center})

			-- Changing the style changes the text that is in it.
			set space before of paragraph style "Quote" of D to 18
			set font of paragraph style "Quote" of D to "Courier"
			set color of paragraph style "Quote" of D to {65535, 0, 0}
			set bold of paragraph style "Quote" of D to true
			my check("text follows its style", {space before, font, color, bold} of paragraph 5 of body text of D, {18.0, "Courier-BoldOblique", {65535, 0, 0}, true})
			my check("other text doesn't", {space before, font, bold} of paragraph 4 of body text of D, {0.0, "Helvetica", false})

			-- Every property of a paragraph style.
			tell paragraph style "Quote" of D
				set bold to false
				set italic to false
				set outline to true
				set underline type to double underline
				set underline color to {1, 2, 3}
				set strikethrough type to single strikethrough
				set strikethrough color to {4, 5, 6}
				set superscript to true
				set baseline shift to 2
				set capitalization type to small caps
				set tracking to 10
				set ligatures to no ligatures
				set character background color to {7, 8, 9}
				set first line indent to 12
				set right indent to 13
				set line spacing type to exactly
				set line spacing to 22
				set space after to 14
				set keep lines together to true
				set keep with next paragraph to true
				set start new page to true
				set prevent widows and orphans to false
				set remove hyphenation to true
				set paragraph background color to {10, 11, 12}
				set paragraph border position to rule above
				set paragraph border offset to 2
				my check("style, border", {paragraph border type, paragraph border position, paragraph border offset}, {solid, rule above, 2.0})
				set paragraph border type to no stroke
				my check("style, border removed", {paragraph border type, paragraph border position}, {no stroke, missing value})
				my check("style, characters", {bold, italic, outline, underline type, underline color, strikethrough type, strikethrough color, superscript, subscript, capitalization type, ligatures, character background color}, {false, false, true, double underline, {1, 2, 3}, single strikethrough, {4, 5, 6}, true, false, small caps, no ligatures, {7, 8, 9}})
				my near("style, baseline shift", baseline shift, 2)
				my near("style, tracking", tracking, 10)
				my check("style, paragraphs", {first line indent, left indent, right indent, line spacing type, line spacing, space before, space after, keep lines together, keep with next paragraph, start new page, prevent widows and orphans, remove hyphenation, paragraph background color}, {12.0, 36.0, 13.0, exactly, 22.0, 18.0, 14.0, true, true, true, false, true, {10, 11, 12}})
				set subscript to true
				my check("style, subscript", {superscript, subscript}, {false, true})
				set subscript to false
				set underline color to missing value
				set strikethrough color to missing value
				set character background color to missing value
				set paragraph background color to missing value
				set start new page to false
				my check("style, colors removed", {underline color, strikethrough color, character background color, paragraph background color}, {missing value, missing value, missing value, missing value})

				my check("no following style", following paragraph style, missing value)
				set following paragraph style to "Heading"
				my check("following style", following paragraph style, paragraph style "Heading" of D)
				set following paragraph style to paragraph style "Body" of D
				my check("following style by reference", name of following paragraph style, "Body")
				set following paragraph style to missing value
				my check("following style removed", following paragraph style, missing value)
				my check("list style of a style", name of its list style, "None")
				set its list style to "Bullet"
				my check("list style of a style set", its list style, list style "Bullet" of D)
				set its list style to list style "None" of D
				try
					set following paragraph style to "No such style"
					my refused("following style that doesn't exist")
				on error message number n
					if n is 9999 then error message
				end try
				try
					set size to 0
					my refused("size 0")
				on error message number n
					if n is 9999 then error message
				end try
				try
					set font to "No Such Font Anywhere"
					my refused("font that doesn't exist")
				on error message number n
					if n is 9999 then error message
				end try
				set p to properties
				my check("properties of a paragraph style", {class of p, name of p, font of p, size of p, outline of p, left indent of p, following paragraph style of p, name of list style of p}, {paragraph style, "Quote", "Courier", 14.0, true, 36.0, missing value, "None"})
			end tell
			my check("text after all that", {outline, underline type, line spacing type, line spacing, right indent} of paragraph 5 of body text of D, {true, double underline, exactly, 22.0, 13.0})

			-- Renaming.
			set name of paragraph style "Quote" of D to "Pull Quote"
			my check("renamed", {name of paragraph style of paragraph 5 of body text of D, exists paragraph style "Quote" of D, exists paragraph style "Pull Quote" of D}, {"Pull Quote", false, true})
			try
				set name of paragraph style "Pull Quote" of D to "Body"
				my refused("renaming to a name in use")
			on error message number n
				if n is 9999 then error message
			end try
			try
				set name of paragraph style "Pull Quote" of D to ""
				my refused("renaming to nothing")
			on error message number n
				if n is 9999 then error message
			end try

			-- A character style, made by the document.
			tell D to set c to make new character style with properties {name:"Shout", bold:true, capitalization type:all caps, color:{65535, 0, 65535}}
			my check("make character style", {c, last character style of D}, {character style "Shout" of D, character style "Shout" of D})
			set character style of word 2 of paragraph 2 of body text of D to c
			my check("text in the character style", {bold, capitalization type, color, name of character style} of word 2 of paragraph 2 of body text of D, {true, all caps, {65535, 0, 65535}, "Shout"})
			my check("what a character style leaves alone", {font of c, size of c}, {missing value, missing value})
			tell character style "Shout" of D
				set italic to true
				set size to 20
				set font to "Courier"
				set underline type to single underline
				set underline color to {1, 2, 3}
				set strikethrough type to double strikethrough
				set strikethrough color to {4, 5, 6}
				set outline to true
				set subscript to true
				set baseline shift to -1
				set tracking to 5
				set ligatures to all ligatures
				set character background color to {65535, 65535, 0}
				my check("character style properties", {bold, italic, size, font, underline type, underline color, strikethrough type, strikethrough color, outline, superscript, subscript, capitalization type, ligatures, character background color, its color}, {true, true, 20.0, "Courier", single underline, {1, 2, 3}, double strikethrough, {4, 5, 6}, true, false, true, all caps, all ligatures, {65535, 65535, 0}, {65535, 0, 65535}})
				my near("character style, baseline shift", baseline shift, -1)
				my near("character style, tracking", tracking, 5)
				set p to properties
				my check("properties of a character style", {class of p, name of p, italic of p, size of p}, {character style, "Shout", true, 20.0})
			end tell
			my check("text follows its character style", {italic, font, underline type, subscript} of word 2 of paragraph 2 of body text of D, {true, "Courier-BoldOblique", single underline, true})
			set p to properties of character style "None" of D
			my check("properties of None", {class of p, name of p, font of p, size of p, color of p}, {character style, "None", missing value, missing value, missing value})

			-- A list style, both ways.
			set l to make new list style at end of list styles of D with properties {name:"My List"}
			my check("make list style", {l, class of l}, {list style "My List" of D, list style})
			tell D to make new list style with properties {name:"Other List"}
			my check("list style made by the document", name of last list style of D, "Other List")
			set name of list style "Other List" of D to "Another List"
			my check("list style renamed", {exists list style "Another List" of D, class of (get properties of list style "Another List" of D)}, {true, list style})
			set list style of paragraph 3 of body text of D to l
			my check("text in the new list style", name of list style of paragraph 3 of body text of D, "My List")

			-- What make refuses.
			set n to count of paragraph styles of D
			try
				make new paragraph style at end of paragraph styles of D with properties {name:"Body"}
				my refused("style with a name in use")
			on error message number n2
				if n2 is 9999 then error message
			end try
			try
				tell D to make new paragraph style
				my refused("style without a name")
			on error message number n2
				if n2 is 9999 then error message
			end try
			try
				tell D to make new character style with properties {name:"Bad", size:-3}
				my refused("style with a bad size")
			on error message number n2
				if n2 is 9999 then error message
			end try
			my check("nothing made", {count of paragraph styles of D, exists character style "Bad" of D}, {n, false})

			-- Deleting. Text in a deleted paragraph style goes to Body.
			delete paragraph style "Pull Quote" of D
			my check("paragraph style deleted", {exists paragraph style "Pull Quote" of D, count of paragraph styles of D, name of paragraph style of paragraph 5 of body text of D}, {false, n - 1, "Body"})
			delete character style "Shout" of D
			my check("character style deleted", {exists character style "Shout" of D, name of character style of word 2 of paragraph 2 of body text of D, bold of word 2 of paragraph 2 of body text of D}, {false, "None", false})
			delete list style "My List" of D
			delete list style "Another List" of D
			my check("list styles deleted", {name of every list style of D, name of list style of paragraph 3 of body text of D}, {listNames, "None"})
			try
				delete character style "None" of D
				my refused("deleting None")
			on error message number n2
				if n2 is 9999 then error message
			end try
			try
				delete list style "None" of D
				my refused("deleting the list style None")
			on error message number n2
				if n2 is 9999 then error message
			end try
			try
				set name of character style "None" of D to "Nothing"
				my refused("renaming None")
			on error message number n2
				if n2 is 9999 then error message
			end try
			try
				set bold of character style "None" of D to true
				my refused("changing None")
			on error message number n2
				if n2 is 9999 then error message
			end try
			try
				delete paragraph style "No such style" of D
				my refused("deleting a style that doesn't exist")
			on error message number n2
				if n2 is 9999 then error message
			end try
			my check("styles as they were", {name of every paragraph style of D, name of every character style of D}, {paragraphNames, characterNames})
		end using terms from
	end tell
end testStyles

on testLists(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set body text of D to "Intro" & linefeed & "Item A" & linefeed & "Item B" & linefeed & "Item C" & linefeed & "Outro"
			tell body text of D
				my check("no lists", {name of list style of every paragraph, indent level of every paragraph}, {{"None", "None", "None", "None", "None"}, {1, 1, 1, 1, 1}})
				set list style of paragraphs 2 thru 4 to "Numbered"
				set indent level of paragraphs 3 thru 4 to 2
				my check("a list", {name of list style of every paragraph, indent level of every paragraph}, {{"None", "Numbered", "Numbered", "Numbered", "None"}, {1, 1, 2, 2, 1}})
				set indent level of paragraph 4 to 3
				set list style of paragraph 3 to list style "Bullet" of D
				my check("a list changed", {name of list style of every paragraph, indent level of every paragraph}, {{"None", "Numbered", "Bullet", "Numbered", "None"}, {1, 1, 2, 3, 1}})
				my check("list style is a reference", list style of paragraph 3, list style "Bullet" of D)
				my check("list style through a word", {name of list style of word 1 of paragraph 3, indent level of word 2 of paragraph 4}, {"Bullet", 3})
				set indent level of word 1 of paragraph 4 to 9
				my check("deepest level", indent level of paragraph 4, 9)
				try
					set indent level of paragraph 4 to 10
					my refused("indent level 10")
				on error message number n
					if n is 9999 then error message
				end try
				try
					set indent level of paragraph 4 to 0
					my refused("indent level 0")
				on error message number n
					if n is 9999 then error message
				end try
				try
					set list style of paragraph 1 to "No such list"
					my refused("list style that doesn't exist")
				on error message number n
					if n is 9999 then error message
				end try
				my check("the text is as it was", (get every paragraph), {"Intro", "Item A", "Item B", "Item C", "Outro"})
				-- Turning the list off leaves the levels; they are set apart.
				set list style of paragraphs 2 thru 4 to "None"
				set indent level of paragraphs 2 thru 4 to 1
				my check("list off", {name of list style of every paragraph, indent level of every paragraph}, {{"None", "None", "None", "None", "None"}, {1, 1, 1, 1, 1}})

				-- Where the numbers start again.
				set list style of paragraphs 2 thru 4 to "Numbered"
				my check("numbers go on", list number start of every paragraph, {missing value, missing value, missing value, missing value, missing value})
				set list number start of paragraph 3 to 7
				my check("numbers start again", {list number start of paragraph 3, list number start of word 1 of paragraph 3, list number start of paragraph 2, list number start of paragraph 4}, {7, 7, missing value, missing value})
				set list number start of paragraph 3 to missing value
				my check("numbers go on again", list number start of paragraph 3, missing value)
				repeat with bad in {0, 10000, "x"}
					try
						set list number start of paragraph 3 to bad
						my refused("list number start " & bad)
					on error message number n
						if n is 9999 then error message
					end try
				end repeat
				set list style of paragraphs 2 thru 4 to "None"
			end tell

			-- The levels of the list styles, as the Bullets & Lists inspector shows them.
			my check("nine levels", {count of list levels of list style "Bullet" of D, class of list level 1 of list style "Bullet" of D, class of (get properties of list level 9 of list style "Bullet" of D)}, {9, list level, list level})
			tell list level 1 of list style "Bullet" of D
				my check("a text bullet", {label type, text label string, label indent, number label tiered}, {text bullet, "•", 0.0, false})
				my near("its text indent", text indent, 81.818)
				my near("its size", label size, 100)
			end tell
			tell list style "Numbered" of D
				my check("numbers", {label type, number label style, number label tiered, label color, label indent of list level 2}, {numbered, number paren zero, false, missing value, 18.0})
				my check("levels that differ", label indent, missing value)
				my near("their text indent", text indent of list level 1, 163.636)
			end tell
			my check("no labels", label type of list level 3 of list style "None" of D, none)
			set imageFile to label image of list style "Image" of D
			my check("an image bullet", {label type of list style "Image" of D, imageFile is missing value, label image of list style "Bullet" of D}, {image bullet, false, missing value})

			-- A list style made with the properties of every level, then a level at a time.
			set S to make new list style at D with properties {name:"Steps", label type:numbered, number label style:letter upper paren one, text indent:150, label size:120, label color:{65535, 0, 0}}
			my check("made with levels", {label type of S, number label style of S, label type of list level 9 of S, number label style of list level 5 of S, label color of S}, {numbered, letter upper paren one, numbered, letter upper paren one, {65535, 0, 0}})
			my near("text indent of every level", text indent of list level 7 of S, 150)
			my near("label size of every level", label size of S, 120)
			set number label style of list level 2 of S to roman lower paren two
			set label indent of list level 2 of S to 30
			set number label tiered of list level 3 of S to true
			set label type of list level 4 of S to text bullet
			set text label string of list level 4 of S to "→"
			set label baseline shift of list level 4 of S to 2
			my check("levels set", {number label style of list level 2 of S, label indent of list level 2 of S, label indent of list level 3 of S, number label tiered of list level 3 of S, label type of list level 4 of S, text label string of list level 4 of S, label baseline shift of list level 4 of S}, {roman lower paren two, 30.0, 0.0, true, text bullet, "→", 2.0})
			my check("the style's own levels differ", {number label style of S, number label tiered of S, label type of S, label baseline shift of S, number label style of list level 1 of S}, {missing value, missing value, missing value, missing value, letter upper paren one})
			my check("other styles left alone", {number label style of list level 2 of list style "Numbered" of D, text label string of list style "Bullet" of D}, {number paren zero, "•"})
			set label image of list level 5 of S to imageFile
			set label type of list level 5 of S to image bullet
			my check("an image bullet given", {label type of list level 5 of S, label image of list level 5 of S is missing value, label image of list level 6 of S}, {image bullet, false, missing value})
			set label color of S to missing value
			set label indent of S to 12
			my check("every level set", {label color of S, label indent of S, label indent of list level 2 of S}, {missing value, 12.0, 12.0})
			set list style of paragraphs 2 thru 4 of body text of D to S
			my check("text in the made style", name of list style of paragraph 3 of body text of D, "Steps")
			repeat with attempt in {{"label type", "x"}, {"number label style", "page footnotes"}, {"label size", 0}, {"label indent", -5}, {"text label string", ""}, {"label image", "/nowhere/at/all.png"}}
				try
					if item 1 of attempt is "label type" then set label type of list level 1 of S to item 2 of attempt
					if item 1 of attempt is "number label style" then set number label style of list level 1 of S to text bullet
					if item 1 of attempt is "label size" then set label size of list level 1 of S to item 2 of attempt
					if item 1 of attempt is "label indent" then set label indent of list level 1 of S to item 2 of attempt
					if item 1 of attempt is "text label string" then set text label string of list level 1 of S to item 2 of attempt
					if item 1 of attempt is "label image" then set label image of list level 1 of S to POSIX file (item 2 of attempt)
					my refused(item 1 of attempt & " set to " & item 2 of attempt)
				on error message number n
					if n is 9999 then error message
				end try
			end repeat
			my check("the level kept", {label type, number label style, label size, label indent, text label string, label image} of list level 1 of S, {numbered, letter upper paren one, 120.0, 12.0, "•", missing value})
			try
				set label type of list style "None" of D to numbered
				my refused("changing the list style None")
			on error message number n
				if n is 9999 then error message
			end try
			try
				make new list style at D with properties {name:"With Image", label image:imageFile}
				my refused("an image for a style not yet made")
			on error message number n
				if n is 9999 then error message
			end try
		end using terms from
	end tell
end testLists

on testComments(D)
	my reset(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			tell body text of D
				my check("no comments", count of comments, 0)
				set c to make new comment at words 2 thru 3 with properties {text:"Is this right?"}
				my check("make returns the comment", {class of c, text of c}, {comment, "Is this right?"})
				make new comment at paragraph 3 with properties {text:"Second comment", author:"Alice"}
				make new comment at characters 1 thru 6 of paragraph 2 with properties {text:"Third comment"}
				my check("comments in the order of the text", {count of comments, text of every comment, highlighted text of every comment}, {3, {"Is this right?", "Third comment", "Second comment"}, {"brave new", "Second", "Third one"}})
				my check("author given", author of comment 3, "Alice")
				if author of comment 1 is "" or author of comment 1 is "Alice" then error "Text test, author of a comment: " & author of comment 1
				my check("creation date", class of (get creation date of comment 1), date)
				my check("highlighted text is text of the document", {character offset of highlighted text of comment 1, length of highlighted text of comment 1}, {7, 9})
				set bold of highlighted text of comment 1 to true
				my check("formatting what a comment is about", {bold of word 2, bold of word 4}, {true, false})
				-- The comments of several paragraphs: a list of them for each.
				set saved to {text of every comment, highlighted text of every comment}
				delete every comment of paragraphs 2 thru 3
				my check("comments of several paragraphs deleted", {count of comments, text of every comment}, {1, {"Is this right?"}})
				make new comment at paragraph 3 with properties {text:"Second comment", author:"Alice"}
				make new comment at characters 1 thru 6 of paragraph 2 with properties {text:"Third comment"}
				my check("comments back", {text of every comment, highlighted text of every comment}, saved)
				my check("comments of a paragraph", {count of comments of paragraph 1, count of comments of paragraph 2, text of comment 1 of paragraph 3}, {1, 1, "Second comment"})
				set p to properties of comment 3
				my check("properties of a comment", {class of p, author of p, highlighted text of p, class of creation date of p, (p as list) contains "Second comment"}, {comment, "Alice", "Third one", date, true})

				-- AppleScript's return breaks a line of a comment as a line feed does.
				set text of comment 1 to "Question?" & return & "Answer" & return & linefeed & "End"
				my check("comment of lines", text of comment 1, "Question?" & linefeed & "Answer" & linefeed & "End")
				set text of comment 1 to "Changed"
				my check("comment changed", text of every comment, {"Changed", "Third comment", "Second comment"})
				try
					set author of comment 1 to "Bob"
					my refused("changing the author of a comment")
				on error message number n
					if n is 9999 then error message
				end try
				-- Text has one comment at most.
				try
					make new comment at words 3 thru 4 with properties {text:"Overlapping"}
					my refused("comment overlapping another")
				on error message number n
					if n is 9999 then error message
				end try
				my check("the first comment is as it was", {count of comments, text of comment 1, highlighted text of comment 1 as text}, {3, "Changed", "brave new"})

				-- Deleting a comment leaves the text.
				delete comment 1
				my check("comment deleted", {text of every comment, it as text}, {{"Third comment", "Second comment"}, "Hello brave new world" & linefeed & "Second paragraph here" & linefeed & "Third one"})
				delete every comment
				my check("every comment deleted", {count of comments, length}, {0, 53})
				try
					make new comment at end with properties {text:"About nothing"}
					my refused("comment at a place")
				on error message number n
					if n is 9999 then error message
				end try
				my check("no comment about nothing", count of comments, 0)
			end tell

			-- The author of new comments is the application's: changing it changes the author of those that open
			-- documents have under the old name, and only those.
			set oldName to author name
			try
				if oldName is "" then error "Text test, author name: empty"
				set author name to "Author Test One"
				tell body text of D
					make new comment at word 1 with properties {text:"By the author"}
					make new comment at word 3 with properties {text:"By someone else", author:"Somebody Else"}
					my check("comments by the author name", {author name of application "Pages", author of every comment}, {"Author Test One", {"Author Test One", "Somebody Else"}})
					my check("comments whose author is", {text of (every comment whose author is "Author Test One"), count of (comments whose author is "Somebody Else")}, {{"By the author"}, 1})
				end tell
				set author name to "Author Test Two"
				tell body text of D
					my check("renamed with the author name", {author of every comment, count of (comments whose author is "Author Test One")}, {{"Author Test Two", "Somebody Else"}, 0})
					make new comment at word 5 with properties {text:"After the change"}
					my check("new comments by the new name", author of comment 3, "Author Test Two")
				end tell
				try
					set author name to ""
					my refused("an empty author name")
				on error message number n
					if n is 9999 then error message
				end try
				my check("author name kept", author name, "Author Test Two")
			on error message number n
				set author name to oldName
				error message number n
			end try
			set author name to oldName
			my check("author name back", author name, oldName)
		end using terms from
	end tell
end testComments

-- The text of a shape and of a text box is text like any other.
on testOtherText(D)
	my reset(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			tell page 1 of D
				set theShape to make new shape with properties {position:{100, 300}, width:200, height:100, object text:"Shape text here"}
				set theBox to make new text item with properties {position:{320, 300}, width:200, height:100}
			end tell
			tell object text of theShape
				set bold of word 2 to true
				set alignment to right
				set link of word 3 to "http://example.com/"
				my check("text of a shape", {bold of word 2, alignment, link of word 3, count of attribute runs, character offset of word 3, length}, {true, right, "http://example.com/", 4, 12, 15})
				set its paragraph style to "Title"
				my check("paragraph style in a shape", name of its paragraph style, "Title")
				make new paragraph at end with data "More"
				my check("paragraph made in a shape", (get every paragraph), {"Shape text here", "More"})
				set words 1 thru 2 to "Some"
				my check("range set in a shape", paragraph 1 as text, "Some here")
				set c to make new comment at word 1 with properties {text:"In a shape"}
				my check("comment in a shape", {count of comments, text of comment 1, highlighted text of comment 1 as text}, {1, "In a shape", "Some"})
				delete comment 1
				my check("comment deleted in a shape", {count of comments, paragraph 1 as text}, {0, "Some here"})
				my check("properties of the text of a shape", class of (get properties), rich text)
			end tell
			-- Text that is empty has properties all the same.
			set object text of theBox to ""
			tell object text of theBox
				set p to properties
				my check("properties of empty text", {class of p, length of p, bold of p, link of p, character style of p, name of paragraph style of p}, {rich text, 0, false, missing value, missing value, name of its paragraph style})
				my check("empty text has nothing in it", {count of attribute runs, count of comments, count of words}, {0, 0, 0})
			end tell
			set body text of D to ""
			tell body text of D
				set p to properties
				my check("properties of an empty body", {class of p, length of p, name of paragraph style of p, name of list style of p, indent level of p, character offset of p}, {rich text, 0, "Body", "None", 1, 1})
				make new paragraph at end with data "Begun again"
				my check("paragraph made in empty text", it as text, "Begun again")
			end tell
			delete theShape
			delete theBox
		end using terms from
	end tell
end testOtherText

-- The shadow of characters, tab stops at even intervals and the decimal tab character, author colors, and misspelled words.
on testShadowTabsAndSpelling(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set body text of D to "Hello brave new world" & linefeed & "Price 12.50"
			tell body text of D
				my check("no shadow", {shadow of word 1, shadow of paragraph style of paragraph 1}, {false, false})
				set shadow of word 1 to true
				set shadow blur of word 1 to 4
				set shadow offset of word 1 to 3
				set shadow angle of word 1 to 45
				set shadow opacity of word 1 to 60
				my check("shadow", {shadow of word 1, shadow of word 2, shadow of (get properties of word 1)}, {true, false, true})
				my near("shadow blur", shadow blur of word 1, 4)
				my near("shadow offset", shadow offset of word 1, 3)
				my near("shadow angle", shadow angle of word 1, 45)
				my near("shadow opacity", shadow opacity of word 1, 60)
				set shadow of word 1 to false
				my check("shadow off", shadow of word 1, false)
				my near("default tab spacing", default tab spacing of paragraph 1, 36)
				my check("decimal tab character", decimal tab character of paragraph 1, ".")
				set default tab spacing of paragraph 2 to 50
				set decimal tab character of paragraph 2 to ","
				my near("default tab spacing set", default tab spacing of paragraph 2, 50)
				my near("default tab spacing of the paragraph before", default tab spacing of paragraph 1, 36)
				my check("decimal tab character set", {decimal tab character of paragraph 2, decimal tab character of paragraph 1}, {",", "."})
				try
					set decimal tab character of paragraph 2 to "ab"
					my refused("decimal tab character of two characters")
				on error message number n
					if n is 9999 then error message
				end try
			end tell
			my near("default tab spacing of a style", default tab spacing of paragraph style "Body" of D, 36)
			set author color of D to teal color
			my check("author color", author color of D, teal color)
			set body text of D to "Thsi is a tset of teh spell checker." & linefeed & "Fine words here."
			tell body text of D
				my check("misspelled words", {count misspelled words, (get misspelled words) as list, count misspelled words of paragraph 2}, {3, {"Thsi", "tset", "teh"}, 0})
				my check("a misspelled word", {class of misspelled word 1, character offset of misspelled word 2, suggestions of misspelled word 2 contains "test"}, {misspelled word, 11, true})
				set misspelled word 1 to "This"
				my check("misspelled word replaced", {paragraph 1 as text, count misspelled words}, {"This is a tset of teh spell checker.", 2})
				delete misspelled word 2
				my check("misspelled word deleted", paragraph 1 as text, "This is a tset of  spell checker.")
			end tell
		end using terms from
	end tell
end testShadowTabsAndSpelling
