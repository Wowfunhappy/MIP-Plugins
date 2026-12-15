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

// Attached to the text objects made here. index is the object's place among
// its container's attribute runs, or NSNotFound for a plain range.
@interface IWSTextElement : NSObject
@property NSUInteger index;
@end

// Is this a rich text object (TMAScriptTextStorage)?
BOOL IWSIsText(id object);

// A text object for a range (in the storage's own terms) inside another.
id IWSTextRange(id parent, NSRange range);

// Applies a TSSPropertyMap to the text object's range.
void IWSFormatText(id text, id map);

// Enumerations are tables of pairs: model value, four-character code. The
// first pair is the default, for values that aren't in the table.
FourCharCode IWSCodeForValue(const unsigned int *pairs, size_t count, int value);
int IWSValueForCode(const unsigned int *pairs, size_t count, FourCharCode code);
