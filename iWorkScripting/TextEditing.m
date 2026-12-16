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
//  - The text the user has selected keeps its selection while a script
//    changes the text around it or in it.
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
    NSScriptObjectSpecifier *key = [command keySpecifier], *receivers = [command receiversSpecifier];
    // set contents of word 3 of … is set word 3 of …
    if ([key isKindOfClass:[NSPropertySpecifier class]] && [[key key] isEqualToString:@"scriptContents"]) {
        key = receivers;
        receivers = [receivers containerSpecifier];
        if (!receivers) return NO;
    }
    id text = [receivers objectsByEvaluatingSpecifier];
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

// delete body text of document 1, delete object text of shape 1, delete
// presenter notes of slide 2: the text is emptied, as setting it to ""
// empties it.
static BOOL IWSDeleteTextProperty(NSDeleteCommand *command, id object)
{
    id value = object ? [[command keySpecifier] objectsByEvaluatingWithContainers:object] : nil;
    NSArray *texts = [value isKindOfClass:[NSArray class]] ? value : value ? @[value] : @[];
    if (![texts count]) return NO;
    for (id text in texts) {
        if (!IWSIsText(text)) return NO;
    }
    // From the last: the body text of several sections is in one storage,
    // and emptying one moves the text after it.
    texts = [texts sortedArrayUsingComparator:^NSComparisonResult(id one, id other) {
        NSUInteger a = [one storageRange].location, b = [other storageRange].location;
        return a > b ? NSOrderedAscending : a < b ? NSOrderedDescending : NSOrderedSame;
    }];
    for (id text in texts) IWSReplaceText([text storage], [text storageRange], @"");
    return YES;
}

static BOOL IWSDeleteText(NSDeleteCommand *command)
{
    id text = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
    // (Cocoa gives "every word of …" as a property specifier too.)
    NSScriptObjectSpecifier *key = [command keySpecifier];
    if ([key isKindOfClass:[NSPropertySpecifier class]] && ![[[key containerClassDescription] toManyRelationshipKeys] containsObject:[key key]]) return IWSDeleteTextProperty(command, text);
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
    // A new paragraph can be empty; a word or a character is its text.
    if (![new length] && class != 'cpar') {
        NSString *name = [[command createClassDescription] className];
        return IWSFail(errAEEventFailed, @"A new %@ needs its text: make new %@ … with data \"…\".", name, name);
    }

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

#pragma mark - The selection

// A script's changes to text are made with commands that leave the window's
// selection alone (or that would put it where typing leaves it, which is
// taken out: IWSQuietTextCommandClass). Left alone, a selection stays at the
// same character indexes while the text moves under it, and covers other
// words. So while a script command is carried out, each text editor of a
// window follows the changes made to its text, as the selection of text
// that changes elsewhere should: it moves along with what is put in or
// taken out before it, and takes in what changes inside it. When the
// command is over, the editor's selection is put where that leaves it.

static NSUInteger IWSScriptCommandDepth;
static NSMutableArray *IWSFollowingEditors;
static char IWSFollowedRangeKey;

// Where a range of text is after a change. A text editor is told of each
// change as the range of the new text and how much longer it is than the
// text it replaced.
static NSRange IWSRangeAfterChange(NSRange range, NSRange changed, long long delta)
{
    long long first = range.location, last = NSMaxRange(range);
    long long start = changed.location, newEnd = NSMaxRange(changed), oldEnd = newEnd - delta;
    if (oldEnd <= first) {
        // Before it, or put in where it starts.
        first += delta;
        last += delta;
    } else if (start >= last) {
        // After it.
    } else if (start >= first && oldEnd <= last) {
        // In it.
        last += delta;
    } else if (start <= first && oldEnd >= last) {
        // All of it replaced: what is left is the place where it was.
        first = last = start;
    } else if (start < first) {
        // Over its start: it keeps the rest of its text.
        first = newEnd;
        last += delta;
    } else {
        // Over its end.
        last = start;
    }
    first = MAX(first, 0);
    return NSMakeRange((NSUInteger)first, (NSUInteger)MAX(last - first, 0));
}

// The range of text a text editor has selected, if it is one of its
// window's current editors.
static NSValue *IWSEditedRange(id editor)
{
    if (![[[[editor interactiveCanvasController] editorController] currentEditors] containsObject:editor]) return nil;
    id selection = [editor selection];
    if (![selection respondsToSelector:@selector(range)]) return nil;
    NSRange range = [selection range];
    return range.location == NSNotFound ? nil : [NSValue valueWithRange:range];
}

static void IWSFollowChange(id editor, NSRange changed, long long delta)
{
    NSValue *followed = objc_getAssociatedObject(editor, &IWSFollowedRangeKey);
    if (!followed) {
        // The first change: the editor still has what the user selected.
        followed = IWSEditedRange(editor);
        if (!followed) return;
        if (!IWSFollowingEditors) IWSFollowingEditors = [NSMutableArray array];
        [IWSFollowingEditors addObject:editor];
    }
    NSRange range = IWSRangeAfterChange([followed rangeValue], changed, delta);
    objc_setAssociatedObject(editor, &IWSFollowedRangeKey, [NSValue valueWithRange:range], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// Without scrolling (flags 0), and only where the command has left the
// selection somewhere else.
static void IWSSelectFollowedRanges(void)
{
    NSArray *editors = IWSFollowingEditors;
    IWSFollowingEditors = nil;
    for (id editor in editors) {
        NSRange range = [objc_getAssociatedObject(editor, &IWSFollowedRangeKey) rangeValue];
        objc_setAssociatedObject(editor, &IWSFollowedRangeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NSValue *selected = IWSEditedRange(editor);
        NSUInteger length = [[editor storage] length];
        range.location = MIN(range.location, length);
        range.length = MIN(range.length, length - range.location);
        if (!selected || NSEqualRanges([selected rangeValue], range)) continue;
        id selection = [editor selection];
        BOOL sameKind = ([selected rangeValue].length == 0) == (range.length == 0);
        id moved = sameKind ? [selection copyWithNewRange:range] : [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:range];
        [editor setSelection:moved withFlags:0];
    }
}

@interface IWSFollowingTextEditor : NSObject
@end

@implementation IWSFollowingTextEditor

- (void)storage:(id)storage didChangeRange:(NSRange)range delta:(long long)delta broadcastKind:(int)kind
{
    ZKOrig(void, storage, range, delta, kind);
    if (IWSScriptCommandDepth && delta != 0 && storage == [(id)self storage]) IWSFollowChange(self, range, delta);
}

@end

// A cell being edited is another matter. Its editor has a text of its own,
// which goes into the cell when editing ends, and editing ends before any
// command changes the document, a script's too (the editor commits its text
// when a command is enqueued, as when the user picks something from a menu
// while typing in a cell). Once the script's command is over, the cell, if
// it is still the one selected, is edited again, as Return begins it, with
// the selection where the change to its text leaves it.
@interface IWSEditedCell : NSObject
@property (nonatomic, weak) id canvas;
@property (nonatomic, strong) id region;
@property (nonatomic, copy) NSString *text;
@property (nonatomic) NSRange range;
@end

@implementation IWSEditedCell
@end

static NSArray *IWSEditedCells(void)
{
    NSMutableArray *cells = [NSMutableArray array];
    Class cellEditorClass = NSClassFromString(@"TSTTableCellTextEditingController"), tableEditorClass = NSClassFromString(@"TSTTableEditor");
    if (!cellEditorClass || !tableEditorClass) return cells;
    for (NSDocument *document in [NSApp orderedDocuments]) {
        for (id windowController in [document windowControllers]) {
            id canvas = [windowController respondsToSelector:@selector(interactiveCanvasController)] ? [windowController interactiveCanvasController] : nil;
            id editors = [canvas editorController];
            id cellEditor = [editors mostSpecificCurrentEditorOfClass:cellEditorClass];
            id tableEditor = [editors mostSpecificCurrentEditorOfClass:tableEditorClass];
            NSValue *range = cellEditor ? IWSEditedRange(cellEditor) : nil;
            id region = [[tableEditor selection] cellRegion];
            if (!range || !region || ![cellEditor storage]) continue;
            IWSEditedCell *cell = [[IWSEditedCell alloc] init];
            cell.canvas = canvas;
            cell.region = region;
            cell.text = [[cellEditor storage] string];
            cell.range = [range rangeValue];
            [cells addObject:cell];
        }
    }
    return cells;
}

// Where the text of the cell changed: from the first character that differs
// to the last, as one change.
static void IWSEditCellAgain(IWSEditedCell *cell)
{
    id editors = [cell.canvas editorController];
    if ([editors mostSpecificCurrentEditorOfClass:NSClassFromString(@"TSTTableCellTextEditingController")]) return;
    id tableEditor = [editors mostSpecificCurrentEditorOfClass:NSClassFromString(@"TSTTableEditor")];
    id region = [[tableEditor selection] cellRegion];
    if (!region || ![region isEqual:cell.region] || ![tableEditor respondsToSelector:@selector(p_beginEditingCellWithText:ignoreExplicitTextFormat:selectedRange:)]) return;
    @try {
        [tableEditor p_beginEditingCellWithText:nil ignoreExplicitTextFormat:NO selectedRange:NSMakeRange(NSNotFound, 0)];
        id cellEditor = [editors mostSpecificCurrentEditorOfClass:NSClassFromString(@"TSTTableCellTextEditingController")];
        NSString *before = cell.text, *after = [[cellEditor storage] string];
        if (!cellEditor || !after) return;
        NSUInteger prefix = 0, suffix = 0, oldLength = [before length], newLength = [after length];
        while (prefix < oldLength && prefix < newLength && [before characterAtIndex:prefix] == [after characterAtIndex:prefix]) prefix++;
        while (suffix < oldLength - prefix && suffix < newLength - prefix && [before characterAtIndex:oldLength - suffix - 1] == [after characterAtIndex:newLength - suffix - 1]) suffix++;
        NSRange range = IWSRangeAfterChange(cell.range, NSMakeRange(prefix, newLength - prefix - suffix), (long long)newLength - (long long)oldLength);
        range.location = MIN(range.location, newLength);
        range.length = MIN(range.length, newLength - range.location);
        [cellEditor setSelection:[[NSClassFromString(@"TSWPSelection") alloc] initWithRange:range] withFlags:0];
    }
    @catch (NSException *exception) {
        // The cell is left selected, as editing it ending left it.
    }
}

@interface IWSFollowingScriptCommand : NSObject
@end

@implementation IWSFollowingScriptCommand

- (id)executeCommand
{
    id result = nil;
    NSArray *editedCells = IWSScriptCommandDepth == 0 ? IWSEditedCells() : nil;
    IWSScriptCommandDepth++;
    @try {
        result = ZKOrig(id);
    }
    @finally {
        if (--IWSScriptCommandDepth == 0) {
            if (IWSFollowingEditors) IWSSelectFollowedRanges();
            for (IWSEditedCell *cell in editedCells) IWSEditCellAgain(cell);
        }
    }
    return result;
}

@end

@interface IWSTextEditing : NSObject
@end

@implementation IWSTextEditing

+ (void)load
{
    IWSAddMethods("IWSTextRangeValue", "TMAScriptTextStorage");
    IWSAddMethods("IWSFollowingTextEditor", "TSWPEditingController");
    IWSAddMethods("IWSFollowingScriptCommand", "NSScriptCommand");
    IWSRegisterCommandHandler([NSSetCommand class], ^BOOL(id command) { return IWSSetText(command) || IWSGatherRange(command); });
    IWSRegisterCommandHandler([NSDeleteCommand class], ^BOOL(id command) { return IWSDeleteText(command); });
    const FourCharCode classes[] = { 'cpar', 'cwor', 'cha ', 'rtxt', 'catr' };
    for (int i = 0; i < 5; i++) {
        IWSRegisterCreator(classes[i], ^id(NSCreateCommand *command, id container) { return IWSMakeText(command, container); });
    }
}

@end
