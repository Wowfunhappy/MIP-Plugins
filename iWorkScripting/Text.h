//
//  Text.h
//  What the other files need of Text.m.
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

// Applies a TSSPropertyMap to the text object's range.
void IWSFormatText(id text, id map);

// Enumerations are tables of pairs: model value, four-character code. The
// first pair is the default, for values that aren't in the table.
FourCharCode IWSCodeForValue(const unsigned int *pairs, size_t count, int value);
int IWSValueForCode(const unsigned int *pairs, size_t count, FourCharCode code);

// Replaces a range of a TSWPStorage with a string (with the command behind
// typing, so that tracked changes are tracked).
void IWSReplaceText(id storage, NSRange range, NSString *string);

// The string a script gave as text: a string, a number or a text object. nil
// if it gave something else.
NSString *IWSStringFromScriptValue(id value);

// Where a `make … at` in text points: the whole text object the place is
// in, and the place in its storage. subject is what the command was sent
// to, for a command without `at`. NO if the place isn't in text.
BOOL IWSTextInsertion(NSCreateCommand *command, id subject, id *text, NSUInteger *location);

// The same for a place that any command names (`to after paragraph 3 of …`).
BOOL IWSTextPlace(id place, id subject, id *text, NSUInteger *location);
