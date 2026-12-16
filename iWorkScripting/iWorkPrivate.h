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
    TSWPDefaultTabStops, TSWPTabs = 84, TSWPLineSpacing, TSWPAlignment, TSWPSpaceBefore,
    TSWPSpaceAfter, TSWPKeepLinesTogether, TSWPKeepWithNext,
    TSWPPageBreakBefore, TSWPWidowControl, TSWPHyphenate, TSWPParagraphFill,
    TSWPFollowingParagraphStyle, TSWPDecimalTab, TSWPParagraphBorderType,
    TSWPParagraphStroke, TSWPParagraphRuleWidth, TSWPParagraphRuleOffset,
    TSWPOutlineLevel, TSWPOutlineStyleType, TSWPListStyleProperty,
    // Text in a shape (TSWPColumnStyle, TSWPShapeStyle)
    TSWPLayoutMargins = 145, TSWPPadding, TSWPMinimumHorizontalInset,
    TSWPColumns, TSWPVerticalAlignment, TSWPShrinkTextToFit = 152,
    // Entries of a table of contents (TSWPTOCEntryStyle)
    TSWPTOCShowPageNumber = 136,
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
    TSTAutoResize = 768, TSTBodyCellsHorizontalBorderStroke = 771,
    TSTBodyCellsVerticalBorderStroke = 772, TSTHeaderColumnBorderStroke = 778,
    TSTHeaderRowBorderStroke = 782, TSTFooterRowBorderStroke = 786,
    TSTTableVerticalStrokesVisible = 788, TSTTableHorizontalStrokesVisible = 789,
    TSTTableHeaderRowVerticalsVisible = 791, TSTTableHeaderColHorizontalsVisible = 793,
    TSTTableFooterVerticalsVisible = 795, TSTTableBorderStrokesVisible = 796,
    TSTTableMasterFontFamily = 797, TSTTableWritingDirection = 798,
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
    // Charts: the formats of labels, beside the number format
    TSCHChartSeriesDateFormat = 1050, TSCHChartSeriesDurationFormat = 1078,
    TSCHChartAxisDateFormat = 1160, TSCHChartAxisDurationFormat = 1171,
    // Charts: the paragraph styles of their text, by index
    TSCHChartSeriesLabelParagraphStyleIndex = 1027, TSCHLegendModelLabelParagraphStyleIndex = 1081,
    TSCHChartInfoTitleParagraphStyleIndex = 1105, TSCHChartAxisLabelParagraphStyleIndex = 1120,
    TSCHChartAxisTitleParagraphStyleIndex = 1182,
    TSCHChartSeriesTrendlineEquationParagraphStyleIndex = 1025,
    TSCHChartSeriesTrendlineRSquaredParagraphStyleIndex = 1088,
    // Charts: more options
    TSCHChartInfoSkipHiddenData = 1062, TSCHChartAxisShowAxis = 1149,
    // Charts: trendlines
    TSCHChartSeriesTrendLineShowR2Value = 1040, TSCHChartSeriesTrendLineShowEquation = 1047,
    TSCHChartSeriesTrendLinePeriod = 1071, TSCHChartSeriesTrendLineType = 1082,
    TSCHChartSeriesShowTrendLine = 1089, TSCHChartSeriesTrendLineShowLabel = 1092,
    TSCHChartSeriesTrendLineOrder = 1129, TSCHChartSeriesTrendLineStroke = 1130,
    TSCHChartSeriesTrendLineLabelString = 1142,
    // Charts: error bars, along the values and (scatter and bubble charts) along x
    TSCHChartSeriesErrorBarSetting = 1032, TSCHChartSeriesErrorBarPercentValue = 1067,
    TSCHChartSeriesErrorBarType = 1111, TSCHChartSeriesErrorBarFixedValue = 1115,
    TSCHChartSeriesShowErrorBar = 1117, TSCHChartSeriesErrorBarStroke = 1172,
    TSCHChartSeriesErrorBarStdDevValue = 1176,
    TSCHChartSeriesShowErrorBarScatterX = 1083, TSCHChartSeriesErrorBarPercentValueScatterX = 1094,
    TSCHChartSeriesErrorBarTypeScatterX = 1143, TSCHChartSeriesErrorBarSettingScatterX = 1146,
    TSCHChartSeriesErrorBarStrokeScatterX = 1147, TSCHChartSeriesErrorBarFixedValueScatterX = 1173,
    TSCHChartSeriesErrorBarStdDevValueScatterX = 1179,
    // Charts: 3D
    TSCHChartInfo3DScale = 1069, TSCHChartInfo3DInterSetDepthGap = 1070,
    TSCHChartInfo3DLightingPackage = 1072, TSCHChartInfo3DBarShape = 1091,
    TSCHChartInfo3DRotation = 1108, TSCHChartInfo3DBevelEdges = 1125,
    // Charts: the tick marks, labels and lines of axes
    TSCHChartAxisShowSeriesLabels = 1037, TSCHChartAxis3DLabelPosition = 1039,
    TSCHChartAxisShowMinorTickmarks = 1048, TSCHChartAxisPlotToEdges = 1049,
    TSCHChartAxisHorizontalSpacing = 1054, TSCHChartAxisTickmarkLocation = 1063,
    TSCHChartAxisShowMinimumLabel = 1095, TSCHChartAxisMajorGridlineStroke = 1121,
    TSCHChartAxis3DGridlineStroke = 1131, TSCHChartAxisLabelsOrientation = 1135,
    TSCHChartAxisMinorGridlineStroke = 1137, TSCHChartAxisShowLastLabel = 1140,
    TSCHChartAxisShowMajorTickmarks = 1154, TSCHChartAxisVerticalSpacing = 1183,
    TSCHChartAxisNumberOfDecades = 1184,
    // Charts: the labels, symbols and shadows of series
    TSCHChartSeriesShowSeriesLabels = 1045, TSCHChartSeriesTrendLineShadow = 1058,
    TSCHChartSeriesSizeDimension = 1077, TSCHChartSeriesShadow = 1113,
    TSCHChartSeriesLabelExplosion = 1118, TSCHChartSeriesShowNegativeData = 1119,
    TSCHChartSeriesErrorBarShadow = 1124, TSCHChartSeriesValueLabelsAxis = 1134,
    TSCHChartSeriesShowLabelsInFront = 1170, TSCHChartSeriesSymbolStroke = 1181,
    // Charts: pie, interactive charts, border, shadows and legend
    TSCHChartInfoCombineLayers = 1028, TSCHChartInfoDataSetNameParagraphStyleIndex = 1059,
    TSCHChartInfoMultiDataControlType = 1060, TSCHChartInfoPieStartAngle = 1139,
    TSCHChartInfoDataSetNameLocation = 1151,
    TSCHLegendModelShadow = 1042, TSCHLegendModelStroke = 1127, TSCHLegendModelFill = 1180,
    // Charts: the fills of the plot area and of data symbols
    TSCHChartInfoGridBackgroundFill = 1177, TSCHChartSeriesSymbolFill = 1101,
    TSCHChartSeriesSymbolFillUseSeriesFill = 1065, TSCHChartSeriesSymbolFillUseSeriesStroke = 1156,
    // Charts: opacities of the plot area's fill, the legend and series
    TSCHChartInfoGridBackgroundOpacity = 1166, TSCHLegendModelOpacity = 1175,
    TSCHChartSeriesOpacity = 1128,
    // Charts: the fill of a series style for 3D columns (its texture)
    TSCHChartSeries3DColumnFill = 1400,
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

// The print margins of a Numbers sheet (TNSheet), in points.
typedef struct {
    double top;
    double left;
    double bottom;
    double right;
} IWSPrintMargins;

// What the condition of a rule of conditional highlighting or of a filter
// (TSTFormulaPredicate) compares with: a value, or a cell. The coordinate of
// a cell is the absolute one, unless the predicate is asked for it at another
// host cell than its own.
enum {
    IWSPredicateArgumentNone = 0, IWSPredicateArgumentNumber, IWSPredicateArgumentDate,
    IWSPredicateArgumentString, IWSPredicateArgumentReference, IWSPredicateArgumentDuration,
};

typedef struct {
    int type;
    union {
        __unsafe_unretained id object;  // NSNumber, NSDate or NSString
        struct {
            unsigned char column;
            unsigned short row;
            CFUUIDRef tableID;
            char columnIsAbsolute;
            char rowIsAbsolute;
        } reference;
        struct {
            double seconds;
            int units;
        } duration;
    };
} IWSPredicateArgument;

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

// The pop-up menu part of a format (TSUMultipleChoiceListFormatStruct).
typedef struct {
    int initialValue;
    unsigned int formatID;
    __unsafe_unretained id data;
} IWSPopUpMenuFormat;

// A custom format (TSUCustomFormat, a C++ class): its name, its kind
// (IWSFormatTypeCustomNumber, …Text or …DateTime) and its definition
// (TSUCustomFormatData). A custom format for numbers can have rules
// (TSUCustomFormatCondition), each with a definition of its own, for the
// numbers that meet a condition; the first that a number meets formats it.
// The rules are a std::vector: the first, the end, the end of the storage.
typedef struct {
    __unsafe_unretained NSString *formatName;       // the custom format's own, not retained
    __unsafe_unretained NSString *formatString;
    __unsafe_unretained NSArray *interstitialStrings;
    __unsafe_unretained NSIndexSet *interstitialStringInsertionIndexes;
    double scaleFactor;
    signed char fractionAccuracy;
    unsigned char minimumIntegerWidth;
    unsigned char decimalWidth;
    unsigned char numberOfNonSpaceIntegerPlaceholderDigits;
    unsigned char numberOfNonSpaceDecimalPlaceholderDigits;
    unsigned char indexFromRightOfLastDigitPlaceholder;
    unsigned char numberOfHashDecimalPlaceholders;
    unsigned char totalNumberOfDecimalPlaceholdersInFormat;
    unsigned short currencyCodeIndex;
    unsigned char flags;
} IWSCustomFormatData;

enum {
    IWSCustomFormatDataShowsThousandsSeparator = 0x01,
    IWSCustomFormatDataIsCondition = 0x08,
    IWSCustomFormatDataDefaultFlags = 0x10,           // those of a definition of dates or of text
};

// The conditions of rules (TSUCustomFormatConditionType), as the Custom
// Format sheet offers them.
enum {
    IWSCustomFormatEqualTo, IWSCustomFormatLessThan, IWSCustomFormatLessThanOrEqualTo,
    IWSCustomFormatGreaterThan, IWSCustomFormatGreaterThanOrEqualTo,
};

typedef struct {
    int conditionType;
    double conditionValue;
    IWSCustomFormatData data;
} IWSCustomFormatRule;

typedef struct {
    __unsafe_unretained NSString *name;             // retained
    __unsafe_unretained id reserved;
    int formatType;
    IWSCustomFormatData defaultFormatData;
    IWSCustomFormatRule *rules;
    IWSCustomFormatRule *rulesEnd;
    IWSCustomFormatRule *rulesCapacity;
} IWSCustomFormatDefinition;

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
- (id)modelEnumeratorForObjectsOfClass:(Class)modelClass;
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
+ (unsigned long long)presetColorCount;
+ (id)authorStorageColorForIndex:(unsigned long long)index;
- (unsigned long long)p_authorColorIndex;
// TSKSetAnnotationAuthorColorCommand
- (id)initWithContext:(id)context annotationAuthor:(id)author color:(id)color;
// TSKCommandController
- (void)enqueueCommand:(id)command;
- (void)openGroup;
- (void)enableProgressiveEnqueuingInCurrentGroup;
- (void)closeGroup;
- (long long)groupingLevel;
// TSKCommand
- (BOOL)process;
- (void)commit;
- (void)setShouldRunSynchronously:(BOOL)flag;
// NSDocument subclasses (TPMacDocument, KNMacDocument, TNMacDocument)
- (id)documentRoot;
// TMADocument, SFUCryptoKey: the password
- (id)encryptionKey;
- (NSString *)documentPasswordHint;
- (void)setEncryptionKeyWithPassphrase:(NSString *)passphrase updateKeychain:(BOOL)updateKeychain;
- (void)setDocumentPasswordHint:(NSString *)hint;
- (id)initAes128KeyFromPassphrase:(NSString *)passphrase withIterationCountAndSaltDataFromCryptoKey:(id)key;
- (unsigned long long)keyLength;
- (const char *)keyData;
// TSDReduceFileSizeController: File > Reduce File Size
- (void)beginReductionForInfos:(NSSet *)infos withCompletionHandler:(void (^)(void))handler;
- (NSArray *)commandsToReduce;
- (unsigned long long)cumulativeSizeReduction;
// TMATemplateSaveController, TSATemplateManager: File > Save as Template
- (NSURL *)uniqueTemplateURLInDirectoryURL:(NSURL *)directory;
- (void)saveToURL:(NSURL *)url completion:(void (^)(BOOL success))completion;
- (NSURL *)userTemplateDirectoryURL;
- (void)invalidateUserTemplates;
// TMADocument, TSKWarning: View > Show Warnings
- (NSArray *)documentWarnings;
- (NSString *)message;
- (NSString *)localizedLocation;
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
- (void)removeValueForProperty:(int)property;
// TSSStyle
- (id)initWithContext:(id)context name:(NSString *)name overridePropertyMap:(id)map isVariation:(BOOL)isVariation;
- (void)setValue:(id)value forProperty:(int)property;
- (void)removeValueForProperty:(int)property;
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
- (id)styleWithIdentifier:(NSString *)identifier;
- (void)addStyle:(id)style withIdentifier:(NSString *)identifier;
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
- (void)setParentInfo:(id)info;
- (void)setDocumentRoot:(id)documentRoot;
- (NSString *)string;
- (NSString *)substringWithRange:(NSRange)range;
- (id)valueForProperty:(int)property atCharIndex:(NSUInteger)index effectiveRange:(NSRange *)range;
- (id)paragraphStyleAtCharIndex:(NSUInteger)index effectiveRange:(NSRange *)range;
- (id)characterStyleAtCharIndex:(NSUInteger)index effectiveRange:(NSRange *)range;
- (id)listStyleAtCharIndex:(NSUInteger)index effectiveRange:(NSRange *)range;
- (id)smartFieldAtCharIndex:(NSUInteger)index attributeKind:(int)kind effectiveRange:(NSRange *)range;
- (NSArray *)smartFieldsWithAttributeKind:(int)kind intersectingRange:(NSRange)range;
- (BOOL)allowsElementKind:(int)kind;
- (BOOL)allowsSmartFieldKind:(int)kind;
// TSWPHyperlinkField
- (NSURL *)url;
// TSWPLineSpacing
- (id)initWithMode:(int)mode amount:(CGFloat)amount;
// TSWPRuleOffset: where the border of a paragraph is
- (id)initWithDX:(double)dx dY:(double)dy;
- (double)dY;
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
- (id)newSubstorageWithRange:(NSRange)range context:(id)context flags:(unsigned int)flags;
- (NSRange)insertAttachmentOrFootnote:(id)attachment range:(NSRange)range;
- (void)deleteRange:(NSRange)range undoTransaction:(void *)transaction;
- (NSUInteger)footnoteCount;
- (id)footnoteAtFootnoteIndex:(NSUInteger)index outCharIndex:(NSUInteger *)charIndex;
// TSWPReplaceTextCommand
- (id)initWithStorage:(id)storage range:(NSRange)range insertText:(id)text;
- (void)setUpdateSelection:(BOOL)flag;
// TSWPNumberAttachment: a page number or page count field
- (int)numberFormat;
- (void)setNumberFormat:(int)format;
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
// TSDDrawableInfo, TSDDrawableComment, TSDDrawableInfoCommentCommand,
// TPDocumentRoot: the comment of an item
- (BOOL)supportsAttachedComments;
- (id)comment;
- (id)initWithParent:(id)info storage:(id)storage;
- (id)initWithContext:(id)context info:(id)info comment:(id)comment;
- (void)p_doWithBeginEditing:(BOOL)beginEditing;
- (id)commandForDeletingComment;
- (id)pageMasterOwningModel:(id)model;
// TSWPSelection
- (id)initWithRange:(NSRange)range;
- (id)copyWithNewRange:(NSRange)range;
// TSWPPageNumberAttachment, TSWPPageCountAttachment, TSWPInsertAttachmentCommand
- (id)initWithContext:(id)context;
- (id)initWithStorage:(id)storage selection:(id)selection attachment:(id)attachment dolcContext:(id)dolcContext;
// TSWPDateTimeSmartField, TSWPInsertDateTimeFieldCommand, TSWPUpdateDateTimeFieldCommand
- (id)initWithLocaleIdentifier:(NSString *)locale dateStyle:(long long)dateStyle timeStyle:(long long)timeStyle format:(NSString *)format autoUpdate:(BOOL)autoUpdate context:(id)context;
- (long long)dateStyle;
- (long long)timeStyle;
- (NSString *)format;
// TSWPStorage, TSWPSmartField: smart fields
- (NSArray *)smartFieldsWithAttributeKind:(int)kind intersectingRange:(NSRange)range;
- (BOOL)allowsSmartFieldKind:(int)kind;
- (int)smartFieldKind;
// TSWPMacStorageSpellChecker: the spelling of a storage
+ (BOOL)canCheckSpelling;
+ (id)spellCheckerForStorage:(id)storage;
+ (NSArray *)suggestionsForRange:(NSRange)range inStorage:(id)storage;
- (void)checkRange:(NSRange)range async:(BOOL)async;
- (NSRange)firstErrorInRange:(NSRange)range;
- (NSRange)rangeOfMisspelledWordAtCharIndex:(NSUInteger)index;
// TSWPApplyPlaceholderTextCommand: placeholder text
- (id)initWithStorage:(id)storage selection:(id)selection remove:(BOOL)remove;
// TSWPDateTimeSmartField, TSWPInsertDateTimeFieldCommand, TSWPUpdateDateTimeFieldCommand
- (id)initWithLocaleIdentifier:(NSString *)locale dateStyle:(long long)dateStyle timeStyle:(long long)timeStyle format:(NSString *)format autoUpdate:(BOOL)autoUpdate context:(id)context;
- (id)initWithStorage:(id)storage selection:(id)selection dateTimeField:(id)field;
- (id)initWithStorage:(id)storage selection:(id)selection dateTimeField:(id)field date:(NSDate *)date dateStyle:(long long)dateStyle timeStyle:(long long)timeStyle;
// TSWPParagraphStyleCommand, TSWPCharacterStyleCommand, TSWPListStyleCommand,
// TSWPSetParagraphLevelCommand, TSWPStyleRenameCommand
- (id)initWithStorage:(id)storage selection:(id)selection paragraphStyle:(id)style stripCharacterStyles:(BOOL)strip;
- (id)initWithStorage:(id)storage selection:(id)selection characterStyle:(id)style;
- (id)initWithStorage:(id)storage selection:(id)selection listStyle:(id)style;
- (id)initWithStorage:(id)storage selection:(id)selection level:(NSUInteger)level;
- (id)initWithTheme:(id)theme style:(id)style updatedName:(NSString *)name;
// TSWPListStyle, TSWPListLabelGeometry
+ (id)defaultArrayForProperty:(int)property;
- (id)initWithScale:(double)scale scaleWithText:(BOOL)scaleWithText baselineOffset:(double)offset;
// TSWPStorage, TSWPSetParagraphFirstTopicNumberCommand: where the numbers of a list start again
- (NSUInteger)listStartAtCharIndex:(NSUInteger)index;
- (id)initWithStorage:(id)storage selection:(id)selection topicNumber:(NSUInteger)number;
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
- (BOOL)isLockable;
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
// TSDImageInfo, TSDMaskInfo, TSDImageMaskCommand: the mask of an image
- (id)maskInfo;
- (id)defaultMaskInfo;
- (id)initWithContext:(id)context geometry:(id)geometry pathSource:(id)pathSource;
- (id)initWithImageInfo:(id)info newMaskInfo:(id)mask;
// TSDImageInfo, TSDInstantAlphaCommand: the outline Instant Alpha leaves
- (id)instantAlphaPath;
- (id)initWithInfo:(id)info newPath:(id)path;
// TSDMediaInfo, TSDMediaFlagsCommand: media placeholders
- (BOOL)isPlaceholder;
- (id)initWithInfo:(id)info wasMediaReplaced:(BOOL)replaced isPlaceholder:(BOOL)placeholder;
// TSDGroupInfo, KNAbstractSlide and the other containers of drawables
- (NSArray *)childInfos;
- (id)ungroupedGeometryForChildInfo:(id)info;
// TSDInfoGeometry
- (CGSize)size;
- (CGPoint)position;
- (id)initWithPosition:(CGPoint)position size:(CGSize)size angle:(CGFloat)angle;
- (id)initWithPosition:(CGPoint)position size:(CGSize)size;
- (BOOL)horizontalFlip;
- (CGFloat)angle;
- (BOOL)widthValid;
- (BOOL)heightValid;
- (void)setSize:(CGSize)size;
- (void)setAngle:(CGFloat)angle;
- (void)setTransformedBoundsOrigin:(CGPoint)origin;
- (id)initWithPosition:(CGPoint)position size:(CGSize)size widthValid:(BOOL)widthValid heightValid:(BOOL)heightValid horizontalFlip:(BOOL)horizontalFlip verticalFlip:(BOOL)verticalFlip angle:(CGFloat)angle;
- (void)setCenter:(CGPoint)center;
// TSDMutableInfoGeometry: a width of the item's own, not fitted to its text
- (void)setWidthValid:(BOOL)valid;
// TSDLayout and subclasses
- (id)inspectorGeometry;
- (BOOL)supportsInspectorPositioning;
- (BOOL)supportsRotation;
- (CGAffineTransform)transformInRoot;
- (CGAffineTransform)pureTransformInRoot;
- (CGPoint)headPoint;
- (CGPoint)tailPoint;
- (NSArray *)children;
// TSWPShapeLayout, TSWPLayout, TSWPColumn: the text of a shape as laid out
- (id)containedLayout;
- (int)layoutResultFlags;
+ (CGRect)caretRectForInsertionPoint:(id)selection withColumns:(NSArray *)columns;
// TSTLayout, TSTLayoutHint: the part of a table on one page, and its rows
- (id)layoutHint;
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
- (void)setGradientStops:(NSArray *)stops;
- (void)setGradientType:(NSUInteger)type;
- (void)setIsAdvancedGradient:(BOOL)advanced;
// TSDGradientStop
+ (id)gradientStopWithColor:(id)color fraction:(CGFloat)fraction inflection:(CGFloat)inflection;
- (CGFloat)fraction;
- (CGFloat)inflection;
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
+ (id)defaultShadow;
+ (id)contactShadowWithAngle:(double)angle offset:(double)offset radius:(double)radius height:(double)height opacity:(double)opacity color:(CGColorRef)color enabled:(BOOL)enabled;
+ (id)curvedShadowWithOffset:(double)offset angle:(double)angle radius:(double)radius curve:(double)curve opacity:(double)opacity color:(CGColorRef)color enabled:(BOOL)enabled;
- (BOOL)isContactShadow;
- (BOOL)isCurvedShadow;
// TSDContactShadow, TSDCurvedShadow (and their mutable subclasses)
- (double)perspective;
- (void)setPerspective:(double)degrees;
- (double)height;
- (double)curve;
- (void)setCurve:(double)curve;
// TSDDefaultRenderingObjects: the swatches of the Shadow presets, with their -shadow
+ (NSArray *)defaultShadowsForTheme:(id)theme;
// TSDLineEnd
+ (id)lineEndWithIdentifier:(NSString *)identifier;
- (NSString *)identifier;
// TSDPathSource and subclasses
+ (id)pathSourceForShapeType:(int)type naturalSize:(CGSize)size;
- (void)setNaturalSize:(CGSize)size;
- (void)scaleToNaturalSize:(CGSize)size;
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
- (CGPoint)minPointValue;
- (CGPoint)maxPointValue;
- (id)bezierPathWithoutFlips;
// TSDBezierPath
- (NSInteger)elementCount;
- (NSBezierPathElement)elementAtIndex:(NSInteger)index associatedPoints:(NSPointArray)points;
// TSDDrawablePathSourceCommand
- (id)initWithInfo:(id)info newPathSource:(id)pathSource;
// TSDBezierPath (see the protocol), TSDBezierPathSource, TSDEditableBezierPathSource
+ (id)uniteBezierPaths:(NSArray *)paths;
+ (id)intersectBezierPaths:(NSArray *)paths;
+ (id)subtractBezierPaths:(NSArray *)paths;
+ (id)excludeBezierPaths:(NSArray *)paths;
+ (id)pathSourceWithBezierPath:(id)path;
+ (id)editableBezierPathSourceWithPathSource:(id)pathSource;
- (id)editableBezierPathStartingAtZero;
- (id)bezierPath;
// TSDShapeLayout: the outline as laid out, and the geometry without the stroke
- (id)pureGeometry;
// TSDCanvasEditor
- (id)commandForDeletingDrawables:(NSSet *)infos;
// TSDDrawableInfo, TSDStyledInfo, TSDDrawableEditor and its subclasses
// (TSDShapeEditor, TSWPShapeEditor, TSDImageEditor, TSDMovieEditor), TSWPShapeInfo:
// the styles of the Style tab
- (Class)editorClass;
- (id)initWithInteractiveCanvasController:(id)controller;
- (void)setInfos:(NSSet *)infos;
- (NSString *)stylePresetKindForInspector;
- (void)stylePresetInspector:(id)inspector didSelectPreset:(id)preset;
- (void)stylePresetInspector:(id)inspector applyPresetAfterRedefine:(id)preset toObject:(id)object;
- (void)stylePresetInspector:(id)inspector removePreset:(id)preset;
- (BOOL)canAddPresetFromSelection;
- (void)addPresetFromSelection:(id)sender;
- (void)redefineTextBoxPresetFromSelection:(id)sender;
- (id)propertyMapForNewPreset;
- (BOOL)displaysInstructionalText;
// TSDConnectionLineInfo, TSDConnectionLinePathSource, TSDConnectionLineAbstractLayout,
// TSDConnectionLineEditor, TSDConnectionLineConnectCommand: connection lines
- (id)connectedFrom;
- (id)connectedTo;
- (void)setConnectedFrom:(id)info;
- (void)setConnectedTo:(id)info;
- (void)computeLayoutInfoGeometry:(id *)geometry andPathSource:(id *)pathSource;
- (double)outsetFrom;
- (double)outsetTo;
- (void)setOutsetFrom:(double)outset;
- (void)setOutsetTo:(double)outset;
- (BOOL)isStraightLine;
- (BOOL)allowsConnections;
- (void)setControlKnobPosition:(NSUInteger)knob toPoint:(CGPoint)point;
+ (id)commandForSettingConnectionLineLayout:(id)layout toType:(int)type;
- (id)initWithConnectionLine:(id)line connectingFrom:(id)from to:(id)to context:(id)context;
// TSDShapeSetLineEndCommand
- (id)initWithShape:(id)shape lineEnd:(id)lineEnd isHeadLineEnd:(BOOL)head;
// TSDShapeStyleSetValueCommand: one property of the style of a shape
- (id)initWithShape:(id)shape property:(int)property boxedValue:(id)value;
// TSWPShapeInfo, TSWPColumn: Shrink Text to Fit, and how small it made the text
- (BOOL)shrinkTextToFit;
- (unsigned long long)scaleTextPercent;
// TSDInfoGeometryCommand
- (id)initWithInfo:(id)info newGeometry:(id)geometry context:(id)context;
// TSDDrawableAspectRatioLockedCommand
- (id)initWithDrawableInfo:(id)info aspectRatioLocked:(BOOL)locked;
// TSDDrawableLockCommand
- (id)initWithDrawableInfo:(id)info lock:(BOOL)lock;
// TSDContainerReorderChildrenCommand
- (id)initWithContainer:(id)container movingChildren:(NSArray *)children toIndexes:(NSIndexSet *)indexes coalesceable:(BOOL)coalesceable objectContext:(id)context;
// TSDContainerRemoveChildrenCommand
- (id)initWithContainer:(id)container removingChildren:(NSArray *)children objectContext:(id)context;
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
- (id)canvasView;
- (void)layoutIfNeeded;
- (id)layoutForInfo:(id)info;
- (void)invalidateComments;
- (id)displayedAnnotation;
- (void)hideDisplayedAnnotation;
- (void)endEditing;
// TSDCanvasEditor
- (id)canvasSelectionWithInfos:(NSSet *)infos;
- (id)canvasSelection;
- (BOOL)canGroupDrawable:(id)info;
- (void)setSelection:(id)selection;
- (id)arrangeInspectorDelegate;
- (void)insertDrawables:(NSArray *)drawables withInsertionContext:(id)context;
- (void)prepareGeometryForInsertingDrawables:(NSArray *)drawables withInsertionContext:(id)context;
- (CGSize)sizeForInsertingMediaOfSize:(CGSize)size;
// TSDDrawableZOrderArranger
- (id)commandToSetZOrderOfInfos:(NSArray *)infos toIndexes:(NSIndexSet *)indexes coalesceable:(BOOL)coalesceable;
// TSDCanvasSelection
+ (id)emptySelection;
- (NSSet *)infos;
// TSDImageFill
- (id)initWithImageData:(id)data technique:(int)technique tintColor:(id)color size:(CGSize)size originalImageData:(id)original;
- (id)tintColor;
- (int)technique;
// TSDMutableImageFill
- (void)setImageData:(id)data;
- (void)setTechnique:(int)technique;
- (void)setScale:(CGFloat)scale;
- (void)setTintColor:(id)color;
// TSDDefaultRenderingObjects: the fills of a theme the Fill menus offer
+ (NSArray *)defaultColorFillsForTheme:(id)theme;
+ (NSArray *)defaultGradientFillsForTheme:(id)theme;
+ (NSArray *)defaultImageFillsForTheme:(id)theme;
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
- (id)movieData;
// TSDImageReplaceCommand
- (id)initWithImageInfo:(id)info imageData:(id)data originalImageData:(id)original instantAlphaPath:(id)path naturalSizeForIAPath:(CGSize)size;
// TSDImageInfo, TSDImageAdjustmentsCommand: the adjustments of a picture
- (id)imageAdjustments;
- (id)initWithImage:(id)info imageAdjustments:(id)adjustments;
// TSWPCommentInfo, TSDCommentStorage
+ (id)commentInfoWithContext:(id)context size:(CGSize)size storage:(id)storage;
- (id)commentStorage;
- (NSDate *)creationDate;
// TSDInsertionContext, TPCanvasEditor
+ (id)nonInteractiveFloatingInsertionContext;
+ (id)dragInsertionContextWithPreferredCenter:(CGPoint)center required:(BOOL)required fromDragToInsertController:(id)controller insertFloating:(BOOL)floating;
- (CGPoint)pDefaultInsertionPoint;
// TSADrawableFactory
- (id)shapeInfoWithType:(int)type preset:(id)preset targetInteractiveCanvasController:(id)controller;
- (id)chartInfoWithType:(id)type stylePresetIndex:(NSUInteger)index drawable:(id)drawable selection:(id)selection;
- (id)tableInfoWithPrototypeIndex:(NSInteger)index stylePreset:(id)preset;
// TSPData
+ (id)dataFromURL:(NSURL *)url context:(id)context;
- (NSString *)filename;
- (BOOL)writeToURL:(NSURL *)url error:(NSError **)error;
// TSDGuideStorage, TSDUserDefinedGuide (see the protocol), TSDGuideCommand: guides
- (NSSet *)guides;
- (int)guideType;
- (id)initWithPosition:(double)position type:(int)type;
- (id)initWithGuideStorage:(id)storage oldStorage:(id)oldStorage mode:(unsigned long long)mode oldGuide:(id)oldGuide newGuide:(id)newGuide;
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
- (NSArray *)paragraphStyles;
+ (NSArray *)swapTuplesForParagraphStyleMutations:(NSDictionary *)mutations forReferencingProperty:(int)property forStyleOwner:(id)owner;
- (id)commandToScaleAllChartFontsBy:(double)factor;
- (id)clamped3DRotationPropertyObject;
// TSCHCommandStyleSwap
- (id)initWithTuples:(NSArray *)tuples;
// TSCH3DLightingPackage
+ (id)packageFromName:(NSString *)name;
// TSCHChartLayout, TSCHChartDrawableLayout
+ (CGSize)legendSizeForChartInfo:(id)chart initialWidth:(CGFloat)width;
+ (id)chartLayoutWithChartInfo:(id)chart;
- (void)layoutForChartBodySize:(CGSize)size;
- (CGRect)chartAreaFrame;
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
- (BOOL)supportsTrendLines;
- (BOOL)supportsErrorBars;
- (BOOL)supportsErrorBarsScatterX;
- (BOOL)isHorizontal;
- (BOOL)supportsGroupedShadows;
- (BOOL)supportsCategoryAxisSeriesNames;
- (BOOL)supportsShowLabelsInFrontOption;
- (BOOL)supportsShadowOffset;
- (float)rotation3DMinX;
- (float)rotation3DMaxX;
- (float)rotation3DMinY;
- (float)rotation3DMaxY;
- (BOOL)supportsBackgroundFill;
// TSCH3DChartType
- (double)minDepthRatio;
- (double)maxDepthRatio;
- (unsigned long long)depthRatioDimension;
- (BOOL)supportsBevels;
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
- (NSUInteger)gridIndexForSeriesDimension:(id)dimension;
// TSCHChartAxis
- (id)axisID;
- (BOOL)isCategory;
// TSCHChartAxisID
- (NSUInteger)ordinal;
// TSCHChartSeriesType
- (NSArray *)legalChartLabelPositions;
- (unsigned int)filterChartLabelPosition:(unsigned int)position forSeries:(id)series;
- (NSArray *)axisTypesForValueLabels;
- (NSArray *)supportedValueLabelsAxisCombinations;
- (BOOL)supportsSeriesFill;
- (BOOL)supportsSeriesStroke;
- (BOOL)supportsSeriesGradientFill;
// TSCHChartAxis, TSCHChartSeries
- (int)gridValueType;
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
+ (BOOL)supportsFormatType:(int)type;
+ (int)labelFormatTypeFromTSUFormatType:(int)type;
- (int)formatType;
- (int)negativeStyle;
- (BOOL)useAccountingStyle;
- (int)fractionAccuracy;
- (void)setFormatType:(int)type;
- (void)setNegativeStyle:(int)style;
- (void)setCurrencyCode:(NSString *)code;
- (void)setUseAccountingStyle:(BOOL)flag;
- (void)setFractionAccuracy:(int)accuracy;
+ (id)numberFormatWithFormatStruct:(IWSCellFormat)format prefixString:(NSString *)prefix suffixString:(NSString *)suffix;
- (BOOL)isCustom;
- (unsigned int)customFormatListKey;
// TSKDocumentRoot, TSTCustomFormatList, TSUCustomFormatWrapper (the custom formats of a document)
- (id)customFormatList;
- (NSArray *)allNumberKeys;
- (id)customFormatWrapperForKey:(unsigned int)key;
- (id)initWithCustomFormat:(IWSCustomFormatDefinition *)format;
- (IWSCustomFormatDefinition *)pointerToTSUCustomFormat;
// TSACommandAddCustomFormat, TSACommandUpdateCustomFormat, TSACommandReplaceCustomFormat
- (id)initWithContext:(id)context customFormat:(id)format forReplacement:(BOOL)forReplacement;
- (id)initWithContext:(id)context customFormat:(id)format customFormatID:(unsigned int)key;
- (id)initWithContext:(id)context customFormat:(id)format replacementFormat:(id)replacement;
// TSTCommandSetAutomaticFormat
- (IWSCellFormat)p_makeADefaultNumberFormat:(IWSCellFormat)format;
// The importer of spreadsheets: ECCurrencyConverter, EITNumberFormatParser,
// EITNumberFormatBranch, EITNumberFormatMapper
+ (id)currencyConverter;
+ (id)parseNumberFormat:(NSString *)code currencyConverter:(id)converter;
- (BOOL)isSupported;
- (BOOL)isDateTime;
- (BOOL)isDuration;
- (BOOL)isText;
- (unsigned long long)branchCount;
- (id)branchAtIndex:(unsigned long long)index;
- (id)conditionValuePairAtBranch:(unsigned long long)index;
- (BOOL)hasCondition;
- (NSString *)formatString;
- (NSString *)prefix;
- (NSString *)suffix;
+ (IWSCustomFormatData)mapCustomNumberFormatData:(id)branch isForChart:(BOOL)isForChart;
// The exporter of spreadsheets: EETNumberFormat, TCNumberFormatUtilities
+ (NSString *)mapCustomNumberFormatStructureToString:(const IWSCustomFormatData *)data formatType:(int)type state:(id)state;
+ (NSString *)mapCustomConditionAndValueToString:(int)conditionType value:(double)value;
+ (id)dateTimeFormatTokenMappings;
+ (NSString *)cleanDateTimeFormatString:(NSString *)format withMappings:(id)mappings;
// TSDShadow
+ (id)shadowWithAngle:(CGFloat)angle offset:(CGFloat)offset radius:(CGFloat)radius opacity:(CGFloat)opacity color:(CGColorRef)color enabled:(BOOL)enabled;
// TSUFormatObject, TSUMutableFormatObject (dates and times, durations)
+ (id)defaultDateFormat;
+ (id)defaultDurationFormat;
- (NSNumber *)durationStyle;
- (NSNumber *)durationUnitLargest;
- (NSNumber *)durationUnitSmallest;
- (NSNumber *)durationUnitsAutomatic;
- (void)setDateFormat:(NSString *)format;
- (void)setTimeFormat:(NSString *)format;
- (void)setDurationStyle:(NSNumber *)style;
- (void)setDurationUnitLargest:(NSNumber *)unit;
- (void)setDurationUnitSmallest:(NSNumber *)unit;
- (void)setDurationUnitsAutomatic:(NSNumber *)flag;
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
- (void)repairMissingSeriesLabelsInMap:(id)storage;
- (void)repairMissingCategoryLabelsInMap:(id)storage;
// TNChartFormulaStorage, TNMutableChartFormulaStorage
- (NSArray *)formulaListForType:(int)type;
- (void)setFormulaList:(NSArray *)formulas forKey:(int)type;
// TNChartFormulaWrapper, TNChartFormulaArgumentCollection, TNChartFormulaArgument
+ (id)emptyChartFormula;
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
// TSCHCommandAddRows, TSCHCommandAddColumns
- (id)initWithChartInfo:(id)info rowRange:(NSRange)range rowName:(NSString *)name;
- (id)initWithChartInfo:(id)info columnRange:(NSRange)range columnName:(NSString *)name;
// TSCHCommandSetScatterFormat, TSCHCommandSetMultiDataSetIndex, TSCHCommandChartApplyPreset
- (id)initWithChartInfo:(id)info scatterFormat:(int)format;
- (id)initWithChartInfo:(id)info multiDataSetIndex:(NSUInteger)index;
- (id)initWithChartInfo:(id)info preset:(id)preset;
// TSCHCommandSetLegendFrame, TSCHCommandSetPieWedgeExplosion
- (id)initWithChartInfo:(id)info legendOffset:(CGPoint)offset legendSize:(CGSize)size;
- (id)initWithChartInfo:(id)info seriesIndexedPieWedgeExplosions:(NSDictionary *)explosions interactiveCanvasController:(id)controller;
// TSCHCommandMutateProperties
+ (id)commandToSetBoxedValue:(id)value forProperty:(int)property onStyleOwner:(id)owner;
+ (id)commandToMutateStyleOwner:(id)owner withPropertyMap:(id)map;
// TSCHFillSetRegistry (the sets of Chart Colors)
+ (id)sharedInstance;
- (NSArray *)colorFillSets;
- (NSArray *)imageFillSets;
- (NSArray *)textureFillSets;
// TSCHFillSet
- (id)commandToApplyToChart:(id)chart context:(id)context;
- (id)fillForSeriesIndex:(NSUInteger)index seriesType:(id)type context:(id)context;
- (NSUInteger)countOfDefinedSeriesForSeriesType:(id)type;
// TSDFill, TSCH3DFill
- (id)convertForChartSeriesType:(id)type context:(id)context;
// TSCH3DFillSetIdentifier
- (NSString *)textureSetID;
- (NSUInteger)seriesIndex;
// TSCHChartStylePreset
- (NSArray *)seriesStyles;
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
// TNCommandSheetInsertDrawables, TNCommandSheetRemoveDrawables
- (id)initWithSheet:(id)sheet drawable:(id)info context:(id)context insertionContext:(id)insertionContext;
- (id)initWithSheet:(id)sheet drawables:(NSArray *)infos atIndex:(NSUInteger)index context:(id)context insertionContext:(id)insertionContext;
- (id)initWithDrawables:(NSSet *)infos onSheet:(id)sheet inContext:(id)context;
// TNCanvasEditor, KNCanvasEditor: the sheet or slide they edit
- (id)p_slideNode;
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
- (void)setTableNameEnabled:(BOOL)flag;
- (BOOL)hasAlternatingRows;
- (id)calcEngine;
- (CFUUIDRef)tableID;
- (unsigned short)numberOfHeaderRows;
- (unsigned short)numberOfHeaderColumns;
- (unsigned short)numberOfFooterRows;
- (IWSCellRange)minPopulatedCellRange;
- (NSString *)tableName;
- (void)chooseUniqueNameInContainer:(id)container forPaste:(BOOL)forPaste;
- (id)tableNameStyle;
- (id)tableNameShapeStyle;
- (BOOL)hasActiveFilters;
- (BOOL)headerRowsFrozen;
- (BOOL)headerColumnsFrozen;
- (id)bandedFillObject;
- (BOOL)hasTableBorder;
- (id)borderStrokeEvenIfNotVisible;
- (BOOL)tableNameBorderEnabled;
- (BOOL)repeatingHeaderRowsEnabled;
- (BOOL)repeatingHeaderColumnsEnabled;
- (id)bodyTextStyle;
- (unsigned long long)presetID;
- (NSArray *)rowHeights;
- (NSArray *)columnWidths;
- (BOOL)repeatingHeaderRowsEnabled;
// TSTCommandSetRepeatingHeaderEnabled (Pages)
- (id)initWithTableInfo:(id)info enableRepeatingHeader:(BOOL)flag inDirection:(int)direction context:(id)context;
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
- (id)initWithFormulaPredicate:(id)predicate;
- (id)predicate;
// TSTFormulaPredicate: the condition of a filter rule or of a rule of
// conditional highlighting
- (id)initWithPredicateType:(int)type arg1:(IWSPredicateArgument)arg1 arg2:(IWSPredicateArgument)arg2 qualifier1:(int)qualifier1 qualifier2:(int)qualifier2 argumentCellReference:(IWSCellReference)cell hostCell:(IWSCellID)host;
- (int)predicateType;
- (int)qualifier1;
- (int)qualifier2;
- (IWSPredicateArgument *)predicateArg1atHostCoordinate:(IWSCellID)host;
- (IWSPredicateArgument *)predicateArg2atHostCoordinate:(IWSCellID)host;
// TSTConditionalStyleSet, TSTConditionalStyleRule
- (id)initWithContext:(id)context rules:(NSArray *)rules;
- (NSArray *)rules;
- (id)initWithPredicate:(id)predicate cellStyle:(id)cellStyle textStyle:(id)textStyle;
- (id)cellStyle;
- (id)textStyle;
// TMAConditionalStyleCellStyleInspectorPaneController,
// TMAConditionalStyleRuleInspectorPaneController: the styles that the
// inspector offers for rules, and the one it gives a new rule of each kind
+ (NSDictionary *)namedStyleMap;
+ (NSDictionary *)defaultStyleMap;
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
- (int)tableRowsBehavior;
- (id)widthHeightCache;
- (void)validateFittingWidthsForRegion:(id)region;
- (double)strokeHeightOfGridRow:(unsigned int)row beginColumn:(unsigned int)begin endColumn:(unsigned int)end;
- (double)strokeWidthOfGridColumn:(unsigned int)column beginRow:(unsigned int)begin endRow:(unsigned int)end;
// TSTWidthHeightCache: the sizes that the content of each row and column needs
- (double)getFitHeightForRow:(unsigned short)row;
- (double)getFitWidthForCol:(unsigned char)column;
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
- (id)initWithStorage:(id)storage;
- (BOOL)requiresRichText;
// TSTEditingState: the text that the cell editor starts with
- (id)storageForCellID:(IWSCellID)cellID;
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
// TSTCommentHosting: the cell of a comment
- (IWSCellID)cellID;
// The commands
- (id)initWithTableInfo:(id)tableInfo newCell:(id)cell cellID:(IWSCellID)cellID;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection desiredAutomaticState:(BOOL)automatic;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection desiredFormatType:(int)type desiredFormatIsGenericNumber:(BOOL)generic forceExplicit:(BOOL)explicit;
- (BOOL)moreThanMaxUniqueChoices;
- (id)initWithTableInfo:(id)tableInfo rowOrColumn:(int)direction atIndex:(unsigned short)index count:(unsigned short)count toSize:(double)size;
- (id)initWithTableInfo:(id)tableInfo rowOrColumn:(int)direction atIndex:(unsigned short)index toSize:(double)size;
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
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection base:(unsigned char)base;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection basePlaces:(unsigned char)places;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection baseUseMinusSign:(BOOL)flag;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection desiredFormatType:(int)type;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection desiredFormat:(IWSCellFormat)format;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection multipleChoiceListFormat:(IWSPopUpMenuFormat)format initialValue:(int)initialValue emptyCellIDsArray:(NSArray *)cellIDs;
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
- (id)initWithTableInfo:(id)tableInfo region:(id)region style:(id)style;
- (id)initWithTableInfo:(id)tableInfo rowOrColumn:(int)direction atIndex:(unsigned short)index count:(unsigned short)count before:(BOOL)before size:(double)size allowHorizontalAutosize:(BOOL)autosize;
- (NSRange)computeInsertionRange;
- (id)initWithTableInfo:(id)tableInfo rowOrColumn:(int)direction indicesToRemove:(NSIndexSet *)indexes allowHorizontalAutosize:(BOOL)autosize;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection action:(int)action setSelection:(BOOL)setSelection;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection fill:(id)fill context:(id)context;
- (id)initWithTableInfo:(id)tableInfo rowOrColumn:(int)direction newFreezeState:(BOOL)frozen;
- (id)initWithTableInfo:(id)tableInfo borderEnabled:(BOOL)flag context:(id)context;
- (id)initWithTableInfo:(id)tableInfo tableName:(NSString *)name stylePropertyMap:(id)map context:(id)context;
- (id)initWithTableInfo:(id)tableInfo fontName:(NSString *)name preserveFace:(BOOL)preserveFace context:(id)context;
- (id)initWithTableInfo:(id)tableInfo scaleFactor:(double)factor resizeRichTextCells:(BOOL)resize context:(id)context;
- (id)initWithTableInfo:(id)tableInfo enableRepeatingHeader:(BOOL)flag inDirection:(int)direction context:(id)context;
- (id)initWithTableInfo:(id)tableInfo presetIndex:(unsigned long long)index clearAndApply:(BOOL)clear forceClearAndApplyFlag:(BOOL)force context:(id)context;
- (id)initWithTableInfo:(id)tableInfo selection:(id)selection conditionalStyleSet:(id)set context:(id)context;
- (id)initWithTableInfo:(id)tableInfo rule:(id)rule atIndex:(NSUInteger)index inFilter:(NSUInteger)filter;
// TSUNumberFormat, TSUNumberFormatter, TSUFormatObject
+ (id)numberFormatFromFormatStruct:(IWSCellFormat)format;
- (id)initWithTSUFormatFormatStruct:(IWSCellFormat)format;
- (NSString *)currencyCode;
+ (NSString *)currencySymbolForCurrencyCode:(NSString *)code;
+ (NSArray *)availableCurrencyCodes;
- (NSString *)formatName;
- (unsigned short)base;
- (unsigned short)basePlaces;
- (BOOL)baseUseMinusSign;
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
- (NSString *)printerID;
- (NSString *)paperID;
- (BOOL)isPrintingAllSheets;
- (void)setPrintingAllSheets:(BOOL)flag;
// TNSheet
- (double)contentScale;
- (BOOL)inPortraitPageOrientation;
- (BOOL)isAutofitOn;
- (long long)startPageNumber;
- (BOOL)isUsingStartPageNumber;
- (IWSPrintMargins)printMargins;
- (double)pageHeaderInset;
- (double)pageFooterInset;
- (NSArray *)tableInfos;
- (NSArray *)headerStorages;
- (NSArray *)footerStorages;
- (void)addChildInfo:(id)info;
// TSUMacPrintUtilities
+ (NSString *)paperNameWithPrinterID:(NSString *)printerID paperID:(NSString *)paperID;
+ (NSString *)paperIDForPageSize:(CGSize)size printerID:(NSString *)printerID;
// TNMacPrintView, TNRenderingExporter, TNPageController: File > Print
- (id)exporter;
- (void)setRenderingAllSheets:(BOOL)flag;
- (id)pageController;
- (void)setSheet:(id)sheet;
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
- (void)setActiveSheet:(id)sheet;
// TNMacTabNavigatorViewController: the tab bar
- (id)dwc;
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
// TSTTableEditor: editing the selected cell, as Return begins it
- (void)p_beginEditingCellWithText:(NSString *)text ignoreExplicitTextFormat:(BOOL)ignore selectedRange:(NSRange)range;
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
- (id)initWithSheet:(id)sheet pageOrder:(int)order context:(id)context;
- (id)initWithSheet:(id)sheet startPageNumber:(long long)number context:(id)context;
- (id)initWithSheet:(id)sheet enableUsingStartPageNumber:(BOOL)flag context:(id)context;
- (id)initWithSheet:(id)sheet printMargins:(IWSPrintMargins)margins context:(id)context;
- (id)initWithSheet:(id)sheet headerInset:(double)header footerInset:(double)footer context:(id)context;
- (id)initWithPrinterID:(NSString *)printerID paperID:(NSString *)paperID pageSize:(CGSize)size context:(id)context;
@end

@interface NSObject (TSelection)
// TSDInteractiveCanvasController, TSDEditorController
- (id)editorController;
- (NSArray *)currentEditors;
- (void)setSelection:(id)selection onModel:(id)model withFlags:(NSUInteger)flags;
- (BOOL)shouldAutoscrollToSelectionAfterLayout;
- (void)setShouldAutoscrollToSelectionAfterLayout:(BOOL)flag;
// TSWPEditingController, TSDCanvasEditor and their selections
- (id)selection;
- (NSSet *)infos;
- (void)setSelectionToInfos:(NSSet *)infos;
// TSDMacAnnotationPopoverController: the comment it shows
- (id)annotation;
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
- (NSUInteger)pageIndexFromCanvasPoint:(CGPoint)point;
- (NSUInteger)pageCount;
- (NSUInteger)pageIndexForCharIndex:(NSUInteger)index forceLayout:(BOOL)force;
- (NSUInteger)pageIndexForAnchoredCharIndex:(NSUInteger)index forceLayout:(BOOL)force;
- (void)withPageLayoutAtIndex:(NSUInteger)index executeBlock:(void (^)(id pageLayout))block;
- (BOOL)okToAnchorDrawable:(id)info toPageIndex:(NSUInteger)index;
// TPPageLayout, TSWPColumn: the columns of the body text of a page
- (id)bodyLayout;
- (NSRange)anchoredRange;
- (CGRect)frameBounds;
// TSWPStorage, in Pages
- (NSUInteger)sectionIndexForCharIndex:(NSUInteger)index;
- (BOOL)supportsColumnStyles;
- (double)bodyWidth;
// TPCanvasEditor
- (id)commandForDeletingDrawables:(NSSet *)infos withTextCommands:(NSMutableArray *)textCommands forSelectionRange:(NSRange)range doNotSelect:(BOOL)doNotSelect selectionBehavior:(id *)behavior;
- (BOOL)canSetObjectPlacementType:(int)type forInfos:(NSArray *)infos;
- (void)setObjectPlacementType:(int)type forInfos:(NSArray *)infos;
- (BOOL)canSetTextWrapType:(int)type forInfos:(NSArray *)infos;
- (void)setTextWrapType:(int)type forInfos:(NSArray *)infos;
- (NSInteger)textWrapTypeForInfos:(NSArray *)infos;
- (BOOL)canSetTextWrapMarginForInfos:(NSArray *)infos;
- (void)setTextWrapMargin:(double)margin forInfos:(NSArray *)infos;
- (double)textWrapMarginForInfos:(NSArray *)infos;
- (BOOL)canSetTextWrapFitTypeForInfos:(NSArray *)infos;
- (void)setTextWrapFitType:(long long)type forInfos:(NSArray *)infos;
- (long long)textWrapFitTypeForInfos:(NSArray *)infos;
- (BOOL)canSetTextWrapAlphaForInfos:(NSArray *)infos;
- (void)setTextWrapAlpha:(double)alpha forInfos:(NSArray *)infos;
- (double)textWrapAlphaForInfos:(NSArray *)infos;
- (id)sectionEditingController;
// TPInteractiveCanvasController: the inspector of the window, and its view
// state
- (BOOL)macInspectorHidden;
- (NSString *)macSelectedInspectorSwitchSegmentIdentifier;
- (void)archivedViewState:(id)viewState setSelectedInspectorSwitchSegmentIdentifier:(NSString *)identifier;
// TPDrawablePositioner: the size Insert gives an item at the insertion point
- (id)initWithCanvasEditor:(id)editor;
- (CGRect)boundsByFittingDrawable:(id)info;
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
- (int)footnoteKind;
- (int)footnoteFormat;
- (int)footnoteNumbering;
- (long long)footnoteGap;
- (BOOL)autoHyphenation;
- (BOOL)useLigatures;
- (BOOL)showCTMarkup;
- (BOOL)showCTDeletions;
// TPChangeCTVisibilityCommand: Markup, Markup Without Deletions, Final
- (id)initWithDocumentRoot:(id)root selection:(id)selection markupVisible:(BOOL)markup deletionsVisible:(BOOL)deletions;
// TPSection
- (id)pageMasterForType:(int)type;
- (BOOL)pageMasterFirstPageHidesHeaderFooter;
- (BOOL)inheritPreviousHeaderFooter;
- (unsigned int)sectionPageNumberKind;
- (unsigned int)sectionPageNumberStart;
- (BOOL)pageMasterFirstPageDifferent;
- (BOOL)pageMasterEvenOddPagesDifferent;
// TPPageMaster
- (id)headerFooter:(int)type fragmentAtIndex:(int)index;
- (NSArray *)masterDrawables;
- (NSUInteger)countOfMasterDrawables;
- (id)section;
// TPDocumentRoot, TPDrawablesZOrder, TPPageController: section masters
- (BOOL)pageMastersAllowDrawable:(id)drawable;
- (id)drawablesZOrder;
- (NSUInteger)drawableCount;
- (id)masterDrawableProviderForPageIndex:(NSUInteger)index;
// TPInsertMasterDrawablesCommand, TPRemoveMasterDrawablesCommand,
// TPInsertDrawablesCommand, TPRemoveDrawablesCommand, TPDrawableDocSetupZOrderArranger
- (id)initWithContext:(id)context masterDrawableProvider:(id)master drawables:(NSArray *)drawables drawableIndex:(NSUInteger)index;
- (id)initWithContext:(id)context masterDrawableProvider:(id)master drawables:(NSArray *)drawables;
- (id)initWithDocumentRoot:(id)root drawables:(NSArray *)drawables pageIndex:(NSUInteger)index zOrder:(NSUInteger)zOrder;
- (id)initWithDocumentRoot:(id)root drawables:(NSSet *)drawables;
- (id)initWithCanvasEditor:(id)editor masterDrawableProvider:(id)master;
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
// TPMoveDrawablesAttachedCommand,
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
// TPDocumentHyphenationCommand, TPDocumentLigaturesCommand
- (id)initWithDocumentRoot:(id)root shouldHyphenate:(BOOL)flag;
- (id)initWithDocumentRoot:(id)root useLigatures:(BOOL)flag;
- (id)initWithStorage:(id)storage selection:(id)selection;
// TPChangeFootnoteKindCommand, TPChangeFootnoteFormatCommand,
// TPChangeFootnoteNumberingCommand, TPChangeFootnoteSpacingCommand
- (id)initWithDocumentRoot:(id)root kind:(int)kind;
- (id)initWithDocumentRoot:(id)root format:(int)format;
- (id)initWithDocumentRoot:(id)root numbering:(int)numbering;
- (id)initWithDocumentRoot:(id)root footnoteSpacing:(long long)spacing;
// TPDocumentRoot, TPTOCController
- (id)tocController;
- (BOOL)enabled;
- (void)p_buildTOCData;
// TSWPInsertTOCCommand, TSWPTOCSettings, TSWPTOCAttachment, TSWPTOCInfo,
// TSWPTOCEntryData
- (id)initWithStorage:(id)storage selection:(id)selection tocSettings:(id)settings withScope:(int)scope;
- (void)setScope:(int)scope;
- (int)scope;
- (id)tocSettings;
- (NSSet *)paragraphStylesShownInTOC;
- (BOOL)showInTOCForParagraphStyle:(id)style;
- (id)entryStyleForParagraphStyle:(id)style;
- (void)addIndexedStyle:(id)style withEntryStyle:(id)entryStyle showInTOC:(BOOL)show;
// TSWPModifyTOCSettingsForTOCInfoCommand
- (id)initWithTOCInfo:(id)info tocSettings:(id)settings;
- (id)initWithTOCInfo:(id)info coalesceable:(BOOL)coalesceable paragraphStyles:(NSSet *)styles stylesheet:(id)stylesheet propertyMap:(id)map;
- (id)tocInfo;
- (NSArray *)tocEntries;
- (NSString *)heading;
@end

@interface NSObject (TKeynote)
// KNDocumentRoot, KNShow, KNSlideTree, KNTheme
- (id)show;
- (id)slideTree;
- (NSArray *)slideNodes;
- (id)rootSlideNode;
- (id)slideNodeWithUniqueIdentifier:(NSString *)identifier;
- (BOOL)containsMasterWithName:(NSString *)name;
- (void)changeShowSizeTo:(CGSize)size;
- (id)recording;
- (double)autoplayTransitionDelay;
- (double)autoplayBuildDelay;
// KNShowCommandProvider
- (id)initWithShow:(id)show;
- (id)commandToSetShowMode:(NSNumber *)mode;
- (id)commandToSetShowTransitionDelay:(NSNumber *)delay;
- (id)commandToSetShowBuildDelay:(NSNumber *)delay;
- (id)commandToSetSoundtrack:(id)soundtrack;
- (id)soundtrack;
- (NSArray *)media;
- (void)setMedia:(NSArray *)media;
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
- (BOOL)isCollapsed;
- (BOOL)hasChildren;
// KNCommandShowInsertSlide
- (id)initWithShow:(id)show slideNode:(id)node parent:(id)parent childIndex:(NSUInteger)index;
// KNSlide, KNCommandSlideNodeSetProperty
- (id)note;
- (id)initWithSlideNode:(id)node property:(NSString *)property value:(id)value;
// KNAbstractSlide (KNSlide, KNMasterSlide)
- (id)master;
- (BOOL)isSlideNumberVisible;
- (id)titlePlaceholder;
- (id)bodyPlaceholder;
- (id)slideNumberPlaceholder;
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
- (id)commandToAddMotionPathBasedOnShape:(id)shape toInfo:(id)info;
- (BOOL)isObjectVisible;
- (id)userDefinedGuideStorage;
// KNMasterSlide
- (BOOL)slideObjectsLayerWithMaster;
- (id)commandToChangeSlideObjectsLayersWithMastersTo:(NSNumber *)flag;
// KNAbstractSlide, KNMasterSlide, KNCommandSlideSetPlaceholdersForTags: the tags of placeholders
- (NSDictionary *)placeholdersForTags;
- (NSString *)tagForInfo:(id)info;
- (id)infoForTag:(NSString *)tag;
- (NSString *)tagforNewPlaceholderInfo:(id)info;
- (id)initWithAbstractSlide:(id)slide placeholdersForTags:(NSDictionary *)tags;
- (void)setShouldBePropagated:(BOOL)flag;
// KNCommandSlideReapplyMaster, KNCanvasSelection
- (id)initWithContext:(id)context slideNodes:(NSSet *)nodes;
- (id)initWithContext:(id)context selection:(id)selection;
- (id)initWithInfos:(NSSet *)infos andContainer:(id)container;
// KNMacPlaybackExitPasswordController
+ (BOOL)requiresPasswordToExit;
+ (BOOL)passwordExists;
+ (void)setPassword:(NSString *)password;
// TMADocument: Optimize Movies for iOS
- (void)p_upgradeIncompatibleMovieInfosFromEnumerator:(NSEnumerator *)enumerator fromEntireDocument:(BOOL)entireDocument requiredCompatibilityLevel:(long long)level askToProceed:(BOOL)ask shouldAllowUndo:(BOOL)undoable warnIfNone:(BOOL)warn withSynchronousWaiting:(BOOL)wait completionHandler:(void (^)(BOOL upgraded))handler;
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
- (NSSet *)inspectableAttributes;
- (id)animationInfo;
- (NSArray *)customAttributes;
- (NSDictionary *)customAttributeDefaults;
- (id)valueForAttributeKey:(NSString *)key;
- (id)commandToSetValue:(id)value forCustomAttributeKey:(NSString *)key;
- (id)directionMenu;
- (NSArray *)directions;
- (NSArray *)localizedDirections;
+ (NSString *)localizedStringForDirection:(NSUInteger)direction shortVersion:(BOOL)shortVersion;
- (id)commandToSetDirection:(NSUInteger)direction;
- (NSUInteger)actionRotationDirection;
- (id)commandToSetActionRotationDirection:(long long)direction;
- (NSUInteger)actionAcceleration;
- (id)commandToSetActionAcceleration:(long long)acceleration;
- (double)actionScale;
- (id)commandToSetActionScale:(double)scale;
- (double)actionOpacity;
- (id)commandToSetActionOpacity:(double)opacity;
- (double)actionRotationAngle;
- (id)commandToSetActionRotationAngle:(double)degrees;
- (id)ghostInfo;
- (id)commandToMoveActionMotionPathEndPointByDelta:(CGPoint)delta;
- (id)actionMotionPathSource;
- (id)commandToSetMotionPathSource:(id)pathSource;
- (NSUInteger)startOffset;
- (NSUInteger)endOffset;
- (id)commandToSetStartOffset:(NSUInteger)offset;
- (id)commandToSetEndOffset:(NSUInteger)offset;
- (BOOL)isActive;
- (id)build;
- (NSArray *)buildChunks;
- (NSArray *)activeBuildChunks;
- (long long)canMoveBuildChunk:(id)chunk toIndex:(NSUInteger)index;
- (id)commandToMoveBuildChunk:(id)chunk toIndex:(NSUInteger)index;
// KNTransition, KNTransitionCommandProvider, KNAnimationInfo
- (id)transition;
- (NSString *)localizedTransitionName;
- (id)initWithSlideNode:(id)node;
- (id)commandToSetTransitionDirection:(NSNumber *)direction;
- (id)commandToSetTransitionColor:(id)color;
// KNSlideTreeEditor, KNSlideCollectionSelection
+ (NSUInteger)defaultMaxSlideDepth;
- (id)slideNodeToEdit;
- (void)setCollapsedPropertyTo:(BOOL)collapsed onSlideNodes:(id)nodes includeDescendants:(BOOL)descendants;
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
- (BOOL)isShowingPresenterNotes;
- (void)showOrHidePresenterNotes:(id)sender;
- (id)interactiveCanvasControllerForModel:(id)model;
// KNMacDocumentWindowController, KNMacPlaybackPresentationController, KNPlaybackController
- (BOOL)isPlayingShow;
- (id)playbackPresentationController;
- (id)playbackController;
- (id)currentSlideNode;
// KNRenderingExporter, KNMovieExportPreset
- (void)setPrintingSelectedSlides:(BOOL)selected;
- (void)setSelectedSlideNodes:(NSSet *)nodes;
- (id)initWithPresetIdentifier:(int)identifier;
- (id)initWithVideoCodec:(NSString *)codec maxVideoSize:(CGSize)size;
// TSUPair
+ (id)pairWithFirst:(id)first second:(id)second;
// KNMacAbstractScriptingSlide, KNMacScriptingSlide
+ (id)scriptingSlideWithNode:(id)node container:(id)document;
- (id)presenterNotes;
// The commands
- (id)initWithMasterSlide:(id)master masterName:(NSString *)name;
- (id)initWithSlideNode:(id)node drawable:(id)info;
- (id)initWithSlideNode:(id)node drawables:(NSArray *)infos atIndex:(long long)index forDrag:(BOOL)forDrag;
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
- (id)p_cellStyle;
- (int)p_formatTypeForScriptFormatValue:(id)value;
- (id)p_scriptFormatValueForCell:(id)cell;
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
- (id)p_imageInfoWithSourceURL:(NSURL *)url context:(id)context theme:(id)theme error:(NSError **)error;
- (NSArray *)scriptAllItems;
- (NSArray *)scriptAllCharts;
- (NSArray *)scriptAllTables;
- (NSArray *)scriptAllGroups;
// TMAFillInspectorUtilities
+ (long long)fillTypeForFill:(id)fill;
+ (id)fillByCoercingFill:(id)fill toFillType:(unsigned long long)type theme:(id)theme;
// TMAScriptUtilities
+ (id)scriptingDocumentWindowControllerForDocumentRoot:(id)documentRoot;
+ (BOOL)getPoint:(CGPoint *)point forScriptValue:(id)value;
+ (id)scriptValueForPoint:(CGPoint)point;
// Cocoa Scripting: NSScriptTypeDescription and NSScriptListTypeDescription
// (the type of a key), NSScriptObjectSpecifier (the type of what it names)
- (BOOL)isList;
- (id)initWithElementTypeDescription:(id)type;
- (id)elementTypeDescription;
// NSScriptComplexTypeDescription: a type that is any of several
- (NSArray *)alternativeTypeDescriptions;
- (id)_typeDescription;
- (id)_moreCompleteVariantOfTypeDescription:(id)type;
// Cocoa Scripting: NSScriptSuiteRegistry, NSScriptDeclaredRecordTypeDescription
- (id)_typeDescriptionForName:(NSString *)name suiteName:(NSString *)suiteName isValid:(BOOL *)valid;
- (id)fieldDescriptionForAppleEventCode:(FourCharCode)code;
// Cocoa Scripting: NSScriptClassDescription (a property or element of the
// class or its superclasses, or of a subclass if asked)
- (id)_propertyDescriptionForAppleEventCode:(FourCharCode)code checkSubclasses:(BOOL)checkSubclasses;
// NSScriptAttributeDescription: the property's name in the dictionary
- (NSString *)firstPresentableName;
@end

// Methods whose names system frameworks also use, with other types. Cast to
// these protocols to call them.

@protocol TSSStyle
- (id)valueForProperty:(int)property;
- (void)setName:(NSString *)name;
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

@protocol TSCH3DVector
- (id)initWithX:(float)x y:(float)y z:(float)z w:(float)w;
- (float)x;
- (float)y;
- (float)z;
- (float)w;
- (float)valueForDimension:(unsigned long long)dimension;
@end

@protocol TSDInfoGeometry
- (CGPoint)position;
- (void)setPosition:(CGPoint)position;
- (CGPoint)center;
@end

@protocol TSDLayoutGeometry
- (CGAffineTransform)transform;
@end

@protocol TSDBezierPath
- (void)transformUsingAffineTransform:(CGAffineTransform)transform;
@end

@protocol TSDUserDefinedGuide
- (double)position;
@end

@protocol TSDGradient
- (CGFloat)opacity;
@end

@protocol TSDImageFill
- (CGFloat)scale;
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

@protocol TSWPDateTimeSmartField
- (NSRange)range;
- (NSDate *)date;
- (void)setDate:(NSDate *)date;
- (long long)dateStyle;
- (long long)timeStyle;
@end

@protocol KNSlideNode
- (NSUInteger)depth;
@end

@protocol KNSlideCollectionSelection
- (NSSet *)slideNodes;
@end

// KNShow, KNSoundtrack
@protocol KNShow
- (int)mode;
- (void)setMode:(int)mode;
@end

@protocol KNBuild
- (double)duration;
- (double)delay;
- (id)attributes;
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

@protocol TSWPLayout
- (NSArray *)columns;
@end

@protocol TSWPListLabelGeometry
- (double)scale;
- (double)baselineOffset;
- (BOOL)scaleWithText;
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
- (NSArray *)scriptDateFields;
- (id)iwsDocumentRoot;
- (NSValue *)iwsRangeValue;
- (id)iwsValueForProperty:(int)property;
- (void)iwsSetValue:(id)value forProperty:(int)property;
- (NSArray *)iwsRunsOfProperties:(NSArray *)properties;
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

@protocol TSDImageAdjustments
- (double)exposure;
- (double)saturation;
- (double)contrast;
- (double)highlights;
- (double)shadows;
- (double)sharpness;
- (double)denoise;
- (double)temperature;
- (double)tint;
- (double)bottomLevel;
- (double)topLevel;
- (BOOL)enhance;
// TSDMutableImageAdjustments
- (void)setExposure:(double)value;
- (void)setSaturation:(double)value;
- (void)setContrast:(double)value;
- (void)setHighlights:(double)value;
- (void)setShadows:(double)value;
- (void)setSharpness:(double)value;
- (void)setDenoise:(double)value;
- (void)setTemperature:(double)value;
- (void)setTint:(double)value;
- (void)setBottomLevel:(double)value;
- (void)setTopLevel:(double)value;
- (void)setEnhance:(BOOL)flag;
@end

@protocol TNSheet
- (void)setName:(NSString *)name;
- (int)pageOrder;
@end
