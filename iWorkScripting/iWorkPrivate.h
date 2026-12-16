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
    // Tables (TSTTableStyle)
    TSTBandedRows = 769, TSTBandedCellFill, TSTTableStrokePresetList = 787,
    // Cells (TSTCellStyle)
    TSTCellTextWrap = 896, TSTCellFill = 898, TSTCellTopStroke, TSTCellBottomStroke,
    TSTCellLeftStroke, TSTCellRightStroke, TSTCellVerticalAlignment, TSTCellPadding,
    // Charts (the "generic" properties: every chart type has its own)
    TSCHChartSeriesShowSymbol = 1030, TSCHChartInfoShowLegend = 1031,
    TSCHChartAxisShowLabels = 1033, TSCHChartInfoInterBarGap = 1034,
    TSCHChartAxisNumberFormat = 1038,
    TSCHChartAxisNumberOfMinorGridlines = 1044, TSCHChartSeriesNumberFormat = 1051,
    TSCHChartSeriesStroke = 1052, TSCHChartAxisTitle = 1055,
    TSCHChartAxisUserMax = 1057, TSCHChartSeriesYAxisOrdinal = 1064,
    TSCHChartSeriesValueLabelPosition = 1073, TSCHChartSeriesSymbolType = 1076,
    TSCHChartSeriesWedgeExplosion = 1079, TSCHChartAxisNumberFormatType = 1086,
    TSCHChartAxisShowMajorGridlines = 1090, TSCHChartAxisUserMin = 1093,
    TSCHChartInfoTitle = 1104, TSCHChartSeriesFill = 1106,
    TSCHChartAxisNumberOfMajorGridlines = 1107, TSCHChartInfoBorderStroke = 1109,
    TSCHChartAxisScale = 1110, TSCHChartSeriesLineType = 1112,
    TSCHChartInfoBackgroundFill = 1122, TSCHChartInfoShowBorder = 1126,
    TSCHChartAxisShowTitle = 1132, TSCHChartInfoShowTitle = 1133,
    TSCHChartAxisShowMinorGridlines = 1138, TSCHChartSeriesNumberFormatType = 1141,
    TSCHChartSeriesShowLine = 1145, TSCHChartSeriesShowValueLabels = 1148,
    TSCHChartSeriesSymbolSize = 1153, TSCHChartInfoInterSetGap = 1167,
    TSCHChartSeriesSeriesType = 1168,
};

// The kind of TSWPStorage attribute that holds smart fields (links among them).
enum { TSWPSmartFieldAttribute = 6 };

// The kinds that hold tracked changes: text added, and text removed.
enum { TSWPInsertionAttribute = 15, TSWPDeletionAttribute = 16 };

// Tables address cells with these.
typedef struct {
    unsigned short row;
    unsigned char column;
    unsigned char reserved;
} IWSCellID;

typedef struct {
    IWSCellID origin;
    struct {
        unsigned short columns;
        unsigned short rows;
    } size;
} IWSCellRange;

// Formulas name cells of other tables with these (TSCERangeRef and
// TSCECellRef). A reference to all the body cells of a column has 0xffff for
// both of its rows; one to those of a row has 0xff for its columns.
typedef struct {
    IWSCellID topLeft;
    IWSCellID bottomRight;
    CFUUIDRef tableID;
} IWSRangeReference;

typedef struct {
    IWSCellID coordinate;
    CFUUIDRef tableID;
} IWSCellReference;

// TSUFormatType, and the format of a cell (TSUFormatStruct).
enum {
    IWSFormatTypeAutomatic = 255, IWSFormatTypeNumber, IWSFormatTypeCurrency, IWSFormatTypePercent,
    IWSFormatTypeScientific, IWSFormatTypeText, IWSFormatTypeDateTime, IWSFormatTypeFraction,
    IWSFormatTypeCheckbox, IWSFormatTypeStepper, IWSFormatTypeSlider, IWSFormatTypePopUpMenu,
    IWSFormatTypeRating, IWSFormatTypeDuration, IWSFormatTypeBase, IWSFormatTypeCustomNumber,
    IWSFormatTypeCustomText, IWSFormatTypeCustomDateTime,
};

typedef struct {
    int type;
    union {
        struct {
            unsigned int currencyCodeIndex:16;
            unsigned int decimalPlaces:8;
            unsigned int negativeStyle:3;
            unsigned int showThousandsSeparator:1;
            unsigned int useAccountingStyle:1;
        } number;
        struct {
            unsigned int accuracy:8;
        } fraction;
        struct {
            unsigned int suppressDateFormat:1;
            unsigned int suppressTimeFormat:1;
            __unsafe_unretained NSString *dateTimeFormat;
        } date;
        struct {
            unsigned int useAutomaticUnits:1;
            int smallestUnit;
            int largestUnit;
            int style;
        } duration;
        struct {
            unsigned int formatID;
            void *data;
        } custom;
        struct {
            double minimum;
            double maximum;
            double increment;
            int displayFormatType;
            unsigned int orientation:2;
            unsigned int position:2;
        } control;
        struct {
            int initialValue;
            unsigned int formatID;
            __unsafe_unretained id data;
        } multipleChoiceList;
    };
} IWSCellFormat;

// TSTCell keeps everything in one struct, mPrivate, that iWork reads with
// inline functions. This is the beginning of that struct.
enum {
    IWSCellValueEmpty = 0, IWSCellValueNumber = 2, IWSCellValueString = 3,
    IWSCellValueDate = 5, IWSCellValueBoolean, IWSCellValueDuration,
    IWSCellValueFormulaError, IWSCellValueRichText,
};

typedef struct {
    unsigned int unused:8;
    unsigned int valueType:8;
    unsigned int flags:16;
    union {
        double number;
        struct {
            unsigned int ID;
            __unsafe_unretained NSString *string;
        } string;
        __unsafe_unretained NSDate *date;
    } value;
    unsigned int cellStyleID;
    __unsafe_unretained id cellStyle;
    unsigned int textStyleID;
    __unsafe_unretained id textStyle;
    unsigned int conditionalStyleSetID;
    __unsafe_unretained id conditionalStyleSet;
    unsigned char conditionalAppliedRule;
    unsigned int formulaID;
    void *formula;
    unsigned int formulaErrorID;
    __unsafe_unretained id formulaError;
    unsigned int richTextPayloadID;
    __unsafe_unretained id richTextPayload;
    unsigned int commentStorageID;
    __unsafe_unretained id commentStorage;
    unsigned int importWarningSetID;
    __unsafe_unretained id importWarningSet;
    unsigned int explicitFormatFlags:16;
    unsigned int currentFormatID;
    IWSCellFormat currentFormat;
} IWSCellFields;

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
- (id)accessController;
// TSKAccessController
- (void)performWrite:(void (^)(void))block;
// TSKFindReplaceController
- (void)invalidateSearchResults;
- (id)annotationAuthorStorage;
// TSKAnnotationAuthorStorage, TSKAnnotationAuthor, TSKAddAnnotationAuthorCommand
- (id)authorWithName:(NSString *)name;
- (id)nextAuthorColor;
+ (NSString *)defaultAuthorName;
- (id)initWithContext:(id)context name:(NSString *)name color:(id)color;
- (id)initWithDocumentRoot:(id)documentRoot annotationAuthor:(id)author;
// TSKCommandController
- (void)enqueueCommand:(id)command;
- (void)openGroup;
- (void)enableProgressiveEnqueuingInCurrentGroup;
- (void)closeGroup;
// TSKCommand
- (BOOL)process;
- (void)commit;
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
- (NSSet *)undeletableStyles;
- (NSSet *)unmodifiableStyles;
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
- (id)sectionAtCharIndex:(NSUInteger)index effectiveRange:(NSRange *)range;
- (BOOL)highlightsAllowed;
- (id)firstHighlightForSelectionRange:(NSRange)range outRange:(NSRange *)outRange;
- (NSRange)rangeForHighlight:(id)highlight;
- (id)changeAtCharIndex:(NSUInteger)index outRange:(NSRange *)range;
- (id)changeAtCharIndex:(NSUInteger)index attributeKind:(int)kind effectiveRange:(NSRange *)range;
- (NSRange)rangeForChange:(id)change;
- (NSUInteger)attachmentCount;
- (id)attachmentAtAttachmentIndex:(NSUInteger)index outCharIndex:(NSUInteger *)charIndex;
- (NSUInteger)footnoteCount;
- (id)footnoteAtFootnoteIndex:(NSUInteger)index outCharIndex:(NSUInteger *)charIndex;
// TSWPHighlight
- (id)author;
- (id)storage;
// TSWPChange
- (BOOL)isDeletion;
- (id)parentStorage;
// TSWPFootnoteReferenceAttachment
- (id)containedStorage;
// TSWPAttachment, TSWPDrawableAttachment
- (NSUInteger)findCharIndex;
- (id)drawable;
// TSWPApplyHighlightTextCommand, TSDCommentStorageApplyCommand,
// TSWPApplyChangesInRangeCommand
- (id)initWithStorage:(id)storage addTextCommentSelection:(id)selection showComment:(BOOL)show author:(id)author;
- (id)initWithStorage:(id)storage removeHighlightSelection:(id)selection;
- (id)initWithContext:(id)context commentStorage:(id)commentStorage commentString:(NSString *)string;
- (id)initWithStorage:(id)storage range:(NSRange)range selectionRange:(NSRange)selectionRange accept:(BOOL)accept forceAll:(BOOL)forceAll;
// TSWPSelection
- (id)initWithRange:(NSRange)range;
// TSWPPageNumberAttachment, TSWPPageCountAttachment, TSWPInsertAttachmentCommand
- (id)initWithContext:(id)context;
- (id)initWithStorage:(id)storage selection:(id)selection attachment:(id)attachment dolcContext:(id)dolcContext;
// TSWPParagraphStyleCommand, TSWPCharacterStyleCommand, TSWPListStyleCommand,
// TSWPSetParagraphLevelCommand, TSWPStyleRenameCommand
- (id)initWithStorage:(id)storage selection:(id)selection paragraphStyle:(id)style stripCharacterStyles:(BOOL)strip;
- (id)initWithStorage:(id)storage selection:(id)selection characterStyle:(id)style;
- (id)initWithStorage:(id)storage selection:(id)selection listStyle:(id)style;
- (id)initWithStorage:(id)storage selection:(id)selection level:(NSUInteger)level;
- (id)initWithTheme:(id)theme style:(id)style updatedName:(NSString *)name;
// TSWPReplaceTextCommand
- (id)initWithStorage:(id)storage selection:(id)selection insertText:(NSString *)text updateSelection:(BOOL)updateSelection;
// TSWPFormatTextCommand
- (id)initWithStorage:(id)storage selection:(id)selection overridePropertyMap:(id)map coalesceable:(BOOL)coalesceable;
// TSWPPadding
+ (id)paddingWithTopInset:(CGFloat)top leftInset:(CGFloat)left bottomInset:(CGFloat)bottom rightInset:(CGFloat)right;
- (CGFloat)topInset;
// TSWPColumns
- (NSUInteger)columnCount;
- (void)setColumnCount:(NSUInteger)count;
- (double)gapForColumnIndex:(NSUInteger)index bodyWidth:(double)width;
- (void)setGap:(double)gap forColumnIndex:(NSUInteger)index bodyWidth:(double)width;
// TSWPTabs, TSWPTab
+ (id)tabs;
- (void)insertTab:(id)tab;
- (id)initWithPosition:(double)position alignment:(int)alignment leader:(NSString *)leader;
@end

@interface NSObject (TSDrawables)
// TSDDrawableInfo
- (BOOL)isInlineWithText;
- (BOOL)isAnchoredToText;
- (id)owningAttachment;
- (id)geometry;
- (void)setGeometry:(id)geometry;
- (id)parentInfo;
- (BOOL)aspectRatioLocked;
- (id)copyWithContext:(id)context;
- (id)commandToFlipWithOrientation:(int)orientation;
- (id)owningAttachmentNoRecurse;
// TSDStyledInfo (TSDShapeInfo, TSDMediaInfo)
- (id)commandForSettingBoxedValue:(id)value forProperty:(int)property;
// TSDShapeInfo
- (id)pathSource;
- (id)headLineEnd;
- (id)tailLineEnd;
// TSDImageInfo
- (id)imageData;
- (CGSize)naturalSize;
- (BOOL)isMasked;
- (id)geometryWithMask;
// TSDGroupInfo, KNAbstractSlide and the other containers of drawables
- (NSArray *)childInfos;
- (id)ungroupedGeometryForChildInfo:(id)info;
// TSDInfoGeometry
- (CGSize)size;
- (CGPoint)position;
- (id)initWithPosition:(CGPoint)position size:(CGSize)size angle:(CGFloat)angle;
- (BOOL)horizontalFlip;
- (CGFloat)angle;
- (BOOL)widthValid;
- (BOOL)heightValid;
- (void)setSize:(CGSize)size;
- (void)setAngle:(CGFloat)angle;
- (void)setTransformedBoundsOrigin:(CGPoint)origin;
// TSDLayout and subclasses
- (id)inspectorGeometry;
- (BOOL)supportsInspectorPositioning;
- (BOOL)supportsRotation;
- (CGAffineTransform)transformInRoot;
- (CGAffineTransform)pureTransformInRoot;
- (CGPoint)headPoint;
- (CGPoint)tailPoint;
- (NSArray *)children;
// TSDLayoutGeometry
- (id)initWithInfoGeometry:(id)geometry;
- (id)geometryByTransformingBy:(CGAffineTransform)transform;
- (CGRect)frame;
- (id)infoGeometry;
// TSDInfoGeometryCommand
- (id)initWithInfo:(id)info newGeometry:(id)geometry context:(id)context;
- (void)setSize:(CGSize)size;
// TPPaginatedPageInfo
- (CGRect)pageFrame;
- (NSUInteger)pageIndex;
// TSDColorFill
+ (id)colorWithColor:(id)color;
- (id)color;
// TSDGradient, TSDAngleGradient
- (id)initWithStartColor:(id)start endColor:(id)end type:(NSUInteger)type angle:(CGFloat)angle;
- (id)initWithGradientStops:(NSArray *)stops type:(NSUInteger)type opacity:(CGFloat)opacity angle:(CGFloat)angle;
- (NSArray *)gradientStops;
- (NSUInteger)gradientType;
- (id)firstColor;
- (id)lastColor;
- (void)setFirstColor:(id)color;
- (void)setLastColor:(id)color;
- (CGFloat)gradientAngleInDegrees;
- (void)setGradientAngle:(CGFloat)radians;
// TSDStroke, TSDMutableStroke, TSDSmartStroke
+ (id)strokeWithColor:(id)color width:(CGFloat)width;
+ (Class)classForName:(NSString *)name;
+ (id)strokeWithName:(NSString *)name color:(id)color width:(CGFloat)width;
- (CGFloat)width;
- (void)setWidth:(CGFloat)width;
- (void)setColor:(id)color;
- (id)pattern;
- (void)setPattern:(id)pattern;
- (NSString *)strokeName;
- (BOOL)isNullStroke;
- (BOOL)isFrame;
// TSDStrokePattern
+ (id)solidPattern;
+ (id)emptyPattern;
+ (id)shortDashPattern;
+ (id)mediumDashPattern;
+ (id)longDashPattern;
+ (id)roundDashPattern;
- (BOOL)isRoundDash;
// TSDShadow, TSDMutableShadow
+ (id)defaultDisabledShadow;
- (BOOL)isEnabled;
- (CGFloat)angle;
- (CGFloat)offset;
- (CGFloat)radius;
- (id)TSUColor;
- (void)setEnabled:(BOOL)enabled;
- (void)setAngle:(CGFloat)angle;
- (void)setOffset:(CGFloat)offset;
- (void)setRadius:(CGFloat)radius;
- (void)setTSUColor:(id)color;
// TSDLineEnd
+ (id)lineEndWithIdentifier:(NSString *)identifier;
- (NSString *)identifier;
// TSDPathSource and subclasses
+ (id)pathSourceForShapeType:(int)type naturalSize:(CGSize)size;
- (void)setNaturalSize:(CGSize)size;
- (BOOL)hasHorizontalFlip;
- (BOOL)hasVerticalFlip;
- (void)setHasHorizontalFlip:(BOOL)flip;
- (void)setHasVerticalFlip:(BOOL)flip;
- (BOOL)isRectangular;
- (BOOL)isOval;
- (CGFloat)scalar;
- (void)setScalar:(CGFloat)scalar;
- (CGFloat)maxScalar;
- (CGPoint)point;
- (void)setPoint:(CGPoint)point;
- (CGFloat)cornerRadius;
- (void)setCornerRadius:(CGFloat)radius;
- (CGFloat)maxCornerRadius;
- (id)bezierPathWithoutFlips;
// TSDBezierPath
- (NSInteger)elementCount;
- (NSBezierPathElement)elementAtIndex:(NSInteger)index associatedPoints:(NSPointArray)points;
// TSDDrawablePathSourceCommand
- (id)initWithInfo:(id)info newPathSource:(id)pathSource;
// TSDShapeSetLineEndCommand
- (id)initWithShape:(id)shape lineEnd:(id)lineEnd isHeadLineEnd:(BOOL)head;
// TSDInfoGeometryCommand
- (id)initWithInfo:(id)info newGeometry:(id)geometry context:(id)context;
// TSDDrawableAspectRatioLockedCommand
- (id)initWithDrawableInfo:(id)info aspectRatioLocked:(BOOL)locked;
// TSDContainerReorderChildrenCommand
- (id)initWithContainer:(id)container movingChildren:(NSArray *)children toIndexes:(NSIndexSet *)indexes coalesceable:(BOOL)coalesceable objectContext:(id)context;
// TSDGroupDrawablesCommand, TSDUngroupGroupCommand
- (id)initWithDrawables:(NSArray *)drawables subcommandProvider:(id)provider objectContext:(id)context;
- (id)initWithGroup:(id)group subcommandProvider:(id)provider objectContext:(id)context;
- (id)group;
// TSDCanvas, TSDLayoutController
- (id)initForTemporaryLayout;
- (void)setInfosToDisplay:(NSArray *)infos;
- (id)layoutController;
- (void)teardown;
// TSDInteractiveCanvasController
- (id)canvasEditor;
- (void)layoutIfNeeded;
- (id)layoutForInfo:(id)info;
// TSDCanvasEditor
- (id)canvasSelectionWithInfos:(NSSet *)infos;
- (BOOL)canGroupDrawable:(id)info;
- (void)setSelection:(id)selection;
- (id)arrangeInspectorDelegate;
- (void)insertDrawables:(NSArray *)drawables withInsertionContext:(id)context;
- (void)prepareGeometryForInsertingDrawables:(NSArray *)drawables withInsertionContext:(id)context;
// TSDDrawableZOrderArranger
- (id)commandToSetZOrderOfInfos:(NSArray *)infos toIndexes:(NSIndexSet *)indexes coalesceable:(BOOL)coalesceable;
// TSDCanvasSelection
+ (id)emptySelection;
- (NSSet *)infos;
// TSDImageFill
- (id)initWithImageData:(id)data technique:(int)technique tintColor:(id)color size:(CGSize)size originalImageData:(id)original;
- (id)tintColor;
// TSDDrawableInfo's link, TSDDrawableHyperlinkCommand
- (BOOL)supportsHyperlinks;
- (NSURL *)hyperlinkURL;
- (id)initWithInfo:(id)info newHyperlinkURL:(NSURL *)url;
// TSDInfoImporter, TSDMovieInfo
- (id)initWithContext:(id)context URL:(NSURL *)url theme:(id)theme;
- (void)importInfoWithCompletionHandler:(void (^)(void))handler;
- (void)cancel;
- (NSError *)error;
- (BOOL)isAudioOnly;
// TSDImageReplaceCommand
- (id)initWithImageInfo:(id)info imageData:(id)data originalImageData:(id)original instantAlphaPath:(id)path naturalSizeForIAPath:(CGSize)size;
// TSWPCommentInfo, TSDCommentStorage
+ (id)commentInfoWithContext:(id)context size:(CGSize)size storage:(id)storage;
- (id)commentStorage;
- (NSDate *)creationDate;
// TSDInsertionContext
+ (id)nonInteractiveFloatingInsertionContext;
// TSADrawableFactory
- (id)shapeInfoWithType:(int)type preset:(id)preset targetInteractiveCanvasController:(id)controller;
- (id)chartInfoWithType:(id)type stylePresetIndex:(NSUInteger)index drawable:(id)drawable selection:(id)selection;
- (id)tableInfoWithPrototypeIndex:(NSInteger)index stylePreset:(id)preset;
// TSPData
+ (id)dataFromURL:(NSURL *)url context:(id)context;
- (NSString *)filename;
- (BOOL)writeToURL:(NSURL *)url error:(NSError **)error;
@end

@interface NSObject (TSCharts)
// TSCHChartDrawableInfo
- (id)chart;
- (CGRect)visibleBoundsForPositioning;
// TSCHChartInfo
- (id)model;
- (id)chartType;
- (id)legend;
- (id)mediator;
// TSCHChartInfo, TSCHLegendModel, TSCHChartAxis, TSCHChartSeries (the "style owners")
- (int)intValueForProperty:(int)property defaultValue:(int)defaultValue;
- (float)floatValueForProperty:(int)property defaultValue:(float)defaultValue;
- (id)commandSetSeriesName:(NSString *)name forSeriesIndex:(NSUInteger)index;
- (id)infoGeometryForDesiredLayoutGeometry:(id)geometry;
- (id)preset;
- (NSString *)masterFontNameForInspectors;
- (id)commandToChangeAllChartFontsToFamilyName:(NSString *)name;
- (CGRect)resizedLegendFrame:(CGRect)frame oldChartSize:(CGSize)oldSize newChartSize:(CGSize)newSize;
// TSCHChartLayout, TSCHChartDrawableLayout
+ (CGSize)legendSizeForChartInfo:(id)chart initialWidth:(CGFloat)width;
- (CGRect)chartBodyFrame;
- (id)chartLayout;
// TSCHChartType
+ (id)columnChart;
- (BOOL)isPie;
- (BOOL)isScatter;
- (BOOL)isBubble;
- (BOOL)isMultiData;
- (BOOL)supportsMultipleSeriesTypes;
- (BOOL)supportsSharedAndSeparateX;
- (BOOL)requiresYAxisOrdinal;
- (NSArray *)valueAxisIDs;
- (NSArray *)supportedAxisScales;
- (NSArray *)supportedSeriesTypes;
// TSCHChartSeriesTypeValueTransformer
+ (id)sharedTransformer;
// TSCHChartModel
- (id)grid;
- (int)scatterFormat;
- (NSUInteger)multiDataSetIndex;
- (NSUInteger)numberOfMultiDataSets;
- (NSArray *)valueAxisList;
- (NSArray *)categoryAxisList;
- (NSUInteger)numberOfSeries;
- (id)seriesAtIndex:(NSUInteger)index;
// TSCHChartAxis
- (id)axisID;
- (BOOL)isCategory;
// TSCHChartAxisID
- (NSUInteger)ordinal;
// TSCHChartSeries
- (id)seriesType;
- (id)axisIDForAxisType:(int)type;
- (NSUInteger)numberOfValues;
- (id)valueForAxisID:(id)axisID index:(NSUInteger)index;
// TSCHNumberFormat, TSCHMutableNumberFormat
+ (id)defaultDecimalNumberFormat;
- (unsigned int)decimalPlaces;
- (NSString *)prefixString;
- (NSString *)suffixString;
- (BOOL)showThousandsSeparator;
- (void)setDecimalPlaces:(unsigned int)places;
- (void)setPrefixString:(NSString *)prefix;
- (void)setSuffixString:(NSString *)suffix;
- (void)setShowThousandsSeparator:(BOOL)flag;
// TSCHLegendModel
- (CGPoint)legendOffset;
- (CGSize)legendSize;
// TSCHChartGrid
- (int)direction;
- (NSUInteger)numberOfRows;
- (NSUInteger)numberOfColumns;
- (NSString *)nameForRow:(NSUInteger)row;
- (NSString *)nameForColumn:(NSUInteger)column;
- (id)valueForRow:(NSUInteger)row column:(NSUInteger)column;
- (NSString *)getNewRowName;
- (NSString *)getNewColumnName;
// TSCHChartMediator (TNChartMediator in Numbers)
- (id)commandToSetChartGridDirection:(int)direction documentRoot:(id)root;
- (BOOL)isPhantom;
- (id)formulaStorage;
- (id)calculationEngine;
- (CFUUIDRef)entityID;
- (NSUInteger)formulaIndexForSeriesDimension:(id)dimension;
- (NSUInteger)p_labelIndexForSeriesNameSeriesIndex:(NSUInteger)index;
- (id)formulaStorageFromTable:(id)tableInfo selection:(id)selection direction:(int)direction;
- (id)commandSetCategoryName:(NSString *)name forCategoryIndex:(NSUInteger)index;
// TNChartFormulaStorage, TNMutableChartFormulaStorage
- (NSArray *)formulaListForType:(int)type;
- (void)setFormulaList:(NSArray *)formulas forKey:(int)type;
// TNChartFormulaWrapper, TNChartFormulaArgumentCollection, TNChartFormulaArgument
+ (id)chartFormulaForRangeReference:(IWSRangeReference)reference;
+ (id)chartFormulaForCellReference:(IWSCellReference)reference;
+ (id)chartFormulaForCellRegion:(id)region inTable:(id)tableModel;
+ (id)chartFormulaForString:(NSString *)string;
- (id)argumentCollectionWithCalcEngine:(id)engine inTable:(CFUUIDRef)owner;
- (BOOL)isCellReference;
- (BOOL)isRangeReference;
- (IWSCellReference)cellReference;
- (IWSRangeReference)rangeReference;
// TNCommandChartMediatorSetEditingState
- (id)initWithChartInfo:(id)info formulas:(id)storage;
// TSCHSeriesDimension
+ (id)seriesDimensionWithSeriesIndex:(NSUInteger)index axisType:(int)type;
// TSCHCommandSetChartType, TSCHCommandSetGridDirection
- (id)initWithChartInfo:(id)info chartType:(id)type interactiveCanvasController:(id)controller;
- (id)initWithChartInfo:(id)info gridDirection:(int)direction;
// TSCHCommandReplaceGridValues, TSCHCommandDeleteRows, TSCHCommandDeleteColumns
- (id)initWithChartInfo:(id)info row:(NSUInteger)row column:(NSUInteger)column dataRows:(NSArray *)rows rowNames:(NSArray *)rowNames columnNames:(NSArray *)columnNames;
- (id)initWithChartInfo:(id)info rowRange:(NSRange)range;
- (id)initWithChartInfo:(id)info columnRange:(NSRange)range;
// TSCHCommandSetScatterFormat, TSCHCommandSetMultiDataSetIndex, TSCHCommandChartApplyPreset
- (id)initWithChartInfo:(id)info scatterFormat:(int)format;
- (id)initWithChartInfo:(id)info multiDataSetIndex:(NSUInteger)index;
- (id)initWithChartInfo:(id)info preset:(id)preset;
// TSCHCommandSetLegendFrame, TSCHCommandSetPieWedgeExplosion
- (id)initWithChartInfo:(id)info legendOffset:(CGPoint)offset legendSize:(CGSize)size;
- (id)initWithChartInfo:(id)info seriesIndexedPieWedgeExplosions:(NSDictionary *)explosions interactiveCanvasController:(id)controller;
// TSCHCommandMutateProperties
+ (id)commandToSetBoxedValue:(id)value forProperty:(int)property onStyleOwner:(id)owner;
@end

@interface NSObject (TSApplication)
// TSADocumentRoot
- (id)drawableFactory;
// TSSTheme
- (id)presetOfKind:(NSString *)kind index:(NSUInteger)index;
// KNAbstractSlide
- (id)slideNode;
// KNCommandSlideMoveDrawableZOrder
- (id)initWithSlideNode:(id)slideNode infos:(NSArray *)infos indexes:(NSIndexSet *)indexes coalesceable:(BOOL)coalesceable;
// TNCommandSheetMoveDrawableZOrder
- (id)initWithSheet:(id)sheet drawableInfos:(NSArray *)infos indexes:(NSIndexSet *)indexes coalesceable:(BOOL)coalesceable;
@end

@interface NSObject (TSTables)
// TSTTableInfo
- (id)tableModel;
- (id)masterLayout;
- (void)updateCell:(id)cell atCellID:(IWSCellID)cellID fromAttributedString:(NSAttributedString *)string andTextTableBlock:(id)block pasteSource:(int)source pasteAsPlainTextRules:(BOOL)plain;
// TSTTableModel
- (id)tableStyle;
- (id)dataStore;
- (int)hidingStateForRow:(unsigned short)row;
- (int)hidingStateForColumn:(unsigned char)column;
- (BOOL)tableNameEnabled;
- (BOOL)hasAlternatingRows;
- (id)calcEngine;
- (CFUUIDRef)tableID;
- (unsigned short)numberOfHeaderRows;
- (unsigned short)numberOfHeaderColumns;
- (unsigned short)numberOfFooterRows;
- (IWSCellRange)minPopulatedCellRange;
- (NSString *)tableName;
- (id)tableNameStyle;
- (id)tableNameShapeStyle;
- (BOOL)hasActiveFilters;
- (BOOL)headerRowsFrozen;
- (BOOL)headerColumnsFrozen;
// TSTConfiguration
+ (id)sharedTableConfiguration;
- (BOOL)disableImplicitNaming;
- (void)setDisableImplicitNaming:(BOOL)flag;
- (BOOL)allowHorizontalAutoresize;
// TPDocumentRoot, KNDocumentRoot, TNDocumentRoot (TSTResolverContainerNameProvider): the names of tables
- (NSString *)resolverContainerNameForResolver:(id)tableInfo;
- (id)resolverContainerForName:(NSString *)name caseSensitive:(BOOL)caseSensitive;
- (BOOL)resolverNameIsUsed:(NSString *)name;
// TSKCommandGroup
- (void)addCommand:(id)command;
// TSTTableInfo, TSTTableModel, TSTTableSortRule: sorting
- (IWSCellRange)bodyRowRange;
- (id)mappingForSortWithRules:(NSArray *)rules inRowRange:(NSRange)rows;
+ (id)ruleWithColumnIndex:(unsigned char)column direction:(int)direction;
// TSTTableInfo, TSTCommandPaste: pasting the cells of a copy of a part of a table
- (id)editingState;
- (id)initWithContext:(id)context fromSourceInfo:(id)tableInfo cellRegion:(id)region carrySelection:(BOOL)carry waitForCalcEngine:(BOOL)wait;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection fromSource:(id)source sourceDescription:(id)description styleMapper:(id)mapper pasteType:(int)type pasteSource:(int)pasteSource originalRangeForMove:(IWSCellRange)range;
// TSTCommandSort, TSTCommandFillCells
- (id)initWithTableInfo:(id)tableInfo mapping:(id)mapping;
- (id)initWithTableInfo:(id)tableInfo sourceSelection:(id)source targetSelection:(id)target fillDirection:(int)direction context:(id)context styleMapper:(id)mapper;
// TSTCellRegion
+ (id)regionFromRange:(IWSCellRange)range;
+ (id)region:(id)region addingRange:(IWSCellRange)range;
// TSCECalculationEngine
- (void)blockUntilRecalcIsCompleteWithTimeout:(NSTimeInterval)timeout;
- (id)resolverForTableID:(CFUUIDRef)tableID;
// TSTTableFilterSet, TSTTableFilterRule
- (id)filterSet;
- (NSUInteger)ruleCount;
- (NSUInteger)filterCount;
- (NSUInteger)numberOfRulesInFilter:(NSUInteger)filter;
- (id)ruleAtAbsoluteIndex:(NSUInteger)index;
- (int)filterSetType;
- (NSUInteger)firstFilterIndexForColumn:(unsigned char)column inTable:(id)tableModel;
- (NSUInteger)newFilterIndex;
+ (id)ruleWhereValuesInTable:(id)tableModel inColumn:(unsigned char)column matchCell:(id)cell;
- (NSString *)localizedTextRepresentation;
- (unsigned char)columnIndexForFilterRuleInTableModel:(id)tableModel;
// TSTMergeRegionMap, TSTMergeRegionMapIterator
- (IWSCellRange)mergedRangeForCellID:(IWSCellID)cellID;
- (id)iterator;
- (BOOL)hasNextMergeRegion;
- (IWSCellRange)nextMergeRegion;
// TSTLayout, TSTLayoutSpaceBundle, TSTLayoutSpace
- (id)spaceBundle;
- (id)space;
- (CGAffineTransform)transformToCanvas;
// TSTMasterLayout
- (void)validate;
- (void)calculateRawTableSize:(CGSize *)size andStrokeDelta:(CGSize *)strokeDelta;
- (double)tableNameHeight;
- (void)strokesForCellID:(IWSCellID)cellID top:(id *)top left:(id *)left bottom:(id *)bottom right:(id *)right;
// TSTTableStyle
- (unsigned int)maskForStrokePreset:(NSUInteger)preset;
// TSTTableSelection
- (int)selectionType;
- (id)initWithTableModel:(id)model andCellRange:(IWSCellRange)range;
- (id)initWithTableModel:(id)model cellRegion:(id)region;
- (BOOL)areCellsInTheSameRegionInTable:(id)tableModel;
// TSTFormula
+ (id)formulaForCell:(id)cell atCellID:(IWSCellID)cellID inTable:(id)tableInfo;
- (NSString *)formulaDetokenizedText;
// TSTRichTextPayload
- (id)storage;
// TSTCellErrorWarningViewController
- (BOOL)reloadDataFromCell:(IWSCellID)cellID ofTableInfo:(id)tableInfo;
- (NSString *)formulaError;
// TSTPopUpMenuModel
- (NSArray *)choices;
- (NSString *)displayStringAtIndex:(NSUInteger)index;
- (int)valueTypeOfItemAtIndex:(NSUInteger)index;
- (double)numberAtIndex:(NSUInteger)index;
- (BOOL)booleanAtIndex:(NSUInteger)index;
- (NSDate *)dateAtIndex:(NSUInteger)index;
- (id)initWithItems:(NSArray *)items context:(id)context;
// The commands
- (id)initWithTableInfo:(id)tableInfo newCell:(id)cell cellID:(IWSCellID)cellID;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection desiredAutomaticState:(BOOL)automatic;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection desiredFormatType:(int)type desiredFormatIsGenericNumber:(BOOL)generic forceExplicit:(BOOL)explicit;
- (BOOL)moreThanMaxUniqueChoices;
- (id)initWithTableInfo:(id)tableInfo rowOrColumn:(int)direction atIndex:(unsigned short)index count:(unsigned short)count toSize:(double)size;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection properties:(id)map context:(id)context;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection presetIndex:(NSUInteger)preset context:(id)context stroke:(id)stroke;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection cellFormat:(IWSCellFormat)format;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection numberOfDecimalPlaces:(unsigned char)places intendedFormatType:(int)type;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection showThousandsSeparator:(BOOL)flag intendedFormatType:(int)type;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection negativeNumberStyle:(int)style intendedFormatType:(int)type;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection currencyCode:(NSString *)code;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection useAccountingStyle:(BOOL)flag;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection dateFormatString:(NSString *)date timeFormatString:(NSString *)time;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection minimum:(double)minimum formatType:(int)type;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection maximum:(double)maximum formatType:(int)type;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection increment:(double)increment formatType:(int)type;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection fractionAccuracy:(int)accuracy;
- (id)initWithTableInfo:(id)tableInfo columnOrRow:(int)direction hideOrShow:(int)action forAction:(int)reason hidingIndex:(unsigned short)index count:(unsigned short)count;
- (id)initWithTableInfo:(id)tableInfo cellID:(IWSCellID)cellID commentStorage:(id)storage;
- (id)initWithTableInfo:(id)tableInfo tableNameEnabled:(BOOL)flag;
- (id)initWithTableInfo:(id)tableInfo enableFilters:(BOOL)flag;
- (id)initWithTableInfo:(id)tableInfo newRules:(NSArray *)rules filter:(NSUInteger)filter;
- (id)initWithTableInfo:(id)tableInfo filterSetType:(int)type;
- (id)initWithTableInfo:(id)tableInfo filterIndex:(NSUInteger)filter ruleIndex:(NSUInteger)rule enable:(BOOL)flag;
- (id)initWithTableInfo:(id)tableInfo ruleIndices:(NSIndexSet *)rules inFilterIndex:(NSUInteger)filter;
- (id)initWithTableInfo:(id)tableInfo properties:(id)map;
- (id)initWithTableInfo:(id)tableInfo tableName:(NSString *)name paragraphStyle:(id)style shapeStyle:(id)shapeStyle;
- (id)initWithTableInfo:(id)tableInfo operatingOn:(int)kind number:(unsigned short)number;
- (id)initWithTableInfo:(id)tableInfo region:(int)kind oldNumber:(unsigned short)oldNumber newNumber:(unsigned short)newNumber;
- (id)initWithTableInfo:(id)tableInfo rowOrColumn:(int)direction atIndex:(unsigned short)index count:(unsigned short)count before:(BOOL)before size:(double)size allowHorizontalAutosize:(BOOL)autosize;
- (NSRange)computeInsertionRange;
- (id)initWithTableInfo:(id)tableInfo rowOrColumn:(int)direction indicesToRemove:(NSIndexSet *)indexes allowHorizontalAutosize:(BOOL)autosize;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection action:(int)action setSelection:(BOOL)setSelection;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection fill:(id)fill context:(id)context;
- (id)initWithTableInfo:(id)tableInfo rowOrColumn:(int)direction newFreezeState:(BOOL)frozen;
// TSUNumberFormat, TSUNumberFormatter, TSUFormatObject
+ (id)numberFormatFromFormatStruct:(IWSCellFormat)format;
- (id)initWithTSUFormatFormatStruct:(IWSCellFormat)format;
- (NSString *)currencyCode;
+ (NSString *)currencySymbolForCurrencyCode:(NSString *)code;
+ (NSArray *)availableCurrencyCodes;
- (NSString *)formatName;
- (NSString *)dateFormat;
- (NSString *)timeFormat;
// TSDStroke, TSDStrokePattern
+ (id)strokeWithColor:(id)color width:(CGFloat)width cap:(int)cap join:(int)join pattern:(id)pattern;
+ (id)emptyStroke;
+ (id)solidPattern;
+ (id)shortDashPattern;
+ (id)mediumDashPattern;
+ (id)longDashPattern;
+ (id)roundDashPattern;
- (BOOL)isNullStroke;
- (BOOL)isRoundDash;
- (BOOL)isDash;
// TSDCommentStorage
- (id)initWithContext:(id)context text:(NSString *)text creationDate:(NSDate *)date author:(id)author;
- (id)author;
@end

@interface NSObject (TNumbers)
// TNDocumentRoot
- (NSArray *)sheets;
- (BOOL)validNameForNewSheet:(NSString *)name;
// TNSheet
- (double)contentScale;
- (BOOL)inPortraitPageOrientation;
- (BOOL)isAutofitOn;
// TNMacDocument, TNSheetScriptInfoProxy
- (NSArray *)scriptAllSheets;
- (id)sheet;
- (id)p_scriptingDocumentWindowController;
- (void)setScriptActiveSheet:(id)sheetProxy;
// TNDocumentRoot's pasteboard controller, TSPPasteboard
- (id)pasteboardController;
+ (id)pasteboardWithUniqueName;
- (void)copySheet:(id)sheet toPasteboard:(id)pasteboard;
- (BOOL)hasSheetOnPasteboard:(id)pasteboard;
- (id)sheetFromPasteboard:(id)pasteboard;
- (id)makeStyleMapper;
// TNMacDocumentWindowController, TNUIState
- (id)uiState;
- (id)uiStateForSheet:(id)sheet;
- (id)activeSheet;
- (id)interactiveCanvasController;
- (id)editorController;
- (void)setSelection:(id)selection onModel:(id)model withFlags:(NSUInteger)flags;
// TSDEditorController and the editors (TSDCanvasEditor, TSTTableEditor,
// TSWPEditingController); TSDCanvasSelection, TSTTableSelection, TSWPSelection
- (id)mostSpecificCurrentEditorOfClass:(Class)editorClass;
- (id)selection;
- (NSSet *)infos;
- (id)canvasSelectionWithInfos:(NSSet *)infos;
- (int)selectionType;
- (id)cellRegion;
- (IWSCellRange)boundingCellRange;
- (BOOL)equalsCellRange:(IWSCellRange)range;
- (BOOL)containsCellID:(IWSCellID)cellID;
- (id)selectionWithRange:(NSRange)range;
- (NSRange)range;
- (void)beginEditingRepForInfo:(id)info;
- (BOOL)isEmpty;
// TMAScriptCellRangeWrapper, TMAScriptInfoProxy, TMAScriptShapeInfoProxy
- (void)select;
- (id)drawableContainer;
- (id)modelForSelection:(id)proxy;
- (id)scriptObjectText;
// The commands
- (id)initWithDocumentRoot:(id)documentRoot sheet:(id)sheet sourceIndex:(NSUInteger)source destIndex:(NSUInteger)destination context:(id)context;
- (id)initWithDocumentRoot:(id)documentRoot sheet:(id)sheet sheetUIState:(id)state styleMapper:(id)mapper atIndex:(NSUInteger)index;
- (id)initWithSheet:(id)sheet newContentScale:(double)scale coalescable:(BOOL)coalescable context:(id)context;
- (id)initWithSheet:(id)sheet portraitOrientationBool:(BOOL)portrait context:(id)context;
- (id)initWithSheet:(id)sheet context:(id)context;
@end

@interface NSObject (TSelection)
// TSDInteractiveCanvasController, TSDEditorController
- (id)editorController;
- (NSArray *)currentEditors;
- (void)setSelection:(id)selection onModel:(id)model withFlags:(NSUInteger)flags;
// TSWPEditingController, TSDCanvasEditor and their selections
- (id)selection;
- (NSSet *)infos;
- (void)setSelectionToInfos:(NSSet *)infos;
// TMAScriptShapeInfoProxy, TMAScriptTableInfoProxy
- (id)scriptObjectText;
- (id)scriptSelection;
- (void)setScriptSelection:(id)range;
@end

@interface NSObject (TPages)
// TPDocumentRoot
- (CGSize)pageSize;
- (double)valueForMargin:(int)margin;
- (id)settings;
- (NSArray *)sections;
- (id)bodyStorage;
- (BOOL)isChangeTrackingEnabled;
- (BOOL)hasTrackedChanges;
- (id)paginatedPageController;
- (BOOL)isChangeTrackingPaused;
- (NSArray *)changeSessionHistory;
- (id)floatingDrawables;
// TPFloatingDrawables
- (NSUInteger)pageIndexForDrawable:(id)drawable;
- (NSSet *)allDrawables;
// TPMacDocument
- (NSArray *)scriptAllPages;
// TPPaginatedPageController
- (void)layoutThroughPageIndex:(NSUInteger)index;
- (NSUInteger)sectionIndexForPageIndex:(NSUInteger)index forceLayout:(BOOL)force;
- (CGPoint)pageOriginForPageIndex:(NSUInteger)index;
- (NSUInteger)pageCount;
- (NSUInteger)pageIndexForCharIndex:(NSUInteger)index forceLayout:(BOOL)force;
- (NSUInteger)pageIndexForAnchoredCharIndex:(NSUInteger)index forceLayout:(BOOL)force;
- (void)withPageLayoutAtIndex:(NSUInteger)index executeBlock:(void (^)(id pageLayout))block;
// TSWPStorage, in Pages
- (NSUInteger)sectionIndexForCharIndex:(NSUInteger)index;
- (BOOL)supportsColumnStyles;
- (double)bodyWidth;
// TPCanvasEditor
- (BOOL)canSetObjectPlacementType:(int)type forInfos:(NSArray *)infos;
- (void)setObjectPlacementType:(int)type forInfos:(NSArray *)infos;
- (BOOL)canSetTextWrapType:(int)type forInfos:(NSArray *)infos;
- (void)setTextWrapType:(int)type forInfos:(NSArray *)infos;
- (NSInteger)textWrapTypeForInfos:(NSArray *)infos;
- (BOOL)canSetTextWrapMarginForInfos:(NSArray *)infos;
- (void)setTextWrapMargin:(double)margin forInfos:(NSArray *)infos;
- (double)textWrapMarginForInfos:(NSArray *)infos;
- (id)sectionEditingController;
// TPSectionEditingController
- (void)createSectionOnPageIndex:(NSUInteger)index afterSection:(BOOL)after overrideInheritPrevious:(BOOL)override;
// TSWPDrawableAttachment
- (BOOL)isAnchored;
- (BOOL)isPartitioned;
- (int)hOffsetType;
- (double)hOffset;
- (int)vOffsetType;
- (double)vOffset;
// TSWPAnchorAttachmentCommand
- (id)initWithStorage:(id)storage attachment:(id)attachment charIndex:(NSUInteger)index hOffsetType:(int)hOffsetType hOffset:(double)hOffset vOffsetType:(int)vOffsetType vOffset:(double)vOffset dolcContext:(id)dolcContext;
// TPDocumentSettings
- (BOOL)hasBody;
- (BOOL)hasHeaders;
- (BOOL)hasFooters;
// TPSection
- (id)pageMasterForType:(int)type;
- (BOOL)pageMasterFirstPageHidesHeaderFooter;
- (BOOL)inheritPreviousHeaderFooter;
- (unsigned int)sectionPageNumberKind;
- (unsigned int)sectionPageNumberStart;
// TPPageMaster
- (id)headerFooter:(int)type fragmentAtIndex:(int)index;
// TPChangeDocumentPrinterOptionsCommand, TPChangeMarginCommand,
// TPChangeHeaderFooterVisibilityCommand, TPChangeSectionPropertyCommand,
// TPInsertSectionBreakCommand, TPDeleteSectionCommand
- (id)initWithContext:(id)context pageSize:(CGSize)size paperID:(id)paperID;
- (id)initWithContext:(id)context margin:(int)margin value:(double)value coalesceable:(BOOL)coalesceable;
- (id)initWithContext:(id)context type:(int)type visible:(BOOL)visible coalesceable:(BOOL)coalesceable;
- (id)initWithDocumentRoot:(id)root sectionIndex:(NSUInteger)index sectionProperty:(NSString *)property sectionValue:(id)value;
- (id)initWithStorage:(id)storage selection:(id)selection replaceParagraphBreak:(BOOL)replace;
- (id)initWithDocumentRoot:(id)root sectionIndex:(NSUInteger)index;
// TPPauseChangeTrackingCommand, TPMoveDrawablesFloatingCommand,
// TPConvertBodyTextForPageLayoutCommand, TPDocumentHasBodyCommand,
// TPMoveSectionCommand, TPMoveDrawablesPageIndexCommand
- (id)initWithContext:(id)context paused:(BOOL)paused;
- (id)initWithDocumentRoot:(id)root pageController:(id)controller drawables:(NSSet *)drawables changeSelection:(BOOL)select;
- (id)initWithDocument:(id)root;
- (id)initWithDocument:(id)root enable:(BOOL)enable;
- (id)initWithDocumentRoot:(id)root moveSectionIndex:(NSUInteger)from toSectionIndex:(NSUInteger)to;
- (id)initWithDocumentRoot:(id)root drawables:(NSSet *)drawables pageIndex:(NSUInteger)index subcommandProvider:(id)provider;
// TPTrackChangesCommand, TPInsertFootnoteCommand
- (id)initWithDocumentRoot:(id)root trackChanges:(BOOL)track;
- (id)initWithStorage:(id)storage selection:(id)selection;
// TPDocumentRoot, TPTOCController
- (id)tocController;
- (BOOL)enabled;
- (void)p_buildTOCData;
// TSWPInsertTOCCommand, TSWPTOCSettings, TSWPTOCAttachment, TSWPTOCInfo,
// TSWPTOCEntryData
- (id)initWithStorage:(id)storage selection:(id)selection tocSettings:(id)settings withScope:(int)scope;
- (void)setScope:(int)scope;
- (id)tocInfo;
- (NSArray *)tocEntries;
- (NSString *)heading;
@end

@interface NSObject (TKeynote)
// KNDocumentRoot, KNShow, KNSlideTree, KNTheme
- (id)show;
- (id)slideTree;
- (NSArray *)slideNodes;
- (id)slideNodeWithUniqueIdentifier:(NSString *)identifier;
- (BOOL)containsMasterWithName:(NSString *)name;
- (void)changeShowSizeTo:(CGSize)size;
// TSATemplateManager, TSATemplateInfo, KNMacThemeDescription
+ (id)sharedManager;
- (id)templateInfoForIdentifier:(NSString *)identifier;
- (id)applicationTemplateWithName:(NSString *)name variantIndex:(NSUInteger)index;
- (NSString *)displayName;
- (id)initWithIdentifier:(NSString *)identifier name:(NSString *)name;
// KNSlideNode
- (id)slide;
- (NSString *)uniqueIdentifier;
- (BOOL)hasNote;
// KNSlide, KNCommandSlideNodeSetProperty
- (id)note;
- (id)initWithSlideNode:(id)node property:(NSString *)property value:(id)value;
// KNAbstractSlide (KNSlide, KNMasterSlide)
- (id)master;
- (BOOL)isSlideNumberVisible;
- (id)titlePlaceholder;
- (id)bodyPlaceholder;
- (BOOL)isTitleVisible;
- (BOOL)isBodyVisible;
- (id)commandToChangePlaceholderProperty:(NSString *)property oldValue:(id)oldValue newValue:(id)newValue;
- (id)backgroundFill;
- (id)commandToChangeBackgroundFillTo:(id)fill;
- (NSArray *)infosToDisplay;
- (NSArray *)builds;
- (NSArray *)buildsOrderedByFirstChunk;
- (id)inBuildForDrawable:(id)info;
- (id)outBuildForDrawable:(id)info;
- (id)commandToAddBuildWithEffect:(NSString *)effect buildType:(int)type drawable:(id)info isExpandedActionSequence:(BOOL)expanded;
- (id)commandToRemoveBuild:(id)build;
- (NSIndexSet *)indexesOfBuildChunks:(NSArray *)chunks;
- (long long)validateMoveBuildChunks:(NSArray *)chunks toIndex:(NSUInteger)index;
- (id)commandToMoveBuildChunksFromIndexes:(NSIndexSet *)indexes toBuildChunkIndex:(NSUInteger)index reverseEnumerate:(BOOL)reverse;
// KNBuild, KNBuildChunk, KNAnimationInfo
+ (id)menuAnimationInfosForDrawableInfo:(id)info animationType:(int)type;
+ (id)buildWithEffect:(NSString *)effect animationType:(int)type drawable:(id)info;
- (id)drawable;
- (int)animationType;
- (NSString *)localizedEffect;
- (BOOL)supportsDuration;
- (NSUInteger)eventTrigger;
- (NSString *)delivery;
- (NSArray *)deliveriesLocalized:(BOOL)localized;
- (id)firstChunk;
- (NSArray *)chunks;
- (NSUInteger)chunkCount;
- (id)commandToSetEffect:(NSString *)effect;
- (id)commandToSetDuration:(double)seconds;
- (id)commandToSetDelivery:(NSString *)delivery;
- (id)commandToSetDelay:(double)seconds;
- (NSArray *)availableEventTriggers;
- (id)commandToSetReferentAndAutomaticFromEventTrigger:(NSUInteger)trigger;
- (NSString *)localizedNameForType:(int)type;
- (NSString *)effectIdentifier;
// KNSlideTreeEditor, KNSlideCollectionSelection
+ (NSUInteger)defaultMaxSlideDepth;
- (id)slideNodeToEdit;
- (void)setSelection:(id)selection withFlags:(NSUInteger)flags;
- (id)commandToMoveSlideNodesAtIndexes:(NSIndexSet *)indexes primaryIndex:(NSUInteger)primary toIndex:(NSUInteger)index targetDepth:(NSUInteger)depth ignoreCollapsedState:(BOOL)ignore separateChildrenFromExpandedParents:(BOOL)separate commandSelectionBehavior:(id *)behavior;
- (id)initWithSlideNodes:(NSSet *)nodes slideNodeToEdit:(id)node;
// KNMacDocumentWindowController, KNMacUILayout, TSDEditorController
- (id)slideTreeEditor;
- (id)editorController;
- (NSArray *)currentEditors;
- (id)uiLayout;
- (BOOL)isShowingMasterSlides;
- (void)p_setMasterSlidesVisible:(BOOL)visible;
- (void)setSelection:(id)selection onModel:(id)model withFlags:(NSUInteger)flags;
// KNMacDocumentWindowController, KNMacPlaybackPresentationController, KNPlaybackController
- (BOOL)isPlayingShow;
- (id)playbackPresentationController;
- (id)playbackController;
- (id)currentSlideNode;
// TSUPair
+ (id)pairWithFirst:(id)first second:(id)second;
// KNMacAbstractScriptingSlide, KNMacScriptingSlide
+ (id)scriptingSlideWithNode:(id)node container:(id)document;
- (id)presenterNotes;
// The commands
- (id)initWithMasterSlide:(id)master masterName:(NSString *)name;
- (id)initWithSlideNode:(id)node drawable:(id)info;
- (id)initWithDrawables:(NSArray *)infos onSlideNode:(id)node;
@end

@interface NSObject (TMAScriptingTables)
// TMAScriptTableInfoProxy
- (id)tableInfo;
- (id)scriptSelection;
- (void)setScriptSelection:(id)range;
- (NSUInteger)countOfScriptRows;
- (NSUInteger)countOfScriptColumns;
- (id)objectInScriptRowsAtIndex:(NSUInteger)index;
- (id)objectInScriptColumnsAtIndex:(NSUInteger)index;
- (void)setScriptRowCount:(NSUInteger)count;
- (void)setScriptColumnCount:(NSUInteger)count;
- (id)scriptCellRange;
// TMAScriptCellRangeWrapper
+ (id)rangeWrapperWithTableInfoProxy:(id)proxy cellRange:(IWSCellRange)range;
- (id)tableInfoProxy;
- (IWSCellRange)cellRange;
- (id)p_textStyle;
- (int)p_formatTypeForScriptFormatValue:(id)value;
- (id)scriptAddRowAboveCommand:(NSScriptCommand *)command;
- (id)scriptAddRowBelowCommand:(NSScriptCommand *)command;
- (id)scriptAddColumnBeforeCommand:(NSScriptCommand *)command;
// TMAScriptCellWrapper
- (id)initWithTableInfoProxy:(id)proxy cellID:(IWSCellID)cellID;
- (int)p_getCell:(id *)cell;
- (id)scriptValue;
- (void)setScriptValue:(id)value;
- (id)scriptFormattedValue;
- (id)scriptFormula;
@end

@interface NSObject (TMAScripting)
// TMAScriptCreateCommand
- (id)p_subjectsSpecifier;
- (id)scriptHandleCreateCommand:(NSScriptCommand *)command;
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
- (id)initWithInfo:(id)info inContainer:(id)container withContainerIdentifier:(NSString *)identifier;
- (id)info;
- (id)containerIdentifier;
- (id)scriptObjectText;
- (BOOL)isLocked;
- (BOOL)canExecuteCommand:(NSScriptCommand *)command;
- (void)becomeSelected;
// TMAScriptDrawableContainerInfoProxy, and the documents
- (id)interactiveCanvasControllerForInfoProxy:(id)proxy;
- (id)scriptHandleCreateCommand:(NSScriptCommand *)command;
- (NSArray *)scriptAllItems;
- (NSArray *)scriptAllCharts;
- (NSArray *)scriptAllTables;
- (NSArray *)scriptAllGroups;
// TMAFillInspectorUtilities
+ (long long)fillTypeForFill:(id)fill;
// TMAScriptUtilities
+ (id)scriptingDocumentWindowControllerForDocumentRoot:(id)documentRoot;
+ (BOOL)getPoint:(CGPoint *)point forScriptValue:(id)value;
+ (id)scriptValueForPoint:(CGPoint)point;
// Cocoa Scripting: NSScriptTypeDescription and NSScriptListTypeDescription
// (the type of a key), NSScriptObjectSpecifier (the type of what it names)
- (BOOL)isList;
- (id)initWithElementTypeDescription:(id)type;
- (id)elementTypeDescription;
- (id)_typeDescription;
- (id)_moreCompleteVariantOfTypeDescription:(id)type;
@end

// Methods whose names system frameworks also use, with other types. Cast to
// these protocols to call them.

@protocol TSSStyle
- (id)valueForProperty:(int)property;
@end

@protocol TSDStrokePattern
- (NSUInteger)count;
- (double *)pattern;
@end

@protocol TSDStyledInfo
- (id)style;
@end

@protocol TSDPathSource
- (int)type;
@end

@protocol TSCHChartAxisID
- (int)type;
@end

@protocol TSDInfoGeometry
- (CGPoint)position;
- (void)setPosition:(CGPoint)position;
@end

@protocol TSDLayoutGeometry
- (CGAffineTransform)transform;
@end

@protocol TSDGradient
- (CGFloat)opacity;
@end

@protocol TSDShadow
- (CGFloat)opacity;
- (void)setOpacity:(CGFloat)opacity;
@end

@protocol TSWPHighlight
- (NSDate *)date;
@end

@protocol TSWPChange
- (id)session;
- (NSDate *)date;
@end

@protocol TSWPSelection
- (NSRange)range;
@end

@protocol KNSlideNode
- (NSUInteger)depth;
@end

@protocol KNSlideCollectionSelection
- (NSSet *)slideNodes;
@end

@protocol KNBuild
- (double)duration;
- (double)delay;
@end

@protocol TSUPair
- (id)first;
- (id)second;
@end

@protocol TSWPTab
- (double)position;
- (int)alignment;
- (NSString *)leader;
@end

@protocol TSWPLineSpacing
- (int)mode;
- (CGFloat)amount;
@end

// What text objects and style objects both implement (Text.m, Styles.m).
@interface NSObject (TPagesScripting)
// TPMacDocument, TPSection
- (id)scriptBodyText;
@end

@interface NSObject (IWSFormattable)
- (FourCharCode)scriptPlacement;
- (void)setScriptPlacement:(FourCharCode)placement;
- (NSArray *)scriptComments;
- (NSArray *)scriptFootnotes;
- (id)iwsDocumentRoot;
- (NSValue *)iwsRangeValue;
- (id)iwsValueForProperty:(int)property;
- (void)iwsSetValue:(id)value forProperty:(int)property;
@end

@protocol TSDStroke
- (id)color;
- (CGFloat)width;
- (int)cap;
- (int)join;
- (id)pattern;
@end

@protocol TSDCommentStorage
- (NSString *)text;
@end

@protocol TNSheet
- (void)setName:(NSString *)name;
@end
