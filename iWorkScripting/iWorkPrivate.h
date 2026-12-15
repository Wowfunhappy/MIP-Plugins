//
//  iWorkPrivate.h
//  Declarations of the iWork methods the plugin calls, found with class-dump.
//  (Pages 5.2, Keynote 6.2, Numbers 3.2.)
//
//  They are declared on NSObject, grouped by the class that implements them,
//  because the classes themselves can't be linked against. (The few whose
//  names clash with methods of the system frameworks are in protocols, at the
//  end.)
//

#import <Cocoa/Cocoa.h>

// TSSProperty: the numbers that name style properties.
enum {
    // Characters (TSWPCharacterStyle, TSWPParagraphStyle)
    TSWPFontName = 16, TSWPFontSize, TSWPFontColor, TSWPBold, TSWPItalic,
    TSWPCapitalization, TSWPUnderline, TSWPUnderlineWidth, TSWPUnderlineColor,
    TSWPWordUnderline, TSWPStrikethru, TSWPStrikethruWidth, TSWPStrikethruColor,
    TSWPWordStrikethrough, TSWPHidden, TSWPOutline, TSWPOutlineColor,
    TSWPBaselineShift, TSWPKerning, TSWPTracking, TSWPSuperscript,
    TSWPTextBackground, TSWPLanguage, TSWPTextShadow, TSWPLigatures,
    // Paragraphs (TSWPParagraphStyle)
    TSWPFirstLineIndent = 80, TSWPLeftIndent, TSWPRightIndent,
    TSWPTabs = 84, TSWPLineSpacing, TSWPAlignment, TSWPSpaceBefore,
    TSWPSpaceAfter, TSWPKeepLinesTogether, TSWPKeepWithNext,
    TSWPPageBreakBefore, TSWPWidowControl, TSWPHyphenate, TSWPParagraphFill,
    TSWPFollowingParagraphStyle, TSWPDecimalTab, TSWPParagraphBorderType,
    TSWPParagraphStroke, TSWPParagraphRuleWidth, TSWPParagraphRuleOffset,
    TSWPOutlineLevel, TSWPOutlineStyleType, TSWPListStyleProperty,
    // Text in a shape (TSWPColumnStyle, TSWPShapeStyle)
    TSWPLayoutMargins = 145, TSWPPadding, TSWPMinimumHorizontalInset,
    TSWPColumns, TSWPVerticalAlignment, TSWPShrinkTextToFit = 152,
    // List levels (TSWPListStyle)
    TSWPListTextIndents = 176, TSWPListLabelIndents, TSWPListLabelType = 180,
    TSWPListLabelGeometries, TSWPListLabelImages, TSWPListLabelStrings,
    TSWPListLabelNumbers, TSWPListLabelTieredNumbers,
    // Drawables (TSDGraphicStyle, TSDMediaStyle, …)
    TSDGeometry = 512, TSDGeometryPosition, TSDFill = 516, TSDStroke,
    TSDOpacity, TSDReflection, TSDShadow, TSDExternalTextWrap, TSDHeadLineEnd,
    TSDTailLineEnd, TSDHyperlinkURL, TSDAspectRatioLocked, TSDPathSource,
};

// The kind of TSWPStorage attribute that holds smart fields (links among them).
enum { TSWPSmartFieldAttribute = 6 };

@interface NSObject (TSKit)
// TSPObject
- (id)context;
- (id)documentRoot;
// TSPObjectContext
- (id)documentObject;
// TSKDocumentRoot
- (id)commandController;
- (id)commandForPropagatingPresetChangeCommand:(id)command alwaysPreserveAppearance:(BOOL)preserve;
- (id)referencedStylesOfClass:(Class)styleClass;
- (id)stylesheet;
- (id)theme;
// TSKFindReplaceController
- (void)invalidateSearchResults;
// TSKCommandController
- (void)enqueueCommand:(id)command;
- (void)openGroup;
- (void)closeGroup;
- (void)enableProgressiveEnqueuingInCurrentGroup;
// NSDocument subclasses (TPMacDocument, KNMacDocument, TNMacDocument)
- (id)documentRoot;
@end

@interface NSObject (TSUtility)
// TSUColor
+ (id)colorWithNSColor:(NSColor *)color;
- (NSColor *)NSColor;
@end

@interface NSObject (TSStyles)
// TSSPropertyMap
+ (id)propertyMap;
- (void)setObject:(id)object forProperty:(int)property;
- (void)setIntValue:(int)value forProperty:(int)property;
- (void)setFloatValue:(float)value forProperty:(int)property;
- (void)setCGFloatValue:(CGFloat)value forProperty:(int)property;
- (void)setBoxedObject:(id)object forProperty:(int)property;
- (id)objectForProperty:(int)property;
- (id)boxedObjectForProperty:(int)property;
- (BOOL)containsProperty:(int)property;
- (void)addValuesFromPropertyMap:(id)map;
// TSSStyle
- (id)initWithContext:(id)context name:(NSString *)name overridePropertyMap:(id)map isVariation:(BOOL)isVariation;
- (NSString *)name;
- (id)parent;
- (BOOL)isNamed;
- (BOOL)isVariation;
- (id)boxedValueForProperty:(int)property;
- (id)propertyMap;
- (int)intValueForProperty:(int)property;
- (float)floatValueForProperty:(int)property;
// TSSStylesheet
- (NSString *)unusedStyleIdentifierWithPackageString:(NSString *)package styleDescriptor:(NSString *)descriptor contentTag:(NSString *)tag;
// TSSTheme
- (NSArray *)presetsOfKind:(NSString *)kind;
- (NSUInteger)indexOfPreset:(id)preset;
// TSSStyleUpdatePropertyMapCommand
- (id)initWithContext:(id)context style:(id)style propertyMap:(id)map;
- (void)setNotifyForStyleClients:(BOOL)notify;
// TSSThemeAddStylePresetCommand, TSSThemeReplaceStylePresetCommand
- (id)initWithTheme:(id)theme preset:(id)preset presetKind:(NSString *)kind identifier:(NSString *)identifier;
- (id)initWithTheme:(id)theme preset:(id)preset index:(NSUInteger)index context:(id)context;
// TSSThemeMovePresetCommand
- (id)initWithTheme:(id)theme preset:(id)preset index:(NSUInteger)index;
@end

@interface NSObject (TSText)
// TSWPStorage
- (NSUInteger)length;
- (NSString *)string;
- (NSString *)substringWithRange:(NSRange)range;
- (id)valueForProperty:(int)property atCharIndex:(NSUInteger)index effectiveRange:(NSRange *)range;
- (id)paragraphStyleAtCharIndex:(NSUInteger)index effectiveRange:(NSRange *)range;
- (id)characterStyleAtCharIndex:(NSUInteger)index effectiveRange:(NSRange *)range;
- (id)listStyleAtCharIndex:(NSUInteger)index effectiveRange:(NSRange *)range;
- (id)smartFieldAtCharIndex:(NSUInteger)index attributeKind:(int)kind effectiveRange:(NSRange *)range;
// TSWPHyperlinkField
- (NSURL *)url;
// TSWPLineSpacing
- (id)initWithMode:(int)mode amount:(CGFloat)amount;
// TSWPCreateHyperlinkCommand, TSWPRemoveHyperlinkCommand
+ (Class)appSpecificCreateHyperlinkCommandClass;
+ (Class)appSpecificRemoveHyperlinkCommandClass;
- (id)initWithStorage:(id)storage range:(NSRange)range URL:(NSURL *)url;
- (id)initWithStorage:(id)storage range:(NSRange)range;
- (NSUInteger)paragraphIndexAtCharIndex:(NSUInteger)index;
- (NSUInteger)paragraphLevelAtCharIndex:(NSUInteger)index;
- (NSUInteger)paragraphCount;
// TSWPSelection
- (id)initWithRange:(NSRange)range;
// TSWPParagraphStyleCommand, TSWPCharacterStyleCommand, TSWPListStyleCommand,
// TSWPSetParagraphLevelCommand, TSWPStyleRenameCommand
- (id)initWithStorage:(id)storage selection:(id)selection paragraphStyle:(id)style stripCharacterStyles:(BOOL)strip;
- (id)initWithStorage:(id)storage selection:(id)selection characterStyle:(id)style;
- (id)initWithStorage:(id)storage selection:(id)selection listStyle:(id)style;
- (id)initWithStorage:(id)storage selection:(id)selection level:(NSUInteger)level;
- (id)initWithTheme:(id)theme style:(id)style updatedName:(NSString *)name;
// TSWPReplaceTextCommand
- (id)initWithStorage:(id)storage range:(NSRange)range insertText:(NSString *)text;
// TSWPFormatTextCommand
- (id)initWithStorage:(id)storage selection:(id)selection overridePropertyMap:(id)map coalesceable:(BOOL)coalesceable;
@end

@interface NSObject (TSDrawables)
// TSDColorFill
+ (id)colorWithColor:(id)tsuColor;
- (id)color;
@end

@interface NSObject (TMAScripting)
// TMAScriptTextStorage
- (id)initWithStorage:(id)storage container:(id)container key:(NSString *)key rangeProvider:(NSRange (^)(void))rangeProvider;
- (id)storage;
- (NSRange)storageRange;
- (id)container;
- (NSString *)key;
// TMAScriptTextSubstorage
- (id)initWithTextStorage:(id)text key:(NSString *)key index:(NSUInteger)index;
- (NSUInteger)index;
// TMAScriptInfoProxy
- (id)info;
- (BOOL)isLocked;
@end

// Methods whose names system frameworks also use, with other types. Cast to
// these protocols to call them.
@protocol TSSStyle
- (id)valueForProperty:(int)property;
@end

@protocol TSWPLineSpacing
- (int)mode;
- (CGFloat)amount;
@end

// What text objects and style objects both implement (Text.m, Styles.m).
@interface NSObject (IWSFormattable)
- (id)iwsDocumentRoot;
- (NSValue *)iwsRangeValue;
- (id)iwsValueForProperty:(int)property;
- (void)iwsSetValue:(id)value forProperty:(int)property;
@end
