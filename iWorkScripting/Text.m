//
//  Text.m
//  Rich text: character and paragraph formatting, attribute runs, links,
//  and making, replacing and deleting stretches of text.
//
//  iWork's rich text objects are TMAScriptTextStorage: a TSWPStorage (the
//  model), plus a block giving the range of it that the object stands for.
//  `paragraph 2 of body text` and the like are TMAScriptTextSubstorage, a
//  subclass that works its range out from an element kind and an index. The
//  ranges made here (attribute runs, and `characters 5 thru 9` taken as one
//  stretch) are plain TMAScriptTextStorage objects with an IWSTextElement
//  attached to say how they are addressed.
//
//  Formatting is read with -[TSWPStorage valueForProperty:atCharIndex:
//  effectiveRange:], which resolves a property through the character style,
//  the paragraph style and their parents, and written with a
//  TSWPFormatTextCommand, the command behind the Format inspector. It sorts
//  the properties it is given into character and paragraph ones itself, and
//  applies the latter to every paragraph the range touches.
//

#import "iWorkScripting.h"
#import "Text.h"

#pragma mark Text objects

static char IWSTextElementKey;

@implementation IWSTextElement
@end

Class IWSTextStorageClass(void)
{
    static Class class;
    if (!class) class = NSClassFromString(@"TMAScriptTextStorage");
    return class;
}

BOOL IWSIsText(id object)
{
    return [object isKindOfClass:IWSTextStorageClass()];
}

IWSTextElement *IWSElementOfText(id text)
{
    return objc_getAssociatedObject(text, &IWSTextElementKey);
}

id IWSTextElementObject(id parent, id storage, NSString *key, NSRange range, NSUInteger index, FourCharCode classCode)
{
    id text = [[IWSTextStorageClass() alloc] initWithStorage:storage container:parent key:key rangeProvider:^NSRange { return range; }];
    IWSTextElement *element = [[IWSTextElement alloc] init];
    element.index = index;
    element.classCode = classCode;
    element.anchor = NSNotFound;
    objc_setAssociatedObject(text, &IWSTextElementKey, element, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return text;
}

static id IWSNewTextObject(id parent, NSString *key, NSRange range, NSUInteger index)
{
    return IWSTextElementObject(parent, [parent storage], key, range, index, [key isEqualToString:IWSAttributeRunsKey] ? 'catr' : 'rtxt');
}

id IWSTextRange(id parent, NSRange range)
{
    return IWSNewTextObject(parent, IWSCharactersKey, range, NSNotFound);
}

NSArray *IWSTextObjectsFromLast(id value, NSUInteger (^location)(id text))
{
    NSMutableArray *texts = [NSMutableArray array];
    NSMutableArray *pending = [NSMutableArray arrayWithObject:value ?: @[]];
    while ([pending count]) {
        id each = [pending lastObject];
        [pending removeLastObject];
        if ([each isKindOfClass:[NSArray class]]) [pending addObjectsFromArray:each];
        else if (IWSIsText(each)) [texts addObject:each];
    }
    NSUInteger (^at)(id) = location ?: ^NSUInteger(id text) { return [text storageRange].location; };
    [texts sortUsingComparator:^NSComparisonResult(id one, id other) {
        NSUInteger a = at(one), b = at(other);
        return a > b ? NSOrderedAscending : a < b ? NSOrderedDescending : NSOrderedSame;
    }];
    // (The same one may be named twice: a header shared by two sections.)
    NSMutableArray *once = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (id text in texts) {
        NSString *place = [NSString stringWithFormat:@"%p %lu", (__bridge void *)[text storage], (unsigned long)at(text)];
        if ([seen containsObject:place]) continue;
        [seen addObject:place];
        [once addObject:text];
    }
    return once;
}

BOOL IWSIsTextElementKey(NSString *key)
{
    // Misspelled words (below) and the placeholder texts of Pages are
    // replaced and deleted as words are.
    return [@[IWSParagraphsKey, IWSWordsKey, IWSCharactersKey, IWSAttributeRunsKey, @"scriptMisspelledWords", @"scriptPlaceholderTexts"] containsObject:key];
}

// Ranges of the elements of text, "characters 5 thru 9 of …", as Cocoa
// evaluates them, with two things put right.
//
// - A reference to a range that is given to a script has to say what its
//   ends are characters of, in full: AppleScript can't use one whose ends
//   are counted "in the container", the way it writes them itself. When such
//   a reference comes back Cocoa looks for the objects at its ends among the
//   characters of the text, and doesn't find them, as text objects are made
//   afresh each time. So an end that is spelt out as an element of the text
//   the range is in is put back as it would be if the script had written
//   the range.
// - To Cocoa a range is its elements, and whatever is asked of the range is
//   asked of each of them: "word 1 of characters 5 thru 20 of …" is the
//   first word of each of sixteen characters. A range of characters is how
//   a stretch of text is referred to here (the selection, for one), so one
//   that something is asked of (a property, elements of its own) is one
//   stretch of text instead. Asked for by itself it is still the list of
//   its characters. Ranges of words, paragraphs and attribute runs answer
//   for each of their elements, as in any application; setting a property
//   of one, deleting it or making something beside it treats it as a
//   stretch too, and that is done in TextEditing.m.
@interface IWSTextRangeSpecifier : NSObject
@end

@implementation IWSTextRangeSpecifier

static void IWSCountInContainer(NSRangeSpecifier *range, NSScriptObjectSpecifier *end, id text)
{
    if (![end containerSpecifier] || [end containerIsRangeContainerObject] || ![[end key] isEqualToString:[range key]]) return;
    id container = [[end containerSpecifier] objectsByEvaluatingSpecifier];
    if (!IWSIsText(container) || [container storage] != [text storage] || !NSEqualRanges([container storageRange], [text storageRange])) return;
    [end setContainerSpecifier:nil];
    [end setContainerIsRangeContainerObject:YES];
}

// NO if the range isn't one of elements of a text object.
static BOOL IWSCountEndsInText(NSRangeSpecifier *range, id text)
{
    if (!IWSIsText(text) || !IWSIsTextElementKey([range key])) return NO;
    IWSCountInContainer(range, [range startSpecifier], text);
    IWSCountInContainer(range, [range endSpecifier], text);
    return YES;
}

static char IWSIsOneStretchKey, IWSIsCountedInKey;
static NSInteger IWSReadingPlace;

- (id)objectsByEvaluatingWithContainers:(id)containers
{
    NSRangeSpecifier *range = (NSRangeSpecifier *)self;
    BOOL isText = IWSCountEndsInText(range, containers);
    objc_setAssociatedObject(self, &IWSIsOneStretchKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    id elements = ZKOrig(id, containers);
    BOOL isContainer = [range childSpecifier] || objc_getAssociatedObject(self, &IWSIsCountedInKey);
    BOOL isStretch = isText && isContainer && [[range key] isEqualToString:IWSCharactersKey];
    if (!isStretch || ![elements isKindOfClass:[NSArray class]] || ![elements count]) return elements;
    NSRange stretch = [[elements objectAtIndex:0] storageRange];
    for (id element in elements) {
        if (!IWSIsText(element)) return elements;
        stretch = NSUnionRange(stretch, [element storageRange]);
    }
    objc_setAssociatedObject(self, &IWSIsOneStretchKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return IWSTextRange(containers, stretch);
}

// Cocoa answers a get with a list if a specifier on the way to the value
// names several objects, and won't have a place before or after several
// objects at all. It asks each specifier with this (a method of Foundation's
// own, found with class-dump). A range that has just come out as one
// stretch names one object, and so does any range of text in a place.
- (BOOL)_specifiesSingleIndexedObjectPerContainer
{
    if (objc_getAssociatedObject(self, &IWSIsOneStretchKey)) return YES;
    if (IWSReadingPlace && IWSIsTextElementKey([(NSRangeSpecifier *)self key])) return YES;
    return ZKOrig(BOOL);
}

// A place before or after a range is found by this alone.
- (NSInteger *)indicesOfObjectsByEvaluatingWithContainer:(id)container count:(NSInteger *)count
{
    IWSCountEndsInText((NSRangeSpecifier *)self, container);
    return ZKOrig(NSInteger *, container, count);
}

@end

// "after characters 5 thru 20 of …": Cocoa turns a place down as it reads it
// from the event, if it is before or after more than one object.
// The original initializer releases the specifier and answers nil if the
// place can't be read; ARC would take this method for an initializer by its
// name and release the specifier again.
@interface IWSTextPlaceSpecifier : NSObject
- (id)_initFromRecord:(NSAppleEventDescriptor *)record __attribute__((objc_method_family(none)));
@end

@implementation IWSTextPlaceSpecifier

- (id)_initFromRecord:(NSAppleEventDescriptor *)record
{
    IWSReadingPlace++;
    id place = ZKOrig(id, record);
    IWSReadingPlace--;
    return place;
}

@end

// "count of words of characters 5 thru 20 of …" arrives as a count of the
// range, with words as the class of thing to count in it.
@interface IWSTextCountCommand : NSObject
@end

@implementation IWSTextCountCommand

- (id)performDefaultImplementation
{
    NSScriptObjectSpecifier *receivers = [(NSScriptCommand *)self receiversSpecifier];
    if ([receivers isKindOfClass:[NSRangeSpecifier class]] && [[(NSScriptCommand *)self arguments] objectForKey:@"ObjectClass"]) {
        objc_setAssociatedObject(receivers, &IWSIsCountedInKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return ZKOrig(id);
}

@end

// iWork counts a surrogate pair as one character.
static NSUInteger IWSCountCharacters(id storage, NSRange range)
{
    NSString *string = [storage substringWithRange:range];
    NSUInteger count = [string length];
    for (NSUInteger i = 0; i < [string length]; i++) {
        if (CFStringIsSurrogateLowCharacter([string characterAtIndex:i])) count--;
    }
    return count;
}

static NSScriptClassDescription *IWSClassDescription(FourCharCode code)
{
    return [[NSScriptSuiteRegistry sharedScriptSuiteRegistry] classDescriptionWithAppleEventCode:code];
}

static FourCharCode IWSTextClassCode(id text)
{
    NSString *key = [text key];
    if ([text isKindOfClass:NSClassFromString(@"TMAScriptTextSubstorage")]) {
        if ([key isEqualToString:@"paragraph"]) return 'cpar';
        if ([key isEqualToString:@"word"]) return 'cwor';
        if ([key isEqualToString:@"character"]) return 'cha ';
    }
    IWSTextElement *element = IWSElementOfText(text);
    return element ? element.classCode : 'rtxt';
}

#pragma mark Reading and writing formatting

static id IWSTextValue(id text, int property)
{
    id storage = [text storage];
    NSUInteger length = [storage length];
    id value = nil;
    if (length == 0) {
        value = [[storage paragraphStyleAtCharIndex:0 effectiveRange:NULL] boxedValueForProperty:property];
    } else {
        value = [storage valueForProperty:property atCharIndex:MIN([text storageRange].location, length - 1) effectiveRange:NULL];
    }
    return value == [NSNull null] ? nil : value;
}

void IWSFormatText(id text, id map)
{
    id storage = [text storage];
    id selection = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:[text storageRange]];
    id command = [[NSClassFromString(@"TSWPFormatTextCommand") alloc] initWithStorage:storage selection:selection overridePropertyMap:map coalesceable:NO];
    IWSEnqueue(IWSDocumentRoot(storage), command);
}

@interface IWSTextStorage : NSObject
@end

@implementation IWSTextStorage

// Several classes of the dictionary (rich text, paragraph, word, character)
// share this one Cocoa class, so Cocoa can't tell which an object is. (Where
// it goes by the Cocoa class alone it takes the class declared last, so
// every class declared for TMAScriptTextStorage has to inherit from rich
// text, or text loses its properties.)

- (FourCharCode)classCode
{
    return IWSTextClassCode(self);
}

- (NSClassDescription *)classDescription
{
    return IWSClassDescription(IWSTextClassCode(self)) ?: ZKOrig(NSClassDescription *);
}

- (NSScriptObjectSpecifier *)objectSpecifier
{
    IWSTextElement *element = objc_getAssociatedObject(self, &IWSTextElementKey);
    if (!element) return ZKOrig(NSScriptObjectSpecifier *);

    id parent = [self container];
    NSScriptObjectSpecifier *parentSpecifier = [parent objectSpecifier];
    NSScriptClassDescription *description = IWSClassDescription('rtxt');
    if (element.index != NSNotFound) {
        return [[NSIndexSpecifier alloc] initWithContainerClassDescription:description containerSpecifier:parentSpecifier key:[self key] index:element.index];
    }

    // characters m thru n of the parent
    NSRange range = [self storageRange], parentRange = [parent storageRange];
    NSUInteger first = IWSCountCharacters([self storage], NSMakeRange(parentRange.location, range.location - parentRange.location));
    NSUInteger count = IWSCountCharacters([self storage], range);
    if (count == 0) return nil;
    NSIndexSpecifier *start = [[NSIndexSpecifier alloc] initWithContainerClassDescription:description containerSpecifier:nil key:IWSCharactersKey index:first];
    if (count == 1) {
        [start setContainerSpecifier:parentSpecifier];
        return start;
    }
    NSIndexSpecifier *end = [[NSIndexSpecifier alloc] initWithContainerClassDescription:description containerSpecifier:nil key:IWSCharactersKey index:first + count - 1];
    [start setContainerSpecifier:parentSpecifier];
    [end setContainerSpecifier:parentSpecifier];
    return [[NSRangeSpecifier alloc] initWithContainerClassDescription:description containerSpecifier:parentSpecifier key:IWSCharactersKey startSpecifier:start endSpecifier:end];
}

- (id)iwsValueForProperty:(int)property
{
    return IWSTextValue(self, property);
}

- (void)iwsSetValue:(id)value forProperty:(int)property
{
    id map = [NSClassFromString(@"TSSPropertyMap") propertyMap];
    [map setBoxedObject:value ?: [NSNull null] forProperty:property];
    IWSFormatText(self, map);
}

// The stretches of the text over which the properties given (boxed TSWP
// property numbers) are the same, as text objects, in order: a change that
// keeps what it doesn't set (superscript turned off where it is on, a
// border's color changed and each paragraph's width kept) is made to each
// from what is there. Empty text is one.
- (NSArray *)iwsRunsOfProperties:(NSArray *)properties
{
    id storage = [self storage];
    NSRange whole = [self storageRange];
    if (whole.length == 0) return @[self];
    // A value can change only where the paragraph's or the characters'
    // style does (the range that the storage gives with a value is that of
    // something else); neighbors with the same values are one stretch.
    NSMutableArray *runs = [NSMutableArray array];
    NSArray *lastValues = nil;
    NSRange last = NSMakeRange(NSNotFound, 0);
    for (NSUInteger index = whole.location; index < NSMaxRange(whole); ) {
        NSRange paragraph = NSMakeRange(NSNotFound, 0), characters = NSMakeRange(NSNotFound, 0);
        [storage paragraphStyleAtCharIndex:index effectiveRange:&paragraph];
        [storage characterStyleAtCharIndex:index effectiveRange:&characters];
        NSUInteger end = NSMaxRange(whole);
        end = NSLocationInRange(index, paragraph) ? MIN(end, NSMaxRange(paragraph)) : index + 1;
        end = NSLocationInRange(index, characters) ? MIN(end, NSMaxRange(characters)) : MIN(end, index + 1);
        NSMutableArray *values = [NSMutableArray array];
        for (NSNumber *property in properties) {
            [values addObject:[storage valueForProperty:[property intValue] atCharIndex:index effectiveRange:NULL] ?: [NSNull null]];
        }
        if (lastValues && [values isEqualToArray:lastValues]) {
            last.length = end - last.location;
        } else {
            if (lastValues) [runs addObject:IWSTextRange(self, last)];
            last = NSMakeRange(index, end - index);
            lastValues = values;
        }
        index = end;
    }
    if (lastValues) [runs addObject:IWSTextRange(self, last)];
    return runs;
}

- (id)iwsDocumentRoot
{
    return IWSDocumentRoot([self storage]);
}

#pragma mark Where the text is

- (NSInteger)scriptCharacterOffset
{
    IWSTextElement *element = IWSElementOfText(self);
    if (element && element.anchor != NSNotFound) {
        return IWSCountCharacters([[self container] storage], NSMakeRange(0, element.anchor)) + 1;
    }
    NSRange range = [self storageRange];
    return IWSCountCharacters([self storage], NSMakeRange(0, range.location)) + 1;
}

- (NSInteger)scriptLength
{
    return IWSCountCharacters([self storage], [self storageRange]);
}

#pragma mark The text itself

// "contents of word 3 of …": the text, as getting word 3 gives it. Setting it
// replaces the text, as setting word 3 does; TextEditing.m takes such a set
// first, so that several stretches are replaced from the last.
- (NSString *)scriptContents
{
    return [[self storage] substringWithRange:[self storageRange]];
}

- (void)setScriptContents:(id)value
{
    NSString *string = IWSStringFromScriptValue(value);
    if (!string) {
        IWSFail(errAECoercionFail, @"Text can only be set to text.");
        return;
    }
    IWSReplaceText([self storage], [self storageRange], string);
}

#pragma mark Attribute runs

// Where what an attribute of the storage has for the character at location
// ends: the end of the object there, or the start of the next one.
static NSUInteger IWSAttributeEnd(NSUInteger location, NSUInteger end, id (^attribute)(NSUInteger index, NSRange *range))
{
    NSRange range = NSMakeRange(location, end - location);
    if (attribute(location, &range)) return MIN(end, MAX(NSMaxRange(range), location + 1));
    for (NSUInteger index = location + 1; index < end; index++) {
        if (attribute(index, NULL)) return index;
    }
    return end;
}

// A run ends where the character style changes (direct formatting is kept
// as an unnamed variation of a character style, so this covers font, size,
// color and the rest), where the paragraph style does, since text gets its
// formatting from there too, where a link begins or ends, and in Pages where
// a tracked change does.
- (NSArray *)attributeRuns
{
    id storage = [self storage];
    NSRange whole = [self storageRange];
    NSMutableArray *runs = [NSMutableArray array];
    NSUInteger location = whole.location, end = NSMaxRange(whole);
    BOOL tracked = [storage respondsToSelector:@selector(hasTrackedChanges)] && [storage hasTrackedChanges];
    while (location < end) {
        NSRange styleRange = NSMakeRange(location, end - location), paragraphRange = styleRange;
        [storage characterStyleAtCharIndex:location effectiveRange:&styleRange];
        id paragraphStyle = [storage paragraphStyleAtCharIndex:location effectiveRange:&paragraphRange];
        // Paragraphs one after another in the very same style can share a run.
        while (NSMaxRange(paragraphRange) < MIN(end, NSMaxRange(styleRange))) {
            NSRange next = NSMakeRange(NSMaxRange(paragraphRange), 1);
            if ([storage paragraphStyleAtCharIndex:next.location effectiveRange:&next] != paragraphStyle || next.length == 0) break;
            paragraphRange.length = NSMaxRange(next) - paragraphRange.location;
        }
        NSUInteger runEnd = MIN(end, MIN(NSMaxRange(styleRange), NSMaxRange(paragraphRange)));
        runEnd = IWSAttributeEnd(location, runEnd, ^id(NSUInteger index, NSRange *range) {
            return [storage smartFieldAtCharIndex:index attributeKind:TSWPSmartFieldAttribute effectiveRange:range];
        });
        if (tracked) {
            for (int kind = TSWPInsertionAttribute; kind <= TSWPDeletionAttribute; kind++) {
                runEnd = IWSAttributeEnd(location, runEnd, ^id(NSUInteger index, NSRange *range) {
                    return [storage changeAtCharIndex:index attributeKind:kind effectiveRange:range];
                });
            }
        }
        if (runEnd <= location) runEnd = location + 1;
        [runs addObject:IWSNewTextObject(self, IWSAttributeRunsKey, NSMakeRange(location, runEnd - location), [runs count])];
        location = runEnd;
    }
    return runs;
}

#pragma mark Links

- (id)scriptLink
{
    NSRange range = [self storageRange];
    id storage = [self storage];
    if (range.location >= [storage length]) return nil;
    id field = [storage smartFieldAtCharIndex:range.location attributeKind:TSWPSmartFieldAttribute effectiveRange:NULL];
    if (![field isKindOfClass:NSClassFromString(@"TSWPHyperlinkField")]) return nil;
    return [[field url] absoluteString];
}

- (void)setScriptLink:(id)link
{
    id storage = [self storage], root = IWSDocumentRoot(storage);
    NSRange range = [self storageRange];
    NSURL *url = nil;
    if ([link isKindOfClass:[NSString class]] && [link length]) {
        // A whole URL, scheme and all ("http://…", "mailto:…"). Keynote's
        // links to slides are the exception: "?slide=next" and the like.
        url = [NSURL URLWithString:link];
        if (![[url scheme] length] && !(IWSIsKeynote() && [link hasPrefix:@"?"])) {
            IWSFail(errAECoercionFail, @"“%@” is not a URL.", link);
            return;
        }
    }
    if (range.length == 0) {
        IWSFail(errAEEventFailed, @"A link needs some text.");
        return;
    }
    IWSPerformGrouped(root, ^{
        Class removeClass = NSClassFromString(@"TSWPRemoveHyperlinkCommand");
        IWSEnqueue(root, [[[removeClass appSpecificRemoveHyperlinkCommandClass] alloc] initWithStorage:storage range:range]);
        if (url) {
            Class createClass = NSClassFromString(@"TSWPCreateHyperlinkCommand");
            IWSEnqueue(root, [[[createClass appSpecificCreateHyperlinkCommandClass] alloc] initWithStorage:storage range:range URL:url]);
        }
    });
}

+ (void)load
{
    IWSAddMethods("IWSTextStorage", "TMAScriptTextStorage");
    IWSAddMethods("IWSTextRangeSpecifier", "NSRangeSpecifier");
    IWSAddMethods("IWSTextPlaceSpecifier", "NSPositionalSpecifier");
    IWSAddMethods("IWSTextCountCommand", "NSCountCommand");
    IWSCopyMethods("IWSTextFormatting", "TMAScriptTextStorage");
    IWSAddMethods("IWSTextSubstorage", "TMAScriptTextSubstorage");
}

@end

@interface IWSTextSubstorage : NSObject
@end

@implementation IWSTextSubstorage

// iWork's own specifier has the element's key in the singular ("paragraph"),
// which is not a key of rich text; it comes out as an element of no class
// as soon as something is asked of it by reference.
- (NSScriptObjectSpecifier *)objectSpecifier
{
    NSString *key = [[self key] stringByAppendingString:@"s"];
    return [[NSIndexSpecifier alloc] initWithContainerClassDescription:IWSClassDescription('rtxt') containerSpecifier:[[self container] objectSpecifier] key:key index:[self index]];
}

@end

#pragma mark - Formatting properties

// Shared by text and by the styles of Styles.m: both answer
// -iwsValueForProperty: and -iwsSetValue:forProperty:.

#define IWS_BOOLEAN(Name, Property) \
    - (BOOL)script##Name { return [[self iwsValueForProperty:Property] intValue] != 0; } \
    - (void)setScript##Name:(BOOL)flag { [self iwsSetValue:@(flag ? 1 : 0) forProperty:Property]; }

#define IWS_REAL(Name, Property) \
    - (double)script##Name { return [[self iwsValueForProperty:Property] doubleValue]; } \
    - (void)setScript##Name:(double)value { [self iwsSetValue:@(value) forProperty:Property]; }

// A color that may be missing value. NO, and the command fails, for
// anything else.
static BOOL IWSIsColorOrNone(id value)
{
    if (!value || value == [NSNull null] || [value isKindOfClass:[NSColor class]]) return YES;
    IWSFail(errAECoercionFail, @"A color is a list of three numbers from 0 to 65535, or missing value.");
    return NO;
}

#define IWS_COLOR(Name, Property) \
    - (id)script##Name { return IWSColorFromModel([self iwsValueForProperty:Property]); } \
    - (void)setScript##Name:(id)color { \
        if (IWSIsColorOrNone(color)) [self iwsSetValue:([color isKindOfClass:[NSColor class]] ? IWSModelColor(color) : nil) forProperty:Property]; \
    }

// An enumeration: pairs of model value and four-character code, the first
// pair being the default.
#define IWS_ENUMERATION(Name, Property, ...) \
    - (FourCharCode)script##Name { \
        static const unsigned int pairs[] = { __VA_ARGS__ }; \
        return IWSCodeForValue(pairs, sizeof(pairs) / sizeof(pairs[0]), [[self iwsValueForProperty:Property] intValue]); \
    } \
    - (void)setScript##Name:(FourCharCode)code { \
        static const unsigned int pairs[] = { __VA_ARGS__ }; \
        [self iwsSetValue:@(IWSValueForCode(pairs, sizeof(pairs) / sizeof(pairs[0]), code)) forProperty:Property]; \
    }

FourCharCode IWSCodeForValue(const unsigned int *pairs, size_t count, int value)
{
    for (size_t i = 0; i + 1 < count; i += 2) {
        if ((int)pairs[i] == value) return pairs[i + 1];
    }
    return pairs[1];
}

int IWSValueForCode(const unsigned int *pairs, size_t count, FourCharCode code)
{
    for (size_t i = 0; i + 1 < count; i += 2) {
        if (pairs[i + 1] == code) return pairs[i];
    }
    return pairs[0];
}

@interface IWSTextFormatting : NSObject
@end

@implementation IWSTextFormatting

#pragma mark Characters

IWS_BOOLEAN(Bold, TSWPBold)
IWS_BOOLEAN(Italic, TSWPItalic)
IWS_BOOLEAN(Outline, TSWPOutline)
IWS_ENUMERATION(UnderlineType, TSWPUnderline, 0, 'noUT', 1, 'sngl', 2, 'dubl')
IWS_COLOR(UnderlineColor, TSWPUnderlineColor)
IWS_ENUMERATION(StrikethroughType, TSWPStrikethru, 0, 'noSU', 1, 'sStk', 2, 'dStk')
IWS_COLOR(StrikethroughColor, TSWPStrikethruColor)
IWS_ENUMERATION(CapitalizationType, TSWPCapitalization, 0, 'capn', 1, 'capa', 2, 'caps', 3, 'capt')
IWS_ENUMERATION(Ligatures, TSWPLigatures, 1, 'dflt', 0, 'noLG', 2, 'alll')
IWS_REAL(BaselineShift, TSWPBaselineShift)
IWS_COLOR(CharacterBackgroundColor, TSWPTextBackground)

// Superscript and subscript are one property: turning one off leaves the
// other where it is.
static void IWSSetBaselinePosition(id text, int position, BOOL flag)
{
    if (flag) {
        [text iwsSetValue:@(position) forProperty:TSWPSuperscript];
        return;
    }
    IWSPerformGrouped([text iwsDocumentRoot], ^{
        for (id run in [text iwsRunsOfProperties:@[@(TSWPSuperscript)]]) {
            if ([[run iwsValueForProperty:TSWPSuperscript] intValue] == position) [run iwsSetValue:@0 forProperty:TSWPSuperscript];
        }
    });
}

- (BOOL)scriptSuperscript { return [[self iwsValueForProperty:TSWPSuperscript] intValue] == 1; }
- (void)setScriptSuperscript:(BOOL)flag { IWSSetBaselinePosition(self, 1, flag); }

- (BOOL)scriptSubscript { return [[self iwsValueForProperty:TSWPSuperscript] intValue] == 2; }
- (void)setScriptSubscript:(BOOL)flag { IWSSetBaselinePosition(self, 2, flag); }

// The model has a fraction of the font size; the inspector's Character
// Spacing, and this, a percentage.
- (double)scriptTracking { return [[self iwsValueForProperty:TSWPTracking] doubleValue] * 100; }
- (void)setScriptTracking:(double)percent { [self iwsSetValue:@(percent / 100) forProperty:TSWPTracking]; }

// The Shadow of the inspector's font options: a drop shadow of the
// characters, a TSDShadow like that of an item. Turning it off keeps its
// settings, as the checkbox does.
static id <TSDShadow> IWSMutableTextShadow(id text)
{
    id shadow = [text iwsValueForProperty:TSWPTextShadow];
    if (![shadow isKindOfClass:NSClassFromString(@"TSDShadow")]) shadow = [NSClassFromString(@"TSDShadow") defaultDisabledShadow];
    return [shadow mutableCopy];
}

- (BOOL)scriptShadow
{
    id shadow = [self iwsValueForProperty:TSWPTextShadow];
    return [shadow isKindOfClass:NSClassFromString(@"TSDShadow")] && [shadow isEnabled];
}

- (void)setScriptShadow:(BOOL)flag
{
    id shadow = IWSMutableTextShadow(self);
    [shadow setEnabled:flag];
    [self iwsSetValue:shadow forProperty:TSWPTextShadow];
}

- (double)scriptShadowAngle { return [(id)IWSMutableTextShadow(self) angle]; }
- (double)scriptShadowOffset { return [(id)IWSMutableTextShadow(self) offset]; }
- (double)scriptShadowBlur { return [(id)IWSMutableTextShadow(self) radius]; }
- (double)scriptShadowOpacity { return round([IWSMutableTextShadow(self) opacity] * 100); }
- (NSColor *)scriptShadowColor { return [IWSColorFromModel([(id)IWSMutableTextShadow(self) TSUColor]) colorWithAlphaComponent:1.0]; }

- (void)iws_setTextShadowValue:(id)value from:(double)minimum to:(double)maximum name:(NSString *)name with:(void (^)(id shadow, double number))change
{
    if (![value isKindOfClass:[NSNumber class]] || [value doubleValue] < minimum || [value doubleValue] > maximum) {
        IWSFail(errAEEventFailed, @"%@ must be a number between %g and %g.", name, minimum, maximum);
        return;
    }
    id shadow = IWSMutableTextShadow(self);
    change(shadow, [value doubleValue]);
    [self iwsSetValue:shadow forProperty:TSWPTextShadow];
}

- (void)setScriptShadowAngle:(id)value
{
    [self iws_setTextShadowValue:value from:0 to:360 name:@"Shadow angle" with:^(id shadow, double number) { [shadow setAngle:number]; }];
}

// The model keeps a drop shadow within 50 points of the text.
- (void)setScriptShadowOffset:(id)value
{
    [self iws_setTextShadowValue:value from:0 to:50 name:@"Shadow offset" with:^(id shadow, double number) { [shadow setOffset:number]; }];
}

- (void)setScriptShadowBlur:(id)value
{
    [self iws_setTextShadowValue:value from:0 to:100 name:@"Shadow blur" with:^(id shadow, double number) { [shadow setRadius:number]; }];
}

- (void)setScriptShadowOpacity:(id)value
{
    [self iws_setTextShadowValue:value from:0 to:100 name:@"Shadow opacity" with:^(id shadow, double number) { [(id <TSDShadow>)shadow setOpacity:number / 100]; }];
}

- (void)setScriptShadowColor:(id)color
{
    if (![color isKindOfClass:[NSColor class]]) { IWSFail(errAECoercionFail, @"Shadow color must be a color."); return; }
    id <TSDShadow> shadow = IWSMutableTextShadow(self);
    // The shadow's colour carries its opacity too.
    CGFloat opacity = [shadow opacity];
    [(id)shadow setTSUColor:IWSModelColor([color colorWithAlphaComponent:1.0])];
    [shadow setOpacity:opacity];
    [self iwsSetValue:shadow forProperty:TSWPTextShadow];
}

#pragma mark Paragraphs

IWS_ENUMERATION(Alignment, TSWPAlignment, 4, 'aaut', 0, 'alft', 1, 'arit', 2, 'actr', 3, 'ajst')
IWS_REAL(FirstLineIndent, TSWPFirstLineIndent)
IWS_REAL(LeftIndent, TSWPLeftIndent)
IWS_REAL(RightIndent, TSWPRightIndent)
IWS_REAL(SpaceBefore, TSWPSpaceBefore)
IWS_REAL(SpaceAfter, TSWPSpaceAfter)
IWS_BOOLEAN(KeepLinesTogether, TSWPKeepLinesTogether)
IWS_BOOLEAN(KeepWithNext, TSWPKeepWithNext)
IWS_BOOLEAN(StartNewPage, TSWPPageBreakBefore)
IWS_BOOLEAN(PreventWidowsAndOrphans, TSWPWidowControl)

- (BOOL)scriptRemoveHyphenation { return [[self iwsValueForProperty:TSWPHyphenate] intValue] == 0; }
- (void)setScriptRemoveHyphenation:(BOOL)flag { [self iwsSetValue:@(flag ? 0 : 1) forProperty:TSWPHyphenate]; }

// The fill behind a paragraph is a bare TSUColor, as the Layout inspector's
// Background Color sets it: the text layout draws only that, and only that
// is saved with the document and exported. A TSDColorFill there is drawn by
// nothing and lost when the document is saved, so one that an older version
// of these scripts left is read as its color, and replaced when it is set.
- (id)scriptParagraphBackgroundColor
{
    id fill = [self iwsValueForProperty:TSWPParagraphFill];
    if ([fill isKindOfClass:NSClassFromString(@"TSDColorFill")]) fill = [fill color];
    return [fill isKindOfClass:NSClassFromString(@"TSUColor")] ? IWSColorFromModel(fill) : nil;
}

- (void)setScriptParagraphBackgroundColor:(id)color
{
    if (!IWSIsColorOrNone(color)) return;
    [self iwsSetValue:[color isKindOfClass:[NSColor class]] ? IWSModelColor(color) : nil forProperty:TSWPParagraphFill];
}

// The inspector's Borders & Rules: a line above or below the paragraph, or
// both, or a box around it, at an offset from the text. The line is a
// TSDStroke, of one of the kinds of line of the inspector's menu (a stroke
// kind of Drawables.sdef); a paragraph without a border has none.
static const unsigned int IWSBorderPositions[] = { 2, 'IWpb', 1, 'IWpt', 3, 'IWpB', 4, 'IWpx' };

static id IWSParagraphBorder(id text)
{
    id stroke = [text iwsValueForProperty:TSWPParagraphStroke];
    return [stroke respondsToSelector:@selector(isNullStroke)] && ![stroke isNullStroke] ? stroke : nil;
}

static FourCharCode IWSParagraphBorderKind(id stroke)
{
    id pattern = [(id <TSDStroke>)stroke pattern];
    Class patterns = NSClassFromString(@"TSDStrokePattern");
    if ([pattern isEqual:[patterns shortDashPattern]]) return 'dshs';
    if ([pattern isEqual:[patterns longDashPattern]]) return 'dshl';
    if ([pattern isRoundDash]) return 'IWrd';
    if ([pattern isDash]) return 'dshm';
    return 'sold';
}

// A new border line, of the kind given, keeping the colour and width of the
// one there was. Dots are round, as the inspector draws them.
static id IWSParagraphBorderStroke(id current, FourCharCode kind, id color, double width)
{
    Class patterns = NSClassFromString(@"TSDStrokePattern");
    id pattern = nil;
    switch (kind) {
        case 'sold': pattern = [patterns solidPattern]; break;
        case 'dshs': pattern = [patterns shortDashPattern]; break;
        case 'dshm': pattern = [patterns mediumDashPattern]; break;
        case 'dshl': pattern = [patterns longDashPattern]; break;
        case 'IWrd': pattern = [patterns roundDashPattern]; break;
    }
    if (!pattern) {
        IWSFail(errAEEventFailed, @"A border is a solid, dashed or dotted line, or no stroke.");
        return nil;
    }
    color = color ?: (current ? [(id <TSDStroke>)current color] : IWSModelColor([NSColor blackColor]));
    if (width <= 0) width = current ? [(id <TSDStroke>)current width] : 1;
    return [NSClassFromString(@"TSDStroke") strokeWithColor:color width:width cap:(kind == 'IWrd' ? kCGLineCapRound : kCGLineCapButt) join:kCGLineJoinMiter pattern:pattern];
}

// Each stretch of paragraphs that have the same border gets a new one made
// from it (nil for none); nil from the block takes the border away. A
// paragraph that gets a border has it below, unless it had a position.
- (void)iws_changeParagraphBorders:(id (^)(id current))change
{
    IWSPerformGrouped([self iwsDocumentRoot], ^{
        for (id run in [self iwsRunsOfProperties:@[@(TSWPParagraphStroke), @(TSWPParagraphBorderType)]]) {
            id current = IWSParagraphBorder(run);
            id stroke = change(current);
            if (!stroke && !current) continue;
            int position = [[run iwsValueForProperty:TSWPParagraphBorderType] intValue];
            if (stroke && position == 0) [run iwsSetValue:@2 forProperty:TSWPParagraphBorderType];
            if (!stroke && position != 0) [run iwsSetValue:@0 forProperty:TSWPParagraphBorderType];
            [run iwsSetValue:stroke forProperty:TSWPParagraphStroke];
        }
    });
}

- (FourCharCode)scriptParagraphBorderType
{
    id stroke = IWSParagraphBorder(self);
    return stroke ? IWSParagraphBorderKind(stroke) : 'noST';
}

- (void)setScriptParagraphBorderType:(FourCharCode)kind
{
    // (Fails for a kind of line that a border can't be.)
    if (kind != 'noST' && !IWSParagraphBorderStroke(nil, kind, nil, 0)) return;
    [self iws_changeParagraphBorders:^id(id current) {
        return kind == 'noST' ? nil : IWSParagraphBorderStroke(current, kind, nil, 0);
    }];
}

- (id)scriptParagraphBorderColor
{
    id stroke = IWSParagraphBorder(self);
    return stroke ? IWSColorFromModel([(id <TSDStroke>)stroke color]) : nil;
}

- (void)setScriptParagraphBorderColor:(id)color
{
    if (!IWSIsColorOrNone(color)) return;
    id modelColor = [color isKindOfClass:[NSColor class]] ? IWSModelColor([color colorWithAlphaComponent:1]) : nil;
    [self iws_changeParagraphBorders:^id(id current) {
        return modelColor ? IWSParagraphBorderStroke(current, current ? IWSParagraphBorderKind(current) : 'sold', modelColor, 0) : nil;
    }];
}

- (double)scriptParagraphBorderWidth
{
    id stroke = IWSParagraphBorder(self);
    return stroke ? [(id <TSDStroke>)stroke width] : 0;
}

- (void)setScriptParagraphBorderWidth:(double)width
{
    if (width < 0 || width > 100) {
        IWSFail(errAECoercionFail, @"The width of a border is from 0 to 100 points.");
        return;
    }
    [self iws_changeParagraphBorders:^id(id current) {
        return width > 0 ? IWSParagraphBorderStroke(current, current ? IWSParagraphBorderKind(current) : 'sold', nil, width) : nil;
    }];
}

- (id)scriptParagraphBorderPosition
{
    if (!IWSParagraphBorder(self)) return nil;
    int position = [[self iwsValueForProperty:TSWPParagraphBorderType] intValue];
    return @(IWSCodeForValue(IWSBorderPositions, 8, position));
}

- (void)setScriptParagraphBorderPosition:(id)value
{
    FourCharCode code = [value isKindOfClass:[NSNumber class]] ? [value unsignedIntValue] : 0;
    int position = IWSValueForCode(IWSBorderPositions, 8, code);
    if (IWSCodeForValue(IWSBorderPositions, 8, position) != code) {
        IWSFail(errAECoercionFail, @"A border is above, below, above and below, or around the paragraph.");
        return;
    }
    // The paragraphs without a border get one.
    NSArray *runs = [self iwsRunsOfProperties:@[@(TSWPParagraphStroke)]];
    IWSPerformGrouped([self iwsDocumentRoot], ^{
        [self iwsSetValue:@(position) forProperty:TSWPParagraphBorderType];
        for (id run in runs) {
            if (!IWSParagraphBorder(run)) [run iwsSetValue:IWSParagraphBorderStroke(nil, 'sold', nil, 0) forProperty:TSWPParagraphStroke];
        }
    });
}

// The model keeps the offset across and down the page; the inspector sets
// both to the one number.
- (double)scriptParagraphBorderOffset
{
    return [(id)[self iwsValueForProperty:TSWPParagraphRuleOffset] dY];
}

- (void)setScriptParagraphBorderOffset:(double)offset
{
    if (offset < 0 || offset > 100) {
        IWSFail(errAECoercionFail, @"The offset of a border is from 0 to 100 points.");
        return;
    }
    [self iwsSetValue:[[NSClassFromString(@"TSWPRuleOffset") alloc] initWithDX:offset dY:offset] forProperty:TSWPParagraphRuleOffset];
}

// Line spacing is one value, a TSWPLineSpacing: a mode and an amount (a
// multiple of the line height in the relative mode, otherwise points).
static const unsigned int IWSLineSpacingModes[] = { 0, 'rltv', 1, 'smin', 2, 'sExa', 3, 'btwn' };

- (FourCharCode)scriptLineSpacingType
{
    return IWSCodeForValue(IWSLineSpacingModes, 8, [(id <TSWPLineSpacing>)[self iwsValueForProperty:TSWPLineSpacing] mode]);
}

- (void)setScriptLineSpacingType:(FourCharCode)code
{
    int mode = IWSValueForCode(IWSLineSpacingModes, 8, code);
    // A multiple and a number of points don't convert; start each from a
    // sensible amount, as the inspector does. Paragraphs that have the
    // kind already keep their amount.
    double amount = mode == 0 ? 1 : (mode == 3 ? 0 : 12);
    IWSPerformGrouped([self iwsDocumentRoot], ^{
        for (id run in [self iwsRunsOfProperties:@[@(TSWPLineSpacing)]]) {
            id <TSWPLineSpacing> spacing = [run iwsValueForProperty:TSWPLineSpacing];
            if (spacing && [spacing mode] == mode) continue;
            [run iwsSetValue:[[NSClassFromString(@"TSWPLineSpacing") alloc] initWithMode:mode amount:amount] forProperty:TSWPLineSpacing];
        }
    });
}

- (double)scriptLineSpacing
{
    return [(id <TSWPLineSpacing>)[self iwsValueForProperty:TSWPLineSpacing] amount];
}

- (void)setScriptLineSpacing:(double)amount
{
    if (amount < 0) {
        IWSFail(errAECoercionFail, @"Line spacing can’t be negative.");
        return;
    }
    // Each paragraph keeps its kind of spacing.
    IWSPerformGrouped([self iwsDocumentRoot], ^{
        for (id run in [self iwsRunsOfProperties:@[@(TSWPLineSpacing)]]) {
            int mode = [(id <TSWPLineSpacing>)[run iwsValueForProperty:TSWPLineSpacing] mode];
            [run iwsSetValue:[[NSClassFromString(@"TSWPLineSpacing") alloc] initWithMode:mode amount:amount] forProperty:TSWPLineSpacing];
        }
    });
}

// Tab stops are one value too, a TSWPTabs of TSWPTab objects: how far from
// the left edge of the text the stop is, what is lined up there, and the
// characters that lead up to it (a dot, for a dotted line) if any. Scripts
// have them as a list of records, and set them all at once.
static const unsigned int IWSTabAlignments[] = { 0, 'alft', 1, 'actr', 2, 'arit', 3, 'aDcm' };

- (NSArray *)scriptTabStops
{
    NSMutableArray *stops = [NSMutableArray array];
    for (id <TSWPTab> tab in [self iwsValueForProperty:TSWPTabs]) {
        NSMutableDictionary *stop = [NSMutableDictionary dictionary];
        [stop setObject:@([tab position]) forKey:@"tabPosition"];
        [stop setObject:@(IWSCodeForValue(IWSTabAlignments, 8, [tab alignment])) forKey:@"tabAlignment"];
        // A stop without a leader has a space for one.
        NSString *leader = [[tab leader] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if ([leader length]) [stop setObject:[tab leader] forKey:@"tabLeader"];
        [stops addObject:stop];
    }
    return stops;
}

- (void)setScriptTabStops:(NSArray *)stops
{
    id tabs = [NSClassFromString(@"TSWPTabs") tabs];
    if (![stops isKindOfClass:[NSArray class]]) stops = stops ? @[stops] : @[];
    for (NSDictionary *stop in stops) {
        id position = [stop isKindOfClass:[NSDictionary class]] ? [stop objectForKey:@"tabPosition"] : nil;
        if (![position isKindOfClass:[NSNumber class]] || [position doubleValue] < 0) {
            IWSFail(errAECoercionFail, @"A tab stop is a record with a position in points, and an alignment and a leader if it has them.");
            return;
        }
        id alignment = [stop objectForKey:@"tabAlignment"], leader = [stop objectForKey:@"tabLeader"];
        if ([alignment isKindOfClass:[NSAppleEventDescriptor class]]) alignment = @([alignment enumCodeValue]);
        int value = [alignment isKindOfClass:[NSNumber class]] ? IWSValueForCode(IWSTabAlignments, 8, [alignment unsignedIntValue]) : 0;
        if (![leader isKindOfClass:[NSString class]] || ![leader length]) leader = nil;
        [tabs insertTab:[[NSClassFromString(@"TSWPTab") alloc] initWithPosition:[position doubleValue] alignment:value leader:leader]];
    }
    [self iwsSetValue:tabs forProperty:TSWPTabs];
}

// The Tabs pane's Default Spacing (the distance between the tab stops that
// follow those set) and Decimal Character (what a decimal tab stop lines
// up). The pane keeps the spacing within these bounds, and the character to
// one character.
- (double)scriptDefaultTabSpacing { return [[self iwsValueForProperty:TSWPDefaultTabStops] doubleValue]; }

- (void)setScriptDefaultTabSpacing:(id)value
{
    if (![value isKindOfClass:[NSNumber class]] || [value doubleValue] < 0.0139 || [value doubleValue] > 468) {
        IWSFail(errAEEventFailed, @"Default tab spacing must be a number of points greater than 0 and at most 468.");
        return;
    }
    [self iwsSetValue:@([value floatValue]) forProperty:TSWPDefaultTabStops];
}

- (NSString *)scriptDecimalTabCharacter { return [self iwsValueForProperty:TSWPDecimalTab]; }

- (void)setScriptDecimalTabCharacter:(id)value
{
    if (![value isKindOfClass:[NSString class]] || [value length] != 1) {
        IWSFail(errAEEventFailed, @"The decimal tab character must be one character, like \".\" or \",\".");
        return;
    }
    [self iwsSetValue:value forProperty:TSWPDecimalTab];
}

@end

#pragma mark - Spelling

// The words that the spell checker finds misspelled in some text: those
// that Check Spelling While Typing underlines, whether it is on or not. The
// text's own checker (the one that underlines it) is asked to check the
// text there and then, in the language of each paragraph, and its spelling
// errors are taken, not its grammar ones. A misspelled word is text like
// any other: setting it replaces it, as choosing a suggestion does.

#define IWSMisspelledWordsKey @"scriptMisspelledWords"

@interface IWSTextSpelling : NSObject
@end

@implementation IWSTextSpelling

// Cocoa looks up properties by Cocoa class, and a misspelled word has one of
// its own: it is TMAScriptTextStorage under another name.
static Class IWSMisspelledWordClass(void)
{
    static Class class;
    if (!class) {
        class = objc_allocateClassPair(IWSTextStorageClass(), "IWSMisspelledWordText", 0);
        if (class) objc_registerClassPair(class);
        else class = NSClassFromString(@"IWSMisspelledWordText");
    }
    return class;
}

- (NSArray *)scriptMisspelledWords
{
    id storage = [self storage];
    NSRange whole = [self storageRange];
    NSMutableArray *words = [NSMutableArray array];
    Class checkerClass = NSClassFromString(@"TSWPMacStorageSpellChecker");
    if (!whole.length || ![checkerClass canCheckSpelling]) return words;
    id checker = [checkerClass spellCheckerForStorage:storage];
    if (!checker) return words;
    [checker checkRange:whole async:NO];
    NSUInteger place = whole.location, end = NSMaxRange(whole);
    while (place < end) {
        NSRange error = [checker firstErrorInRange:NSMakeRange(place, end - place)];
        if (error.location == NSNotFound || error.location >= end || !error.length) break;
        if (NSEqualRanges([checker rangeOfMisspelledWordAtCharIndex:error.location], error) && NSMaxRange(error) <= end) {
            id word = IWSTextElementObject(self, storage, IWSMisspelledWordsKey, error, [words count], 'IWmW');
            object_setClass(word, IWSMisspelledWordClass());
            [words addObject:word];
        }
        place = NSMaxRange(error);
    }
    return words;
}

// The spell checker's guesses, as Spelling and Grammar shows them.
- (NSArray *)scriptSuggestions
{
    NSArray *guesses = [NSClassFromString(@"TSWPMacStorageSpellChecker") suggestionsForRange:[self storageRange] inStorage:[self storage]];
    return guesses ?: @[];
}

+ (void)load
{
    IWSCopyMethods("IWSTextSpelling", "TMAScriptTextStorage");
    IWSMisspelledWordClass();
}

@end
