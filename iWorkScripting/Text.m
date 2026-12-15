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

BOOL IWSIsTextElementKey(NSString *key)
{
    return [@[IWSParagraphsKey, IWSWordsKey, IWSCharactersKey, IWSAttributeRunsKey] containsObject:key];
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
@interface IWSTextPlaceSpecifier : NSObject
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
    IWSOpenGroup(root);
    Class removeClass = NSClassFromString(@"TSWPRemoveHyperlinkCommand");
    IWSEnqueue(root, [[[removeClass appSpecificRemoveHyperlinkCommandClass] alloc] initWithStorage:storage range:range]);
    if (url) {
        Class createClass = NSClassFromString(@"TSWPCreateHyperlinkCommand");
        IWSEnqueue(root, [[[createClass appSpecificCreateHyperlinkCommandClass] alloc] initWithStorage:storage range:range URL:url]);
    }
    IWSCloseGroup(root);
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

- (BOOL)scriptSuperscript { return [[self iwsValueForProperty:TSWPSuperscript] intValue] == 1; }
- (void)setScriptSuperscript:(BOOL)flag
{
    if (flag || [self scriptSuperscript]) [self iwsSetValue:@(flag ? 1 : 0) forProperty:TSWPSuperscript];
}

- (BOOL)scriptSubscript { return [[self iwsValueForProperty:TSWPSuperscript] intValue] == 2; }
- (void)setScriptSubscript:(BOOL)flag
{
    if (flag || [self scriptSubscript]) [self iwsSetValue:@(flag ? 2 : 0) forProperty:TSWPSuperscript];
}

// The model has a fraction of the font size; the inspector's Character
// Spacing, and this, a percentage.
- (double)scriptTracking { return [[self iwsValueForProperty:TSWPTracking] doubleValue] * 100; }
- (void)setScriptTracking:(double)percent { [self iwsSetValue:@(percent / 100) forProperty:TSWPTracking]; }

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

// The fill behind a paragraph is a TSDColorFill, not a bare color.
- (id)scriptParagraphBackgroundColor
{
    id fill = [self iwsValueForProperty:TSWPParagraphFill];
    return [fill respondsToSelector:@selector(color)] ? IWSColorFromModel([fill color]) : nil;
}

- (void)setScriptParagraphBackgroundColor:(id)color
{
    if (!IWSIsColorOrNone(color)) return;
    id fill = [color isKindOfClass:[NSColor class]] ? [NSClassFromString(@"TSDColorFill") colorWithColor:IWSModelColor(color)] : nil;
    [self iwsSetValue:fill forProperty:TSWPParagraphFill];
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
    id <TSWPLineSpacing> spacing = [self iwsValueForProperty:TSWPLineSpacing];
    if (spacing && [spacing mode] == mode) return;
    // A multiple and a number of points don't convert; start each from a
    // sensible amount, as the inspector does.
    double amount = mode == 0 ? 1 : (mode == 3 ? 0 : 12);
    [self iwsSetValue:[[NSClassFromString(@"TSWPLineSpacing") alloc] initWithMode:mode amount:amount] forProperty:TSWPLineSpacing];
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
    int mode = [(id <TSWPLineSpacing>)[self iwsValueForProperty:TSWPLineSpacing] mode];
    [self iwsSetValue:[[NSClassFromString(@"TSWPLineSpacing") alloc] initWithMode:mode amount:amount] forProperty:TSWPLineSpacing];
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

@end
