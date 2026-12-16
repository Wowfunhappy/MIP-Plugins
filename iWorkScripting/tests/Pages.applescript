-- Pages: the page and its margins, sections with their headers and footers, breaks and page number fields,
-- footnotes, tracked changes, how items sit in the text, items made at and moved to places in the text,
-- documents without body text, tables of contents, section masters, comments on items, placeholders,
-- passwords, reducing the file size, saving as a template, and the options of export.
-- Makes its documents, checks everything of Pages.sdef, closes them without saving.
-- Returns "OK", or fails with an error that names the check.

on check(what, actual, expected)
	if actual is not expected then error "Pages test, " & what & ": expected " & my show(expected) & " but got " & my show(actual)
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

on near(what, actual, expected)
	if actual is missing value or (actual - expected) > 0.01 or (expected - actual) > 0.01 then error "Pages test, " & what & ": expected about " & expected & " but got " & my show(actual)
end near

-- An error that a check raises itself has number 9999; any other error is the refusal the check wanted.
on refused(what)
	error "Pages test, " & what & ": no error" number 9999
end refused

-- Each part has a document of its own.
on run
	repeat with part from 1 to 21
		tell application "Pages" to set D to make new document
		try
			if part is 1 then my testPage(D)
			if part is 2 then my testSections(D)
			if part is 3 then my testBreaksAndFields(D)
			if part is 4 then my testFootnotes(D)
			if part is 5 then my testChanges(D)
			if part is 6 then my testPlacement(D)
			if part is 7 then my testPageLayout(D)
			if part is 8 then my testItemsInText(D)
			if part is 9 then my testFieldElements(D)
			if part is 10 then my testSavedChanges(D)
			if part is 11 then my testTablesOfContents(D)
			if part is 12 then my testItemsDrawn(D)
			if part is 13 then my testSectionMasters(D)
			if part is 14 then my testItemComments(D)
			if part is 15 then my testPlaceholders(D)
			if part is 16 then my testPassword(D)
			if part is 17 then my testFileSizeAndTemplates(D)
			if part is 18 then my testWarnings(D)
			if part is 19 then my testImageQuality(D)
			if part is 20 then my testAnchoring(D)
		on error message number n
			tell application "Pages" to close D saving no
			error message number n
		end try
		tell application "Pages" to close D saving no
	end repeat
	return "OK"
end run

-- Page size, margins, and whether there are headers and footers.
on testPage(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set body text of D to "Some text"
			my check("page at first", {page width, page height, top margin, bottom margin, left margin, right margin, header margin, header showing, footer showing, document body} of D, {612.0, 792.0, 72.0, 72.0, 72.0, 72.0, 36.0, true, true, true})
			my near("footer margin at first", footer margin of D, 43.2)
			-- Setting them to what they are changes nothing.
			set header showing of D to true
			set footer showing of D to true
			my check("headers and footers set to what they are", {header showing of D, footer showing of D}, {true, true})
			set header showing of D to false
			set header showing of D to false
			set footer showing of D to false
			set footer showing of D to false
			my check("headers and footers off, twice", {header showing of D, footer showing of D}, {false, false})
			set header showing of D to true
			set footer showing of D to true
			my check("headers and footers on again", {header showing of D, footer showing of D}, {true, true})
			set page width of D to 595
			set page height of D to 842
			my check("page size", {page width of D, page height of D}, {595.0, 842.0})
			set top margin of D to 90
			set bottom margin of D to 80
			set left margin of D to 54
			set right margin of D to 60.5
			set header margin of D to 30
			set footer margin of D to 40
			my check("margins", {top margin, bottom margin, left margin, right margin, header margin, footer margin} of D, {90.0, 80.0, 54.0, 60.5, 30.0, 40.0})
			try
				set page width of D to 10
				my refused("page 10 points wide")
			on error message number n
				if n is 9999 then error message
			end try
			try
				set left margin of D to -5
				my refused("negative margin")
			on error message number n
				if n is 9999 then error message
			end try
			try
				set top margin of D to "high"
				my refused("margin that isn't a number")
			on error message number n
				if n is 9999 then error message
			end try
			my check("unchanged by bad values", {page width, left margin, top margin} of D, {595.0, 54.0, 90.0})

			-- Turning the header off removes what was in it.
			set center header of section 1 of D to "Head"
			set left footer of section 1 of D to "Foot"
			set header showing of D to false
			my check("header off", {header showing of D, footer showing of D, center header of section 1 of D as text, left footer of section 1 of D as text}, {false, true, "", "Foot"})
			my check("properties of a header that isn't showing", class of (get properties of center header of section 1 of D), rich text)
			set header showing of D to true
			set footer showing of D to false
			my check("footer off", {header showing of D, footer showing of D, left footer of section 1 of D as text}, {true, false, ""})
			set footer showing of D to true
			my check("footer on", footer showing of D, true)

			-- The Document inspector's Hyphenation and Ligatures.
			my check("hyphenation and ligatures at first", {hyphenation of D, use ligatures of D}, {false, true})
			set hyphenation of D to true
			set use ligatures of D to false
			my check("hyphenation and ligatures", {hyphenation of D, use ligatures of D}, {true, false})
			set hyphenation of D to false
			set use ligatures of D to true
			my check("hyphenation and ligatures back", {hyphenation of D, use ligatures of D}, {false, true})

			set p to properties of D
			my check("properties of the document", {class of p, page width of p, left margin of p, header showing of p, footer showing of p, change tracking of p, document body of p}, {document, 595.0, 54.0, true, true, false, true})
		end using terms from
	end tell
end testPage

on testSections(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set body text of D to "Chapter one" & linefeed & "Some text here" & linefeed & "Chapter two" & linefeed & "More text" & linefeed & "Chapter three"
			my check("one section", {count of sections of D, body text of section 1 of D as text}, {1, body text of D as text})
			tell section 1 of D
				my check("headers and footers at first", {left header as text, center header as text, right header as text, left footer as text, center footer as text, right footer as text}, {"", "", "", "", "", ""})
				set left header to "Left"
				set center header to "My Report"
				set right header to "Right"
				set left footer to "Foot left"
				set center footer to "Foot center"
				set right footer to "Page "
				my check("headers and footers", {left header as text, center header as text, right header as text, left footer as text, center footer as text, right footer as text}, {"Left", "My Report", "Right", "Foot left", "Foot center", "Page "})
				my check("a header is text", {class of center header, class of word 2 of center header, count of words of center header, length of center header}, {rich text, word, 2, 9})

				-- Formatting them, and what can be made in them.
				set bold of center header to true
				set color of word 2 of center header to {65535, 0, 0}
				set alignment of left footer to right
				set size of right footer to 9
				my check("formatting a header", {bold of center header, color of word 1 of center header, color of word 2 of center header, alignment of left footer, size of right footer, bold of left header}, {true, {0, 0, 0}, {65535, 0, 0}, right, 9, false})
				my check("runs of a header", count of attribute runs of center header, 2)
				my check("style of a header", name of paragraph style of center header, "Header & Footer")
				set word 1 of center header to "Our"
				my check("editing a header", center header as text, "Our Report")
				make new word at end of center header with data " 2014"
				my check("making text in a header", center header as text, "Our Report 2014")
				set p to properties of center header
				my check("properties of a header", {class of p, length of p, bold of p}, {rich text, 15, true})
				try
					set center header to {1, 2}
					my refused("header set to a list")
				on error message number n
					if n is 9999 then error message
				end try

				my check("page numbering at first", {different first page, reuse headers and footers, page number start}, {false, false, missing value})
				set different first page to true
				set page number start to 5
				my check("page numbering", {different first page, page number start}, {true, 5})
				set page number start to missing value
				set different first page to false
				my check("page numbering back", {different first page, page number start}, {false, missing value})
				-- The format of the page numbers in the headers and footers.
				my check("no page numbers, no format", page number format, missing value)
				try
					set page number format to lower roman page numbers
					my refused("a format without page numbers")
				on error message number n
					if n is 9999 then error message
				end try
				make new page number at end of left footer
				make new page number at end of right header
				my check("page number format at first", page number format, decimal page numbers)
				set page number format to upper roman page numbers
				my check("page number format", {page number format, count of page numbers of left footer, count of page numbers of right header, left footer as text}, {upper roman page numbers, 1, 1, "Foot left" & (character id 65532)})
				set page number format to decimal page numbers
				my check("page number format back", page number format, decimal page numbers)
				delete page number 1 of left footer
				delete page number 1 of right header
				my check("page numbers gone, format gone", {page number format, left footer as text, right header as text}, {missing value, "Foot left", "Right"})
				try
					set page number start to 0
					my refused("page numbers from 0")
				on error message number n
					if n is 9999 then error message
				end try
				try
					set reuse headers and footers to true
					my refused("first section reusing headers")
				on error message number n
					if n is 9999 then error message
				end try
			end tell

			try
				delete section 9 of D
				my refused("delete a section that isn't there")
			on error message number n
				if n is 9999 then error message
				my check("delete a section that isn't there", {n, message contains "section 9"}, {-1719, true})
			end try
			try
				delete footnote 9 of body text of D
				my refused("delete a footnote that isn't there")
			on error message number n
				if n is 9999 then error message
				my check("delete a footnote that isn't there", {n, message contains "footnote 9"}, {-1719, true})
			end try

			-- A new section begins cleanly with the paragraph after the place it is made at.
			set s to make new section at after paragraph 2 of body text of D
			my check("make section", {s, count of sections of D}, {section 2 of D, 2})
			my check("text of the sections", {body text of section 1 of D as text, body text of section 2 of D as text}, {"Chapter one" & linefeed & "Some text here", "Chapter two" & linefeed & "More text" & linefeed & "Chapter three"})
			my check("paragraphs as before", count of paragraphs of body text of D, 5)
			set s to make new section at before paragraph 5 of body text of D
			my check("make section before a paragraph", {s, count of sections of D, body text of section 2 of D as text, body text of section 3 of D as text}, {section 3 of D, 3, "Chapter two" & linefeed & "More text", "Chapter three"})

			-- A new section reuses the headers and footers of the one before, until told not to.
			my check("new sections reuse", reuse headers and footers of every section of D, {false, true, true})
			my check("reused footer", {left footer of section 2 of D as text, center header of section 3 of D as text}, {"Foot left", "Our Report 2014"})
			set left footer of section 3 of D to "Shared foot"
			my check("a reused footer is one footer", {left footer of section 1 of D as text, left footer of section 2 of D as text, left footer of section 3 of D as text}, {"Shared foot", "Shared foot", "Shared foot"})
			set reuse headers and footers of section 2 of D to false
			set left footer of section 2 of D to "Second foot"
			my check("a footer of its own", {reuse headers and footers of every section of D, left footer of section 1 of D as text, left footer of section 2 of D as text, left footer of section 3 of D as text}, {{false, false, true}, "Shared foot", "Second foot", "Second foot"})
			set page number start of section 2 of D to 1
			my check("numbering of the second section", {page number start of section 1 of D, page number start of section 2 of D}, {missing value, 1})
			set reuse headers and footers of section 2 of D to true
			my check("reusing again", {reuse headers and footers of section 2 of D, left footer of section 2 of D as text, left footer of section 3 of D as text}, {true, "Shared foot", "Shared foot"})

			set p to properties of section 2 of D
			my check("properties of a section", {class of p, body text of p, left footer of p, reuse headers and footers of p, different first page of p, page number start of p}, {section, "Chapter two" & linefeed & "More text", "Shared foot", true, false, 1})

			-- In the middle of a paragraph a section break splits it; at the end of the text the new section is empty.
			set s to make new section at after word 1 of paragraph 1 of body text of D
			my check("section in a paragraph", {s, count of sections of D, body text of section 1 of D as text, paragraph 1 of body text of section 2 of D as text}, {section 2 of D, 4, "Chapter", " one"})
			set s to make new section at end of body text of D
			my check("section at the end", {s, count of sections of D, body text of section 5 of D as text}, {section 5 of D, 5, ""})
			try
				make new section at end of center header of section 1 of D
				my refused("section in a header")
			on error message number n
				if n is 9999 then error message
			end try

			-- Deleting a section deletes its text.
			delete section 5 of D
			delete section 2 of D
			my check("sections deleted", {count of sections of D, body text of section 1 of D as text, body text of section 2 of D as text, body text of section 3 of D as text}, {3, "Chapter", "Chapter two" & linefeed & "More text", "Chapter three"})
			delete sections 2 thru 3 of D
			my check("a range of sections deleted", {count of sections of D, body text of D as text}, {1, "Chapter"})
			delete section 1 of D
			my check("the only section is emptied", {count of sections of D, body text of D as text}, {1, ""})
		end using terms from
	end tell
end testSections

on testBreaksAndFields(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set body text of D to "One" & linefeed & "Two" & linefeed & "Three"
			my check("one page", count of pages of D, 1)
			set b to make new page break at after paragraph 1 of body text of D
			my check("page break", {id of (character 4 of body text of D as text), count of pages of D, length of body text of D}, {5, 2, 14})
			my check("reference to the break", id of (b as text), 5)
			my check("text of the pages", {paragraph 1 of body text of page 1 of D as text, body text of page 2 of D contains "Two"}, {"One", true})
			set b to make new column break at before paragraph 3 of body text of D
			my check("column break", {id of (b as text), length of body text of D}, {12, 15})
			-- A break is a character, and is deleted like one.
			delete character 4 of body text of D
			my check("page break deleted", {length of body text of D, id of (character 5 of body text of D as text)}, {14, 12})
			delete (every character of body text of D whose it is (character id 12))
			my check("column break deleted", {length of body text of D, body text of D as text, count of pages of D}, {13, "One" & linefeed & "Two" & linefeed & "Three", 1})

			-- Fields go anywhere in text; mostly in a footer.
			tell section 1 of D
				set right footer to "Page "
				set f to make new page number at end of right footer
				make new word at end of right footer with data " of "
				set g to make new page count at end of right footer
				my check("fields in a footer", {length of right footer, right footer as text}, {11, "Page " & (character id 65532) & " of " & (character id 65532)})
				my check("a field is a character", {id of (f as text), id of (g as text), character offset of f, character offset of g}, {65532, 65532, 6, 11})
				set bold of f to true
				my check("formatting a field", {bold of character 6 of right footer, bold of character 5 of right footer}, {true, false})
				make new page number at beginning of center header
				my check("field in an empty header", {length of center header, id of (center header as text)}, {1, 65532})
				delete character 1 of center header
				my check("field deleted", length of center header, 0)
			end tell
			make new page count at end of paragraph 1 of body text of D
			my check("field in the body", {length of paragraph 1 of body text of D, id of (character 4 of body text of D as text)}, {4, 65532})
			my check("properties of text with a field", class of (get properties of paragraph 1 of body text of D), paragraph)
		end using terms from
	end tell
end testBreaksAndFields

on testFootnotes(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set body text of D to "Hello brave new world" & linefeed & "Second paragraph here" & linefeed & "Third one"
			tell body text of D
				my check("no footnotes", count of footnotes, 0)
				set f to make new footnote at after word 2 of paragraph 2 with data "A note"
				my check("make footnote", {class of f, f as text, count of footnotes, bold of f}, {footnote, "A note", 1, false})
				my check("its mark is in the text", {character offset of footnote 1, length of footnote 1, length, id of (character 39 as text)}, {39, 6, 54, 14})
				set bold of footnote 1 to true
				set color of word 2 of footnote 1 to {0, 0, 65535}
				my check("formatting a footnote", {bold of footnote 1, color of word 2 of footnote 1, color of word 1 of footnote 1, bold of paragraph 2}, {true, {0, 0, 65535}, {0, 0, 0}, false})
				my check("style of a footnote", name of paragraph style of footnote 1, "Footnote")
				set footnote 1 to "Rewritten note"
				my check("set footnote", {footnote 1 as text, count of footnotes, bold of footnote 1}, {"Rewritten note", 1, true})
				set word 1 of footnote 1 to "Second"
				my check("editing a footnote", {footnote 1 as text, count of words of footnote 1}, {"Second note", 2})

				-- In the order of their marks.
				make new footnote at end of paragraph 1 with data "First"
				make new footnote at end with data "Third"
				make new footnote at beginning of paragraph 3
				my check("footnotes in order", {(get every footnote), character offset of every footnote}, {{"First", "Second note", "", "Third"}, {22, 40, 47, 57}})
				my check("footnotes of a paragraph", {(get every footnote of paragraph 2), count of footnotes of paragraph 3}, {{"Second note"}, 2})
				set footnote 3 to "Was empty"
				my check("empty footnote set", (get every footnote), {"First", "Second note", "Was empty", "Third"})
				set p to properties of footnote 2
				my check("properties of a footnote", {class of p, length of p, character offset of p, bold of p}, {footnote, 11, 40, true})
				my check("the paragraphs are as they were", {paragraph 1 as text, count of paragraphs}, {"Hello brave new world" & (character id 14), 3})

				delete footnote 3
				my check("footnote deleted", {(get every footnote), length of paragraph 3}, {{"First", "Second note", "Third"}, 10})
				-- Those of several paragraphs: a list for each.
				delete every footnote of paragraphs 2 thru 3
				my check("footnotes of paragraphs deleted", (get every footnote), {"First"})
				make new footnote at after word 2 of paragraph 2 with data "Second note"
				set bold of footnote 2 to true
				make new footnote at end of paragraph 3 with data "Third"
				delete (every footnote whose it contains "ir")
				my check("footnotes deleted", {(get every footnote), it as text}, {{"Second note"}, "Hello brave new world" & linefeed & "Second paragraph" & (character id 14) & " here" & linefeed & "Third one"})
				-- Deleting the mark deletes the footnote.
				delete character 39
				my check("mark deleted", {count of footnotes, paragraph 2 as text}, {0, "Second paragraph here"})
				try
					make new footnote at end with data {1, 2}
					my refused("footnote made from a list")
				on error message number n
					if n is 9999 then error message
				end try
			end tell
			try
				make new footnote at end of center header of section 1 of D with data "No"
				my refused("footnote in a header")
			on error message number n
				if n is 9999 then error message
			end try
			my check("no footnote made", count of footnotes of body text of D, 0)

			-- The Document inspector's footnote settings. Endnotes are footnotes to a script too.
			my check("footnote settings", {footnote type, footnote format, footnote numbering, footnote spacing} of D, {page footnotes, arabic numerals, continuous, 10.0})
			make new footnote at end of paragraph 1 of body text of D with data "One"
			make new footnote at end of paragraph 3 of body text of D with data "Two"
			set footnote type of D to document endnotes
			set footnote format of D to roman numerals
			set footnote numbering of D to restart on each section
			set footnote spacing of D to 14.4
			my check("footnote settings changed", {footnote type, footnote format, footnote numbering, footnote spacing} of D, {document endnotes, roman numerals, restart on each section, 14.0})
			my check("endnotes", {count of footnotes of body text of D, footnote 2 of body text of D as text}, {2, "Two"})
			make new footnote at end of paragraph 2 of body text of D with data "Between"
			my check("endnote made", (get every footnote of body text of D), {"One", "Between", "Two"})
			set footnote type of D to section endnotes
			set footnote format of D to symbols
			set footnote numbering of D to restart on each page
			my check("section endnotes", {footnote type, footnote format, footnote numbering} of D, {section endnotes, symbols, restart on each page})
			set footnote type of D to page footnotes
			set footnote numbering of D to continuous
			set footnote format of D to arabic numerals
			my check("back to footnotes", {footnote type of D, count of footnotes of body text of D}, {page footnotes, 3})
			try
				set footnote spacing of D to -1
				my refused("negative footnote spacing")
			on error message number n
				if n is 9999 then error message
			end try
			try
				set footnote type of D to roman numerals
				my refused("a footnote type that is a format")
			on error message number n
				if n is 9999 then error message
			end try
			my check("settings kept", {footnote type, footnote spacing} of D, {page footnotes, 14.0})
		end using terms from
	end tell
end testFootnotes

on testChanges(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set body text of D to "Hello brave new world" & linefeed & "Second paragraph here" & linefeed & "Third one"
			my check("not tracking", {change tracking of D, count of changes of body text of D, deleted of body text of D}, {false, 0, false})
			set change tracking of D to true
			my check("tracking", change tracking of D, true)
			tell body text of D
				set word 1 to "Howdy"
				make new paragraph at end with data "Added later"
				delete word 2 of paragraph 2
				-- Deleted text stays in the text until the change is accepted.
				my check("text with changes", it as text, "HelloHowdy brave new world" & linefeed & "Second paragraph here" & linefeed & "Third one" & linefeed & "Added later")
				my check("changes", {count of changes, kind of every change, changed text of every change}, {4, {deletion, insertion, deletion, insertion}, {"Hello", "Howdy", "paragraph", linefeed & "Added later"}})
				my check("where the changes are", {character offset of changed text of change 1, length of changed text of change 1, character offset of changed text of change 3, character offset of changed text of change 4}, {1, 5, 35, 59})
				my check("who and when", {author of change 1 is not "", class of (get creation date of change 1)}, {true, date})
				-- Made under the application's author name.
				set theAuthor to author name of application "Pages"
				my check("changes by the author name", {author of change 2, count of (changes whose author is theAuthor), count of (changes whose author is "Nobody At All")}, {theAuthor, 4, 0})
				set p to properties of change 3
				my check("properties of a change", {class of p, kind of p, changed text of p, author of p}, {change, deletion, "paragraph", author of change 1})
				my check("changes of a paragraph", {count of changes of paragraph 1, kind of change 1 of paragraph 2, count of changes of paragraph 3, count of changes of paragraph 4}, {2, deletion, 0, 1})

				-- Telling deleted text from the rest.
				my check("counts include deleted text", {count of paragraphs, length, character offset of paragraph 2}, {4, 70, 28})
				my check("runs end at changes", (get every attribute run), {"Hello", "Howdy", " brave new world" & linefeed & "Second ", "paragraph", " here" & linefeed & "Third one", linefeed & "Added later"})
				my check("deleted", deleted of every attribute run, {true, false, false, true, false, false})
				my check("runs that aren't deleted", (get every attribute run whose deleted is false), {"Howdy", " brave new world" & linefeed & "Second ", " here" & linefeed & "Third one", linefeed & "Added later"})
				my check("deleted is of the first character", {deleted of it, deleted of word 2 of paragraph 2, deleted of paragraph 3, deleted of changed text of change 3, deleted of changed text of change 2}, {true, true, false, true, false})
				my check("deleted, in properties", deleted of (get properties of word 2 of paragraph 2), true)
			end tell
			
			-- The markup view: what the window, and so a PDF, shows of the changes.
			set f to POSIX path of (path to temporary items) & "Pages Test Markup.pdf"
			my check("markup view", markup view of D, markup)
			export D to POSIX file f as PDF
			my check("PDF with markup", my pdfWords(f), {true, true})
			set markup view of D to markup without deletions
			my check("markup without deletions", markup view of D, markup without deletions)
			export D to POSIX file f as PDF
			my check("PDF without deletions", my pdfWords(f), {false, true})
			set markup view of D to final
			export D to POSIX file f as PDF
			my check("PDF final", my pdfWords(f), {false, true})
			my check("final: deleted text still read", {markup view of D, body text of D as text}, {final, "HelloHowdy brave new world" & linefeed & "Second paragraph here" & linefeed & "Third one" & linefeed & "Added later"})
			set markup view of D to markup
			do shell script "rm -f " & quoted form of f
			
			tell body text of D

				-- One at a time.
				accept change 1
				my check("deletion accepted", {count of changes, paragraph 1 as text}, {3, "Howdy brave new world"})
				reject change 1
				my check("insertion rejected", {count of changes, paragraph 1 as text}, {2, " brave new world"})
				reject change 1
				my check("deletion rejected", {count of changes, paragraph 2 as text, deleted of word 2 of paragraph 2}, {1, "Second paragraph here", false})
				accept change 1
				my check("insertion accepted", {count of changes, it as text, deleted of it}, {0, " brave new world" & linefeed & "Second paragraph here" & linefeed & "Third one" & linefeed & "Added later", false})

				-- Whole paragraphs, and every change at once.
				delete paragraph 2
				make new paragraph at beginning with data "New first"
				set bold of paragraph 4 to true
				my check("paragraph changes", {kind of every change, changed text of every change}, {{insertion, deletion}, {"New first" & linefeed, "Second paragraph here" & linefeed}})
				reject every change
				my check("every change rejected", {count of changes, it as text}, {0, " brave new world" & linefeed & "Second paragraph here" & linefeed & "Third one" & linefeed & "Added later"})
				delete paragraph 2
				make new paragraph at beginning with data "New first"
				set word 1 of last paragraph to "Appended"
				my check("mixed changes", count of changes, 4)
				accept every change
				my check("every change accepted", {count of changes, it as text}, {0, "New first" & linefeed & " brave new world" & linefeed & "Third one" & linefeed & "Appended later"})

				-- A change that is gone is left alone.
				delete word 1
				set c to change 1
				accept c
				try
					accept c
				end try
				my check("accepting twice", {count of changes, paragraph 1 as text}, {0, " first"})
				make new word at end with data " now"
			end tell
			try
				set change tracking of D to false
				my refused("tracking off with changes pending")
			on error message number n
				if n is 9999 then error message
			end try
			my check("still tracking", change tracking of D, true)
			accept every change of body text of D
			set change tracking of D to false
			my check("tracking off", {change tracking of D, count of changes of body text of D}, {false, 0})
			set word 1 of body text of D to "x"
			my check("not tracked", count of changes of body text of D, 0)

			-- A scripting author: what scripts add is by a second author, with a color of its own; the author
			-- name, and what was added under it, stay as they are.
			set theAuthor to author name
			my check("no scripting author", scripting author, missing value)
			set body text of D to "One two three. Four five six."
			set change tracking of D to true
			make new comment at word 1 of body text of D with properties {text:"By the user"}
			set word 2 of body text of D to "TWO"
			set userColor to author color of D
			try
				set scripting author to "Scripting Author Test"
				my check("scripting author", scripting author, "Scripting Author Test")
				make new comment at word 4 of body text of D with properties {text:"By the script"}
				set word 5 of body text of D to "FIVE"
				tell body text of D
					my check("comments by both", author of every comment, {theAuthor, "Scripting Author Test"})
					my check("changes by both", author of every change, {theAuthor, theAuthor, "Scripting Author Test", "Scripting Author Test"})
				end tell
				my check("author name kept", author name, theAuthor)
				if author color of D is userColor then error "Pages test, scripting author: the same color as the user's"
				set scripting author to missing value
			on error message number n
				set scripting author to missing value
				error message number n
			end try
			my check("scripting author off", scripting author, missing value)
			my check("the user's color", author color of D, userColor)
			set word 6 of body text of D to "SIX"
			my check("changes by the author name again", author of changes 5 thru 6 of body text of D, {theAuthor, theAuthor})
			reject every change of body text of D
			my check("rejected", {count of changes of body text of D, body text of D as text}, {0, "One two three. Four five six."})
			set change tracking of D to false
		end using terms from
	end tell
end testChanges

-- How items sit in the text.
on testPlacement(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set body text of D to "Hello brave new world" & linefeed & "Second paragraph here" & linefeed & "Third one"
			tell page 1 of D to make new shape with properties {position:{100, 300}, width:120, height:80}
			tell page 1 of D to make new text item with properties {position:{300, 300}, width:120, height:80, object text:"Box"}
			set s to shape 1 of D
			my check("a new item is fixed", {placement of s, wrap of s, character offset of s, count of shapes of D, count of shapes of page 1 of D}, {fixed, automatic wrap, missing value, 1, 1})
			my near("extra space at first", extra space of s, 12)
			repeat with w in {wrap around, wrap above and below, no wrap, automatic wrap}
				set wrap of s to w
				my check("wrap", wrap of s, contents of w)
			end repeat
			set extra space of s to 20
			my near("extra space", extra space of s, 20)
			try
				set extra space of s to -1
				my refused("negative extra space")
			on error message number n
				if n is 9999 then error message
			end try
			-- Text Fit and Alpha: a shape has no alpha.
			my check("text fit at first", {text fit of s, wrap alpha of s}, {outline fit, missing value})
			set text fit of s to box fit
			my check("text fit", text fit of s, box fit)
			set text fit of s to outline fit
			try
				set wrap alpha of s to 20
				my refused("alpha of a shape")
			on error message number n
				if n is 9999 then error message
			end try
			-- Repeat Header Rows on Each Page.
			set t to make new table at page 1 of D with properties {position:{72, 500}}
			my check("header rows repeat at first", repeating header rows of t, true)
			set repeating header rows of t to false
			my check("header rows don't repeat", repeating header rows of t, false)
			set repeating header rows of t to true
			my check("header rows repeat", repeating header rows of t, true)
			delete t

			set placement of s to moving
			my check("moving", {placement of s, class of (get character offset of s), count of shapes of D}, {moving, integer, 1})
			set wrap of s to wrap above and below
			my check("moving keeps its wrap", {placement of s, wrap of s}, {moving, wrap above and below})
			my near("moving keeps its extra space", extra space of s, 20)

			-- Inline, the item is a character of the text, and still an item of the document.
			set placement of shape 1 of D to inline
			set n to character offset of shape 1 of D
			my check("inline", {placement of shape 1 of D, wrap of shape 1 of D, count of shapes of D, class of iWork items of D, id of (character n of body text of D as text)}, {inline, no wrap, 1, {text item, shape}, 65532})
			my check("properties of an inline item", {class, placement, character offset} of (get properties of shape 1 of D), {shape, inline, n})
			set fill color of shape 1 of D to {65535, 0, 0}
			my check("an inline item is an item like the others", {fill color of shape 1 of D, width of shape 1 of D, height of shape 1 of D}, {{65535, 0, 0}, 120, 80})
			set width of shape 1 of D to 90
			set height of shape 1 of D to 60
			my check("size of an inline item", {width of shape 1 of D, height of shape 1 of D, placement of shape 1 of D}, {90, 60, inline})
			-- An inline item is selected as a click selects it.
			set selectedBefore to selection of D
			set selection of D to shape 1 of D
			my check("inline item selected", {selection of D, width of (selection of D)}, {{shape 1 of D}, 90})
			set selection of D to selectedBefore
			try
				set wrap of shape 1 of D to wrap around
				my refused("wrap of an inline item")
			on error message number n
				if n is 9999 then error message
			end try
			set inlineSpot to position of shape 1 of D
			set placement of shape 1 of D to moving
			my check("moving again", {placement of shape 1 of D, count of shapes of D}, {moving, 1})
			-- It stays at its line, a point down from the top of the line, as an item dropped there.
			my check("moving again, at its line", item 2 of (get position of shape 1 of D), (item 2 of inlineSpot) + 1)
			set placement of shape 1 of D to inline
			set placement of shape 1 of D to fixed
			my check("fixed again", {placement of shape 1 of D, character offset of shape 1 of D, count of shapes of page 1 of D, body text of D as text}, {fixed, missing value, 1, "Hello brave new world" & linefeed & "Second paragraph here" & linefeed & "Third one"})

			-- Deleting an inline item takes its character out of the text.
			set placement of text item 1 of D to inline
			my check("inline text item", {placement of text item 1 of D, length of body text of D}, {inline, 54})
			delete text item 1 of D
			my check("inline item deleted", {count of text items of D, length of body text of D, count of iWork items of D}, {0, 53, 1})

			my check("placement in properties", {placement, wrap, character offset} of (get properties of shape 1 of D), {fixed, automatic wrap, missing value})
		end using terms from
	end tell
end testPlacement

-- A document without body text is made of pages.
on testPageLayout(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set body text of D to "Text that will go" & linefeed & "More of it"
			tell page 1 of D to make new shape with properties {position:{100, 300}, width:120, height:80}
			set placement of shape 1 of D to moving
			try
				make new page at end of pages of D
				my refused("page made in a document with body text")
			on error message number n
				if n is 9999 then error message
			end try
			try
				delete page 1 of D
				my refused("page deleted in a document with body text")
			on error message number n
				if n is 9999 then error message
			end try
			-- The current page is a page like the others.
			try
				delete current page of D
				my refused("current page deleted in a document with body text")
			on error message number n
				if n is 9999 then error message
				my check("deleting the current page says what to do", message contains "Delete the text", true)
			end try
			try
				move current page of D to end of pages of D
				my refused("current page moved in a document with body text")
			on error message number n
				if n is 9999 then error message
				my check("moving the current page says what to do", message contains "Move the text", true)
			end try

			set document body of D to false
			my check("no body", {document body of D, count of pages of D, body text of D, count of shapes of page 1 of D, placement of shape 1 of D}, {false, 1, missing value, 1, fixed})
			my check("properties without a body", {class, document body, body text} of (get properties of D), {document, false, missing value})

			set p to make new page at end of pages of D
			my check("page at end", {p, count of pages of D}, {page 2 of D, 2})
			tell page 2 of D to make new text item with properties {position:{50, 60}, width:100, height:50}
			tell page 2 of D to make new line with properties {start point:{10, 20}, end point:{110, 20}}
			my check("items on the pages", {class of iWork items of page 1 of D, class of iWork items of page 2 of D, position of text item 1 of page 2 of D, start point of line 1 of page 2 of D, end point of line 1 of page 2 of D}, {{shape}, {text item, line}, {50, 60}, {10, 20}, {110, 20}})
			set end point of line 1 of page 2 of D to {200, 300}
			my check("end of a line on a second page", {start point of line 1 of page 2 of D, end point of line 1 of page 2 of D}, {{10, 20}, {200, 300}})
			set p to make new page at after page 1 of D
			my check("page after", {p, count of pages of D, class of iWork items of every page of D}, {page 2 of D, 3, {{shape}, {}, {text item, line}}})
			set p to make new page at beginning of pages of D
			my check("page at beginning", {p, count of pages of D, class of iWork items of every page of D}, {page 1 of D, 4, {{}, {shape}, {}, {text item, line}}})
			set p to make new page at before page 4 of D
			my check("page before", {p, count of pages of D, class of iWork items of every page of D}, {page 4 of D, 5, {{}, {shape}, {}, {}, {text item, line}}})
			tell D to make new page
			my check("page made by the document", count of pages of D, 6)

			delete page 1 of D
			my check("page deleted", {count of pages of D, class of iWork items of page 1 of D}, {5, {shape}})
			delete page 1 of D
			my check("page deleted with its items", {count of pages of D, count of shapes of D}, {4, 0})
			-- The current page is the page shown, deleted as it is deleted by its number.
			tell D to make new page
			delete current page of D
			my check("current page deleted", {count of pages of D, (current page of D) is not missing value}, {4, true})

			-- Body text again: empty, in the sections that the pages were.
			set document body of D to true
			my check("body again", {document body of D, count of words of body text of D, count of sections of D}, {true, 0, 4})
			make new word at end of body text of D with data "Back"
			my check("text again", {count of words of body text of D, body text of last section of D as text}, {1, "Back"})
		end using terms from
	end tell
end testPageLayout

-- Items made at a place in the body text, and moved to one.
on testItemsInText(D)
	set imagePath to POSIX path of (path to temporary items) & "Pages Test.jpg"
	do shell script "sips -s format jpeg -Z 200 '/Library/Desktop Pictures/Zebras.jpg' --out " & quoted form of imagePath
	set theImage to POSIX file imagePath
	tell application "Pages"
		using terms from script "Pages Scripting"
			set t to ""
			repeat with i from 1 to 60
				set t to t & "Paragraph " & i & " of the text, long enough to fill some of the line." & linefeed
			end repeat
			set body text of D to t
			set n to length of body text of D
			my check("two pages of text", count of pages of D, 2)

			-- Where text is: the page it begins on, and the top left of its first line there, with the line's height.
			set lh to line height of paragraph 1 of body text of D
			my check("where the text begins", {position of paragraph 1 of body text of D, lh > 10 and lh < 20}, {{72, 72}, true})
			set {x, y} to position of paragraph 2 of body text of D
			my check("the line below", {x, (y - 72 - lh) ^ 2 < 0.25}, {72, true})
			set {x, y} to position of word 3 of paragraph 1 of body text of D
			my check("a word along the line", {x > 100, y}, {true, 72})
			my check("the pages of paragraphs", {containing page of paragraph 1 of body text of D, containing page of paragraph 60 of body text of D}, {page 1 of D, page 2 of D})
			my check("text in a header", {containing page, position, line height} of center header of section 1 of D, {missing value, missing value, missing value})
			tell page 2 of D to set box to make new shape with properties {position:{300, 400}, width:200, height:100, object text:"Inside"}
			set {x, y} to position of object text of box
			my check("text of a shape", {containing page of object text of box, x > 300 and x < 500, y > 400 and y < 500, line height of object text of box > 10}, {page 2 of D, true, true, true})
			delete box

			-- Inline at the place, unless the placement says otherwise.
			set tb to make new table at after paragraph 12 of body text of D with properties {row count:2, column count:2, name:"In text"}
			my check("table made in the text", {class of tb, placement of tb, name of tb, count of tables of D, length of body text of D}, {table, inline, "In text", 1, n + 1})
			my check("table after paragraph 12", (character offset of tb) + 2, character offset of paragraph 13 of body text of D)
			-- The text of a cell is where its cell is: the top left corner of the cell.
			set value of cell "A1" of tb to "Cell"
			my check("text of a cell", {containing page, position, line height} of object text of cell "A1" of tb, {page 1 of D, position of tb, missing value})
			set sh to make new shape at before paragraph 3 of body text of D with properties {width:30, height:20}
			my check("shape made in the text", {class of sh, placement of sh, width of sh, height of sh}, {shape, inline, 30, 20})
			my check("shape before paragraph 3", character offset of sh, character offset of paragraph 3 of body text of D)
			-- As Insert puts it with the insertion point at the end of paragraph 50: in the middle of the column (72 to
			-- 540), 12 points below the top of that line, which goes below it, and anchored to the end of the line above.
			set lineTop to item 2 of (get position of paragraph 50 of body text of D)
			set ti to make new text item at after paragraph 50 of body text of D with properties {object text:"Box", width:100, placement:moving}
			my check("text item anchored in the text", {class of ti, placement of ti, object text of ti as text}, {text item, moving, "Box"})
			my check("text item above the line of paragraph 50", (character offset of ti) + 2, character offset of paragraph 50 of body text of D)
			set {x, y} to position of ti
			my check("text item where Insert puts it", {x, (y - (lineTop + 12)) ^ 2 < 1}, {72 + (468 - 100) / 2, true})
			set ch to make new chart at end of body text of D with properties {width:240, height:160}
			my check("chart made in the text", {class of ch, placement of ch, character offset of ch, width of ch, height of ch}, {chart, inline, length of body text of D, 240, 160})
			set ln to make new line at after word 2 of paragraph 5 of body text of D
			my check("line made in the text", {class of ln, placement of ln}, {line, inline})
			my check("line after a word", (character offset of ln) + 2, character offset of word 3 of paragraph 5 of body text of D)
			my check("items of the document", {count of tables of D, count of shapes of D, count of text items of D, count of charts of D, count of lines of D, length of body text of D}, {1, 1, 1, 2 - 1, 1, n + 5})
			try
				make new table at after paragraph 5 of body text of D with properties {placement:moving}
				my refused("moving table made in the text")
			on error message number m
				if m is 9999 then error message
			end try
			try
				make new shape at end of center header of section 1 of D
				my refused("shape made in a header")
			on error message number m
				if m is 9999 then error message
			end try
			my check("nothing made by the refusals", {count of tables of D, count of shapes of D}, {1, 1})

			-- Insert at the insertion point gives a chart the size of its frame, which grows it by its labels and legend;
			-- the legend then sits on the chart, with the title above it. On a page, the legend is above the title.
			set c1 to make new chart at after paragraph 40 of body text of D with properties {title showing:true}
			my check("chart made in the text at Insert's size", {placement of c1, width of c1, height of c1}, {inline, 428, 342})
			my check("its title above its legend", (item 2 of (get legend position of c1)) - (item 2 of (get position of c1)) > 10, true)
			-- Its legend moved to the right goes as far as a drag takes it, past the column: the chart is around it, and
			-- its body stays.
			set {legendX, legendY} to legend position of c1
			set chartPlace to position of c1
			set legend position of c1 to {legendX + 240, legendY}
			my check("an inline chart's legend moved right", {legend position of c1, position of c1, width of c1}, {{legendX + 240, legendY}, chartPlace, legendX + 240 + (legend width of c1) - (item 1 of chartPlace)})
			set c2 to make new chart at after paragraph 44 of body text of D with properties {width:440, height:280, title showing:true, placement:moving}
			my check("chart of a given size made in the text", {placement of c2, position of c2, width of c2, height of c2}, {moving, {72 + (468 - 440) / 2, item 2 of (get position of c2)}, 440, 280})
			my check("its title above its legend too", (item 2 of (get legend position of c2)) - (item 2 of (get position of c2)) > 10, true)
			tell page 1 of D to set c3 to make new chart with properties {title showing:true, position:{72, 300}}
			my check("chart made on a page", {placement of c3, width of c3, height of c3, legend position of c3}, {fixed, 400, 300, {92, 300}})
			-- Made to move with the text at a position, on a page or at a place in the text: where it was put.
			tell page 1 of D to set c4 to make new chart with properties {position:{80, 450}, placement:moving}
			my check("moving chart made on a page", {placement of c4, position of c4}, {moving, {80, 450}})
			set c5 to make new chart at after paragraph 2 of body text of D with properties {position:{80, 300}, width:200, height:150, placement:moving}
			my check("moving chart made in the text at a position", {placement of c5, position of c5, width of c5, height of c5}, {moving, {80, 300}, 200, 150})
			delete c5
			delete c4
			delete c3
			delete c2
			delete c1
			my check("charts made in the text deleted", {count of charts of D, length of body text of D}, {1, n + 5})

			-- An inline item is where the text puts it, on whatever page that is.
			set spot to position of tb
			my check("position of an inline table", {class of spot, (item 1 of spot) ≥ 72, (item 2 of spot) > 72}, {list, true, true})
			try
				set position of tb to {10, 10}
				my refused("position of an inline item")
			on error message number m
				if m is 9999 then error message
			end try
			set width of ch to 300
			my check("width of an inline chart", {width of ch, height of ch}, {300, 160})

			-- Moving: an item in the text stays as it is, inline or moving.
			set moved to move tb to after paragraph 20 of body text of D
			my check("inline table moved", {class of moved, placement of moved, (character offset of moved) + 2, count of tables of D}, {table, inline, character offset of paragraph 21 of body text of D, 1})
			move table 1 of D to before paragraph 2 of body text of D
			my check("inline table moved back", character offset of table 1 of D, character offset of paragraph 2 of body text of D)
			set moved to move ti to end of paragraph 30 of body text of D
			my check("anchored text item moved", {placement of moved, (character offset of moved) + 2}, {moving, character offset of paragraph 31 of body text of D})
			-- One that was fixed on its page becomes inline.
			tell page 1 of D to set fx to make new shape with properties {position:{300, 500}, width:40, height:40}
			my check("a fixed shape", {placement of fx, position of fx, character offset of fx}, {fixed, {300, 500}, missing value})
			set moved to move fx to after word 2 of paragraph 8 of body text of D
			my check("fixed shape moved into the text", {placement of moved, (character offset of moved) + 2, count of shapes of D}, {inline, character offset of word 3 of paragraph 8 of body text of D, 2})
			try
				move table 1 of D to end of center header of section 1 of D
				my refused("table moved to a header")
			on error message number m
				if m is 9999 then error message
			end try

			-- The character that is the anchor: moving it moves the item, deleting it deletes the item.
			set o to character offset of table 1 of D
			move character o of body text of D to end of paragraph 1 of body text of D
			my check("anchor character moved", {count of tables of D, (character offset of table 1 of D) + 2}, {1, character offset of paragraph 2 of body text of D})
			try
				move paragraph 1 of body text of D to end of paragraph 4 of body text of D
				my refused("text moved with an item in it")
			on error message number m
				if m is 9999 then error message
			end try
			my check("the item is still there", {count of tables of D, name of table 1 of D}, {1, "In text"})
			set n to length of body text of D
			delete character (character offset of table 1 of D) of body text of D
			my check("anchor character deleted", {count of tables of D, length of body text of D}, {0, n - 1})
			delete ti
			my check("anchored item deleted", {count of text items of D, length of body text of D}, {0, n - 2})
			delete line 1 of D
			my check("inline item deleted", {count of lines of D, length of body text of D}, {0, n - 3})

			-- A placement given to "make" on a page: the answer is the item where it now is.
			tell page 1 of D to set tb to make new table with properties {row count:2, column count:2, name:"Made inline", placement:inline}
			my check("table made inline on a page", {class of tb, placement of tb, name of tb}, {table, inline, "Made inline"})
			tell page 1 of D to set sh to make new shape with properties {position:{300, 300}, width:20, height:20, placement:moving}
			my check("shape made moving on a page", {class of sh, placement of sh, position of sh, width of sh, height of sh}, {shape, moving, {300, 300}, 20, 20})
			tell page 1 of D to set sh to make new shape with properties {width:25, height:15, placement:inline}
			my check("shape made inline on a page", {class of sh, placement of sh, width of sh, height of sh}, {shape, inline, 25, 15})
			-- The page has a shape that moves with the text: the answer is still the new one.
			tell page 1 of D to set sh to make new shape with properties {position:{100, 650}, width:33, height:12}
			my check("shape made beside a moving one", {placement of sh, width of sh, position of sh}, {fixed, 33, {100, 650}})
			delete sh

			-- Images, inline and anchored.
			set n to length of body text of D
			set img to make new image at after paragraph 3 of body text of D with properties {file:theImage, width:60}
			my check("image made in the text", {class of img, placement of img, width of img, (character offset of img) + 2, length of body text of D}, {image, inline, 60, character offset of paragraph 4 of body text of D, n + 1})
			-- Text doesn't wrap around an inline image: its Text Fit is off in the inspector, and refused here.
			try
				set text fit of img to box fit
				error "Pages test failed: text fit of an inline image set" number 9999
			on error message number errorNumber
				if errorNumber is 9999 then error message
				my check("text fit of an inline image refused", message contains "inline", true)
			end try
			-- As Insert puts it for an insertion point there: in the middle of the column, 12 points below the top of
			-- the line, and anchored to the end of the line above it (here the end of paragraph 6).
			set lineTop to item 2 of (get position of paragraph 7 of body text of D)
			set img to make new image at before paragraph 7 of body text of D with properties {file:theImage, width:50, placement:moving}
			my check("image anchored in the text", {class of img, placement of img, (character offset of img) + 2, count of images of D}, {image, moving, character offset of paragraph 7 of body text of D, 2})
			set {x, y} to position of img
			my check("where Insert puts it", {x, (y - (lineTop + 12)) ^ 2 < 1}, {72 + (468 - 50) / 2, true})
			-- Moved, it is anchored again where it ends up, as when it is dragged there; the text selected stays selected.
			set selection of D to word 2 of paragraph 30 of body text of D
			set lineTop to item 2 of (get position of paragraph 12 of body text of D)
			set position of img to {300, lineTop}
			set o to character offset of img
			my check("moved image", {placement of img, position of img, (selection of D) as text}, {moving, {300, lineTop}, "30"})
			-- (As when it is dropped there: anchored to the text above it, here the end of paragraph 10.)
			my check("anchored at its new place", o ≥ (character offset of paragraph 10 of body text of D) and o < (character offset of paragraph 12 of body text of D), true)
			set rotation of img to 10
			my check("turned image", {placement of img, rotation of img, (selection of D) as text}, {moving, 10, "30"})
			set rotation of img to 0
			-- Made with a position at a place in the text: put there, on the page of the place, and anchored where it
			-- lands, as when it is dragged there or its position is set.
			set lineTop to item 2 of (get position of paragraph 22 of body text of D)
			set img to make new image at before paragraph 2 of body text of D with properties {file:theImage, width:50, placement:moving, position:{100, lineTop}}
			set o to character offset of img
			my check("image made at a position", {placement of img, position of img}, {moving, {100, lineTop}})
			my check("anchored where it was put", o ≥ (character offset of paragraph 20 of body text of D) and o < (character offset of paragraph 22 of body text of D), true)
			delete every image of D
			my check("images deleted", {count of images of D, length of body text of D}, {0, n})
			-- The Alpha of a picture whose outline the text follows.
			tell page 1 of D to set fi to make new image with properties {file:theImage, position:{300, 400}, width:60}
			my check("alpha at first", {text fit of fi, wrap alpha of fi}, {outline fit, 50.0})
			set wrap alpha of fi to 25
			my check("alpha", wrap alpha of fi, 25.0)
			set text fit of fi to box fit
			my check("no alpha for a box", {text fit of fi, wrap alpha of fi}, {box fit, missing value})
			delete fi
			-- With images in the text already, moving and inline, the new one is the one put in place.
			make new image at after paragraph 4 of body text of D with properties {file:theImage, width:40, placement:moving}
			set o to character offset of (first image of D whose width is 40)
			set img to make new image at after paragraph 2 of body text of D with properties {file:theImage, width:70}
			my check("image made beside a moving one", {placement of img, width of img, (character offset of img) + 2}, {inline, 70, character offset of paragraph 3 of body text of D})
			my check("the moving image stays", {placement, character offset} of (first image of D whose width is 40), {moving, o + 1})
			set img to make new image at after paragraph 1 of body text of D with properties {file:theImage, width:90, placement:moving}
			my check("moving image made beside both", {placement of img, width of img, (character offset of img) + 2}, {moving, 90, character offset of paragraph 2 of body text of D})
			my check("the others stay", {placement of (first image of D whose width is 40), character offset of (first image of D whose width is 40), placement of (first image of D whose width is 70)}, {moving, o + 2, inline})
			tell page 1 of D to set img to make new image with properties {file:theImage, width:55, position:{300, 600}}
			my check("image made on a page beside them", {placement of img, width of img, count of images of D}, {fixed, 55, 4})
			delete every image of D
			my check("images deleted again", {count of images of D, length of body text of D}, {0, n})
			-- The body text deleted is emptied, as deleting every character of it empties it. (The shape made to move
			-- with the text, anchored at its end, stays, as it does when the characters are deleted.)
			delete body text of D
			my check("body text deleted", {count of words of body text of D, length of body text of D < 2, count of pages of D}, {0, true, 1})
		end using terms from
	end tell
	do shell script "rm -f " & quoted form of imagePath
end testItemsInText

-- Page numbers and page counts as elements of text.
on testFieldElements(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set center footer of section 1 of D to "Page "
			make new page number at end of center footer of section 1 of D
			make new attribute run at end of center footer of section 1 of D with data " of "
			make new page count at end of center footer of section 1 of D
			tell center footer of section 1 of D
				my check("fields of a footer", {count of page numbers, count of page counts, length}, {1, 1, 11})
				my check("where the fields are", {character offset of page number 1, character offset of page count 1, class of page number 1, class of page count 1}, {6, 11, page number, page count})
				delete page count 1
				my check("page count deleted", {count of page numbers, count of page counts, length}, {1, 0, 10})
				delete every page number
				my check("page numbers deleted", {count of page numbers, it as text}, {0, "Page  of "})
			end tell
			my check("no fields in the body", {count of page numbers of body text of D, count of page counts of body text of D}, {0, 0})

			-- Date and time fields: the text of the date they show, in a format of their menu.
			set body text of D to "Written on " & linefeed & "Second paragraph"
			set theDate to date "Tuesday, January 7, 2014 9:41:00 AM"
			set f to make new date field at end of paragraph 1 of body text of D
			my check("a date field as Insert makes it", {class of f, format of f, (current date) - (date of f) < 60}, {date field, full date, true})
			my check("its text", {count of date fields of body text of D, character offset of date field 1 of body text of D, count of page numbers of body text of D}, {1, 12, 0})
			set date of f to theDate
			my check("date set", {date of date field 1 of body text of D, date field 1 of body text of D as text, paragraph 1 of body text of D as text}, {theDate, "Tuesday, January 7, 2014", "Written on Tuesday, January 7, 2014"})
			set format of date field 1 of body text of D to short date
			my check("format set", {format of date field 1 of body text of D, date field 1 of body text of D as text, date of date field 1 of body text of D}, {short date, "1/7/14", theDate})
			set format of date field 1 of body text of D to long date and time
			my check("date and time", date field 1 of body text of D as text, "January 7, 2014 at 9:41 AM")
			make new date field at beginning of paragraph 2 of body text of D with properties {date:theDate, format:medium time, italic:true}
			my check("made with properties", {count of date fields of body text of D, date field 2 of body text of D as text, italic of date field 2 of body text of D, count of date fields of paragraph 2 of body text of D}, {2, "9:41:00 AM", true, 1})
			my check("properties of a date field", {class, format, date} of (get properties of date field 2 of body text of D), {date field, medium time, theDate})
			make new date field at end of center header of section 1 of D with properties {format:long date, date:theDate}
			my check("in a header", center header of section 1 of D as text, "January 7, 2014")
			try
				set format of date field 1 of body text of D to page footnotes
				my refused("a format that isn't a date format")
			on error message number m
				if m is 9999 then error message
			end try
			delete date field 1 of body text of D
			my check("date field deleted", {count of date fields of body text of D, paragraph 1 of body text of D as text}, {1, "Written on "})
			delete every date field of center header of section 1 of D
			my check("every date field deleted", center header of section 1 of D as text, "")

			-- The columns of the body text.
			set body text of D to "One" & linefeed & "Two" & linefeed & "Three"
			my check("one column", {column count of body text of D, column gutter of body text of D}, {1, missing value})
			set selection of D to paragraph 1 of body text of D
			set column count of paragraph 2 of body text of D to 3
			set sel to selection of D
			my check("the selection stays where it was", {character offset of sel, length of sel}, {1, 3})
			-- Properties and elements of the selection, directly: as they are of what it refers to.
			set bold of (selection of D) to true
			my check("bold of the selection", {bold of (selection of D), bold of paragraph 1 of body text of D, bold of paragraph 2 of body text of D}, {true, true, false})
			my check("words of the selection", {word 1 of (selection of D), count characters of (selection of D)}, {"One", 3})
			set bold of (selection of D) to false
			my check("three columns, for the whole section", {column count of body text of D, column count of paragraph 1 of body text of D, class of (get column gutter of body text of D)}, {3, 3, real})
			set column gutter of body text of D to 36
			my near("gutter", column gutter of body text of D, 36)
			make new column break at after paragraph 1 of body text of D
			my check("column break", {count of pages of D, id of (character 4 of body text of D as text)}, {1, 12})
			try
				set column count of body text of D to 0
				my refused("no columns")
			on error message number m
				if m is 9999 then error message
			end try
			try
				set column gutter of body text of D to 500
				my refused("a gutter as wide as the page")
			on error message number m
				if m is 9999 then error message
			end try
			set column count of body text of D to 1
			my check("one column again", {column count of body text of D, column gutter of body text of D}, {1, missing value})
			try
				set column gutter of body text of D to 20
				my refused("gutter of one column")
			on error message number m
				if m is 9999 then error message
			end try
			tell page 1 of D to make new text item with properties {object text:"Box"}
			my check("text in a text item", column count of object text of text item 1 of D, 1)
			try
				set column count of object text of text item 1 of D to 2
				my refused("columns of the text of a text item")
			on error message number m
				if m is 9999 then error message
			end try
			make new page number at end of body text of D
			my check("a field in the body", {count of page numbers of body text of D, exists page number 1 of body text of D, exists page number 2 of body text of D}, {1, true, false})
		end using terms from
	end tell
end testFieldElements

-- Changes that were read from a file are accepted and rejected like any.
on testSavedChanges(D)
	set f to POSIX path of (path to temporary items) & "Pages Test Changes.pages"
	do shell script "rm -rf " & quoted form of f
	set theFile to POSIX file f
	tell application "Pages"
		using terms from script "Pages Scripting"
			-- (In a document of its own: D is closed by the run handler.)
			set E to make new document
			set body text of E to "Hello brave new world" & linefeed & "Second paragraph here"
			-- A paragraph's background color is kept with the document, as the inspector's is.
			set paragraph background color of paragraph 2 of body text of E to {0, 65535, 65535}
			set change tracking of E to true
			set word 2 of body text of E to "bold"
			make new paragraph at end of body text of E with data "Added later"
			my check("changes before saving", count of changes of body text of E, 3)
			save E in theFile
			-- Saved, it has another name; it is the front document.
			close document 1 saving no
			set D2 to open theFile
			try
				my check("changes after opening", {count of changes of body text of D2, kind of change 1 of body text of D2, changed text of change 1 of body text of D2 as text}, {3, deletion, "brave"})
				my check("paragraph background color after opening", {paragraph background color of paragraph 1 of body text of D2, paragraph background color of paragraph 2 of body text of D2}, {missing value, {0, 65535, 65535}})
				accept change 1 of body text of D2
				my check("change accepted", count of changes of body text of D2, 2)
				reject every change of body text of D2
				my check("changes rejected", {count of changes of body text of D2, body text of D2 as text}, {0, "Hello  new world" & linefeed & "Second paragraph here"})
				set change tracking of D2 to false
				my check("tracking off", change tracking of D2, false)
			on error message number m
				close D2 saving no
				do shell script "rm -rf " & quoted form of f
				error message number m
			end try
			close D2 saving no
		end using terms from
	end tell
	do shell script "rm -rf " & quoted form of f
end testSavedChanges

-- Tables of contents.
on testTablesOfContents(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set body text of D to "Intro" & linefeed & "Chapter One" & linefeed & "Text one." & linefeed & "Chapter Two" & linefeed & "Text two." & linefeed & "Chapter Three" & linefeed & "The end."
			set paragraph style of paragraph 2 of body text of D to "Heading"
			set paragraph style of paragraph 4 of body text of D to "Heading"
			set paragraph style of paragraph 6 of body text of D to "Heading 2"
			my check("no table of contents", count of tables of contents of D, 0)
			set selection of D to word 2 of paragraph 4 of body text of D
			set n to length of body text of D
			set toc to make new table of contents at before paragraph 1 of body text of D
			my check("made", {class of toc, count of tables of contents of D, character offset of toc}, {table of contents, 1, 1})
			my check("its headings", entries of toc, {"Chapter One", "Chapter Two", "Chapter Three"})
			-- One character for it, and a page break.
			my check("in the text", {length of body text of D, id of (character 2 of body text of D as text)}, {n + 2, 5})
			my check("not an item", {count of text items of D, count of iWork items of D}, {0, 0})
			set sel to selection of D
			my check("the selected word, moved along", {sel as text, character offset of sel}, {"Two", 39})
			make new paragraph at end of body text of D with data "Chapter Four" with properties {paragraph style:"Heading"}
			my check("a heading added", entries of table of contents 1 of D, {"Chapter One", "Chapter Two", "Chapter Three", "Chapter Four"})
			set p to properties of toc
			my check("properties", {class, character offset, entries, scope, showing page numbers} of p, {table of contents, 1, {"Chapter One", "Chapter Two", "Chapter Three", "Chapter Four"}, entire document, true})

			-- The inspector's settings: the styles it lists, with or without page numbers, and its range.
			set theStyles to included styles of toc
			set theNames to {}
			repeat with s in theStyles
				set end of theNames to name of s
			end repeat
			my check("lists the template's styles", {class of item 1 of theStyles, theNames contains "Title", theNames contains "Heading", theNames contains "Heading 2"}, {paragraph style, true, true, true})
			my check("an entry style for each", count of entry styles of toc, count of theStyles)
			set included styles of toc to {paragraph style "Heading 2" of D, paragraph style "Heading" of D}
			set theStyles to included styles of toc
			my check("styles chosen", {name of item 1 of theStyles, name of item 2 of theStyles, count of theStyles}, {"Heading", "Heading 2", 2})
			my check("their entries", entries of toc, {"Chapter One", "Chapter Two", "Chapter Three", "Chapter Four"})
			-- A repeat over the list, and its items, without getting the list first.
			set theNames to {}
			repeat with s in included styles of table of contents 1 of D
				set end of theNames to name of s
			end repeat
			my check("a repeat over the included styles", theNames, {"Heading", "Heading 2"})
			my check("items of the included styles", {name of item 2 of included styles of toc, name of last item of included styles of toc, count of included styles of toc}, {"Heading 2", "Heading 2", 2})
			set included styles of toc to {"Heading"}
			my check("one style", entries of toc, {"Chapter One", "Chapter Two", "Chapter Four"})
			my check("entry styles", {name of every entry style of toc, name of paragraph style of entry style 1 of toc}, {{"Heading"}, "Heading"})
			set showing page numbers of toc to false
			my check("no page numbers", {showing page numbers of toc, showing page numbers of entry style "Heading" of toc}, {false, false})
			set included styles of toc to {"Heading", "Heading 2"}
			my check("some with page numbers", {showing page numbers of toc, showing page numbers of every entry style of toc}, {missing value, {false, true}})
			-- The format of the entries of one style: how far in they are, their font.
			tell entry style "Heading 2" of toc
				set first line indent to 24
				set left indent to 24
				set bold to true
			end tell
			my check("entry format", {first line indent, left indent, bold} of entry style "Heading 2" of toc, {24.0, 24.0, true})
			my check("only those entries", {bold of entry style "Heading" of toc, bold of paragraph style "Heading 2" of D, left indent of paragraph style "Heading 2" of D}, {false, true, 0.0})
			try
				set name of entry style "Heading 2" of toc to "Other"
				my refused("renaming an entry style")
			on error message number m
				if m is 9999 then error message
			end try
			try
				set paragraph style of paragraph 3 of body text of D to entry style "Heading 2" of toc
				my refused("an entry style for body text")
			on error message number m
				if m is 9999 then error message
			end try
			try
				set included styles of toc to {"No Such Style"}
				my refused("a style that isn't there")
			on error message number m
				if m is 9999 then error message
			end try
			my check("styles kept", count of entry styles of toc, 2)
			set scope of toc to this section
			my check("scope", scope of toc, this section)
			set scope of toc to until next table of contents
			my check("scope changed", scope of toc, until next table of contents)
			set scope of toc to entire document
			set included styles of toc to {}
			my check("no styles, no entries", {entries of toc, count of entry styles of toc}, {{}, 0})
			set included styles of toc to {"Heading"}
			my check("given back", entries of toc, {"Chapter One", "Chapter Two", "Chapter Four"})

			tell page 1 of D to set theShape to make new shape with properties {position:{300, 600}, width:40, height:40}
			set selection of D to {theShape}
			make new table of contents at after paragraph 5 of body text of D
			my check("a second one", {count of tables of contents of D, character offset of table of contents 2 of D}, {2, 42})
			set sel to selection of D
			my check("the shape stays selected", {count of sel, class of item 1 of sel}, {1, shape})
			delete table of contents 2 of D
			my check("deleted, with its page break left", {count of tables of contents of D, length of body text of D}, {1, n + 2 + 13 + 1})
			try
				make new table of contents at end of center header of section 1 of D
				my refused("a table of contents in a header")
			on error message number m
				if m is 9999 then error message
			end try
			tell page 1 of D to set theBox to make new text item with properties {object text:"Box"}
			try
				make new table of contents at end of object text of theBox
				my refused("a table of contents in a text item")
			on error message number m
				if m is 9999 then error message
			end try
			my check("nothing more made", count of tables of contents of D, 1)
			make new table of contents at end of body text of D
			delete every table of contents of D
			my check("all deleted", count of tables of contents of D, 0)
			-- Its settings given when it is made, the styles first whatever their place in the record.
			set toc to make new table of contents at before paragraph 1 of body text of D with properties {showing page numbers:false, scope:this section, included styles:{"Heading", "Heading 2"}}
			my check("made with settings", {entries, scope, showing page numbers} of toc, {{"Chapter One", "Chapter Two", "Chapter Three", "Chapter Four"}, this section, false})
		end using terms from
	end tell
end testTablesOfContents

-- An item that moves with the text, anchored just after a line too wide to sit beside it (a chart that a
-- picture pushes onto the next page): every paragraph of that page is drawn, not only those down to the chart.
on testItemsDrawn(D)
	set imagePath to POSIX path of (path to temporary items) & "Pages Test Lake.jpg"
	set pdfPath to POSIX path of (path to temporary items) & "Pages Test.pdf"
	do shell script "sips -s format jpeg -Z 640 '/Library/Desktop Pictures/Lake.jpg' --out " & quoted form of imagePath
	set theImage to POSIX file imagePath
	tell application "Pages"
		using terms from script "Pages Scripting"
			set t to ""
			repeat with i from 1 to 30
				set t to t & "Paragraph number " & i & " with some words in it."
				if i < 30 then set t to t & linefeed
			end repeat
			set body text of D to t
			set start new page of paragraph 12 of body text of D to true
			make new image at after paragraph 3 of body text of D with properties {file:theImage, width:300}
			set img to make new image at after paragraph 5 of body text of D with properties {file:theImage, width:120, placement:moving}
			make new chart at after paragraph 4 of body text of D with properties {chart type:column chart, width:440, height:280, row names:{"2012", "2013"}, column names:{"Europe", "Asia", "Americas"}, data:{{120, 90, 200}, {150, 140, 210}}, title:"Revenue by region", title showing:true, legend showing:true}
			my check("the moving picture", {placement of img, wrap of img}, {moving, automatic wrap})
			export D to POSIX file pdfPath as PDF
		end using terms from
	end tell
	-- The paragraphs found on the pages, by their numbers: text wraps around the moving picture, which splits some lines.
	set py to "import sys, re, Quartz; from Foundation import NSURL; d = Quartz.PDFDocument.alloc().initWithURL_(NSURL.fileURLWithPath_(sys.argv[1])); print len(set(n for i in range(d.pageCount()) for n in re.findall(r'Paragraph number (\\d+) with', d.pageAtIndex_(i).string())))"
	set drawn to do shell script "/usr/bin/python -c " & quoted form of py & " " & quoted form of pdfPath
	do shell script "rm -f " & quoted form of imagePath & " " & quoted form of pdfPath
	my check("paragraphs drawn", drawn as integer, 30)
end testItemsDrawn

-- Items on section masters: made there, moved to and from pages, changed, ordered, duplicated and deleted.
on testSectionMasters(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set body text of D to "One" & linefeed & "Two"
			make new page break at after paragraph 1 of body text of D
			set selection of D to word 1 of body text of D
			set theSelection to selection of D
			my check("one master", count of section masters of section 1 of D, 1)
			set SM to section master 1 of section 1 of D
			my check("master properties", properties of SM, {class:section master, shown on:all pages})
			my check("master of a page", {section master of page 1 of D, section master of page 2 of D}, {SM, SM})
			my check("no master items", count of iWork items of SM, 0)

			-- made at the master: not on any page
			set S to make new shape at SM with properties {position:{100, 300}, width:100, height:80}
			my check("made on the master", {S, count of iWork items of SM, count of iWork items of page 1 of D, count of iWork items of page 2 of D}, {shape 1 of SM, 1, 0, 0})
			my check("its geometry", {position of S, width of S, height of S, class of S}, {{100, 300}, 100, 80, shape})
			set T to make new text item at end of SM with properties {position:{300, 500}, object text:"Draft"}
			my check("text item on the master", {T, object text of T, position of T, parent of T}, {text item 1 of SM, "Draft", {300, 500}, SM})
			set position of S to {120, 320}
			set width of S to 150
			set object text of T to "Copy"
			set opacity of S to 50
			my check("master items changed", {position of S, width of S, object text of T, opacity of S}, {{120, 320}, 150, "Copy", 50})

			-- in front of and behind each other
			my check("order", class of every iWork item of SM, {shape, text item})
			move S to end of SM
			my check("shape to the front", class of every iWork item of SM, {text item, shape})
			move text item 1 of SM to end of SM
			my check("text item to the front", class of every iWork item of SM, {shape, text item})

			-- from a page to the master and back
			set P to make new shape at page 2 of D with properties {position:{50, 60}, width:40, height:30}
			set onMaster to move P to SM
			my check("moved to the master", {onMaster, position of onMaster, count of iWork items of SM, count of iWork items of page 2 of D}, {shape 2 of SM, {50, 60}, 3, 0})
			set onPage to move shape 1 of SM to page 2 of D
			my check("moved to a page", {onPage, position of onPage, count of iWork items of SM, count of iWork items of page 2 of D}, {shape 1 of page 2 of D, {120, 320}, 2, 1})
			my check("an item moving with the text", placement of onPage, fixed)
			set placement of onPage to moving
			set onMaster to move onPage to SM
			my check("moved to the master, fixed", {position of onMaster, count of iWork items of SM, count of iWork items of page 2 of D}, {{120, 320}, 3, 0})

			-- copies
			set C to duplicate shape 1 of SM
			my check("duplicated on the master", {C, count of iWork items of SM}, {shape 3 of SM, 4})
			set Q to make new shape at page 1 of D with properties {position:{400, 100}, width:30, height:30}
			set C to duplicate Q to SM
			my check("duplicated to the master", {C, position of C, count of iWork items of SM, count of iWork items of page 1 of D}, {shape 4 of SM, {400, 100}, 5, 1})

			-- refused
			set inlineShape to make new shape at after paragraph 1 of body text of D
			try
				move inlineShape to SM
				my refused("an inline item moved to the master")
			on error message number n
				if n is 9999 then error message number n
			end try
			try
				make new group at SM with data {shape 1 of SM, shape 2 of SM}
				my refused("a group made on the master")
			on error message number n
				if n is 9999 then error message number n
			end try
			try
				move shape 1 of SM to D
				my refused("a master item moved to the document")
			on error message number n
				if n is 9999 then error message number n
			end try
			my check("nothing changed by refusals", count of iWork items of SM, 5)

			-- deleted
			delete shape 1 of SM
			my check("one deleted", count of iWork items of SM, 4)
			delete every shape of SM
			my check("every shape deleted", {count of iWork items of SM, class of iWork item 1 of SM}, {1, text item})
			my check("selection untouched", selection of D, theSelection)
		end using terms from
	end tell
end testSectionMasters

-- An item other than a table has one comment at most, as the Comment button gives it.
on testItemComments(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set body text of D to "One" & linefeed & "Two" & linefeed & "Three"
			tell page 1 of D
				set s to make new shape with properties {position:{100, 300}, width:120, height:80}
				set ln to make new line with properties {start point:{100, 500}, end point:{300, 500}}
				set tb to make new table with properties {position:{72, 600}, row count:2, column count:2}
			end tell
			set inl to make new shape at after paragraph 1 of body text of D with properties {width:30, height:20}
			my check("no comment", count of comments of s, 0)
			set c to make new comment at s with properties {text:"Look at this", author:"Tester"}
			my check("comment made on a shape", {c, text of c, author of c, class of c, highlighted text of c}, {comment 1 of s, "Look at this", "Tester", comment, missing value})
			set p to properties of comment 1 of s
			-- (text of a record is all the text in it.)
			my check("its properties", {class of p, author of p, highlighted text of p}, {comment, "Tester", missing value})
			my check("its date", class of (get creation date of comment 1 of s), date)
			set text of comment 1 of s to "Changed" & return & "twice"
			my check("text of the comment", text of comment 1 of s, "Changed" & linefeed & "twice")
			try
				make new comment at s with properties {text:"Again"}
				my refused("a second comment on an item")
			on error message number n
				if n is 9999 then error message
			end try
			-- A table's comments are on its cells, each the comment of its cell; the refusals say so.
			try
				make new comment at tb with properties {text:"On a table"}
				my refused("a comment on a table")
			on error message number n
				if n is 9999 then error message
				my check("refusal of a comment on a table", message contains "cells", true)
			end try
			try
				make new comment at cell "B2" of tb with properties {text:"On a cell"}
				my refused("a comment made at a cell")
			on error message number n
				if n is 9999 then error message
				my check("refusal of a comment made at a cell", message contains "comment of the cell", true)
			end try
			my check("no comment on the cell", comment of cell "B2" of tb, missing value)
			tell section master 1 of section 1 of D to make new shape with properties {position:{400, 650}, width:40, height:40}
			try
				make new comment at shape 1 of section master 1 of section 1 of D with properties {text:"On the master"}
				my refused("a comment on an item of a section master")
			on error message number n
				if n is 9999 then error message
			end try
			make new comment at ln with properties {text:"On a line"}
			make new comment at inl with properties {text:"Inline"}
			my check("comments of the items", {text of comments of ln, text of comments of inl, author of comment 1 of ln is author name}, {{"On a line"}, {"Inline"}, true})
			my check("whose author is", {text of (every comment of s whose author is "Tester"), every comment of ln whose author is "Tester"}, {{"Changed" & linefeed & "twice"}, {}})
			-- Deleting a comment leaves its item.
			delete comment 1 of inl
			my check("comment deleted", {count of comments of inl, count of shapes of D, placement of inl}, {0, 2, inline})
			delete every comment of s
			my check("every comment deleted", {count of comments of s, count of comments of ln}, {0, 1})
		end using terms from
	end tell
end testItemComments

-- Placeholder text, as Format > Advanced > Define as Placeholder Text makes it, and media placeholders.
on testPlaceholders(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set body text of D to "Dear Name, hello world."
			tell body text of D
				my check("no placeholder text", {placeholder of word 2, count placeholder texts}, {false, 0})
				set placeholder of word 2 to true
				my check("placeholder text made", {placeholder of word 2, placeholder of paragraph 1, count placeholder texts, placeholder text 1 as text, class of placeholder text 1}, {true, false, 1, "Name", placeholder text})
				set placeholder of word 4 to true
				my check("second placeholder text", {count placeholder texts, placeholder text 2 as text, placeholder of word 3}, {2, "world", false})
				set placeholder of word 2 to false
				my check("placeholder text made plain", {count placeholder texts, placeholder text 1 as text, it as text}, {1, "world", "Dear Name, hello world."})
				delete placeholder text 1
				my check("placeholder text deleted", {count placeholder texts, it as text}, {0, "Dear Name, hello ."})
			end tell
			-- Setting placeholder text replaces it, as typing in it does: the text that takes its place looks as it did, and is no placeholder.
			set body text of D to "Dear Name, hello world."
			tell body text of D
				set placeholder of word 2 to true
				set bold of word 4 to true
				set placeholder of word 4 to true
				set placeholder text 2 to "Jane Doe"
				my check("placeholder text set", {it as text, count placeholder texts, placeholder text 1 as text, placeholder of words 4 thru 5, bold of words 4 thru 5, bold of word 3}, {"Dear Name, hello Jane Doe.", 1, "Name", {false, false}, {true, true}, false})
				set contents of placeholder text 1 to "Sir"
				my check("contents of placeholder text set", {it as text, count placeholder texts, placeholder of word 2}, {"Dear Sir, hello Jane Doe.", 0, false})
				-- contents of some text is the text, and setting it sets the text.
				my check("contents of a word", {contents of word 3, contents of characters 1 thru 4}, {"hello", "Dear"})
				set contents of word 3 to "hi"
				set contents of characters 1 thru 4 to "Hey"
				my check("contents of text set", it as text, "Hey Sir, hi Jane Doe.")
			end tell
			set S to make new shape at page 1 of D with properties {position:{100, 300}, width:200, height:100, object text:"Your title"}
			set placeholder of object text of S to true
			my check("placeholder text in a shape", {placeholder of object text of S, count placeholder texts of object text of S}, {true, 1})
			set placeholder text 1 of object text of S to "Annual report"
			my check("placeholder text in a shape set", {object text of S as text, placeholder of object text of S, count placeholder texts of object text of S}, {"Annual report", false, 0})
			set placeholder of object text of S to true
			set I to make new image at page 1 of D with properties {file:POSIX file "/Library/Desktop Pictures/Zebras.jpg", position:{100, 450}, width:100}
			my check("not a media placeholder", placeholder of I, false)
			set placeholder of I to true
			my check("media placeholder", {placeholder of I, placeholder of (get properties of I)}, {true, true})
			set placeholder of I to false
			my check("media placeholder no more", placeholder of I, false)
		end using terms from
	end tell
end testPlaceholders

-- File > Set Password and Change Password, saved and encrypted.
on testPassword(D)
	set f to POSIX path of (path to temporary items) & "Pages Test Password.pages"
	do shell script "rm -rf " & quoted form of f
	tell application "Pages"
		using terms from script "Pages Scripting"
			-- (In a document of its own: D is closed by the run handler.)
			set E to make new document
			set body text of E to "Secret text."
			my check("no password", {password protected of E, password hint of E}, {false, missing value})
			change password E to "abc123" hint "letters and numbers"
			my check("password set", {password protected of E, password hint of E}, {true, "letters and numbers"})
			try
				change password E to "x"
				my refused("password changed without the old one")
			on error message number n
				if n is 9999 then error message
			end try
			try
				change password E to "x" old password "wrong"
				my refused("password changed with a wrong old one")
			on error message number n
				if n is 9999 then error message
			end try
			change password E to "def456" old password "abc123"
			my check("password changed, hint kept", {password protected of E, password hint of E}, {true, "letters and numbers"})
			save E in POSIX file f
			-- Saved, it has another name; it is the front document.
			set E to document 1
			try
				-- Pages writes the hint beside the encrypted data.
				my check("saved encrypted", do shell script "cat " & quoted form of (f & "/.iwph"), "letters and numbers")
				try
					remove password E old password "abc123"
					my refused("password removed with a wrong old one")
				on error message number n
					if n is 9999 then error message
				end try
				remove password E old password "def456"
				my check("password removed", {password protected of E, password hint of E}, {false, missing value})
				save E
				my check("saved plain", do shell script "test -e " & quoted form of (f & "/.iwph") & " && echo encrypted || echo plain", "plain")
			on error message number n
				close E saving no
				do shell script "rm -rf " & quoted form of f
				error message number n
			end try
			close E saving no
		end using terms from
	end tell
	do shell script "rm -rf " & quoted form of f
end testPassword

-- File > Advanced > Reduce File Size, and File > Save as Template.
on testFileSizeAndTemplates(D)
	set f to POSIX path of (path to temporary items) & "Pages Test.template"
	do shell script "rm -rf " & quoted form of f
	tell application "Pages"
		using terms from script "Pages Scripting"
			set body text of D to "A template."
			-- A picture far bigger than it is shown.
			set I to make new image at page 1 of D with properties {file:POSIX file "/Library/Desktop Pictures/Zebras.jpg", position:{100, 300}, width:120}
			set saved to reduce file size D
			if saved ≤ 0 then error "Pages test, reduce file size: nothing saved"
			my check("reduced already", reduce file size D, 0)
			my check("image as it was", width of I, 120)
			set theFile to save as template D in POSIX file f
			my check("template file", {POSIX path of theFile, (do shell script "test -d " & quoted form of f & " && echo yes")}, {f, "yes"})
			try
				save as template D in POSIX file (POSIX path of (path to temporary items) & "Pages Test.pages")
				my refused("template file without .template")
			on error message number n
				if n is 9999 then error message
			end try
			try
				save as template D name "a/b"
				my refused("template name with a slash")
			on error message number n
				if n is 9999 then error message
			end try
			set theTemplate to save as template D name "Pages Test Template"
			try
				my check("template in the Template Chooser", name of every template whose name is "Pages Test Template", {"Pages Test Template"})
				try
					save as template D name "Pages Test Template"
					my refused("second template of the same name")
				on error message number n
					if n is 9999 then error message
				end try
			on error message number n
				do shell script "rm -rf " & quoted form of POSIX path of theTemplate
				error message number n
			end try
			do shell script "rm -rf " & quoted form of POSIX path of theTemplate
		end using terms from
	end tell
	do shell script "rm -rf " & quoted form of f
end testFileSizeAndTemplates

-- The warnings of View > Show Warnings: a Word file with a font that this
-- Mac doesn't have.
on testWarnings(D)
	set dir to POSIX path of (path to temporary items) & "Pages Test Warnings"
	set f to dir & ".docx"
	do shell script "rm -rf " & quoted form of dir & " " & quoted form of f & "; mkdir -p " & quoted form of (dir & "/_rels") & " " & quoted form of (dir & "/word")
	my writeText(dir & "/[Content_Types].xml", "<?xml version=\"1.0\" encoding=\"UTF-8\"?><Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/></Types>")
	my writeText(dir & "/_rels/.rels", "<?xml version=\"1.0\" encoding=\"UTF-8\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"word/document.xml\"/></Relationships>")
	my writeText(dir & "/word/document.xml", "<?xml version=\"1.0\" encoding=\"UTF-8\"?><w:document xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:body><w:p><w:r><w:rPr><w:rFonts w:ascii=\"Nonesuch Sans\" w:hAnsi=\"Nonesuch Sans\"/></w:rPr><w:t>Hello</w:t></w:r></w:p></w:body></w:document>")
	do shell script "cd " & quoted form of dir & " && zip -q -r " & quoted form of f & " ."
	set theFile to POSIX file f
	tell application "Pages"
		using terms from script "Pages Scripting"
			my check("no warnings", warnings of D, {})
			set E to open theFile
			try
				set theWarnings to warnings of E
				if (count of theWarnings) is not 1 or item 1 of theWarnings does not contain "Nonesuch Sans" then error "Pages test, warnings: got " & my show(theWarnings)
			on error message number n
				close E saving no
				do shell script "rm -rf " & quoted form of dir & " " & quoted form of f
				error message number n
			end try
			close E saving no
		end using terms from
	end tell
	do shell script "rm -rf " & quoted form of dir & " " & quoted form of f
end testWarnings

on writeText(thePath, theText)
	set fileRef to open for access POSIX file thePath with write permission
	set eof fileRef to 0
	write theText to fileRef as «class utf8»
	close access fileRef
end writeText

-- Whether a PDF shows the word that was deleted ("Hello"), and the one that
-- was put in its place.
on pdfWords(thePath)
	set found to do shell script "/usr/bin/python -c 'import sys
from Quartz import PDFDocument
from Foundation import NSURL
t = PDFDocument.alloc().initWithURL_(NSURL.fileURLWithPath_(sys.argv[1])).string()
print (u\"Hello\" in t), (u\"Howdy\" in t)' " & quoted form of thePath
	return {word 1 of found is "True", word 2 of found is "True"}
end pdfWords

-- The Image Quality of the Export panel's PDF.
-- An item made at a place in the text, with a position beside that place, is anchored there, even level with
-- the top of a paragraph after a heading (dragged there, it would go with the line above the heading). Moved to a
-- place, it goes to the top of that line, a point down; the anchor takes the look of the text after it, not that of
-- the heading before, and the line keeps its height.
on testAnchoring(D)
	tell application "Pages"
		using terms from script "Pages Scripting"
			set body text of D to "The first paragraph, which is long enough to take more than one line of the page across its width." & return & "A heading" & return & "The paragraph that the chart goes beside, which is long enough to take more than one line of the page across its width." & return & "The last paragraph."
			set paragraph style of paragraph 2 of body text of D to "Heading"
			set y to item 2 of (get position of paragraph 3 of body text of D)
			set c to make new chart at before paragraph 3 of body text of D with properties {placement:moving, position:{300, y}, width:150, height:120}
			set c to chart 1 of D
			my check("anchored at the place given", {character offset of c, position of c}, {character offset of paragraph 3 of body text of D, {300, y}})
			my check("the anchor looks like the text after it", size of character 1 of paragraph 3 of body text of D, size of character 2 of paragraph 3 of body text of D)
			my check("the paragraph stays where it was", item 2 of (get position of paragraph 3 of body text of D), y)
			set position of c to {300, y + 40}
			move c to before paragraph 3 of body text of D
			set c to chart 1 of D
			my check("moved to the place", {character offset of c, position of c}, {character offset of paragraph 3 of body text of D, {300, y + 1}})
			my check("the anchor moved looks like the text after it", size of character 1 of paragraph 3 of body text of D, size of character 2 of paragraph 3 of body text of D)
			delete c
		end using terms from
	end tell
end testAnchoring

on testImageQuality(D)
	set f to POSIX path of (path to temporary items) & "Pages Test Quality "
	tell application "Pages"
		using terms from script "Pages Scripting"
			set body text of D to "A picture far bigger than it is shown."
			tell page 1 of D to make new image with properties {file:POSIX file "/Library/Desktop Pictures/Zebras.jpg", position:{100, 200}, width:200}
			export D to POSIX file (f & "good.pdf") as PDF with properties {image quality:Good}
			export D to POSIX file (f & "best.pdf") as PDF with properties {image quality:Best}
		end using terms from
	end tell
	set goodSize to (do shell script "stat -f %z " & quoted form of (f & "good.pdf")) as integer
	set bestSize to (do shell script "stat -f %z " & quoted form of (f & "best.pdf")) as integer
	do shell script "rm -f " & quoted form of f & "*"
	if goodSize * 2 > bestSize then error "Pages test, image quality: Good isn't smaller than Best"
end testImageQuality

-- The options of the Export panel's ePub pane: title, author, primary category, language and the first page as the
-- cover image, read back from the book's package file. Left out, they start as the panel starts them.
on testEPub(D)
	set f to POSIX path of (path to temporary items) & "Pages Test Book "
	tell application "Pages"
		using terms from script "Pages Scripting"
			set body text of D to "The cover" & return & "Chapter one" & return & "Some text."
			make new page break at after paragraph 1 of body text of D
			export D to POSIX file (f & "a.epub") as epub with properties {title:"Kitchen", author:"Jo Writer", genre:"Humor", language:"French", cover:true}
			export D to POSIX file (f & "b.epub") as epub with properties {cover:false, language:"de"}
			export D to POSIX file (f & "c.epub") as epub
			set docName to name of D
			try
				export D to POSIX file (f & "d.epub") as epub with properties {language:"Nowhere Speech"}
				my refused("an unknown language")
			on error message number n
				if n is 9999 then error message
			end try
		end using terms from
	end tell
	my check("book with every option", my bookFacts(f & "a.epub"), {"Kitchen", "Jo Writer", "Humor", "fr", true, false})
	my check("book with a language code", my bookFacts(f & "b.epub"), {docName, long user name of (system info), "", "de", false, true})
	my check("book as the panel starts", my bookFacts(f & "c.epub"), {docName, long user name of (system info), "", text 1 thru 2 of user locale of (system info), false, true})
	do shell script "rm -f " & quoted form of f & "*"
end testEPub

-- {title, author, subject, language, has a cover image, the first page is in the text}
on bookFacts(thePath)
	set unzipped to "unzip -p " & quoted form of thePath & " '*.opf' | sed -n "
	set facts to {}
	repeat with element in {"dc:title", "dc:creator", "dc:subject", "dc:language"}
		set end of facts to do shell script unzipped & quoted form of ("s/.*<" & element & "[^>]*>\\([^<]*\\)<.*/\\1/p")
	end repeat
	set opf to do shell script "unzip -p " & quoted form of thePath & " '*.opf'"
	set chapter to do shell script "unzip -p " & quoted form of thePath & " OPS/chapter-1.xhtml"
	return facts & {opf contains "<meta name=\"cover\"", chapter contains "The cover"}
end bookFacts
