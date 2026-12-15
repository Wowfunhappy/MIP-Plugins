//
//  iWorkPrivate.h
//  Declarations of the iWork methods the plugin calls, found with class-dump.
//  (Pages 5.2, Keynote 6.2, Numbers 3.2.)
//
//  They are declared on NSObject, grouped by the class that implements them,
//  because the classes themselves can't be linked against.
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

@interface NSObject (TSKit)
// TSPObject
- (id)context;
- (id)documentRoot;
// TSPObjectContext
- (id)documentObject;
// TSKDocumentRoot
- (id)commandController;
- (id)stylesheet;
- (id)theme;
// TSKCommandController
- (void)enqueueCommand:(id)command;
- (void)openGroup;
- (void)closeGroup;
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
- (id)objectForProperty:(int)property;
- (BOOL)containsProperty:(int)property;
// TSSStyle
- (NSString *)name;
- (id)parent;
- (id)propertyMap;
- (id)valueForProperty:(int)property;
- (int)intValueForProperty:(int)property;
- (float)floatValueForProperty:(int)property;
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
// TSWPSelection
- (id)initWithRange:(NSRange)range;
// TSWPFormatTextCommand
- (id)initWithStorage:(id)storage selection:(id)selection overridePropertyMap:(id)map coalesceable:(BOOL)coalesceable;
@end

@interface NSObject (TMAScripting)
// TMAScriptTextStorage
- (id)storage;
- (NSRange)storageRange;
- (id)container;
- (NSString *)key;
// TMAScriptInfoProxy
- (id)info;
- (BOOL)isLocked;
@end
