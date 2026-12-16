//
//  TextEditing.m
//  Replacing, deleting and making text.
//
//  - A range of text is one stretch of text. Cocoa turns
//    `characters 1 thru 5 of body text` into five objects, and iWork replaced
//    or deleted them one after another by index while the indexes shifted
//    under it: setting those five characters to "Howdy" left
//    "HHHHHowdywdywdywdywdy". A range is now replaced, deleted or formatted
//    as a whole, and several separate elements (`every word whose …`) from
//    the last to the first.
//  - `make new paragraph` (or word, or character) `at` a place in text, which
//    iWork didn't have.
//
//  (Commands.m is where these get their turn.)
//

#import "iWorkScripting.h"
#import "Text.h"

#pragma mark Elements of text

// The text objects that a specifier for elements of a text object stands
// for, in order, or nil if that isn't what it is.
static NSArray *IWSTextElements(NSScriptObjectSpecifier *specifier, id text)
{
    if (!IWSIsText(text) || !IWSIsTextElementKey([specifier key])) return nil;
    id objects = [specifier objectsByEvaluatingWithContainers:text];
    if (!objects) return nil;
    if (![objects isKindOfClass:[NSArray class]]) objects = @[objects];
    for (id object in objects) {
        if (!IWSIsText(object)) return nil;
    }
    return objects;
}

static NSRange IWSRangeOfElements(NSArray *elements)
{
    NSRange range = [[elements objectAtIndex:0] storageRange];
    for (id element in elements) range = NSUnionRange(range, [element storageRange]);
    return range;
}

// The ranges of some elements, last first, so that each can be changed
// without moving the ones still to come.
static NSArray *IWSRangesFromLast(NSArray *elements)
{
    NSArray *ranges = [elements valueForKey:@"iwsRangeValue"];
    return [ranges sortedArrayUsingComparator:^NSComparisonResult(NSValue *a, NSValue *b) {
        NSUInteger first = [a rangeValue].location, second = [b rangeValue].location;
        return first < second ? NSOrderedDescending : (first > second ? NSOrderedAscending : NSOrderedSame);
    }];
}

// iWork ends paragraphs with a line feed. AppleScript's `return` is a
// carriage return, which iWork also breaks paragraphs at but otherwise
// treats as part of the paragraph before it.
NSString *IWSNormalizedText(NSString *string)
{
    if ([string rangeOfString:@"\r"].location == NSNotFound) return string;
    string = [string stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    return [string stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
}

static BOOL IWSIsParagraphBreak(unichar character)
{
    return character == '\n' || character == '\r' || character == 0x2029;
}

void IWSReplaceText(id storage, NSRange range, NSString *string)
{
    string = IWSNormalizedText(string);
    // Not updating the selection: the command would otherwise leave the
    // insertion point after the new text, as typing does, and the window
    // goes to wherever that is (in Keynote, to another slide, or to the
    // presenter notes, which it opens for the purpose).
    id selection = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:range];
    id command = [[NSClassFromString(@"TSWPReplaceTextCommand") alloc] initWithStorage:storage selection:selection insertText:string updateSelection:NO];
    IWSEnqueue(IWSDocumentRoot(storage), command);
}

// The commands that insert a field, a footnote or a section break put the
// insertion point after it, or in the note, as they should for typing, and
// have no way to be told not to. Their subclass made here does as they do,
// short of setting the selection (-[TSWPTextBaseCommand setSelection:
// onStorage:], with or without flags).
@interface IWSQuietTextCommand : NSObject
@end

@implementation IWSQuietTextCommand

- (void)setSelection:(id)selection onStorage:(id)storage
{
}

- (void)setSelection:(id)selection onStorage:(id)storage withFlags:(unsigned long long)flags
{
}

@end

Class IWSQuietTextCommandClass(NSString *name)
{
    NSString *quietName = [@"IWSQuiet" stringByAppendingString:name];
    Class class = NSClassFromString(quietName), base = NSClassFromString(name);
    if (!class && base) {
        class = objc_allocateClassPair(base, [quietName UTF8String], 0);
        if (!class) return base;
        objc_registerClassPair(class);
        IWSCopyMethods("IWSQuietTextCommand", [quietName UTF8String]);
    }
    return class;
}

// What a script gave as text: a string, or a text object. (The parameters
// are declared as being of any type, so Cocoa leaves them as descriptors.)
NSString *IWSStringFromScriptValue(id value)
{
    if ([value isKindOfClass:[NSAppleEventDescriptor class]]) {
        if ([value descriptorType] == typeObjectSpecifier) {
            value = [NSScriptObjectSpecifier objectSpecifierWithDescriptor:value];
        } else {
            value = [[value coerceToDescriptorType:typeUnicodeText] stringValue];
        }
    }
    if ([value isKindOfClass:[NSScriptObjectSpecifier class]]) value = [value objectsByEvaluatingSpecifier];
    if (IWSIsText(value)) return [[value storage] substringWithRange:[value storageRange]];
    if ([value isKindOfClass:[NSString class]]) return value;
    if ([value isKindOfClass:[NSNumber class]]) return [value stringValue];
    return nil;
}

@implementation IWSObjectSpecifier
{
    id _object;
}

- (id)initWithObject:(id)object
{
    NSScriptClassDescription *description = (NSScriptClassDescription *)[object classDescription];
    if ((self = [super initWithContainerClassDescription:description containerSpecifier:nil key:nil])) {
        _object = object;
    }
    return self;
}

- (NSScriptClassDescription *)keyClassDescription
{
    return (NSScriptClassDescription *)[_object classDescription];
}

- (id)objectsByEvaluatingSpecifier
{
    return _object;
}

- (id)objectsByEvaluatingWithContainers:(id)containers
{
    return _object;
}

@end

@interface IWSTextRangeValue : NSObject
@end

@implementation IWSTextRangeValue

// What iWork's own `set` of text ends in.
+ (void)insertText:(NSString *)string intoStorage:(id)storage atStorageRange:(NSRange)range
{
    ZKOrig(void, [string isKindOfClass:[NSString class]] ? IWSNormalizedText(string) : string, storage, range);
}

- (NSValue *)iwsRangeValue
{
    return [NSValue valueWithRange:[self storageRange]];
}

@end

#pragma mark - set

static BOOL IWSSetText(NSSetCommand *command)
{
    NSScriptObjectSpecifier *key = [command keySpecifier];
    id text = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
    // A footnote is set like any text, though its text is in a storage of its own.
    BOOL footnotes = [[key key] isEqualToString:@"scriptFootnotes"];
    NSArray *elements = footnotes ? [key objectsByEvaluatingWithContainers:text] : IWSTextElements(key, text);
    if (elements && ![elements isKindOfClass:[NSArray class]]) elements = @[elements];
    if (![elements count] || !IWSIsText([elements objectAtIndex:0])) return NO;

    NSString *string = IWSStringFromScriptValue([[command arguments] objectForKey:@"Value"]);
    if (!string) {
        IWSFail(errAECoercionFail, @"Text can only be set to text.");
        return YES;
    }
    if ([key isKindOfClass:[NSRangeSpecifier class]] && !footnotes) {
        IWSReplaceText([text storage], IWSRangeOfElements(elements), string);
    } else {
        NSArray *lastFirst = [elements sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
            NSUInteger first = [a storageRange].location, second = [b storageRange].location;
            return first < second ? NSOrderedDescending : (first > second ? NSOrderedAscending : NSOrderedSame);
        }];
        for (id element in lastFirst) IWSReplaceText([element storage], [element storageRange], string);
    }
    return YES;
}

// set <a property> of <a range of words, paragraphs or attribute runs>: the
// range becomes the one receiver, a stretch of text with what is between
// its elements, and the command goes on as usual. (A range of characters is
// a stretch already, by Text.m.)
static BOOL IWSGatherRange(NSSetCommand *command)
{
    NSScriptObjectSpecifier *receivers = [command receiversSpecifier], *key = [command keySpecifier];
    if (![receivers isKindOfClass:[NSRangeSpecifier class]] || ![key isKindOfClass:[NSPropertySpecifier class]]) return NO;
    id text = [[receivers containerSpecifier] objectsByEvaluatingSpecifier];
    NSArray *elements = IWSTextElements(receivers, text);
    if ([elements count] < 2) return NO;

    IWSObjectSpecifier *range = [[IWSObjectSpecifier alloc] initWithObject:IWSTextRange(text, IWSRangeOfElements(elements))];
    NSPropertySpecifier *property = [[NSPropertySpecifier alloc] initWithContainerClassDescription:[range keyClassDescription] containerSpecifier:range key:[key key]];
    [command setReceiversSpecifier:property];
    return NO;
}

#pragma mark - delete

static BOOL IWSDeleteText(NSDeleteCommand *command)
{
    id text = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
    NSArray *elements = IWSTextElements([command keySpecifier], text);
    if (![elements count]) return NO;
    id storage = [text storage];
    BOOL paragraphs = [[[command keySpecifier] key] isEqualToString:IWSParagraphsKey];
    // words 2 thru 4 go with what is between them.
    NSArray *ranges = IWSRangesFromLast(elements);
    if ([[command keySpecifier] isKindOfClass:[NSRangeSpecifier class]]) ranges = @[[NSValue valueWithRange:IWSRangeOfElements(elements)]];
    for (NSValue *value in ranges) {
        NSRange range = [value rangeValue];
        // A paragraph doesn't include the break that ends it; deleting the
        // paragraph takes the break along (the one before it, for the last).
        if (paragraphs) {
            NSString *string = [storage string];
            if (NSMaxRange(range) < [string length] && IWSIsParagraphBreak([string characterAtIndex:NSMaxRange(range)])) {
                range.length++;
            } else if (range.location > 0 && IWSIsParagraphBreak([string characterAtIndex:range.location - 1])) {
                range.location--;
                range.length++;
            }
        }
        IWSReplaceText(storage, range, @"");
    }
    return YES;
}

#pragma mark - make

// Where a `make … at` in text points: the whole text object the place is in,
// and the place in its storage. `at` is before or after an object (a
// paragraph, a range, the text itself) or at its beginning or end; with no
// `at`, the end of the object the command was sent to.
BOOL IWSTextInsertion(NSCreateCommand *command, id subject, id *text, NSUInteger *location)
{
    return IWSTextPlace([[command arguments] objectForKey:@"Location"], subject, text, location);
}

BOOL IWSTextPlace(id place, id subject, id *text, NSUInteger *location)
{
    NSPositionalSpecifier *position = place;
    id object = subject;
    BOOL atStart = NO;
    if ([position isKindOfClass:[NSPositionalSpecifier class]]) {
        object = [[position objectSpecifier] objectsByEvaluatingSpecifier];
        atStart = [position position] == NSPositionBefore || [position position] == NSPositionBeginning;
    } else if ([position isKindOfClass:[NSScriptObjectSpecifier class]]) {
        object = [(NSScriptObjectSpecifier *)position objectsByEvaluatingSpecifier];
    }
    if ([object isKindOfClass:[NSArray class]]) object = atStart ? [object firstObject] : [object lastObject];
    if ([object isKindOfClass:[NSDocument class]] && [object respondsToSelector:@selector(scriptBodyText)]) object = [object scriptBodyText];
    if (!IWSIsText(object)) return NO;
    NSRange range = [object storageRange];
    *location = atStart ? range.location : NSMaxRange(range);
    while (IWSIsText([object container])) object = [object container];
    *text = object;
    return YES;
}

static id IWSMakeText(NSCreateCommand *command, id subject)
{
    id text = nil;
    NSUInteger location = 0;
    if (!IWSTextInsertion(command, subject, &text, &location)) return nil;
    FourCharCode class = [[command createClassDescription] appleEventCode];
    id storage = [text storage];
    NSString *string = [storage string];
    id data = [[command arguments] objectForKey:@"ObjectData"];
    NSString *new = data ? IWSStringFromScriptValue(data) : @"";
    if (!new) return IWSFail(errAECoercionFail, @"Text can only be made from text.");
    new = IWSNormalizedText(new);

    // A paragraph gets the breaks it needs to be one: before it unless it
    // starts the text or follows a break, after it unless it ends the text
    // or a break follows.
    NSUInteger prefix = 0, suffix = 0;
    if (class == 'cpar') {
        if (location > 0 && !IWSIsParagraphBreak([string characterAtIndex:location - 1])) {
            new = [@"\n" stringByAppendingString:new];
            prefix = 1;
        }
        if (location < NSMaxRange([text storageRange]) && !IWSIsParagraphBreak([string characterAtIndex:location])) {
            new = [new stringByAppendingString:@"\n"];
            suffix = 1;
        }
    }
    IWSReplaceText(storage, NSMakeRange(location, 0), new);

    NSRange range = NSMakeRange(location + prefix, [new length] - prefix - suffix);
    id made;
    if (class == 'cpar') {
        // Relative to the text object the script addressed, as paragraph n of it.
        NSUInteger first = [storage paragraphIndexAtCharIndex:[text storageRange].location];
        NSUInteger index = [storage paragraphIndexAtCharIndex:range.location] - first;
        made = [[NSClassFromString(@"TMAScriptTextSubstorage") alloc] initWithTextStorage:text key:@"paragraph" index:index];
    } else {
        made = IWSTextRange(text, range);
    }
    IWSApplyProperties(command, made);
    return [made objectSpecifier];
}

@interface IWSTextEditing : NSObject
@end

@implementation IWSTextEditing

+ (void)load
{
    IWSAddMethods("IWSTextRangeValue", "TMAScriptTextStorage");
    IWSRegisterCommandHandler([NSSetCommand class], ^BOOL(id command) { return IWSSetText(command) || IWSGatherRange(command); });
    IWSRegisterCommandHandler([NSDeleteCommand class], ^BOOL(id command) { return IWSDeleteText(command); });
    const FourCharCode classes[] = { 'cpar', 'cwor', 'cha ', 'rtxt', 'catr' };
    for (int i = 0; i < 5; i++) {
        IWSRegisterCreator(classes[i], ^id(NSCreateCommand *command, id container) { return IWSMakeText(command, container); });
    }
}

@end
