//
//  Styles.m
//  Paragraph, character and list styles: the named styles of a document as
//  objects, and the style, list style and indent level of text.
//
//  A document's named styles are "presets" of its theme (TSSTheme), kept in
//  the order of the Format inspector's style menus; a few more named styles
//  that the menus don't show (those of tables, say) are in the stylesheet.
//  Text that departs from its style has an unnamed "variation" of the style
//  instead, a child holding just the differences, so the style of some text
//  is the nearest named ancestor of whatever the storage has.
//
//  A style object made by `make` isn't in the document until Cocoa inserts
//  it, which it does after setting the properties the script gave. Until
//  then the properties collect in a property map of its own.
//

#import "iWorkScripting.h"
#import "Text.h"

static NSString *IWSParagraphStylePresetKind = @"TSSParagraphStylePresetKind";
static NSString *IWSCharacterStylePresetKind = @"TSSCharacterStylePresetKind";
static NSString *IWSListStylePresetKind = @"TSSListStylePresetKind";

@interface IWSStyle : NSObject
@property (strong) id model;            // the TSSStyle; nil until the object is in a document
@property (strong) id documentRoot;
@property (strong) id pendingMap;       // TSSPropertyMap
@property (copy) NSString *pendingName;
- (BOOL)iwsCanChange;
- (void)iwsSetValue:(id)value forProperty:(int)property;
- (void)iwsRemoveValueForProperty:(int)property;
+ (FourCharCode)classCode;
+ (NSString *)presetKind;
+ (NSString *)modelClassName;
+ (NSString *)elementsKey;
+ (NSString *)styleDescriptor;
+ (id)styleWithModel:(id)style;
@end

@interface IWSParagraphStyle : IWSStyle
@end

@interface IWSCharacterStyle : IWSStyle
@end

@interface IWSListStyle : IWSStyle
@end

// One of the nine levels of a list style.
@interface IWSListLevel : NSObject
@property (strong) IWSListStyle *listStyle;
@property NSUInteger index;
@end

static const NSUInteger IWSListLevelCount = 9;

// The style and the levels a list style or list level object stands for.
@interface NSObject (IWSListLevels)
- (IWSListStyle *)iwsListStyle;
- (NSRange)iwsLevels;
@end

@interface IWSTOCEntryStyle : IWSParagraphStyle
@property (strong) id tocInfo;
@property (strong) id paragraphStyle;
@property (strong) NSScriptObjectSpecifier *tableSpecifier;
@end

static NSDocument *IWSDocumentForRoot(id root)
{
    for (NSDocument *document in [NSApp orderedDocuments]) {
        if ([document respondsToSelector:@selector(documentRoot)] && [document documentRoot] == root) return document;
    }
    return nil;
}

// The named style a style is, or is a variation of.
static id IWSNamedStyle(id style)
{
    while (style && ![style isNamed]) style = [style parent];
    return style;
}

// The named styles of a kind: the presets, in menu order, then the others
// that something in the document uses. (A deleted preset stays in the
// stylesheet, for Undo, but nothing uses it.)
static NSArray *IWSNamedStyles(id root, Class class)
{
    NSMutableArray *styles = [NSMutableArray array];
    Class modelClass = NSClassFromString([class modelClassName]);
    for (id style in [[root theme] presetsOfKind:[class presetKind]]) {
        if ([style isKindOfClass:modelClass]) [styles addObject:style];
    }
    for (id style in [root referencedStylesOfClass:modelClass]) {
        id named = style;
        while (named && ![named isNamed]) named = [named parent];
        if (named && ![styles containsObject:named]) [styles addObject:named];
    }
    return styles;
}

// A script names a style with a style object, or just with its name.
static id IWSModelStyleFromScriptValue(id value, id root, Class class)
{
    if ([value isKindOfClass:[NSScriptObjectSpecifier class]]) value = [value objectsByEvaluatingSpecifier];
    if ([value isKindOfClass:[IWSStyle class]]) {
        if (![value isKindOfClass:class] || [value isKindOfClass:[IWSTOCEntryStyle class]] || ![value model]) return IWSFail(errAECoercionFail, @"That is not a style of the right kind.");
        if ([value documentRoot] != root) return IWSFail(errAEEventFailed, @"The style belongs to another document.");
        return [value model];
    }
    if ([value isKindOfClass:[NSString class]]) {
        for (id style in IWSNamedStyles(root, class)) {
            if ([[style name] isEqualToString:value]) return style;
        }
        for (id style in IWSNamedStyles(root, class)) {
            if ([[style name] caseInsensitiveCompare:value] == NSOrderedSame) return style;
        }
        return IWSFail(errAENoSuchObject, @"The document has no style named “%@”.", value);
    }
    return IWSFail(errAECoercionFail, @"A style is given as a style or as its name.");
}

#pragma mark - Style objects

@implementation IWSStyle

+ (FourCharCode)classCode { return 0; }
+ (NSString *)presetKind { return nil; }
+ (NSString *)modelClassName { return nil; }
+ (NSString *)elementsKey { return nil; }
+ (NSString *)styleDescriptor { return nil; }

+ (id)styleWithModel:(id)style
{
    if (!style) return nil;
    Class class = Nil;
    for (Class candidate in @[[IWSParagraphStyle class], [IWSCharacterStyle class], [IWSListStyle class]]) {
        if ([style isKindOfClass:NSClassFromString([candidate modelClassName])]) class = candidate;
    }
    IWSStyle *object = [[class alloc] init];
    object.model = style;
    object.documentRoot = IWSDocumentRoot(style);
    return object;
}

- (id)init
{
    if ((self = [super init])) {
        _pendingMap = [NSClassFromString(@"TSSPropertyMap") propertyMap];
    }
    return self;
}

- (BOOL)isEqual:(id)other
{
    return [other isKindOfClass:[IWSStyle class]] && _model && [(IWSStyle *)other model] == _model;
}

- (NSUInteger)hash
{
    return [_model hash];
}

- (NSScriptObjectSpecifier *)objectSpecifier
{
    NSDocument *document = IWSDocumentForRoot(_documentRoot);
    if (!document || !_model) return nil;
    NSScriptClassDescription *description = [NSScriptClassDescription classDescriptionForClass:[document class]];
    return [[NSNameSpecifier alloc] initWithContainerClassDescription:description containerSpecifier:[document objectSpecifier] key:[[self class] elementsKey] name:[_model name]];
}

- (id)iwsDocumentRoot
{
    return _documentRoot;
}

- (id)iwsValueForProperty:(int)property
{
    id value = nil;
    if (!_model) {
        value = [_pendingMap boxedObjectForProperty:property];
    } else {
        value = [_model boxedValueForProperty:property];
    }
    return value == [NSNull null] ? nil : value;
}

// The inspector's Update button does the same: a new property map for the
// style, and whatever the document needs to do to follow.
- (void)iwsSetValue:(id)value forProperty:(int)property
{
    [self iwsChangeMap:^(id map) { [map setBoxedObject:value ?: [NSNull null] forProperty:property]; }];
}

- (void)iwsRemoveValueForProperty:(int)property
{
    [self iwsChangeMap:^(id map) { [map removeValueForProperty:property]; }];
}

- (void)iwsChangeMap:(void (^)(id map))change
{
    if (!_model) {
        change(_pendingMap);
        return;
    }
    if (![self iwsCanChange]) return;
    id map = [[_model propertyMap] copy];
    change(map);
    id command = [[NSClassFromString(@"TSWPStyleUpdatePropertyMapCommand") alloc] initWithContext:[_documentRoot context] style:_model propertyMap:map];
    [command setNotifyForStyleClients:YES];
    IWSPerformGrouped(_documentRoot, ^{
        id propagation = [_documentRoot commandForPropagatingPresetChangeCommand:command alwaysPreserveAppearance:NO];
        if (propagation) IWSEnqueue(_documentRoot, propagation);
        IWSEnqueue(_documentRoot, command);
    });
}

// The None of character styles and of list styles stand for no style, and
// stay as they are in the inspector too.
- (BOOL)iwsCanChange
{
    if (![[[_documentRoot theme] unmodifiableStyles] containsObject:_model]) return YES;
    IWSFail(errAEEventFailed, @"The style “%@” can’t be changed.", [_model name]);
    return NO;
}

- (NSString *)name
{
    return _model ? [_model name] : _pendingName;
}

- (void)setName:(NSString *)name
{
    if (![name length]) {
        IWSFail(errAECoercionFail, @"A style needs a name.");
    } else if (!_model) {
        self.pendingName = name;
    } else if (![name isEqualToString:[_model name]] && [self iwsCanChange]) {
        for (id other in IWSNamedStyles(_documentRoot, [self class])) {
            if ([[other name] isEqualToString:name]) {
                IWSFail(errAEEventFailed, @"The document already has a style named “%@”.", name);
                return;
            }
        }
        IWSEnqueue(_documentRoot, [[NSClassFromString(@"TSWPStyleRenameCommand") alloc] initWithTheme:[_documentRoot theme] style:_model updatedName:name]);
    }
}

// Text has these three from iWork itself; styles get them here.

// A character style needn't say: text in it then has the font, size or
// color of its paragraph style.

- (NSString *)scriptFontName { return [self iwsValueForProperty:TSWPFontName]; }
- (void)setScriptFontName:(NSString *)name
{
    NSFont *font = [name isKindOfClass:[NSString class]] ? [NSFont fontWithName:name size:12] : nil;
    if (!font) {
        IWSFail(errAECoercionFail, @"There is no font named “%@”.", name);
        return;
    }
    [self iwsSetValue:[font fontName] forProperty:TSWPFontName];
}

- (id)scriptFontSize { return [self iwsValueForProperty:TSWPFontSize]; }
- (void)setScriptFontSize:(id)size
{
    if (![size isKindOfClass:[NSNumber class]] || [size doubleValue] <= 0) {
        IWSFail(errAECoercionFail, @"A font size must be more than 0.");
        return;
    }
    [self iwsSetValue:@([size doubleValue]) forProperty:TSWPFontSize];
}

- (id)scriptFontColor { return IWSColorFromModel([self iwsValueForProperty:TSWPFontColor]); }
- (void)setScriptFontColor:(NSColor *)color
{
    if (![color isKindOfClass:[NSColor class]]) {
        IWSFail(errAECoercionFail, @"The color of a style must be a color.");
        return;
    }
    [self iwsSetValue:IWSModelColor(color) forProperty:TSWPFontColor];
}

@end

@implementation IWSParagraphStyle

+ (FourCharCode)classCode { return 'cPSt'; }
+ (NSString *)presetKind { return IWSParagraphStylePresetKind; }
+ (NSString *)modelClassName { return @"TSWPParagraphStyle"; }
+ (NSString *)elementsKey { return @"scriptParagraphStyles"; }
+ (NSString *)styleDescriptor { return @"paragraphstyle"; }

- (id)scriptFollowingParagraphStyle
{
    return [IWSStyle styleWithModel:IWSNamedStyle([self iwsValueForProperty:TSWPFollowingParagraphStyle])];
}

- (void)setScriptFollowingParagraphStyle:(id)value
{
    id style = nil;
    if (value && value != [NSNull null]) {
        if (!self.documentRoot) {
            IWSFail(errAEEventFailed, @"Set the following paragraph style once the style has been made.");
            return;
        }
        style = IWSModelStyleFromScriptValue(value, self.documentRoot, [IWSParagraphStyle class]);
        if (!style) return;
    }
    [self iwsSetValue:style forProperty:TSWPFollowingParagraphStyle];
}

- (id)scriptListStyle
{
    return [IWSStyle styleWithModel:IWSNamedStyle([self iwsValueForProperty:TSWPListStyleProperty])];
}

- (void)setScriptListStyle:(id)value
{
    if (!self.documentRoot) {
        IWSFail(errAEEventFailed, @"Set the list style once the style has been made.");
        return;
    }
    id style = IWSModelStyleFromScriptValue(value, self.documentRoot, [IWSListStyle class]);
    if (style) [self iwsSetValue:style forProperty:TSWPListStyleProperty];
}

@end

@implementation IWSCharacterStyle

+ (FourCharCode)classCode { return 'cCSt'; }
+ (NSString *)presetKind { return IWSCharacterStylePresetKind; }
+ (NSString *)modelClassName { return @"TSWPCharacterStyle"; }
+ (NSString *)elementsKey { return @"scriptCharacterStyles"; }

@end

@implementation IWSListStyle

+ (FourCharCode)classCode { return 'cLSt'; }
+ (NSString *)presetKind { return IWSListStylePresetKind; }
+ (NSString *)modelClassName { return @"TSWPListStyle"; }
+ (NSString *)elementsKey { return @"scriptListStyles"; }
+ (NSString *)styleDescriptor { return @"liststyle"; }

- (NSArray *)scriptListLevels
{
    NSMutableArray *levels = [NSMutableArray array];
    if (!self.model) return levels;
    for (NSUInteger index = 0; index < IWSListLevelCount; index++) {
        IWSListLevel *level = [[IWSListLevel alloc] init];
        level.listStyle = self;
        level.index = index;
        [levels addObject:level];
    }
    return levels;
}

- (IWSListStyle *)iwsListStyle { return self; }
- (NSRange)iwsLevels { return NSMakeRange(0, IWSListLevelCount); }

// The color of the labels of every level; none (missing value) gives them
// the color of the text.
- (NSColor *)scriptLabelColor
{
    return IWSColorFromModel([self iwsValueForProperty:TSWPFontColor]);
}

- (void)setScriptLabelColor:(id)color
{
    if (color == [NSNull null]) color = nil;
    if (color && ![color isKindOfClass:[NSColor class]]) {
        IWSFail(errAECoercionFail, @"The label color must be a color, or missing value for the color of the text.");
        return;
    }
    if (color) {
        [self iwsSetValue:IWSModelColor(color) forProperty:TSWPFontColor];
    } else {
        [self iwsRemoveValueForProperty:TSWPFontColor];
    }
}

@end

#pragma mark - List levels

// A list style (TSWPListStyle) says how each of nine levels is labelled and
// indented, each thing the Bullets & Lists inspector sets in an array of nine:
// the kind of label, the text of a text bullet, the image of an image bullet,
// the number format and whether numbers are tiered (1.2.1), the size and
// baseline offset of the label (TSWPListLabelGeometry), and the indents. The
// inspector changes the level of the selected paragraphs; a script names the
// level, or gives the property to the list style to set every level.

@implementation IWSListLevel

- (IWSListStyle *)iwsListStyle { return _listStyle; }
- (NSRange)iwsLevels { return NSMakeRange(_index, 1); }

- (NSScriptObjectSpecifier *)objectSpecifier
{
    NSScriptObjectSpecifier *style = [_listStyle objectSpecifier];
    if (!style) return nil;
    return [[NSIndexSpecifier alloc] initWithContainerClassDescription:[style keyClassDescription] containerSpecifier:style key:@"scriptListLevels" index:_index];
}

- (BOOL)isEqual:(id)other
{
    return [other isKindOfClass:[IWSListLevel class]] && [[(IWSListLevel *)other listStyle] isEqual:_listStyle] && [(IWSListLevel *)other index] == _index;
}

- (NSUInteger)hash
{
    return [_listStyle hash] + _index;
}

@end

// TSWPListLabelType: 0 none, 1 image, 2 text, 3 number.
static const FourCharCode IWSLabelTypes[] = {'mvrn', 'blti', 'bltt', 'bltn'};

// The number formats of the inspector's menu, in iWork's order (decimal,
// double paren, right paren): 1. (1) 1) I. (I) I) i. (i) i) A. (A) A) a. (a)
// a). The codes are iWork '09's, whose names number them in the same order,
// but for two that other terms have. The menu adds formats of other scripts
// (Chinese, Japanese and so on) for some keyboard languages.
static const FourCharCode IWSNumberFormats[] = {
    'NLnm', 'nmp1', 'nmp2', 'rmnc', 'rcp1', 'rcp2', 'rmns', 'rsp1', 'rsp2',
    'NLuc', 'cpp1', 'cpp2', 'lwrs', 'lwp1', 'lwp2'
};

static NSInteger IWSIndexOfCode(id value, const FourCharCode *codes, NSUInteger count)
{
    if (![value isKindOfClass:[NSNumber class]]) return -1;
    for (NSUInteger i = 0; i < count; i++) {
        if (codes[i] == [value unsignedIntValue]) return i;
    }
    return -1;
}

// The nine values of an array property; a style without it has iWork's
// defaults, as the layout does.
static NSArray *IWSListValues(IWSListStyle *style, int property)
{
    id values = [style iwsValueForProperty:property];
    if (![values isKindOfClass:[NSArray class]] || [values count] < IWSListLevelCount) {
        values = [NSClassFromString(@"TSWPListStyle") defaultArrayForProperty:property];
    }
    return values;
}

// The value the levels have, as the script sees it, or nil if they differ.
static id IWSListValue(id object, int property, id (^convert)(id value))
{
    NSArray *values = IWSListValues([object iwsListStyle], property);
    NSRange levels = [object iwsLevels];
    id result = nil;
    for (NSUInteger index = levels.location; index < NSMaxRange(levels) && index < [values count]; index++) {
        id value = [values objectAtIndex:index];
        if (value == [NSNull null]) value = nil;
        if (convert) value = convert(value);
        if (index == levels.location) {
            result = value;
        } else if (result != value && ![result isEqual:value]) {
            return nil;
        }
    }
    return result;
}

// One change to the style for all the levels.
static void IWSSetListValue(id object, int property, id (^change)(id old))
{
    IWSListStyle *style = [object iwsListStyle];
    NSMutableArray *values = [IWSListValues(style, property) mutableCopy];
    NSRange levels = [object iwsLevels];
    for (NSUInteger index = levels.location; index < NSMaxRange(levels); index++) {
        id old = [values objectAtIndex:index];
        [values replaceObjectAtIndex:index withObject:change(old == [NSNull null] ? nil : old) ?: [NSNull null]];
    }
    [style iwsSetValue:values forProperty:property];
}

static BOOL IWSIsNumber(id value, double minimum, double maximum, NSString *message)
{
    if ([value isKindOfClass:[NSNumber class]] && [value doubleValue] >= minimum && [value doubleValue] <= maximum) return YES;
    IWSFail(errAECoercionFail, @"%@", message);
    return NO;
}

// A copy of an image of the document in the app's temporary folder, under
// the name of the file it came from, for a script to read.
static NSURL *IWSFileForImageData(id data)
{
    static NSMutableDictionary *copies;
    if (!copies) copies = [NSMutableDictionary dictionary];
    if (![data respondsToSelector:@selector(writeToURL:error:)]) return nil;
    NSString *key = [NSString stringWithFormat:@"%p", data];
    NSURL *url = copies[key];
    if (url && [url checkResourceIsReachableAndReturnError:NULL]) return url;
    NSString *folder = [NSString stringWithFormat:@"%@iWork Scripting %d/%@", NSTemporaryDirectory(), getpid(), key];
    [[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
    url = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:[data filename] ?: @"Image"]];
    if (![data writeToURL:url error:NULL]) return nil;
    copies[key] = url;
    return url;
}

// What a list style and a list level both have: the list style objects give
// and set them for every level.
@interface IWSListLevelProperties : NSObject
@end

@implementation IWSListLevelProperties

- (id)scriptLabelType
{
    return IWSListValue(self, TSWPListLabelType, ^id(id value) {
        int type = [value intValue];
        return type >= 0 && type < 4 ? @(IWSLabelTypes[type]) : nil;
    });
}

- (void)setScriptLabelType:(id)value
{
    NSInteger type = IWSIndexOfCode(value, IWSLabelTypes, 4);
    if (type < 0) {
        IWSFail(errAECoercionFail, @"The label type must be none, text bullet, image bullet or numbered.");
        return;
    }
    IWSSetListValue(self, TSWPListLabelType, ^id(id old) { return @(type); });
}

- (NSString *)scriptTextLabel
{
    return IWSListValue(self, TSWPListLabelStrings, nil);
}

- (void)setScriptTextLabel:(id)value
{
    if (![value isKindOfClass:[NSString class]] || ![value length]) {
        IWSFail(errAECoercionFail, @"The text of a text bullet must be one or more characters.");
        return;
    }
    IWSSetListValue(self, TSWPListLabelStrings, ^id(id old) { return value; });
}

- (id)scriptNumberFormat
{
    return IWSListValue(self, TSWPListLabelNumbers, ^id(id value) {
        int format = [value intValue];
        return format >= 0 && format < (int)(sizeof(IWSNumberFormats) / sizeof(*IWSNumberFormats)) ? @(IWSNumberFormats[format]) : nil;
    });
}

- (void)setScriptNumberFormat:(id)value
{
    NSInteger format = IWSIndexOfCode(value, IWSNumberFormats, sizeof(IWSNumberFormats) / sizeof(*IWSNumberFormats));
    if (format < 0) {
        IWSFail(errAECoercionFail, @"That is not a number format of lists.");
        return;
    }
    IWSSetListValue(self, TSWPListLabelNumbers, ^id(id old) { return @(format); });
}

- (id)scriptTieredNumbers
{
    return IWSListValue(self, TSWPListLabelTieredNumbers, ^id(id value) { return @([value boolValue]); });
}

- (void)setScriptTieredNumbers:(id)value
{
    if (![value isKindOfClass:[NSNumber class]]) {
        IWSFail(errAECoercionFail, @"Tiered numbers is true or false.");
        return;
    }
    IWSSetListValue(self, TSWPListLabelTieredNumbers, ^id(id old) { return @([value boolValue]); });
}

// The Bullet indent of the inspector: from the margin to the label.
- (id)scriptLabelIndent
{
    return IWSListValue(self, TSWPListLabelIndents, ^id(id value) { return @([value doubleValue]); });
}

- (void)setScriptLabelIndent:(id)value
{
    if (!IWSIsNumber(value, 0, 999, @"The label indent must be from 0 to 999 points.")) return;
    IWSSetListValue(self, TSWPListLabelIndents, ^id(id old) { return @([value doubleValue]); });
}

// The Text indent of the inspector, from the label to the text, is kept as a
// fraction of the size of the text, so that a list style suits text of any
// size; the inspector shows it in points for the selected text.
- (id)scriptTextIndent
{
    return IWSListValue(self, TSWPListTextIndents, ^id(id value) { return @(round([value doubleValue] * 100 * 1000) / 1000); });
}

- (void)setScriptTextIndent:(id)value
{
    if (!IWSIsNumber(value, 0, 10000, @"The text indent must be a percentage of the size of the text, from 0 to 10000.")) return;
    IWSSetListValue(self, TSWPListTextIndents, ^id(id old) { return @([value doubleValue] / 100); });
}

- (id)scriptLabelSize
{
    return IWSListValue(self, TSWPListLabelGeometries, ^id(id value) { return value ? @(round([(id <TSWPListLabelGeometry>)value scale] * 100 * 1000) / 1000) : nil; });
}

- (void)setScriptLabelSize:(id)value
{
    if (!IWSIsNumber(value, 1, 1000, @"The label size must be a percentage of the size of the text, from 1 to 1000.")) return;
    IWSSetListValue(self, TSWPListLabelGeometries, ^id(id old) {
        return [[NSClassFromString(@"TSWPListLabelGeometry") alloc] initWithScale:[value doubleValue] / 100 scaleWithText:old ? [old scaleWithText] : YES baselineOffset:[old baselineOffset]];
    });
}

// The Align of the inspector.
- (id)scriptLabelBaselineShift
{
    return IWSListValue(self, TSWPListLabelGeometries, ^id(id value) { return value ? @([value baselineOffset]) : nil; });
}

- (void)setScriptLabelBaselineShift:(id)value
{
    if (!IWSIsNumber(value, -999, 999, @"The label baseline shift must be from -999 to 999 points.")) return;
    IWSSetListValue(self, TSWPListLabelGeometries, ^id(id old) {
        return [[NSClassFromString(@"TSWPListLabelGeometry") alloc] initWithScale:old ? [(id <TSWPListLabelGeometry>)old scale] : 1 scaleWithText:old ? [old scaleWithText] : YES baselineOffset:[value doubleValue]];
    });
}

- (NSURL *)scriptLabelImage
{
    return IWSListValue(self, TSWPListLabelImages, ^id(id value) { return IWSFileForImageData(value); });
}

- (void)setScriptLabelImage:(id)value
{
    IWSListStyle *style = [self iwsListStyle];
    NSURL *url = [value isKindOfClass:[NSURL class]] ? value : nil;
    if ([value isKindOfClass:[NSString class]] && [value isAbsolutePath]) url = [NSURL fileURLWithPath:value];
    if (!url) {
        IWSFail(errAECoercionFail, @"The label image is set to an image file.");
        return;
    }
    if (!style.documentRoot) {
        IWSFail(errAEEventFailed, @"Set the label image once the style has been made.");
        return;
    }
    if (![url checkResourceIsReachableAndReturnError:NULL]) {
        IWSFail(fnfErr, @"The file “%@” doesn’t exist.", [url path]);
        return;
    }
    id data = [NSImageRep imageRepClassForType:[[NSWorkspace sharedWorkspace] typeOfFile:[url path] error:NULL] ?: @""] ? [NSClassFromString(@"TSPData") dataFromURL:url context:[style.documentRoot context]] : nil;
    if (!data) {
        IWSFail(errAEEventFailed, @"The file “%@” isn’t an image that can be read.", [url lastPathComponent]);
        return;
    }
    IWSSetListValue(self, TSWPListLabelImages, ^id(id old) { return data; });
}

@end

#pragma mark - Entry styles of tables of contents

// A table of contents formats the entries of each paragraph style it lists
// with an entry style (TSWPTOCEntryStyle, a kind of paragraph style) that its
// settings (TSWPTOCSettings) keep for that style. Selecting entries and
// changing their format in the Format inspector changes it, as a variation
// of the entry style, for that table alone. Each change replaces the
// settings, so the object looks the entry style up every time.
@implementation IWSTOCEntryStyle

- (id)model
{
    return [[_tocInfo tocSettings] entryStyleForParagraphStyle:_paragraphStyle];
}

- (BOOL)isEqual:(id)other
{
    return [other isKindOfClass:[IWSTOCEntryStyle class]] && [other tocInfo] == _tocInfo && [other paragraphStyle] == _paragraphStyle;
}

- (NSUInteger)hash
{
    return [_paragraphStyle hash];
}

- (NSScriptObjectSpecifier *)objectSpecifier
{
    return [[NSNameSpecifier alloc] initWithContainerClassDescription:[_tableSpecifier keyClassDescription] containerSpecifier:_tableSpecifier key:@"scriptEntryStyles" name:[_paragraphStyle name]];
}

- (id)iwsValueForProperty:(int)property
{
    id value = [[self model] boxedValueForProperty:property];
    return value == [NSNull null] ? nil : value;
}

- (void)iwsSetValue:(id)value forProperty:(int)property
{
    id root = self.documentRoot;
    id map = [NSClassFromString(@"TSSPropertyMap") propertyMap];
    [map setBoxedObject:value ?: [NSNull null] forProperty:property];
    IWSEnqueueTOCChange(root, [[NSClassFromString(@"TSWPModifyTOCSettingsForTOCInfoCommand") alloc] initWithTOCInfo:_tocInfo coalesceable:NO paragraphStyles:[NSSet setWithObject:_paragraphStyle] stylesheet:[root stylesheet] propertyMap:map]);
}

- (BOOL)iwsCanChange
{
    return YES;
}

// Named after the paragraph style whose entries it formats.
- (NSString *)name
{
    return [_paragraphStyle name];
}

- (void)setName:(NSString *)name
{
    IWSFail(errAEEventFailed, @"An entry style has the name of its paragraph style, which can’t be changed here.");
}

- (id)scriptParagraphStyle
{
    return [IWSStyle styleWithModel:_paragraphStyle];
}

- (BOOL)scriptShowingPageNumbers
{
    return [[self iwsValueForProperty:TSWPTOCShowPageNumber] intValue] != 0;
}

- (void)setScriptShowingPageNumbers:(BOOL)flag
{
    [self iwsSetValue:@(flag ? 1 : 0) forProperty:TSWPTOCShowPageNumber];
}

@end

// Pages takes a change to the settings of a table of contents for a change
// to the document's styles, after which the window scrolls to the selection
// once it has laid the pages out again. The inspector's selection is the
// table itself; a script's change leaves the window where it was.
void IWSEnqueueTOCChange(id root, id command)
{
    NSMutableArray *controllers = [NSMutableArray array], *flags = [NSMutableArray array];
    for (NSWindowController *windowController in [IWSDocumentForRoot(root) windowControllers]) {
        if (![windowController respondsToSelector:@selector(interactiveCanvasController)]) continue;
        id controller = [windowController interactiveCanvasController];
        if (!controller) continue;
        [controllers addObject:controller];
        [flags addObject:@([controller shouldAutoscrollToSelectionAfterLayout])];
    }
    IWSEnqueue(root, command);
    for (NSUInteger index = 0; index < [controllers count]; index++) {
        [[controllers objectAtIndex:index] setShouldAutoscrollToSelectionAfterLayout:[[flags objectAtIndex:index] boolValue]];
    }
}

NSArray *IWSNamedParagraphStyles(id root)
{
    return IWSNamedStyles(root, [IWSParagraphStyle class]);
}

id IWSParagraphStyleObject(id style)
{
    return [IWSStyle styleWithModel:style];
}

id IWSParagraphStyleFromScriptValue(id value, id root)
{
    return IWSModelStyleFromScriptValue(value, root, [IWSParagraphStyle class]);
}

id IWSTOCEntryStyleObject(id tocInfo, id paragraphStyle, NSScriptObjectSpecifier *table)
{
    IWSTOCEntryStyle *object = [[IWSTOCEntryStyle alloc] init];
    object.tocInfo = tocInfo;
    object.paragraphStyle = paragraphStyle;
    object.tableSpecifier = table;
    object.documentRoot = IWSDocumentRoot(tocInfo);
    return object;
}

#pragma mark - The styles of a document

@interface IWSDocumentStyles : NSObject
@end

@implementation IWSDocumentStyles

static NSArray *IWSStyleObjects(id document, Class class)
{
    NSMutableArray *objects = [NSMutableArray array];
    for (id style in IWSNamedStyles([document documentRoot], class)) [objects addObject:[IWSStyle styleWithModel:style]];
    return objects;
}

- (NSArray *)scriptParagraphStyles { return IWSStyleObjects(self, [IWSParagraphStyle class]); }
- (NSArray *)scriptCharacterStyles { return IWSStyleObjects(self, [IWSCharacterStyle class]); }
- (NSArray *)scriptListStyles { return IWSStyleObjects(self, [IWSListStyle class]); }

// A new style starts as a copy of the first of its kind (Title, among
// paragraph styles; None, among the others), is given the properties from
// the script, and is added to the theme the way the inspector's "+" adds one.
static void IWSAddStyle(id document, IWSStyle *object)
{
    id root = [document documentRoot], theme = [root theme];
    Class class = [object class];
    NSString *name = object.pendingName;
    if (object.model) {
        IWSFail(errAEEventFailed, @"The style is already in a document.");
        return;
    }
    if (![name length]) {
        IWSFail(errAEEventFailed, @"A new style needs a name.");
        return;
    }
    NSArray *existing = IWSNamedStyles(root, class);
    for (id other in existing) {
        if ([[other name] isEqualToString:name]) {
            IWSFail(errAEEventFailed, @"The document already has a style named “%@”.", name);
            return;
        }
    }
    id base = [existing count] ? [existing objectAtIndex:0] : nil;
    if ([base isKindOfClass:NSClassFromString(@"TSWPParagraphStyle")]) {
        // Of the paragraph styles, Body is the better start.
        for (id other in existing) {
            if ([[other name] isEqualToString:@"Body"]) base = other;
        }
    }
    id map = [[base propertyMap] copy] ?: [NSClassFromString(@"TSSPropertyMap") propertyMap];
    [map addValuesFromPropertyMap:object.pendingMap];
    id style = [[NSClassFromString([class modelClassName]) alloc] initWithContext:[root context] name:name overridePropertyMap:map isVariation:NO];
    NSString *identifier = nil;
    if ([class styleDescriptor]) {
        identifier = [[theme stylesheet] unusedStyleIdentifierWithPackageString:@"text" styleDescriptor:[class styleDescriptor] contentTag:name];
    }
    IWSEnqueue(root, [[NSClassFromString(@"TSSThemeAddStylePresetCommand") alloc] initWithTheme:theme preset:style presetKind:[class presetKind] identifier:identifier]);
    object.model = style;
    object.documentRoot = root;
}

// Text in the removed style goes to the style a new one starts from.
static void IWSRemoveStyle(id document, Class class, NSUInteger index)
{
    id root = [document documentRoot], theme = [root theme];
    NSArray *styles = IWSNamedStyles(root, class);
    if (index >= [styles count]) return;
    id style = [styles objectAtIndex:index];
    NSArray *presets = [theme presetsOfKind:[class presetKind]];
    // The inspector keeps the same few: None, the style of links.
    if (![presets containsObject:style] || [presets count] < 2 || [[theme undeletableStyles] containsObject:style]) {
        IWSFail(errAEEventFailed, @"The style “%@” can’t be deleted.", [style name]);
        return;
    }
    id replacement = [presets objectAtIndex:([presets objectAtIndex:0] == style ? 1 : 0)];
    if (class == [IWSParagraphStyle class]) {
        for (id other in presets) {
            if (other != style && [[other name] isEqualToString:@"Body"]) replacement = other;
        }
    } else if ([presets objectAtIndex:0] == style) {
        IWSFail(errAEEventFailed, @"The style “%@” can’t be deleted.", [style name]);
        return;
    }
    // As the inspector does it: the replacement takes the place of the
    // deleted style, text and all, and then goes back to where it was.
    NSUInteger deleted = [theme indexOfPreset:style], kept = [theme indexOfPreset:replacement];
    id replace = [[NSClassFromString(@"TSSThemeReplaceStylePresetCommand") alloc] initWithTheme:theme preset:replacement index:deleted context:[root context]];
    id move = [[NSClassFromString(@"TSSThemeMovePresetCommand") alloc] initWithTheme:theme preset:replacement index:(deleted < kept ? kept - 1 : kept)];
    IWSPerformGrouped(root, ^{
        id propagation = [root commandForPropagatingPresetChangeCommand:replace alwaysPreserveAppearance:NO];
        if (propagation) IWSEnqueue(root, propagation);
        IWSEnqueue(root, replace);
        IWSEnqueue(root, move);
    });
}

- (void)insertObject:(IWSStyle *)style inScriptParagraphStylesAtIndex:(NSUInteger)index { IWSAddStyle(self, style); }
- (void)insertObject:(IWSStyle *)style inScriptCharacterStylesAtIndex:(NSUInteger)index { IWSAddStyle(self, style); }
- (void)insertObject:(IWSStyle *)style inScriptListStylesAtIndex:(NSUInteger)index { IWSAddStyle(self, style); }

- (void)removeObjectFromScriptParagraphStylesAtIndex:(NSUInteger)index { IWSRemoveStyle(self, [IWSParagraphStyle class], index); }
- (void)removeObjectFromScriptCharacterStylesAtIndex:(NSUInteger)index { IWSRemoveStyle(self, [IWSCharacterStyle class], index); }
- (void)removeObjectFromScriptListStylesAtIndex:(NSUInteger)index { IWSRemoveStyle(self, [IWSListStyle class], index); }

@end

#pragma mark - The styles of text

@interface IWSTextStyles : NSObject
@end

@implementation IWSTextStyles

static id IWSSelection(id text)
{
    return [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:[text storageRange]];
}

static NSUInteger IWSTextIndex(id text)
{
    NSUInteger length = [[text storage] length];
    return length ? MIN([text storageRange].location, length - 1) : 0;
}

- (id)scriptParagraphStyle
{
    return [IWSStyle styleWithModel:IWSNamedStyle([[self storage] paragraphStyleAtCharIndex:IWSTextIndex(self) effectiveRange:NULL])];
}

- (void)setScriptParagraphStyle:(id)value
{
    id storage = [self storage], root = IWSDocumentRoot(storage);
    id style = IWSModelStyleFromScriptValue(value, root, [IWSParagraphStyle class]);
    if (!style) return;
    IWSEnqueue(root, [[NSClassFromString(@"TSWPParagraphStyleCommand") alloc] initWithStorage:storage selection:IWSSelection(self) paragraphStyle:style stripCharacterStyles:NO]);
}

// Text without a character style has none at all, or a variation of none;
// the "None" at the top of the menu is a style that stands for that.
- (id)scriptCharacterStyle
{
    id storage = [self storage];
    if (![storage length]) return nil;
    return [IWSStyle styleWithModel:IWSNamedStyle([storage characterStyleAtCharIndex:IWSTextIndex(self) effectiveRange:NULL])];
}

- (void)setScriptCharacterStyle:(id)value
{
    id storage = [self storage], root = IWSDocumentRoot(storage);
    id style = nil;
    if (value && value != [NSNull null]) {
        style = IWSModelStyleFromScriptValue(value, root, [IWSCharacterStyle class]);
        if (!style) return;
    } else {
        style = [[[root theme] presetsOfKind:IWSCharacterStylePresetKind] firstObject];
    }
    IWSEnqueue(root, [[NSClassFromString(@"TSWPCharacterStyleCommand") alloc] initWithStorage:storage selection:IWSSelection(self) characterStyle:style]);
}

- (id)scriptListStyle
{
    return [IWSStyle styleWithModel:IWSNamedStyle([[self storage] listStyleAtCharIndex:IWSTextIndex(self) effectiveRange:NULL])];
}

- (void)setScriptListStyle:(id)value
{
    id storage = [self storage], root = IWSDocumentRoot(storage);
    id style = IWSModelStyleFromScriptValue(value, root, [IWSListStyle class]);
    if (!style) return;
    IWSEnqueue(root, [[NSClassFromString(@"TSWPListStyleCommand") alloc] initWithStorage:storage selection:IWSSelection(self) listStyle:style]);
}

// The Start from of the inspector: a numbered list item can start the count
// again at a number of its own. 0 is Continue from previous.
- (id)scriptListNumberStart
{
    id storage = [self storage];
    if (![storage length]) return nil;
    NSUInteger number = [storage listStartAtCharIndex:IWSTextIndex(self)];
    return number ? @(number) : nil;
}

- (void)setScriptListNumberStart:(id)value
{
    if (value == [NSNull null]) value = nil;
    if (value && (![value isKindOfClass:[NSNumber class]] || [value integerValue] < 1 || [value integerValue] > 9999 || [value doubleValue] != [value integerValue])) {
        IWSFail(errAECoercionFail, @"A list starts again at a whole number from 1 to 9999, or continues (missing value).");
        return;
    }
    id storage = [self storage];
    IWSEnqueue(IWSDocumentRoot(storage), [[NSClassFromString(@"TSWPSetParagraphFirstTopicNumberCommand") alloc] initWithStorage:storage selection:IWSSelection(self) topicNumber:[value unsignedIntegerValue]]);
}

// The model counts levels from 0; the first is 1 here, as it was in iWork '09.
- (NSInteger)scriptIndentLevel
{
    id storage = [self storage];
    if (![storage length]) return 1;
    return [storage paragraphLevelAtCharIndex:IWSTextIndex(self)] + 1;
}

- (void)setScriptIndentLevel:(NSInteger)level
{
    if (level < 1 || level > 9) {
        IWSFail(errAECoercionFail, @"The indent level must be from 1 to 9.");
        return;
    }
    id storage = [self storage];
    IWSEnqueue(IWSDocumentRoot(storage), [[NSClassFromString(@"TSWPSetParagraphLevelCommand") alloc] initWithStorage:storage selection:IWSSelection(self) level:level - 1]);
}

+ (void)load
{
    IWSAddMethods("IWSTextStyles", "TMAScriptTextStorage");
    for (NSString *class in @[@"TPMacDocument", @"KNMacDocument", @"TNMacDocument"]) {
        IWSCopyMethods("IWSDocumentStyles", [class UTF8String]);
    }
    // make new paragraph style at end of paragraph styles of document 1, or
    // tell document 1 to make new paragraph style, with properties {…}
    for (Class class in @[[IWSParagraphStyle class], [IWSCharacterStyle class], [IWSListStyle class]]) {
        IWSRegisterCreator([class classCode], ^id(NSCreateCommand *command, id container) {
            // `at end of paragraph styles of document 1` gives a style of the document.
            if ([container isKindOfClass:[IWSStyle class]]) container = IWSDocumentForRoot([container documentRoot]);
            if (![container isKindOfClass:[NSDocument class]]) return nil;
            IWSStyle *style = [[class alloc] init];
            IWSApplyProperties(command, style);
            if ([command scriptErrorNumber] == noErr) IWSAddStyle(container, style);
            return [command scriptErrorNumber] == noErr ? [style objectSpecifier] : nil;
        });
    }
    IWSCopyMethods("IWSListLevelProperties", "IWSListStyle");
    IWSCopyMethods("IWSListLevelProperties", "IWSListLevel");
    IWSCopyMethods("IWSTextFormatting", "IWSParagraphStyle");
    IWSCopyMethods("IWSTextFormatting", "IWSCharacterStyle");
}

@end
