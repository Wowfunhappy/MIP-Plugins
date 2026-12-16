//
//  Text.h
//  What the other files need of Text.m, and of Styles.m.
//

#import <Cocoa/Cocoa.h>

// The keys of the elements of text.
#define IWSParagraphsKey    @"paragraphs"
#define IWSWordsKey         @"words"
#define IWSCharactersKey    @"characters"
#define IWSAttributeRunsKey @"attributeRuns"

// Attached to the text objects made here, to say how each is addressed:
// index is its place among the elements of its container that its key
// names, or NSNotFound for a plain range (`characters 5 thru 9`). classCode
// is its class if it isn't rich text. A footnote is text of its own, and
// anchor is where its mark is in the text it belongs to.
@interface IWSTextElement : NSObject
@property NSUInteger index;
@property FourCharCode classCode;
@property NSUInteger anchor;
@end

// The element a text object was made with, or nil for iWork's own.
IWSTextElement *IWSElementOfText(id text);

// A text object for an element of a text object: the range of the element in
// storage (the parent's storage, unless the element has text of its own).
id IWSTextElementObject(id parent, id storage, NSString *key, NSRange range, NSUInteger index, FourCharCode classCode);

// Is this a rich text object (TMAScriptTextStorage)?
BOOL IWSIsText(id object);

// Is this the key of elements of text (one of the four above)?
BOOL IWSIsTextElementKey(NSString *key);

// A text object for a range (in the storage's own terms) inside another.
id IWSTextRange(id parent, NSRange range);

// The text objects a command names (fields, footnotes), each once and from
// the last, so that taking one out moves none of those still to go: a list
// for each of several texts ("every page number of every paragraph of …")
// comes as a list of lists. location gives where each is in its storage;
// nil for the start of its range.
NSArray *IWSTextObjectsFromLast(id value, NSUInteger (^location)(id text));

// Applies a TSSPropertyMap to the text object's range.
void IWSFormatText(id text, id map);

// Enumerations are tables of pairs: model value, four-character code. The
// first pair is the default, for values that aren't in the table.
FourCharCode IWSCodeForValue(const unsigned int *pairs, size_t count, int value);
int IWSValueForCode(const unsigned int *pairs, size_t count, FourCharCode code);

// Replaces a range of a TSWPStorage with a string (with the command behind
// typing, so that tracked changes are tracked).
void IWSReplaceText(id storage, NSRange range, NSString *string);

// A subclass of the named TSWPTextBaseCommand that leaves the window's
// selection alone, for commands that would move it (TextEditing.m).
Class IWSQuietTextCommandClass(NSString *name);

// The string a script gave as text: a string, a number or a text object. nil
// if it gave something else.
NSString *IWSStringFromScriptValue(id value);

// Where a `make … at` in text points: the whole text object the place is
// in, and the place in its storage. subject is what the command was sent
// to, for a command without `at`. NO if the place isn't in text.
BOOL IWSTextInsertion(NSCreateCommand *command, id subject, id *text, NSUInteger *location);

// The same for a place that any command names (`to after paragraph 3 of …`).
BOOL IWSTextPlace(id place, id subject, id *text, NSUInteger *location);

// Paragraph styles (Styles.m), for tables of contents: a document's named
// paragraph styles in the order of the style menu; the script object for
// one; the TSWPParagraphStyle a script names with a style object or a name
// (nil, and the command fails, if there is none); and the entry style of a
// table of contents (its tocInfo) for one of the styles it lists. Commands
// that change a table's settings go through IWSEnqueueTOCChange, which keeps
// the window from scrolling.
NSArray *IWSNamedParagraphStyles(id root);
id IWSParagraphStyleObject(id style);
id IWSParagraphStyleFromScriptValue(id value, id root);
id IWSTOCEntryStyleObject(id tocInfo, id paragraphStyle, NSScriptObjectSpecifier *table);
void IWSEnqueueTOCChange(id root, id command);
