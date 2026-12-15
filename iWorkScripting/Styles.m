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
    if ([value isKindOfClass:[IWSStyle class]]) {
        if (![value isKindOfClass:class] || ![value model]) return IWSFail(errAECoercionFail, @"That is not a style of the right kind.");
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
    if (!_model) {
        [_pendingMap setBoxedObject:value ?: [NSNull null] forProperty:property];
        return;
    }
    if (![self iwsCanChange]) return;
    id map = [[_model propertyMap] copy];
    [map setBoxedObject:value ?: [NSNull null] forProperty:property];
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

@end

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
    IWSCopyMethods("IWSTextFormatting", "IWSParagraphStyle");
    IWSCopyMethods("IWSTextFormatting", "IWSCharacterStyle");
}

@end
