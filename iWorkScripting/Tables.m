//
//  Tables.m
//  Tables and their cells, in every iWork app.
//
//  The apps' own dictionary has tables, ranges, cells, rows and columns with
//  the basic properties. This adds:
//  - formulas that can be set, and values that keep their type (dates,
//    booleans) and leave the format of their cell alone;
//  - formulas with their references written as coordinates;
//  - value, formula and formatted value of a whole range, row or column as
//    lists, read or written in one event and undone in one step;
//  - bold, italic, underline and strikethrough of cells;
//  - cell borders;
//  - the details of cell formats (decimal places, currency, date format,
//    slider range, pop-up menu items, …);
//  - hidden rows and columns, merged ranges, comments on cells;
//  - whether a table shows its name and has alternating rows;
//  - "make new row" and "make new column" with properties, with data, and
//    outside a tell block;
//  - Autofill ("fill down" and the others), "paste style", and "sort" by
//    several columns.
//
//  iWork's scripting objects for the cells of a table (TMAScriptCellWrapper
//  and the others, all TMAScriptCellRangeWrapper) hold the table's proxy and
//  a cell range. Its setters for formatting select the range and then ask
//  the table editor to do what the inspector would. Here the commands are
//  made directly, with a selection object that is only used to name the
//  cells, so the selection the user sees stays where it is and no window is
//  needed. Some of iWork's setters are replaced for the same reason.
//
#import "iWorkScripting.h"

_Static_assert(offsetof(IWSCellFields, formula) == 0x50, "TSTCell layout");
_Static_assert(offsetof(IWSCellFields, currentFormat) == 0xa0, "TSTCell layout");

enum { IWSRows = 0, IWSColumns = 1 };

#pragma mark Tables, ranges and commands

static id IWSTableInfo(id range)
{
    return [[range tableInfoProxy] tableInfo];
}

static id IWSTableModel(id range)
{
    return [IWSTableInfo(range) tableModel];
}

static id IWSSelectionForRange(id tableInfo, IWSCellRange cellRange)
{
    return [[NSClassFromString(@"TSTTableSelection") alloc] initWithTableModel:[tableInfo tableModel] andCellRange:cellRange];
}

// Names the cells of the range for a command. It never becomes the selection.
static id IWSSelection(id range)
{
    return IWSSelectionForRange(IWSTableInfo(range), [range cellRange]);
}

static void IWSPerform(id tableInfo, id command)
{
    if (command) IWSEnqueue(IWSDocumentRoot(tableInfo), command);
}

// Some of iWork's commands leave the cells that they changed selected. This
// runs a block and puts the selection of the table back as it was.
static void IWSKeepingSelection(id tableInfo, void (^block)(void))
{
    id editingState = [tableInfo editingState], selection = [editingState selection];
    block();
    if (selection && ![selection isEqual:[editingState selection]]) [(id)editingState setSelection:selection];
}

static BOOL IWSCanChange(id range)
{
    if (![[range tableInfoProxy] isLocked]) return YES;
    IWSFail(errAEEventFailed, @"The table is locked.");
    return NO;
}

static BOOL IWSIsRow(id range)
{
    return [range isKindOfClass:NSClassFromString(@"TMAScriptRowWrapper")];
}

static BOOL IWSIsColumn(id range)
{
    return [range isKindOfClass:NSClassFromString(@"TMAScriptColumnWrapper")];
}

static id IWSRangeWrapper(id proxy, IWSCellRange cellRange)
{
    return [NSClassFromString(@"TMAScriptCellRangeWrapper") rangeWrapperWithTableInfoProxy:proxy cellRange:cellRange];
}

static id IWSCellWrapper(id proxy, NSUInteger row, NSUInteger column)
{
    IWSCellID cellID = { (unsigned short)row, (unsigned char)column, 0 };
    return [[NSClassFromString(@"TMAScriptCellWrapper") alloc] initWithTableInfoProxy:proxy cellID:cellID];
}

static id IWSFirstCellWrapper(id range)
{
    if ([range isKindOfClass:NSClassFromString(@"TMAScriptCellWrapper")]) return range;
    IWSCellID origin = [range cellRange].origin;
    return IWSCellWrapper([range tableInfoProxy], origin.row, origin.column);
}

// Lists of values are answered as descriptors: in a list Cocoa would turn
// NSNull into null, and there is nothing else it takes for missing value.
static NSAppleEventDescriptor *IWSDescriptor(id value)
{
    if ([value isKindOfClass:[NSAppleEventDescriptor class]]) return value;
    if ([value isKindOfClass:[NSString class]]) return [NSAppleEventDescriptor descriptorWithString:value];
    if ([value isKindOfClass:[NSDate class]]) {
        LongDateTime seconds = (LongDateTime)floor([value timeIntervalSinceReferenceDate] + 0.5) + 3061152000LL;
        // Seconds since 1904 in the local time zone, the way AppleScript counts them.
        seconds += [[NSTimeZone localTimeZone] secondsFromGMTForDate:value];
        return [NSAppleEventDescriptor descriptorWithDescriptorType:typeLongDateTime bytes:&seconds length:sizeof(seconds)];
    }
    if ([value isKindOfClass:[NSNumber class]]) {
        if (CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return [NSAppleEventDescriptor descriptorWithBoolean:[value boolValue]];
        double number = [value doubleValue];
        return [NSAppleEventDescriptor descriptorWithDescriptorType:typeIEEE64BitFloatingPoint bytes:&number length:sizeof(number)];
    }
    if ([value isKindOfClass:[NSArray class]]) {
        NSAppleEventDescriptor *list = [NSAppleEventDescriptor listDescriptor];
        for (id item in value) [list insertDescriptor:IWSDescriptor(item) atIndex:0];
        return list;
    }
    return [NSAppleEventDescriptor descriptorWithTypeCode:'msng'];
}

static BOOL IWSIsMissingValue(id value)
{
    if (!value || value == [NSNull null]) return YES;
    return [value isKindOfClass:[NSAppleEventDescriptor class]] && [value typeCodeValue] == 'msng';
}

// What a script sent, when Cocoa left it a descriptor (it does for a list
// with missing value in it). nil for what can't be in a cell.
static id IWSObjectForDescriptor(NSAppleEventDescriptor *descriptor)
{
    switch ([descriptor descriptorType]) {
        case typeAEList: {
            NSMutableArray *list = [NSMutableArray array];
            for (NSInteger i = 1; i <= [descriptor numberOfItems]; i++) {
                id item = IWSObjectForDescriptor([descriptor descriptorAtIndex:i]);
                if (!item) return nil;
                [list addObject:item];
            }
            return list;
        }
        case typeType:
        case typeNull:
            return [descriptor descriptorType] == typeNull || [descriptor typeCodeValue] == 'msng' ? [NSNull null] : nil;
        case typeTrue:
        case typeFalse:
        case typeBoolean:
            return [NSNumber numberWithBool:[descriptor booleanValue]];
        case typeLongDateTime: {
            LongDateTime seconds = 0;
            [[descriptor data] getBytes:&seconds length:sizeof(seconds)];
            NSDate *date = [NSDate dateWithTimeIntervalSinceReferenceDate:seconds - 3061152000.0];
            return [date dateByAddingTimeInterval:-[[NSTimeZone localTimeZone] secondsFromGMTForDate:[date dateByAddingTimeInterval:-[[NSTimeZone localTimeZone] secondsFromGMTForDate:date]]]];
        }
    }
    NSAppleEventDescriptor *number = [descriptor coerceToDescriptorType:typeIEEE64BitFloatingPoint];
    if (number && [descriptor descriptorType] != typeUnicodeText && [descriptor descriptorType] != typeUTF8Text && [descriptor descriptorType] != typeChar) {
        double value = 0;
        [[number data] getBytes:&value length:sizeof(value)];
        return @(value);
    }
    return [descriptor stringValue];
}

static BOOL IWSIsBoolean(id value)
{
    return [value isKindOfClass:[NSNumber class]] && CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID();
}

#pragma mark Cells

// TSTCell has no methods for its content; iWork reads the fields.
static IWSCellFields *IWSFields(id cell)
{
    static ptrdiff_t offset;
    if (!offset) offset = ivar_getOffset(class_getInstanceVariable(NSClassFromString(@"TSTCell"), "mPrivate"));
    return (IWSCellFields *)((char *)(__bridge void *)cell + offset);
}

// A copy of the model's cell, after the calculation engine has caught up.
static id IWSCell(id cellWrapper)
{
    id cell = nil;
    [cellWrapper p_getCell:&cell];
    return cell;
}

static id IWSFirstCell(id range)
{
    return IWSCell(IWSFirstCellWrapper(range));
}

// The model keeps a date as the moment in GMT that reads like the date shown
// in the cell; scripts get the moment in the local time zone that reads so.
static NSDate *IWSScriptDate(NSDate *modelDate)
{
    NSTimeZone *zone = [NSTimeZone localTimeZone];
    NSDate *date = [modelDate dateByAddingTimeInterval:-[zone secondsFromGMTForDate:modelDate]];
    return [modelDate dateByAddingTimeInterval:-[zone secondsFromGMTForDate:date]];
}

static NSDate *IWSModelDate(NSDate *scriptDate)
{
    return [scriptDate dateByAddingTimeInterval:[[NSTimeZone localTimeZone] secondsFromGMTForDate:scriptDate]];
}

#pragma mark Pop-up menus

// A pop-up menu cell holds the number of the chosen item of the
// TSTPopUpMenuModel in its format. Item 0 is usually an empty one, "None".
enum { IWSPopUpItemNone = 0, IWSPopUpItemBoolean, IWSPopUpItemString, IWSPopUpItemDate, IWSPopUpItemNumber };

static id IWSPopUpMenuModel(id cell)
{
    IWSCellFields *fields = IWSFields(cell);
    return fields->currentFormat.type == IWSFormatTypePopUpMenu ? fields->currentFormat.multipleChoiceList.data : nil;
}

static id IWSPopUpMenuItem(id model, NSUInteger index)
{
    if (index >= [[model choices] count]) return nil;
    switch ([model valueTypeOfItemAtIndex:index]) {
        case IWSPopUpItemNone: return nil;
        case IWSPopUpItemBoolean: return [NSNumber numberWithBool:[model booleanAtIndex:index]];
        case IWSPopUpItemDate: return IWSScriptDate([model dateAtIndex:index]);
        case IWSPopUpItemNumber: return @([model numberAtIndex:index]);
    }
    return [model displayStringAtIndex:index];
}

static NSArray *IWSPopUpMenuItems(id model)
{
    if (!model) return nil;
    NSMutableArray *items = [NSMutableArray array];
    for (NSUInteger i = 0; i < [[model choices] count]; i++) {
        id item = IWSPopUpMenuItem(model, i);
        if (item) [items addObject:item];
    }
    return items;
}

static NSUInteger IWSPopUpMenuIndexOfItem(id model, id value)
{
    for (NSUInteger i = 0; i < [[model choices] count]; i++) {
        id item = IWSPopUpMenuItem(model, i);
        if (item ? [item isEqual:value] : IWSIsMissingValue(value)) return i;
        if ([value isKindOfClass:[NSString class]] && [[model displayStringAtIndex:i] isEqualToString:value]) return i;
    }
    return NSNotFound;
}

// Chooses an item of the cell's menu. cell is a copy of the one in the table.
static void IWSChoosePopUpMenuIndex(id cellWrapper, id cell, NSUInteger index)
{
    IWSCellFields *fields = IWSFields(cell);
    fields->valueType = IWSCellValueNumber;
    fields->value.number = index;
    id tableInfo = IWSTableInfo(cellWrapper);
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandSetCell") alloc] initWithTableInfo:tableInfo newCell:cell cellID:[cellWrapper cellRange].origin]);
}

#pragma mark Values

static id IWSCellValue(id cell)
{
    if (!cell) return nil;
    IWSCellFields *fields = IWSFields(cell);
    id popUpMenu = IWSPopUpMenuModel(cell);
    if (popUpMenu && fields->valueType == IWSCellValueNumber) return IWSPopUpMenuItem(popUpMenu, (NSUInteger)fields->value.number);
    switch (fields->valueType) {
        case IWSCellValueNumber:
        case IWSCellValueDuration:
            return @(fields->value.number);
        case IWSCellValueBoolean:
            return [NSNumber numberWithBool:fields->value.number != 0];
        case IWSCellValueString:
            return [fields->value.string.string copy];
        case IWSCellValueDate:
            return fields->value.date ? IWSScriptDate(fields->value.date) : nil;
        case IWSCellValueRichText:
            return [[[fields->richTextPayload storage] string] copy];
    }
    return nil;
}

static BOOL IWSWritingCoordinates;

// The formula as the formula bar has it, where a cell is called by the
// headers of its column and row if they have text ("Rent Jan"); or with
// every cell called by its coordinates ("B2", "Costs::B2"), which is what the
// formula bar would show if no header had any text. Both can be given back
// to a cell as its formula.
static NSString *IWSCellFormulaText(id cellWrapper, BOOL coordinates)
{
    id cell = IWSCell(cellWrapper);
    if (!cell || !IWSFields(cell)->formula) return nil;
    id formula = [NSClassFromString(@"TSTFormula") formulaForCell:cell atCellID:[cellWrapper cellRange].origin inTable:IWSTableInfo(cellWrapper)];
    // References are named after headers unless the configuration of
    // tables, which is the app's and not a document's, says otherwise.
    id configuration = [NSClassFromString(@"TSTConfiguration") sharedTableConfiguration];
    BOOL wasDisabled = [configuration disableImplicitNaming];
    NSString *text = nil;
    @try {
        if (coordinates) [configuration setDisableImplicitNaming:YES];
        IWSWritingCoordinates = coordinates;
        text = [formula formulaDetokenizedText];
    }
    @finally {
        IWSWritingCoordinates = NO;
        [configuration setDisableImplicitNaming:wasDisabled];
    }
    return text ? [@"=" stringByAppendingString:text] : nil;
}

// Without header names a reference to a whole row is written as the number
// of the row, "2", which typed into a formula is the number 2. "2:2" is the
// row.
@interface IWSReferenceNode : NSObject
@end

@implementation IWSReferenceNode

- (id)formulaPlainText
{
    NSString *text = ZKOrig(id);
    if (!IWSWritingCoordinates || ![text length]) return text;
    IWSRangeReference reference = [self rangeReference];
    if (reference.topLeft.column != 0xff || reference.topLeft.row == 0xffff) return text;
    NSRange table = [text rangeOfString:@"::" options:NSBackwardsSearch];
    NSString *rows = table.length ? [text substringFromIndex:NSMaxRange(table)] : text;
    return [rows rangeOfString:@":"].length ? text : [NSString stringWithFormat:@"%@:%@", text, rows];
}

+ (void)load
{
    IWSAddMethods("IWSReferenceNode", "TSTReferenceNode");
}

@end

static NSString *IWSCellFormula(id cellWrapper)
{
    return IWSCellFormulaText(cellWrapper, NO);
}

// What the text would become if it were typed into the cell.
static id IWSCellFromText(id cellWrapper, NSString *text)
{
    id cell = [[NSClassFromString(@"TSTCell") alloc] init];
    NSAttributedString *string = [[NSAttributedString alloc] initWithString:text];
    [IWSTableInfo(cellWrapper) updateCell:cell atCellID:[cellWrapper cellRange].origin fromAttributedString:string andTextTableBlock:nil pasteSource:0 pasteAsPlainTextRules:NO];
    return cell;
}

// A number as it would be typed into a cell: with as many digits as it
// takes to tell it from every other number, and the decimal separator of
// the user's locale.
static NSString *IWSTextForNumber(NSNumber *number)
{
    double value = [number doubleValue];
    NSString *text = nil;
    for (int digits = 15; digits <= 17; digits++) {
        text = [NSString stringWithFormat:@"%.*g", digits, value];
        if ([text doubleValue] == value) break;
    }
    NSString *separator = [[NSLocale currentLocale] objectForKey:NSLocaleDecimalSeparator];
    return separator ? [text stringByReplacingOccurrencesOfString:@"." withString:separator] : text;
}

// The format that the cell was given, as against one it has taken from its
// content (TSUFormatType; automatic for the latter).
static int IWSExplicitFormatType(id cell)
{
    enum { IWSCurrentFormatIsExplicit = 0x10 };
    IWSCellFields *fields = cell ? IWSFields(cell) : NULL;
    return fields && (fields->explicitFormatFlags & IWSCurrentFormatIsExplicit) ? fields->currentFormat.type : IWSFormatTypeAutomatic;
}

// A cell with the currency format keeps it when a number is typed into it,
// and so does one with the duration format. iWork's setter gives the number
// the automatic format instead. Here the cell is made as typing would leave
// it, a copy of the one in the table, and is then given the exact number and
// the format the cell had. A duration is a number of seconds. Returns nil if
// the copy didn't come out as a number.
static id IWSCellWithNumber(id cellWrapper, id cell, double number)
{
    IWSCellFields *fields = IWSFields(cell);
    IWSCellFormat format = fields->currentFormat;
    unsigned int formatID = fields->currentFormatID, explicitFlags = fields->explicitFormatFlags;
    // Typing over the copy rids it of a formula and of what came with it.
    NSAttributedString *zero = [[NSAttributedString alloc] initWithString:@"0"];
    [IWSTableInfo(cellWrapper) updateCell:cell atCellID:[cellWrapper cellRange].origin fromAttributedString:zero andTextTableBlock:nil pasteSource:0 pasteAsPlainTextRules:NO];
    if (fields->formula || (fields->valueType != IWSCellValueNumber && fields->valueType != IWSCellValueDuration)) return nil;
    fields->valueType = format.type == IWSFormatTypeDuration ? IWSCellValueDuration : IWSCellValueNumber;
    fields->value.number = number;
    fields->currentFormat = format;
    fields->currentFormatID = formatID;
    fields->explicitFormatFlags = explicitFlags;
    return cell;
}

static void IWSClearCells(id range)
{
    id tableInfo = IWSTableInfo(range);
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandDeleteCellContents") alloc] initWithTableInfo:tableInfo selection:IWSSelection(range)]);
}

// The author of new comments: the name in the General preferences, as one of
// the document's authors.
static id IWSAnnotationAuthor(id documentRoot)
{
    Class authors = NSClassFromString(@"TSKAnnotationAuthor");
    NSString *name = [authors defaultAuthorName];
    if (![name length]) name = NSFullUserName();
    id storage = [documentRoot annotationAuthorStorage];
    id author = [storage authorWithName:name];
    if (!author) {
        author = [[authors alloc] initWithContext:[documentRoot context] name:name color:[storage nextAuthorColor]];
        IWSEnqueue(documentRoot, [[NSClassFromString(@"TSKAddAnnotationAuthorCommand") alloc] initWithDocumentRoot:documentRoot annotationAuthor:author]);
    }
    return author;
}

#pragma mark Lists of cells

// A row or column answers with a list of its cells' values, any other range
// with a list of rows, each a list.
static id IWSCollect(id range, id (^valueOfCell)(id cellWrapper))
{
    IWSCellRange cellRange = [range cellRange];
    id proxy = [range tableInfoProxy];
    BOOL flat = IWSIsRow(range) || IWSIsColumn(range);
    NSMutableArray *list = [NSMutableArray arrayWithCapacity:cellRange.size.rows];
    for (NSUInteger row = 0; row < cellRange.size.rows; row++) {
        NSMutableArray *items = flat ? list : [NSMutableArray arrayWithCapacity:cellRange.size.columns];
        for (NSUInteger column = 0; column < cellRange.size.columns; column++) {
            @autoreleasepool {
                id value = valueOfCell(IWSCellWrapper(proxy, cellRange.origin.row + row, cellRange.origin.column + column));
                [items addObject:value ?: [NSNull null]];
            }
        }
        if (!flat) [list addObject:items];
    }
    return IWSDescriptor(list);
}

static BOOL IWSContainsList(NSArray *list)
{
    for (id item in list) if ([item isKindOfClass:[NSArray class]]) return YES;
    return NO;
}

// Turns what a script gave for a range into rows of the range's shape: one
// value for every cell, a list for a row or a column, or a list of rows.
// Returns nil, with the script error set, if it doesn't fit.
static NSArray *IWSRowsForRange(id range, id value)
{
    IWSCellRange cellRange = [range cellRange];
    NSUInteger rowCount = cellRange.size.rows, columnCount = cellRange.size.columns;
    NSMutableArray *rows = [NSMutableArray array];
    if ([value isKindOfClass:[NSAppleEventDescriptor class]]) {
        value = IWSObjectForDescriptor(value);
        if (!value) return IWSFail(errAECoercionFail, @"A cell's value must be a number, text, a date, a boolean or missing value.");
    }
    if (![value isKindOfClass:[NSArray class]]) {
        NSMutableArray *row = [NSMutableArray array];
        for (NSUInteger i = 0; i < columnCount; i++) [row addObject:value ?: [NSNull null]];
        for (NSUInteger i = 0; i < rowCount; i++) [rows addObject:row];
        return rows;
    }
    if (IWSContainsList(value)) {
        for (id row in value) {
            if (![row isKindOfClass:[NSArray class]]) return IWSFail(errAECoercionFail, @"Every item of a list of rows must be a list.");
            if ([row count] > columnCount) return IWSFail(errAEEventFailed, @"The list has more columns than the range.");
        }
        [rows setArray:value];
    } else if (rowCount == 1 || IWSIsRow(range)) {
        if ([value count] > columnCount) return IWSFail(errAEEventFailed, @"The list has more items than the range has columns.");
        [rows addObject:value];
    } else if (columnCount == 1 || IWSIsColumn(range)) {
        for (id item in value) [rows addObject:@[item]];
    } else {
        return IWSFail(errAECoercionFail, @"The values for a range of several rows and columns must be a list of rows, each a list.");
    }
    if ([rows count] > rowCount) return IWSFail(errAEEventFailed, @"The list has more rows than the range.");
    return rows;
}

// One undo step, however many cells. The commands are left to wait for the
// group to close (no cell is set twice, so none needs to see the one
// before): performed one at a time they take some 15 ms each, most of it
// the table catching up after every one.
static void IWSSetCells(id range, NSArray *rows, void (^setCell)(id cellWrapper, id value))
{
    IWSCellID origin = [range cellRange].origin;
    id proxy = [range tableInfoProxy];
    id controller = [IWSDocumentRoot(IWSTableInfo(range)) commandController];
    NSScriptCommand *command = [NSScriptCommand currentCommand];
    [controller openGroup];
    [rows enumerateObjectsUsingBlock:^(NSArray *items, NSUInteger row, BOOL *stopRows) {
        [items enumerateObjectsUsingBlock:^(id value, NSUInteger column, BOOL *stop) {
            @autoreleasepool {
                setCell(IWSCellWrapper(proxy, origin.row + row, origin.column + column), value);
            }
            if ([command scriptErrorNumber]) *stop = *stopRows = YES;
        }];
    }];
    [controller closeGroup];
}

static BOOL IWSIsCellValue(id value)
{
    return IWSIsMissingValue(value) || [value isKindOfClass:[NSString class]] || [value isKindOfClass:[NSNumber class]] || [value isKindOfClass:[NSDate class]];
}

static BOOL IWSIsFormula(id value)
{
    return [value isKindOfClass:[NSString class]] && [value hasPrefix:@"="];
}

#pragma mark Text style and cell style

static id IWSTextStyleValue(id range, int property)
{
    id value = @([[range p_textStyle] intValueForProperty:property]);
    return value == [NSNull null] ? nil : value;
}

// The command behind the format bar and the inspector, for properties of the
// text style or of the cell style.
static void IWSStyleCells(id range, void (^fill)(id map))
{
    if (!IWSCanChange(range)) return;
    id map = [NSClassFromString(@"TSSPropertyMap") propertyMap];
    fill(map);
    id tableInfo = IWSTableInfo(range);
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandStyleCells") alloc] initWithTableInfo:tableInfo selection:IWSSelection(range) properties:map context:[tableInfo context]]);
}

static NSNumber *IWSCodeForValue(int value, const FourCharCode *codes, int count)
{
    return @(codes[value >= 0 && value < count ? value : 0]);
}

static int IWSValueForCode(id code, const FourCharCode *codes, int count)
{
    for (int i = 0; i < count; i++) if (codes[i] == [code unsignedIntValue]) return i;
    return -1;
}

static const FourCharCode IWSUnderlineCodes[] = { 'noUT', 'sngl', 'dubl' };
static const FourCharCode IWSStrikethroughCodes[] = { 'noSU', 'sStk', 'dStk' };

#pragma mark Borders

// The bits of a table style's stroke presets: which edges of the selection
// a border command draws.
enum {
    IWSEdgeTop = 1, IWSEdgeBottom = 2, IWSEdgeLeft = 4, IWSEdgeRight = 8,
    IWSEdgeInnerHorizontal = 16, IWSEdgeInnerVertical = 32,
    IWSEdgeOutside = IWSEdgeTop | IWSEdgeBottom | IWSEdgeLeft | IWSEdgeRight,
};

static NSString * const IWSBorderColorKey = @"strokeColor";
static NSString * const IWSBorderWidthKey = @"strokeWidth";
static NSString * const IWSBorderTypeKey = @"strokeType";

static BOOL IWSStrokeIsVisible(id stroke)
{
    return stroke && stroke != [NSNull null] && ![stroke isNullStroke] && [(id <TSDStroke>)stroke width] > 0;
}

// The line drawn at one edge of a cell, as the layout has resolved it from
// the cell, its neighbor and the table style. nil if there is none.
static id IWSStrokeOfCell(id tableInfo, NSUInteger row, NSUInteger column, int edge)
{
    IWSCellID cellID = { (unsigned short)row, (unsigned char)column, 0 };
    id top = nil, left = nil, bottom = nil, right = nil;
    [[tableInfo masterLayout] strokesForCellID:cellID top:&top left:&left bottom:&bottom right:&right];
    id stroke = edge == IWSEdgeTop ? top : edge == IWSEdgeBottom ? bottom : edge == IWSEdgeLeft ? left : right;
    return IWSStrokeIsVisible(stroke) ? stroke : nil;
}

static id IWSStrokeOfRange(id range, int edge)
{
    id tableInfo = IWSTableInfo(range);
    IWSCellRange cellRange = [range cellRange];
    NSUInteger row = cellRange.origin.row, column = cellRange.origin.column;
    // The layout hears of changes at the end of the event; make it catch up.
    [[tableInfo masterLayout] validate];
    switch (edge) {
        case IWSEdgeBottom:
            return IWSStrokeOfCell(tableInfo, row + cellRange.size.rows - 1, column, IWSEdgeBottom);
        case IWSEdgeRight:
            return IWSStrokeOfCell(tableInfo, row, column + cellRange.size.columns - 1, IWSEdgeRight);
        case IWSEdgeInnerHorizontal:
            return cellRange.size.rows > 1 ? IWSStrokeOfCell(tableInfo, row, column, IWSEdgeBottom) : nil;
        case IWSEdgeInnerVertical:
            return cellRange.size.columns > 1 ? IWSStrokeOfCell(tableInfo, row, column, IWSEdgeRight) : nil;
    }
    return IWSStrokeOfCell(tableInfo, row, column, edge);
}

static FourCharCode IWSStrokeType(id stroke)
{
    id pattern = [(id <TSDStroke>)stroke pattern];
    Class patterns = NSClassFromString(@"TSDStrokePattern");
    if ([pattern isEqual:[patterns shortDashPattern]]) return 'dshs';
    if ([pattern isEqual:[patterns longDashPattern]]) return 'dshl';
    if ([pattern isRoundDash]) return 'IWrd';
    if ([pattern isDash]) return 'dshm';
    return 'sold';
}

static id IWSPatternForStrokeType(FourCharCode type)
{
    Class patterns = NSClassFromString(@"TSDStrokePattern");
    switch (type) {
        case 'sold': return [patterns solidPattern];
        case 'dshs': return [patterns shortDashPattern];
        case 'dshm': return [patterns mediumDashPattern];
        case 'dshl': return [patterns longDashPattern];
        case 'IWrd': return [patterns roundDashPattern];
    }
    return nil;
}

static NSDictionary *IWSBorderForStroke(id stroke)
{
    if (!stroke) return nil;
    NSColor *color = IWSColorFromModel([(id <TSDStroke>)stroke color]) ?: [NSColor blackColor];
    return @{ IWSBorderColorKey: color, IWSBorderWidthKey: @(round([(id <TSDStroke>)stroke width] * 1000) / 1000), IWSBorderTypeKey: @(IWSStrokeType(stroke)) };
}

static id IWSBorderOfRange(id range, int edge)
{
    if (edge != IWSEdgeOutside) return IWSBorderForStroke(IWSStrokeOfRange(range, edge));
    // The outside border has a value when the four sides are alike.
    NSDictionary *border = IWSBorderForStroke(IWSStrokeOfRange(range, IWSEdgeTop));
    for (int side = IWSEdgeBottom; side <= IWSEdgeRight; side <<= 1) {
        NSDictionary *other = IWSBorderForStroke(IWSStrokeOfRange(range, side));
        if (border != other && ![border isEqual:other]) return nil;
    }
    return border;
}

// The stroke for a border record. What the record leaves out comes from the
// line that is there now, or is a solid black line one point wide. Returns
// nil, with the script error set, for a bad record.
static id IWSStrokeForBorder(NSDictionary *border, id current)
{
    id color = [border objectForKey:IWSBorderColorKey], width = [border objectForKey:IWSBorderWidthKey], type = [border objectForKey:IWSBorderTypeKey];
    if (color && ![color isKindOfClass:[NSColor class]]) return IWSFail(errAECoercionFail, @"The stroke color of a border must be a color.");
    if (width && (![width isKindOfClass:[NSNumber class]] || [width doubleValue] < 0 || [width doubleValue] > 100)) {
        return IWSFail(errAECoercionFail, @"The stroke width of a border must be a number of points between 0 and 100.");
    }
    id pattern = type ? IWSPatternForStrokeType([type unsignedIntValue]) : [(id <TSDStroke>)current pattern];
    CGFloat points = width ? [width doubleValue] : current ? [(id <TSDStroke>)current width] : 1;
    Class strokes = NSClassFromString(@"TSDStroke");
    if ((type && [type unsignedIntValue] == 'noST') || points == 0) return [strokes emptyStroke];
    if (type && !pattern) return IWSFail(errAECoercionFail, @"The stroke type of a border is not one of the stroke types.");
    id modelColor = color ? IWSModelColor(color) : [(id <TSDStroke>)current color];
    if (!modelColor) modelColor = IWSModelColor([NSColor blackColor]);
    return [strokes strokeWithColor:modelColor width:points cap:[(id <TSDStroke>)current cap] join:[(id <TSDStroke>)current join] pattern:pattern ?: [NSClassFromString(@"TSDStrokePattern") solidPattern]];
}

// The border command takes the edges as the index of one of the table
// style's stroke presets (the grid of buttons in the Cell inspector).
static NSUInteger IWSStrokePresetForEdges(id tableModel, unsigned int edges)
{
    id tableStyle = [tableModel tableStyle];
    NSUInteger count = [[(id <TSSStyle>)tableStyle valueForProperty:TSTTableStrokePresetList] count];
    for (NSUInteger i = 0; i < count; i++) if ([tableStyle maskForStrokePreset:i] == edges) return i;
    return NSNotFound;
}

static void IWSSetBorderOfRange(id range, int edge, id border)
{
    if (!IWSCanChange(range)) return;
    id stroke = [NSClassFromString(@"TSDStroke") emptyStroke];
    if (!IWSIsMissingValue(border)) {
        if (![border isKindOfClass:[NSDictionary class]]) {
            IWSFail(errAECoercionFail, @"A border is a record with stroke color, stroke width and stroke type, or missing value for no border.");
            return;
        }
        stroke = IWSStrokeForBorder(border, IWSStrokeOfRange(range, edge == IWSEdgeOutside ? IWSEdgeTop : edge));
        if (!stroke) return;
    }
    id tableInfo = IWSTableInfo(range);
    NSUInteger preset = IWSStrokePresetForEdges([tableInfo tableModel], edge);
    if (preset == NSNotFound) {
        IWSFail(errAEEventFailed, @"The table's style doesn't allow this border to be changed.");
        return;
    }
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandApplyCellBorderStroke") alloc] initWithTableInfo:tableInfo selection:IWSSelection(range) presetIndex:preset context:[tableInfo context] stroke:stroke]);
}

#pragma mark Formats

static IWSCellFormat IWSFormat(id range)
{
    IWSCellFormat format;
    bzero(&format, sizeof(format));
    id cell = IWSFirstCell(range);
    if (cell) format = IWSFields(cell)->currentFormat;
    return format;
}

static BOOL IWSFormatHasDecimals(int type)
{
    return type >= IWSFormatTypeNumber && type <= IWSFormatTypeScientific;
}

static BOOL IWSFormatIsControl(int type)
{
    return type == IWSFormatTypeStepper || type == IWSFormatTypeSlider;
}

static id IWSNumberFormat(IWSCellFormat format)
{
    return [NSClassFromString(@"TSUNumberFormat") numberFormatFromFormatStruct:format];
}

static id IWSFormatObject(IWSCellFormat format)
{
    return [[NSClassFromString(@"TSUFormatObject") alloc] initWithTSUFormatFormatStruct:format];
}

// Format commands are made with the table, the cells and one more value.
static void IWSFormatCells(id range, id (^command)(id tableInfo, id selection))
{
    if (!IWSCanChange(range)) return;
    id tableInfo = IWSTableInfo(range);
    IWSPerform(tableInfo, command(tableInfo, IWSSelection(range)));
}

// A detail of a format (its decimal places, its currency) is set in the
// cells of a range that have that kind of format, each keeping its own: in a
// column of amounts under a heading the amounts stay currency and the
// heading stays text. kind answers what a cell is to the detail, or nil if
// the detail isn't for it; the cells of a column that are the same to it,
// one below another, get one command. NO if it was for none of the cells.
static BOOL IWSFormatCellsOfKind(id range, id (^kind)(IWSCellFormat format, int valueType), id (^command)(id tableInfo, id selection, IWSCellFormat format, id kind))
{
    if (!IWSCanChange(range)) return YES;
    id tableInfo = IWSTableInfo(range), proxy = [range tableInfoProxy];
    IWSCellRange cells = [range cellRange];
    __block BOOL found = NO;
    IWSPerformGrouped(IWSDocumentRoot(tableInfo), ^{
        for (NSUInteger column = 0; column < cells.size.columns; column++) {
            id runKind = nil;
            IWSCellFormat runFormat;
            NSUInteger start = 0;
            for (NSUInteger row = 0; row <= cells.size.rows; row++) {
                id cellKind = nil;
                IWSCellFormat format;
                bzero(&format, sizeof(format));
                format.type = IWSFormatTypeAutomatic;
                if (row < cells.size.rows) {
                    id cell = IWSCell(IWSCellWrapper(proxy, cells.origin.row + row, cells.origin.column + column));
                    if (cell) format = IWSFields(cell)->currentFormat;
                    cellKind = kind(format, cell ? IWSFields(cell)->valueType : IWSCellValueEmpty);
                }
                if (runKind && ![runKind isEqual:cellKind]) {
                    IWSCellRange run = { { (unsigned short)(cells.origin.row + start), (unsigned char)(cells.origin.column + column), 0 }, { 1, (unsigned short)(row - start) } };
                    IWSPerform(tableInfo, command(tableInfo, IWSSelectionForRange(tableInfo, run), runFormat, runKind));
                    found = YES;
                    runKind = nil;
                }
                if (cellKind && !runKind) {
                    runKind = cellKind;
                    runFormat = format;
                    start = row;
                }
            }
        }
    });
    return found;
}

// The details of a number format are for the cells that have a format with
// decimals, and for those with no format of their own that hold a number or
// nothing, which get the plain number format.
static BOOL IWSFormatNumberCells(id range, id (^command)(id tableInfo, id selection, int type))
{
    BOOL found = IWSFormatCellsOfKind(range, ^id(IWSCellFormat format, int valueType) {
        if (IWSFormatHasDecimals(format.type)) return @(format.type);
        BOOL holdsNumber = valueType == IWSCellValueEmpty || valueType == IWSCellValueNumber;
        return (format.type == IWSFormatTypeAutomatic || format.type == 0) && holdsNumber ? @(IWSFormatTypeNumber) : nil;
    }, ^id(id tableInfo, id selection, IWSCellFormat format, id kind) {
        return command(tableInfo, selection, [kind intValue]);
    });
    if (!found) IWSFail(errAEEventFailed, @"None of the cells holds a number or has a number format.");
    return found;
}

// The cells that have one type of format, or NO and an error.
static BOOL IWSFormatCellsOfType(id range, int type, NSString *name, id (^command)(id tableInfo, id selection, IWSCellFormat format))
{
    BOOL found = IWSFormatCellsOfKind(range, ^id(IWSCellFormat format, int valueType) {
        return format.type == type ? (id)[NSData dataWithBytes:&format length:sizeof(format)] : nil;
    }, ^id(id tableInfo, id selection, IWSCellFormat format, id kind) {
        return command(tableInfo, selection, format);
    });
    if (!found) IWSFail(errAEEventFailed, @"Set the format of the cells to %@ first.", name);
    return found;
}

// The cells of the range that hold a duration, as a TSTCellRegion; nil if
// there are none. Only the cells that have something in them are looked at.
static id IWSDurationCells(id range)
{
    IWSCellRange cellRange = [range cellRange], populated = [IWSTableModel(range) minPopulatedCellRange];
    if (populated.origin.row == 0xffff || populated.origin.column == 0xff) return nil;
    NSUInteger top = MAX(cellRange.origin.row, populated.origin.row), left = MAX(cellRange.origin.column, populated.origin.column);
    NSUInteger bottom = MIN(cellRange.origin.row + cellRange.size.rows, populated.origin.row + populated.size.rows);
    NSUInteger right = MIN(cellRange.origin.column + cellRange.size.columns, populated.origin.column + populated.size.columns);
    id proxy = [range tableInfoProxy], region = nil;
    for (NSUInteger row = top; row < bottom; row++) {
        for (NSUInteger column = left; column < right; column++) {
            @autoreleasepool {
                id cell = IWSCell(IWSCellWrapper(proxy, row, column));
                if (!cell || IWSFields(cell)->valueType != IWSCellValueDuration) continue;
                IWSCellRange one = { { (unsigned short)row, (unsigned char)column, 0 }, { 1, 1 } };
                Class regions = NSClassFromString(@"TSTCellRegion");
                region = region ? [regions region:region addingRange:one] : [regions regionFromRange:one];
            }
        }
    }
    return region;
}

enum { IWSDecimalPlacesAutomatic = 253 };

static const FourCharCode IWSNegativeStyleCodes[] = { 'NSmi', 'NSrd', 'NSpa', 'NSrp' };
static const FourCharCode IWSFractionAccuracyCodes[] = { 'FAd1', 'FAd2', 'FAd3', 'FAh2', 'FAh4', 'FAh8', 'FA16', 'FA10', 'FA1C' };
static const unsigned char IWSFractionAccuracies[] = { 0xff, 0xfe, 0xfd, 2, 4, 8, 16, 10, 100 };
static const FourCharCode IWSDurationUnitCodes[] = { 'DUwk', 'DUdy', 'DUhr', 'DUmn', 'DUsc', 'DUms' };
static const FourCharCode IWSDurationStyleCodes[] = { 'DSno', 'DSsh', 'DSlg' };

static NSNumber *IWSCodeForDurationUnit(int unit)
{
    for (int i = 0; i < 6; i++) if (unit == 1 << i) return @(IWSDurationUnitCodes[i]);
    return nil;
}

// The table's TSTMergeRegionMap. The data store has no method for it.
static id IWSMergedRanges(id tableModel)
{
    id dataStore = [tableModel dataStore];
    Ivar ivar = class_getInstanceVariable([dataStore class], "mMergedCellRanges");
    return ivar ? object_getIvar(dataStore, ivar) : nil;
}

#pragma mark Changing a table without selecting it

// iWork's setters of a table's name and of its number of rows, columns,
// header rows and footer rows, of the colors and font of cells, and its
// commands that add, remove, merge and sort, select the table or the cells
// in the window and then have the window's table editor do what the menu
// command would. That shows the table's sheet or slide, and the user's
// selection is lost; and a window that still has the editor of the table
// that was selected before (it gets the new one as the run loop turns) makes
// the change to that other table. Here the commands are made for the table
// itself, as the editor makes them.

// What TSTCommandSetNumberOfHeadersOrFooters changes.
enum { IWSHeaderRows = 1, IWSHeaderColumns = 2, IWSFooterRows = 3 };
enum { IWSMostHeaders = 5 };
enum { IWSMergeCells = 0, IWSUnmergeCells = 1 };

static NSUInteger IWSCountOf(id tableModel, int direction)
{
    return [[tableModel valueForKey:direction == IWSRows ? @"numberOfRows" : @"numberOfColumns"] unsignedIntegerValue];
}

static NSUInteger IWSMostOf(int direction)
{
    id configuration = [NSClassFromString(@"TSTConfiguration") sharedTableConfiguration];
    return [[configuration valueForKey:direction == IWSRows ? @"maxNumberOfRows" : @"maxNumberOfColumns"] unsignedIntegerValue];
}

// Does a merged range go across the line before row (or column) index?
static BOOL IWSMergeCrosses(id tableModel, int direction, NSUInteger index)
{
    id iterator = [IWSMergedRanges(tableModel) iterator];
    while ([iterator hasNextMergeRegion]) {
        IWSCellRange merged = [iterator nextMergeRegion];
        NSUInteger first = direction == IWSRows ? merged.origin.row : merged.origin.column;
        NSUInteger count = direction == IWSRows ? merged.size.rows : merged.size.columns;
        if (first < index && index < first + count) return YES;
    }
    return NO;
}

// Commands that are performed, and undone, as one.
static id IWSCommandGroup(id tableInfo, NSArray *commands)
{
    id group = [[NSClassFromString(@"TSKCommandGroup") alloc] initWithContext:[[tableInfo tableModel] context]];
    for (id command in commands) [group addCommand:command];
    return group;
}

static id IWSSetNumberOfHeaders(id tableInfo, int kind, NSUInteger number)
{
    return [[NSClassFromString(@"TSTCommandSetNumberOfHeadersOrFooters") alloc] initWithTableInfo:tableInfo operatingOn:kind number:number];
}

// Rows added next to a row that has cells merged across it have the same
// cells merged, as they do in the window; columns likewise.
static NSArray *IWSRepeatedMerges(id tableInfo, int direction, NSUInteger source, NSRange added)
{
    NSMutableArray *commands = [NSMutableArray array];
    id iterator = [IWSMergedRanges([tableInfo tableModel]) iterator];
    while ([iterator hasNextMergeRegion]) {
        IWSCellRange merged = [iterator nextMergeRegion];
        BOOL across = direction == IWSRows ? merged.size.rows == 1 && merged.origin.row == source : merged.size.columns == 1 && merged.origin.column == source;
        if (!across) continue;
        for (NSUInteger index = added.location; index < NSMaxRange(added); index++) {
            if (direction == IWSRows) merged.origin.row = (unsigned short)index;
            else merged.origin.column = (unsigned char)index;
            [commands addObject:[[NSClassFromString(@"TSTCommandMergeUnmergeCells") alloc] initWithTableInfo:tableInfo selection:IWSSelectionForRange(tableInfo, merged) action:IWSMergeCells setSelection:NO]];
        }
    }
    return commands;
}

// Adds count rows (or columns) before or after the one at index, as Add Row
// Above and the others do: they are header rows if that row is one, footer
// rows if it is one of those, and as high as it is. Answers the index of the
// first of them, or NSNotFound with the error set if the table can't have
// them.
static NSUInteger IWSAddRows(id tableProxy, int direction, NSUInteger index, NSUInteger count, BOOL before)
{
    id tableInfo = [tableProxy tableInfo], model = [tableInfo tableModel];
    NSUInteger total = IWSCountOf(model, direction);
    NSUInteger headers = direction == IWSRows ? [model numberOfHeaderRows] : [model numberOfHeaderColumns];
    NSUInteger footers = direction == IWSRows ? [model numberOfFooterRows] : 0;
    NSString *problem = nil;
    if (total + count > IWSMostOf(direction)) {
        problem = [NSString stringWithFormat:direction == IWSRows ? @"A table can have at most %lu rows." : @"A table can have at most %lu columns.", (unsigned long)IWSMostOf(direction)];
    } else if (index < headers && headers + count > IWSMostHeaders) {
        problem = direction == IWSRows ? @"A table can have at most 5 header rows." : @"A table can have at most 5 header columns.";
    } else if (index >= total - footers && footers + count > IWSMostHeaders) {
        problem = @"A table can have at most 5 footer rows.";
    }
    if (problem) {
        IWSFail(errAEEventFailed, @"%@", problem);
        return NSNotFound;
    }
    id beside = direction == IWSRows ? [tableProxy objectInScriptRowsAtIndex:index] : [tableProxy objectInScriptColumnsAtIndex:index];
    double size = [[beside valueForKey:direction == IWSRows ? @"scriptHeight" : @"scriptWidth"] doubleValue];
    BOOL autosize = direction == IWSRows || [[NSClassFromString(@"TSTConfiguration") sharedTableConfiguration] allowHorizontalAutoresize];
    id insert = [[NSClassFromString(@"TSTCommandInsertColumnsOrRows") alloc] initWithTableInfo:tableInfo rowOrColumn:direction atIndex:index count:count before:before size:size allowHorizontalAutosize:autosize];
    NSRange added = [insert computeInsertionRange];
    IWSPerform(tableInfo, IWSCommandGroup(tableInfo, [@[insert] arrayByAddingObjectsFromArray:IWSRepeatedMerges(tableInfo, direction, index, added)]));
    return added.location;
}

// Removes rows (or columns), as Delete Row does: header and footer rows
// among them leave the table with fewer. NO, with the error set, if the
// table would have no rows of its body left.
static BOOL IWSRemoveRows(id tableInfo, int direction, NSIndexSet *indexes)
{
    id model = [tableInfo tableModel];
    NSUInteger total = IWSCountOf(model, direction);
    NSUInteger headers = direction == IWSRows ? [model numberOfHeaderRows] : [model numberOfHeaderColumns];
    NSUInteger footers = direction == IWSRows ? [model numberOfFooterRows] : 0;
    NSUInteger inHeaders = [indexes countOfIndexesInRange:NSMakeRange(0, headers)];
    NSUInteger inFooters = [indexes countOfIndexesInRange:NSMakeRange(total - footers, footers)];
    if ([indexes count] - inHeaders - inFooters >= total - headers - footers) {
        IWSFail(errAEEventFailed, direction == IWSRows ? @"A table keeps at least one row that isn't a header or footer row." : @"A table keeps at least one column that isn't a header column.");
        return NO;
    }
    NSMutableArray *commands = [NSMutableArray array];
    if (inHeaders) [commands addObject:IWSSetNumberOfHeaders(tableInfo, direction == IWSRows ? IWSHeaderRows : IWSHeaderColumns, headers - inHeaders)];
    if (inFooters) [commands addObject:IWSSetNumberOfHeaders(tableInfo, IWSFooterRows, footers - inFooters)];
    BOOL autosize = direction == IWSRows || [[NSClassFromString(@"TSTConfiguration") sharedTableConfiguration] allowHorizontalAutoresize];
    [commands addObject:[[NSClassFromString(@"TSTCommandRemoveColumnsOrRows") alloc] initWithTableInfo:tableInfo rowOrColumn:direction indicesToRemove:indexes allowHorizontalAutosize:autosize]];
    IWSPerform(tableInfo, IWSCommandGroup(tableInfo, commands));
    return YES;
}

#pragma mark - Ranges

@interface IWSTableRange : NSObject
@end

@implementation IWSTableRange

#pragma mark Values

- (id)scriptValue
{
    return IWSCollect(self, ^(id cellWrapper) { return IWSCellValue(IWSCell(cellWrapper)); });
}

- (void)setScriptValue:(id)value
{
    if (!IWSCanChange(self)) return;
    NSArray *rows = IWSRowsForRange(self, value);
    if (!rows) return;
    for (NSArray *row in rows) {
        for (id item in row) {
            if (IWSIsCellValue(item)) continue;
            IWSFail(errAECoercionFail, @"A cell's value must be a number, text, a date, a boolean or missing value.");
            return;
        }
    }
    IWSSetCells(self, rows, ^(id cellWrapper, id item) { [cellWrapper setScriptValue:item]; });
}

- (id)scriptFormattedValue
{
    return IWSCollect(self, ^(id cellWrapper) { return [cellWrapper scriptFormattedValue]; });
}

- (id)scriptFormula
{
    return IWSCollect(self, ^id (id cellWrapper) { return IWSCellFormula(cellWrapper); });
}

- (id)scriptCoordinateFormula
{
    return IWSCollect(self, ^id (id cellWrapper) { return IWSCellFormulaText(cellWrapper, YES); });
}

// missing value in the list leaves a cell as it is, so that the formulas
// read from one range can be given to another.
- (void)setScriptFormula:(id)value
{
    if (!IWSCanChange(self)) return;
    NSArray *rows = IWSRowsForRange(self, value);
    if (!rows) return;
    for (NSArray *row in rows) {
        for (id item in row) {
            if (IWSIsMissingValue(item) || IWSIsFormula(item)) continue;
            IWSFail(errAECoercionFail, @"A formula is text that begins with “=”.");
            return;
        }
    }
    IWSSetCells(self, rows, ^(id cellWrapper, id item) {
        if (!IWSIsMissingValue(item)) [cellWrapper setScriptFormula:item];
    });
}

#pragma mark Text style

- (BOOL)scriptBold { return [IWSTextStyleValue(self, TSWPBold) boolValue]; }
- (void)setScriptBold:(BOOL)flag { IWSStyleCells(self, ^(id map) { [map setIntValue:flag forProperty:TSWPBold]; }); }

- (BOOL)scriptItalic { return [IWSTextStyleValue(self, TSWPItalic) boolValue]; }
- (void)setScriptItalic:(BOOL)flag { IWSStyleCells(self, ^(id map) { [map setIntValue:flag forProperty:TSWPItalic]; }); }

- (id)scriptUnderlineType
{
    return IWSCodeForValue([IWSTextStyleValue(self, TSWPUnderline) intValue], IWSUnderlineCodes, 3);
}

- (void)setScriptUnderlineType:(id)code
{
    int value = IWSValueForCode(code, IWSUnderlineCodes, 3);
    if (value < 0) { IWSFail(errAECoercionFail, @"Not a kind of underline."); return; }
    IWSStyleCells(self, ^(id map) { [map setIntValue:value forProperty:TSWPUnderline]; });
}

- (id)scriptStrikethroughType
{
    return IWSCodeForValue([IWSTextStyleValue(self, TSWPStrikethru) intValue], IWSStrikethroughCodes, 3);
}

- (void)setScriptStrikethroughType:(id)code
{
    int value = IWSValueForCode(code, IWSStrikethroughCodes, 3);
    if (value < 0) { IWSFail(errAECoercionFail, @"Not a kind of strikethrough."); return; }
    IWSStyleCells(self, ^(id map) { [map setIntValue:value forProperty:TSWPStrikethru]; });
}

#pragma mark iWork's formatting, without selecting

// These replace setters that select the cells first.

- (void)setScriptFontSize:(id)size
{
    if (![size isKindOfClass:[NSNumber class]] || [size doubleValue] < 1 || [size doubleValue] > 2000) {
        IWSFail(errAECoercionFail, @"The font size must be a number of points, 1 or more.");
        return;
    }
    IWSStyleCells(self, ^(id map) { [map setFloatValue:[size floatValue] forProperty:TSWPFontSize]; });
}

- (void)setScriptHorizontalAlignment:(id)code
{
    static const FourCharCode codes[] = { 'alft', 'arit', 'actr', 'ajst', 'aaut' };
    int alignment = IWSValueForCode(code, codes, 5);
    if (alignment < 0) { ZKOrig(void, code); return; }
    IWSStyleCells(self, ^(id map) { [map setIntValue:alignment forProperty:TSWPAlignment]; });
}

- (void)setScriptVerticalAlignment:(id)code
{
    static const FourCharCode codes[] = { 'avtp', 'actr', 'avbt' };
    int alignment = IWSValueForCode(code, codes, 3);
    if (alignment < 0) { ZKOrig(void, code); return; }
    IWSStyleCells(self, ^(id map) { [map setIntValue:alignment forProperty:TSTCellVerticalAlignment]; });
}

- (void)setScriptTextWrap:(BOOL)wrap
{
    IWSStyleCells(self, ^(id map) { [map setIntValue:wrap forProperty:TSTCellTextWrap]; });
}

- (void)setScriptFormat:(id)code
{
    enum { IWSFormatTypeInvalid = -999 };
    int type = [self p_formatTypeForScriptFormatValue:code];
    // Sliders, checkboxes and the other controls are for Numbers alone.
    // (iWork's setter says as much, after selecting the cells.)
    if (type == IWSFormatTypeInvalid) { IWSFail(errAEEventFailed, @"The cells of this table can’t have that format."); return; }
    if (!IWSCanChange(self)) return;
    // A duration takes no format but number, text and pop-up menu: the
    // command for any other leaves it as it is. As a number (of days, which
    // is what the number format makes of it) it takes them all, and so the
    // durations are made numbers first, in the same step for Undo.
    BOOL takesDurations = type == IWSFormatTypeAutomatic || type == IWSFormatTypeNumber || type == IWSFormatTypeText || type == IWSFormatTypePopUpMenu || type == IWSFormatTypeDuration;
    id durations = takesDurations ? nil : IWSDurationCells(self);
    if (durations && type == IWSFormatTypeDateTime) {
        IWSFail(errAEEventFailed, @"A duration can’t have the date and time format.");
        return;
    }
    id tableInfo = IWSTableInfo(self);
    IWSPerformGrouped(IWSDocumentRoot(tableInfo), ^{
        if (durations) {
            id selection = [[NSClassFromString(@"TSTTableSelection") alloc] initWithTableModel:[tableInfo tableModel] cellRegion:durations];
            IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandCoerceMultipleCells") alloc] initWithTableInfo:tableInfo selection:selection desiredFormatType:IWSFormatTypeNumber desiredFormatIsGenericNumber:NO forceExplicit:YES]);
        }
        [self iwsSetFormatType:type];
    });
}

- (void)iwsSetFormatType:(int)type
{
    IWSFormatCells(self, ^id (id tableInfo, id selection) {
        if (type == IWSFormatTypeAutomatic) {
            return [[NSClassFromString(@"TSTCommandSetAutomaticFormat") alloc] initWithTableInfo:tableInfo selection:selection desiredAutomaticState:YES];
        }
        if (type == IWSFormatTypePopUpMenu) {
            // The items of the menu are the values that the cells have now.
            id command = [[NSClassFromString(@"TSTCommandSetMultipleCellsMultipleChoiceList") alloc] initWithTableInfo:tableInfo selection:selection];
            if ([command moreThanMaxUniqueChoices]) return IWSFail(errAEEventFailed, @"To format cells as pop-up menus, give a range with 250 or fewer different values.");
            return command;
        }
        return [[NSClassFromString(@"TSTCommandCoerceMultipleCells") alloc] initWithTableInfo:tableInfo selection:selection desiredFormatType:type desiredFormatIsGenericNumber:NO forceExplicit:YES];
    });
}

- (void)setScriptTextColor:(id)color
{
    if (![color isKindOfClass:[NSColor class]]) { IWSFail(errAECoercionFail, @"A text color is a color."); return; }
    IWSStyleCells(self, ^(id map) { [map setObject:IWSModelColor(color) forProperty:TSWPFontColor]; });
}

- (void)setScriptFillColor:(id)color
{
    if (![color isKindOfClass:[NSColor class]]) { IWSFail(errAECoercionFail, @"A background color is a color."); return; }
    if (!IWSCanChange(self)) return;
    id tableInfo = IWSTableInfo(self);
    id fill = [NSClassFromString(@"TSDColorFill") colorWithColor:IWSModelColor(color)];
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandSetFillProperty") alloc] initWithTableInfo:tableInfo selection:IWSSelection(self) fill:fill context:[tableInfo context]]);
}

// The PostScript name of a font ("Helvetica-Bold"), as iWork's getter gives
// it. Bold and italic go with the font, as when it is chosen in the Fonts
// window.
- (void)setScriptFontName:(id)name
{
    NSFont *font = [name isKindOfClass:[NSString class]] ? [NSFont fontWithName:name size:12] : nil;
    if (!font) {
        IWSFail(errAEEventFailed, @"There is no font named “%@”.", name);
        return;
    }
    NSFontSymbolicTraits traits = [[font fontDescriptor] symbolicTraits];
    IWSStyleCells(self, ^(id map) {
        [map setObject:[font fontName] forProperty:TSWPFontName];
        [map setIntValue:(traits & NSFontBoldTrait) != 0 forProperty:TSWPBold];
        [map setIntValue:(traits & NSFontItalicTrait) != 0 forProperty:TSWPItalic];
    });
}

#pragma mark Adding rows and columns, merging

// add row above range "B3:C4" of table 1: as many rows as the range has,
// above it. The answer is the first of them.
- (id)iwsAdd:(int)direction before:(BOOL)before
{
    if (!IWSCanChange(self)) return nil;
    id proxy = [self tableInfoProxy];
    IWSCellRange range = [self cellRange];
    NSUInteger first = direction == IWSRows ? range.origin.row : range.origin.column;
    NSUInteger count = direction == IWSRows ? range.size.rows : range.size.columns;
    NSUInteger index = IWSAddRows(proxy, direction, before ? first : first + count - 1, count, before);
    if (index == NSNotFound) return nil;
    return [(direction == IWSRows ? [proxy objectInScriptRowsAtIndex:index] : [proxy objectInScriptColumnsAtIndex:index]) objectSpecifier];
}

- (id)scriptAddRowAboveCommand:(NSScriptCommand *)command { return [self iwsAdd:IWSRows before:YES]; }
- (id)scriptAddRowBelowCommand:(NSScriptCommand *)command { return [self iwsAdd:IWSRows before:NO]; }
- (id)scriptAddColumnBeforeCommand:(NSScriptCommand *)command { return [self iwsAdd:IWSColumns before:YES]; }
- (id)scriptAddColumnAfterCommand:(NSScriptCommand *)command { return [self iwsAdd:IWSColumns before:NO]; }

- (id)scriptMergeCommand:(NSScriptCommand *)command
{
    if (!IWSCanChange(self)) return nil;
    id tableInfo = IWSTableInfo(self), model = [tableInfo tableModel], selection = IWSSelection(self);
    IWSCellRange range = [self cellRange];
    if (range.size.rows * range.size.columns < 2) return IWSFail(errAEEventFailed, @"Give two or more cells to merge.");
    if (![selection areCellsInTheSameRegionInTable:model]) return IWSFail(errAEEventFailed, @"Cells of the header rows, the header columns, the body and the footer rows can’t be merged with one another.");
    if ([model hasActiveFilters]) return IWSFail(errAEEventFailed, @"The cells of a filtered table can’t be merged.");
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandMergeUnmergeCells") alloc] initWithTableInfo:tableInfo selection:selection action:IWSMergeCells setSelection:NO]);
    return nil;
}

- (id)scriptUnmergeCommand:(NSScriptCommand *)command
{
    if (!IWSCanChange(self)) return nil;
    id tableInfo = IWSTableInfo(self);
    IWSCellRange range = [self cellRange];
    BOOL merged = NO;
    id iterator = [IWSMergedRanges([tableInfo tableModel]) iterator];
    while (!merged && [iterator hasNextMergeRegion]) {
        IWSCellRange other = [iterator nextMergeRegion];
        merged = other.origin.row < range.origin.row + range.size.rows && range.origin.row < other.origin.row + other.size.rows
            && other.origin.column < range.origin.column + range.size.columns && range.origin.column < other.origin.column + other.size.columns;
    }
    if (!merged) return IWSFail(errAEEventFailed, @"None of these cells is merged.");
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandMergeUnmergeCells") alloc] initWithTableInfo:tableInfo selection:IWSSelection(self) action:IWSUnmergeCells setSelection:NO]);
    return nil;
}

- (id)scriptDeleteCommand:(NSScriptCommand *)command
{
    if (IWSCanChange(self)) IWSClearCells(self);
    return nil;
}

#pragma mark Borders

- (id)scriptTopBorder { return IWSBorderOfRange(self, IWSEdgeTop); }
- (void)setScriptTopBorder:(id)border { IWSSetBorderOfRange(self, IWSEdgeTop, border); }
- (id)scriptBottomBorder { return IWSBorderOfRange(self, IWSEdgeBottom); }
- (void)setScriptBottomBorder:(id)border { IWSSetBorderOfRange(self, IWSEdgeBottom, border); }
- (id)scriptLeftBorder { return IWSBorderOfRange(self, IWSEdgeLeft); }
- (void)setScriptLeftBorder:(id)border { IWSSetBorderOfRange(self, IWSEdgeLeft, border); }
- (id)scriptRightBorder { return IWSBorderOfRange(self, IWSEdgeRight); }
- (void)setScriptRightBorder:(id)border { IWSSetBorderOfRange(self, IWSEdgeRight, border); }
- (id)scriptInnerHorizontalBorder { return IWSBorderOfRange(self, IWSEdgeInnerHorizontal); }
- (void)setScriptInnerHorizontalBorder:(id)border { IWSSetBorderOfRange(self, IWSEdgeInnerHorizontal, border); }
- (id)scriptInnerVerticalBorder { return IWSBorderOfRange(self, IWSEdgeInnerVertical); }
- (void)setScriptInnerVerticalBorder:(id)border { IWSSetBorderOfRange(self, IWSEdgeInnerVertical, border); }
- (id)scriptOutsideBorder { return IWSBorderOfRange(self, IWSEdgeOutside); }
- (void)setScriptOutsideBorder:(id)border { IWSSetBorderOfRange(self, IWSEdgeOutside, border); }

#pragma mark Number formats

- (id)scriptDecimalPlaces
{
    IWSCellFormat format = IWSFormat(self);
    if (!IWSFormatHasDecimals(format.type) || format.number.decimalPlaces == IWSDecimalPlacesAutomatic) return nil;
    return @(format.number.decimalPlaces);
}

- (void)setScriptDecimalPlaces:(id)places
{
    BOOL automatic = IWSIsMissingValue(places);
    if (!automatic && (![places isKindOfClass:[NSNumber class]] || [places integerValue] < 0 || [places integerValue] > 30)) {
        IWSFail(errAECoercionFail, @"Decimal places must be a number between 0 and 30, or missing value for as many as needed.");
        return;
    }
    IWSFormatNumberCells(self, ^(id tableInfo, id selection, int type) {
        return [[NSClassFromString(@"TSTCommandSetNumberOfDecimalPlaces") alloc] initWithTableInfo:tableInfo selection:selection numberOfDecimalPlaces:automatic ? IWSDecimalPlacesAutomatic : [places intValue] intendedFormatType:type];
    });
}

- (BOOL)scriptThousandsSeparator
{
    IWSCellFormat format = IWSFormat(self);
    return IWSFormatHasDecimals(format.type) && format.number.showThousandsSeparator;
}

- (void)setScriptThousandsSeparator:(BOOL)flag
{
    IWSFormatNumberCells(self, ^(id tableInfo, id selection, int type) {
        return [[NSClassFromString(@"TSTCommandSetShowThousandsSeparator") alloc] initWithTableInfo:tableInfo selection:selection showThousandsSeparator:flag intendedFormatType:type];
    });
}

- (id)scriptNegativeStyle
{
    IWSCellFormat format = IWSFormat(self);
    return IWSFormatHasDecimals(format.type) ? IWSCodeForValue(format.number.negativeStyle, IWSNegativeStyleCodes, 4) : nil;
}

- (void)setScriptNegativeStyle:(id)code
{
    int style = IWSValueForCode(code, IWSNegativeStyleCodes, 4);
    if (style < 0) { IWSFail(errAECoercionFail, @"Not a style for negative numbers."); return; }
    IWSFormatNumberCells(self, ^(id tableInfo, id selection, int type) {
        return [[NSClassFromString(@"TSTCommandSetNegativeNumberStyle") alloc] initWithTableInfo:tableInfo selection:selection negativeNumberStyle:style intendedFormatType:type];
    });
}

- (id)scriptCurrencyCode
{
    IWSCellFormat format = IWSFormat(self);
    return format.type == IWSFormatTypeCurrency ? [IWSNumberFormat(format) currencyCode] : nil;
}

- (void)setScriptCurrencyCode:(id)code
{
    Class formatter = NSClassFromString(@"TSUNumberFormatter");
    if (![code isKindOfClass:[NSString class]] || ![[formatter availableCurrencyCodes] containsObject:[code uppercaseString]]) {
        IWSFail(errAECoercionFail, @"The currency code must be the three letters of a currency, like “USD”.");
        return;
    }
    IWSFormatCellsOfType(self, IWSFormatTypeCurrency, @"currency", ^(id tableInfo, id selection, IWSCellFormat format) {
        return [[NSClassFromString(@"TSTCommandSetCurrencyCode") alloc] initWithTableInfo:tableInfo selection:selection currencyCode:[code uppercaseString]];
    });
}

- (id)scriptCurrencySymbol
{
    NSString *code = [self scriptCurrencyCode];
    return code ? [NSClassFromString(@"TSUNumberFormatter") currencySymbolForCurrencyCode:code] : nil;
}

- (BOOL)scriptAccountingStyle
{
    IWSCellFormat format = IWSFormat(self);
    return format.type == IWSFormatTypeCurrency && format.number.useAccountingStyle;
}

- (void)setScriptAccountingStyle:(BOOL)flag
{
    IWSFormatCellsOfType(self, IWSFormatTypeCurrency, @"currency", ^(id tableInfo, id selection, IWSCellFormat format) {
        return [[NSClassFromString(@"TSTCommandSetUseAccountingStyle") alloc] initWithTableInfo:tableInfo selection:selection useAccountingStyle:flag];
    });
}

// The model has the denominator, or minus the number of digits it may have.
- (id)scriptFractionAccuracy
{
    IWSCellFormat format = IWSFormat(self);
    if (format.type != IWSFormatTypeFraction) return nil;
    for (int i = 0; i < 9; i++) if (IWSFractionAccuracies[i] == format.fraction.accuracy) return @(IWSFractionAccuracyCodes[i]);
    return nil;
}

- (void)setScriptFractionAccuracy:(id)code
{
    int index = IWSValueForCode(code, IWSFractionAccuracyCodes, 9);
    if (index < 0) { IWSFail(errAECoercionFail, @"Not a fraction accuracy."); return; }
    IWSFormatCellsOfType(self, IWSFormatTypeFraction, @"fraction", ^(id tableInfo, id selection, IWSCellFormat format) {
        return [[NSClassFromString(@"TSTCommandSetFractionAccuracy") alloc] initWithTableInfo:tableInfo selection:selection fractionAccuracy:(signed char)IWSFractionAccuracies[index]];
    });
}

#pragma mark Date, time and duration formats

- (id)scriptDateFormat
{
    IWSCellFormat format = IWSFormat(self);
    if (format.type != IWSFormatTypeDateTime) return nil;
    NSString *pattern = [IWSFormatObject(format) dateFormat];
    return [pattern length] ? pattern : nil;
}

- (id)scriptTimeFormat
{
    IWSCellFormat format = IWSFormat(self);
    if (format.type != IWSFormatTypeDateTime) return nil;
    NSString *pattern = [IWSFormatObject(format) timeFormat];
    return [pattern length] ? pattern : nil;
}

// The command sets both halves of a date and time format. The half that
// isn't being set stays as each cell has it. The format is for the cells
// that have a date and time format or hold a date.
- (void)iwsSetDateOrTimeFormat:(id)value time:(BOOL)isTime
{
    if (!IWSIsMissingValue(value) && ![value isKindOfClass:[NSString class]]) {
        IWSFail(errAECoercionFail, @"A date or time format is a pattern like “M/d/yy” or “h:mm a”, or missing value for none.");
        return;
    }
    NSString *pattern = IWSIsMissingValue(value) ? @"" : value;
    BOOL found = IWSFormatCellsOfKind(self, ^id(IWSCellFormat format, int valueType) {
        if (format.type != IWSFormatTypeDateTime) return valueType == IWSCellValueDate ? @"" : nil;
        id object = IWSFormatObject(format);
        return (isTime ? [object dateFormat] : [object timeFormat]) ?: @"";
    }, ^id(id tableInfo, id selection, IWSCellFormat format, id other) {
        return [[NSClassFromString(@"TSTCommandSetDateTimeFormat") alloc] initWithTableInfo:tableInfo selection:selection dateFormatString:(isTime ? other : pattern) timeFormatString:(isTime ? pattern : other)];
    });
    if (!found) IWSFail(errAEEventFailed, @"None of the cells holds a date or has a date and time format.");
}

- (void)setScriptDateFormat:(id)pattern { [self iwsSetDateOrTimeFormat:pattern time:NO]; }
- (void)setScriptTimeFormat:(id)pattern { [self iwsSetDateOrTimeFormat:pattern time:YES]; }

- (id)scriptLargestDurationUnit
{
    IWSCellFormat format = IWSFormat(self);
    return format.type == IWSFormatTypeDuration ? IWSCodeForDurationUnit(format.duration.largestUnit) : nil;
}

- (id)scriptSmallestDurationUnit
{
    IWSCellFormat format = IWSFormat(self);
    return format.type == IWSFormatTypeDuration ? IWSCodeForDurationUnit(format.duration.smallestUnit) : nil;
}

- (id)scriptDurationStyle
{
    IWSCellFormat format = IWSFormat(self);
    return format.type == IWSFormatTypeDuration ? IWSCodeForValue(format.duration.style, IWSDurationStyleCodes, 3) : nil;
}

- (BOOL)scriptAutomaticDurationUnits
{
    IWSCellFormat format = IWSFormat(self);
    return format.type == IWSFormatTypeDuration && format.duration.useAutomaticUnits;
}

// There is no command for one part of a duration format; each cell gets its
// whole format, changed.
- (void)iwsSetDurationFormat:(void (^)(IWSCellFormat *format))change
{
    IWSFormatCellsOfType(self, IWSFormatTypeDuration, @"duration", ^id(id tableInfo, id selection, IWSCellFormat format) {
        change(&format);
        if (format.duration.smallestUnit < format.duration.largestUnit) {
            return IWSFail(errAEEventFailed, @"The smallest duration unit can't be larger than the largest.");
        }
        return [[NSClassFromString(@"TSTCommandSetExplicitFormat") alloc] initWithTableInfo:tableInfo selection:selection cellFormat:format];
    });
}

- (void)setScriptLargestDurationUnit:(id)code
{
    int unit = IWSValueForCode(code, IWSDurationUnitCodes, 6);
    if (unit < 0) { IWSFail(errAECoercionFail, @"Not a duration unit."); return; }
    [self iwsSetDurationFormat:^(IWSCellFormat *format) {
        format->duration.largestUnit = 1 << unit;
        format->duration.useAutomaticUnits = NO;
    }];
}

- (void)setScriptSmallestDurationUnit:(id)code
{
    int unit = IWSValueForCode(code, IWSDurationUnitCodes, 6);
    if (unit < 0) { IWSFail(errAECoercionFail, @"Not a duration unit."); return; }
    [self iwsSetDurationFormat:^(IWSCellFormat *format) {
        format->duration.smallestUnit = 1 << unit;
        format->duration.useAutomaticUnits = NO;
    }];
}

- (void)setScriptDurationStyle:(id)code
{
    int style = IWSValueForCode(code, IWSDurationStyleCodes, 3);
    if (style < 0) { IWSFail(errAECoercionFail, @"Not a duration style."); return; }
    [self iwsSetDurationFormat:^(IWSCellFormat *format) { format->duration.style = style; }];
}

- (void)setScriptAutomaticDurationUnits:(BOOL)flag
{
    [self iwsSetDurationFormat:^(IWSCellFormat *format) { format->duration.useAutomaticUnits = flag; }];
}

#pragma mark Controls

- (id)scriptMinimumValue
{
    IWSCellFormat format = IWSFormat(self);
    return IWSFormatIsControl(format.type) ? @(format.control.minimum) : nil;
}

- (id)scriptMaximumValue
{
    IWSCellFormat format = IWSFormat(self);
    return IWSFormatIsControl(format.type) ? @(format.control.maximum) : nil;
}

- (id)scriptIncrement
{
    IWSCellFormat format = IWSFormat(self);
    return IWSFormatIsControl(format.type) ? @(format.control.increment) : nil;
}

- (void)iwsSetControlValue:(id)value command:(NSString *)name make:(id (^)(id command, id tableInfo, id selection, double number, int type))make
{
    if (![value isKindOfClass:[NSNumber class]]) {
        IWSFail(errAECoercionFail, @"The value must be a number.");
        return;
    }
    BOOL found = IWSFormatCellsOfKind(self, ^id(IWSCellFormat format, int valueType) {
        return IWSFormatIsControl(format.type) ? @(format.type) : nil;
    }, ^id(id tableInfo, id selection, IWSCellFormat format, id type) {
        return make([NSClassFromString(name) alloc], tableInfo, selection, [value doubleValue], [type intValue]);
    });
    if (!found) IWSFail(errAEEventFailed, @"Set the format of the cells to slider or stepper first.");
}

- (void)setScriptMinimumValue:(id)value
{
    [self iwsSetControlValue:value command:@"TSTCommandSetControlMinimum" make:^(id command, id tableInfo, id selection, double number, int type) {
        return [command initWithTableInfo:tableInfo selection:selection minimum:number formatType:type];
    }];
}

- (void)setScriptMaximumValue:(id)value
{
    [self iwsSetControlValue:value command:@"TSTCommandSetControlMaximum" make:^(id command, id tableInfo, id selection, double number, int type) {
        return [command initWithTableInfo:tableInfo selection:selection maximum:number formatType:type];
    }];
}

- (void)setScriptIncrement:(id)value
{
    if ([value isKindOfClass:[NSNumber class]] && [value doubleValue] <= 0) {
        IWSFail(errAECoercionFail, @"The increment must be greater than 0.");
        return;
    }
    [self iwsSetControlValue:value command:@"TSTCommandSetControlIncrement" make:^(id command, id tableInfo, id selection, double number, int type) {
        return [command initWithTableInfo:tableInfo selection:selection increment:number formatType:type];
    }];
}

- (id)scriptPopUpMenuItems
{
    id cell = IWSFirstCell(self);
    return cell ? IWSDescriptor(IWSPopUpMenuItems(IWSPopUpMenuModel(cell))) : nil;
}

// The menu of the first cell, with new items, for every cell of the range.
// A menu that has an empty first item, for a cell with nothing chosen, keeps
// it. A cell keeps its value if that is still an item, and otherwise gets
// the first item.
- (void)setScriptPopUpMenuItems:(id)value
{
    if (!IWSCanChange(self)) return;
    NSArray *items = [value isKindOfClass:[NSAppleEventDescriptor class]] ? IWSObjectForDescriptor(value) : value;
    BOOL valid = [items isKindOfClass:[NSArray class]] && [items count] > 0 && [items count] <= 250 && [[NSSet setWithArray:items] count] == [items count];
    for (id item in valid ? items : nil) {
        if (![item isKindOfClass:[NSString class]] || ![item length]) valid = NO;
    }
    if (!valid) {
        IWSFail(errAECoercionFail, @"The items of a pop-up menu are a list of 1 to 250 different texts, none of them empty.");
        return;
    }
    __block IWSCellFormat format = IWSFormat(self);
    if (format.type != IWSFormatTypePopUpMenu) {
        IWSFail(errAEEventFailed, @"Set the format of the cells to pop up menu first.");
        return;
    }
    id oldModel = format.multipleChoiceList.data;
    BOOL hasEmptyItem = [[oldModel choices] count] && [oldModel valueTypeOfItemAtIndex:0] == IWSPopUpItemNone;
    NSMutableArray *choices = [NSMutableArray array];
    if (hasEmptyItem) [choices addObject:[[NSClassFromString(@"TSCENilCellValue") alloc] init]];
    for (NSString *item in items) [choices addObject:[[NSClassFromString(@"TSCEStringCellValue") alloc] initWithString:item]];
    id tableInfo = IWSTableInfo(self);
    id model = [[NSClassFromString(@"TSTPopUpMenuModel") alloc] initWithItems:choices context:[tableInfo context]];
    // What each cell has now, to choose again from the new menu.
    IWSCellRange cellRange = [self cellRange];
    id proxy = [self tableInfoProxy];
    NSMutableArray *chosen = [NSMutableArray array];
    for (NSUInteger row = 0; row < cellRange.size.rows; row++) {
        for (NSUInteger column = 0; column < cellRange.size.columns; column++) {
            id cell = IWSCell(IWSCellWrapper(proxy, cellRange.origin.row + row, cellRange.origin.column + column));
            [chosen addObject:(cell && IWSPopUpMenuModel(cell) ? IWSCellValue(cell) : nil) ?: [NSNull null]];
        }
    }
    format.multipleChoiceList.data = model;
    format.multipleChoiceList.formatID = 0;
    IWSPerformGrouped(IWSDocumentRoot(tableInfo), ^{
        IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandSetExplicitFormat") alloc] initWithTableInfo:tableInfo selection:IWSSelection(self) cellFormat:format]);
        NSUInteger each = 0;
        for (NSUInteger row = 0; row < cellRange.size.rows; row++) {
            for (NSUInteger column = 0; column < cellRange.size.columns; column++) {
                id wrapper = IWSCellWrapper(proxy, cellRange.origin.row + row, cellRange.origin.column + column);
                id cell = IWSCell(wrapper), was = chosen[each++];
                id menu = cell ? IWSPopUpMenuModel(cell) : nil;
                if (!menu) continue;
                NSUInteger index = was == [NSNull null] && hasEmptyItem ? 0 : IWSPopUpMenuIndexOfItem(menu, was);
                if (index == NSNotFound) index = hasEmptyItem ? 1 : 0;
                IWSCellFields *fields = IWSFields(cell);
                if (fields->valueType == IWSCellValueNumber && fields->value.number == index) continue;
                IWSChoosePopUpMenuIndex(wrapper, cell, index);
            }
        }
    });
}

- (id)scriptTable
{
    return [self tableInfoProxy];
}

#pragma mark Autofill

// fill down range "C2:C10" of table 1
// Table > Autofill Cells > Autofill Down and the others: the cells of the
// first row of the range (the last, to fill up; the first or last column,
// to fill right or left) are copied into the rest of it, as dragging the
// fill handle of those cells over the range would. (That goes on with a
// series where it sees one: below "a" comes "b".)
enum { IWSFillDown = 1, IWSFillUp, IWSFillRight, IWSFillLeft };

- (id)iwsFill:(int)direction
{
    if (!IWSCanChange(self)) return nil;
    IWSCellRange target = [self cellRange], source = target;
    BOOL vertical = direction == IWSFillDown || direction == IWSFillUp;
    if ((vertical ? target.size.rows : target.size.columns) < 2) {
        return IWSFail(errAEEventFailed, vertical ? @"A range must have two rows or more to be filled down or up." : @"A range must have two columns or more to be filled right or left.");
    }
    if (direction == IWSFillUp) source.origin.row += target.size.rows - 1;
    if (direction == IWSFillLeft) source.origin.column += target.size.columns - 1;
    if (vertical) source.size.rows = 1;
    else source.size.columns = 1;
    id tableInfo = IWSTableInfo(self);
    IWSKeepingSelection(tableInfo, ^{
        IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandFillCells") alloc] initWithTableInfo:tableInfo sourceSelection:IWSSelectionForRange(tableInfo, source) targetSelection:IWSSelection(self) fillDirection:direction context:nil styleMapper:nil]);
    });
    return nil;
}

// paste style range "B2:D9" of table 1 from cell "B1" of table 1
// Format > Copy Style on some cells and Paste Style on others, without the
// clipboard: the cells get the format, fill, borders, font and alignment of
// the others, and keep what is in them. Paste Style takes its cells from a
// table on the clipboard; here that table is a copy of the cells to take the
// style from, which belongs to no sheet.
- (id)handlePasteStyleScriptCommand:(NSScriptCommand *)command
{
    enum { IWSPasteTypeStyle = 8 };
    if (!IWSCanChange(self)) return nil;
    id source = [[command evaluatedArguments] objectForKey:@"Source"];
    if ([source isKindOfClass:[NSScriptObjectSpecifier class]]) source = [source objectsByEvaluatingSpecifier];
    if (![source isKindOfClass:NSClassFromString(@"TMAScriptCellRangeWrapper")]) {
        return IWSFail(errAEParamMissed, @"Give the cells to take the style from: paste style (some cells) from (a cell or range).");
    }
    id tableInfo = IWSTableInfo(self), sourceInfo = IWSTableInfo(source);
    if (IWSDocumentRoot(sourceInfo) != IWSDocumentRoot(tableInfo)) {
        return IWSFail(errAEEventFailed, @"The cells to take the style from must be in the same document.");
    }
    id region = [NSClassFromString(@"TSTCellRegion") regionFromRange:[source cellRange]];
    // No range that the cells are moved from: this isn't a move.
    IWSCellRange nowhere = { { 0xffff, 0xff, 0 }, { 0, 0 } };
    // Copying and pasting leave the cells they were about selected.
    IWSKeepingSelection(sourceInfo, ^{
        id copy = [[NSClassFromString(@"TSTTableInfo") alloc] initWithContext:[tableInfo context] fromSourceInfo:sourceInfo cellRegion:region carrySelection:NO waitForCalcEngine:YES];
        IWSKeepingSelection(tableInfo, ^{
            IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandPaste") alloc] initWithTableInfo:tableInfo selection:IWSSelection(self) fromSource:copy sourceDescription:nil styleMapper:nil pasteType:IWSPasteTypeStyle pasteSource:0 originalRangeForMove:nowhere]);
        });
    });
    return nil;
}

- (id)handleFillDownScriptCommand:(NSScriptCommand *)command { return [self iwsFill:IWSFillDown]; }
- (id)handleFillUpScriptCommand:(NSScriptCommand *)command { return [self iwsFill:IWSFillUp]; }
- (id)handleFillRightScriptCommand:(NSScriptCommand *)command { return [self iwsFill:IWSFillRight]; }
- (id)handleFillLeftScriptCommand:(NSScriptCommand *)command { return [self iwsFill:IWSFillLeft]; }

- (id)scriptCustomFormatName
{
    IWSCellFormat format = IWSFormat(self);
    if (format.type < IWSFormatTypeCustomNumber || format.type > IWSFormatTypeCustomDateTime) return nil;
    return [IWSNumberFormat(format) formatName];
}

+ (void)load
{
    IWSAddMethods("IWSTableRange", "TMAScriptCellRangeWrapper");
}

@end

#pragma mark - Cells

@interface IWSTableCell : NSObject
@end

@implementation IWSTableCell

// iWork's own getter gives a date as it is in the model, hours off unless
// the time zone is GMT, and a checkbox as 1 or 0.
- (id)scriptValue
{
    id cell = nil;
    int result = [self p_getCell:&cell];
    if (result != 0 || !cell) return ZKOrig(id);
    return IWSCellValue(cell);
}

// Text is taken as if it were typed into the cell, so "=A1+1" is a formula
// and "12%" a number. iWork's setter does that; it needs help with dates,
// booleans (which it makes 1 or 0 unless the cell is a checkbox) and
// missing value.
- (void)setScriptValue:(id)value
{
    if (!IWSCanChange(self)) return;
    if (!IWSIsCellValue(value)) {
        IWSFail(errAECoercionFail, @"A cell's value must be a number, text, a date, a boolean or missing value.");
        return;
    }
    id cell = IWSCell(self);
    id popUpMenu = cell ? IWSPopUpMenuModel(cell) : nil;
    if (popUpMenu) {
        [self iwsChoosePopUpMenuItem:value inCell:cell];
        return;
    }
    if (IWSIsMissingValue(value)) {
        IWSClearCells(self);
        return;
    }
    if ([value isKindOfClass:[NSDate class]]) {
        value = IWSModelDate(value);
    } else if ([value isKindOfClass:[NSNumber class]]) {
        // iWork's setter makes a boolean of any number if the cell holds a
        // boolean now, and a number otherwise. The other way goes as text.
        BOOL cellIsBoolean = cell && IWSFields(cell)->valueType == IWSCellValueBoolean;
        int format = cell ? IWSFields(cell)->currentFormat.type : IWSFormatTypeAutomatic;
        BOOL cellIsCheckbox = format == IWSFormatTypeCheckbox;
        if (!IWSIsBoolean(value) && (format == IWSFormatTypeCurrency || format == IWSFormatTypeDuration)) {
            id newCell = IWSCellWithNumber(self, cell, [value doubleValue]);
            id tableInfo = IWSTableInfo(self);
            if (newCell) {
                IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandSetCell") alloc] initWithTableInfo:tableInfo newCell:newCell cellID:[self cellRange].origin]);
                return;
            }
        }
        // In a cell with the text format a number is text, as if typed.
        if (!IWSIsBoolean(value) && IWSExplicitFormatType(cell) == IWSFormatTypeText) value = IWSTextForNumber(value);
        if (IWSIsBoolean(value) && !cellIsBoolean) {
            NSString *word = [value boolValue] ? @"TRUE" : @"FALSE";
            value = [[NSBundle mainBundle] localizedStringForKey:word value:word table:@"TSTables"];
        } else if ([value isKindOfClass:[NSNumber class]] && !IWSIsBoolean(value) && cellIsBoolean && !cellIsCheckbox) {
            value = IWSTextForNumber(value);
        }
    }
    ZKOrig(void, value);
}

// iWork's setter would replace the pop-up menu by the value.
- (void)iwsChoosePopUpMenuItem:(id)value inCell:(id)cell
{
    NSUInteger index = IWSPopUpMenuIndexOfItem(IWSPopUpMenuModel(cell), value);
    if (index == NSNotFound) {
        IWSFail(errAEEventFailed, @"The pop-up menu of the cell has no such item.");
        return;
    }
    IWSChoosePopUpMenuIndex(self, cell, index);
}

- (id)scriptFormula
{
    return IWSCellFormula(self);
}

- (void)setScriptFormula:(id)formula
{
    if (!IWSCanChange(self)) return;
    if (IWSIsMissingValue(formula)) {
        if (IWSCellFormula(self)) IWSClearCells(self);
        return;
    }
    if (!IWSIsFormula(formula)) {
        IWSFail(errAECoercionFail, @"A formula is text that begins with “=”.");
        return;
    }
    // A formula that can't be parsed would become an error with no formula.
    if (!IWSFields(IWSCellFromText(self, formula))->formula) {
        IWSFail(errAEEventFailed, @"The formula has a syntax error.");
        return;
    }
    [self setScriptValue:formula];
}

- (id)scriptCoordinateFormula
{
    return IWSCellFormulaText(self, YES);
}

// What is wrong isn't kept in the cell: the red triangle in the cell works
// it out when it is clicked, by calculating the formula again. The view
// controller of its popover does that for a cell without being shown. (It
// loads its views to do it, so one is kept.)
- (id)scriptFormulaError
{
    id cell = IWSCell(self);
    if (!cell || IWSFields(cell)->valueType != IWSCellValueFormulaError) return nil;
    static id popover;
    if (!popover) popover = [[NSClassFromString(@"TSTCellErrorWarningViewController") alloc] initWithNibName:nil bundle:nil];
    NSString *message = nil;
    @try {
        if ([popover reloadDataFromCell:[self cellRange].origin ofTableInfo:IWSTableInfo(self)]) message = [popover formulaError];
    }
    @catch (NSException *exception) {
        message = nil;
    }
    if (![message length]) message = [IWSFields(cell)->formulaError string];
    return [message length] ? [message copy] : @"";
}

#pragma mark Merged cells

- (id)scriptMergedRange
{
    IWSCellID cellID = [self cellRange].origin;
    IWSCellRange merged = [IWSMergedRanges(IWSTableModel(self)) mergedRangeForCellID:cellID];
    if (merged.origin.row == 0xffff || merged.size.rows * merged.size.columns < 2) return nil;
    return IWSRangeWrapper([self tableInfoProxy], merged);
}

#pragma mark Comments

- (id)scriptComment
{
    id cell = IWSCell(self);
    id storage = cell ? IWSFields(cell)->commentStorage : nil;
    return [[(id <TSDCommentStorage>)storage text] copy];
}

- (void)setScriptComment:(id)text
{
    if (!IWSCanChange(self)) return;
    BOOL remove = IWSIsMissingValue(text);
    if (!remove && ![text isKindOfClass:[NSString class]]) {
        IWSFail(errAECoercionFail, @"A comment is text, or missing value for none.");
        return;
    }
    id tableInfo = IWSTableInfo(self);
    id cell = IWSCell(self);
    id current = cell ? IWSFields(cell)->commentStorage : nil;
    if (remove && !current) return;
    id documentRoot = IWSDocumentRoot(tableInfo);
    IWSOpenGroup(documentRoot);
    id storage = nil;
    if (!remove) {
        id author = [current author] ?: IWSAnnotationAuthor(documentRoot);
        // A line of a comment ends in a line feed, as one typed does.
        storage = [[NSClassFromString(@"TSDCommentStorage") alloc] initWithContext:[tableInfo context] text:IWSNormalizedText(text) creationDate:[NSDate date] author:author];
    }
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandApplyCellComment") alloc] initWithTableInfo:tableInfo cellID:[self cellRange].origin commentStorage:storage]);
    IWSCloseGroup(documentRoot);
}

+ (void)load
{
    IWSAddMethods("IWSTableCell", "TMAScriptCellWrapper");
}

@end

#pragma mark - Rows and columns

static BOOL IWSIsHidden(id rowOrColumn, int direction)
{
    id model = IWSTableModel(rowOrColumn);
    IWSCellID origin = [rowOrColumn cellRange].origin;
    return (direction == IWSRows ? [model hidingStateForRow:origin.row] : [model hidingStateForColumn:origin.column]) != 0;
}

// The command of Table > Hide Row and Unhide. (Rows that a filter hides are
// hidden too, but showing them is for the filter to do.)
static void IWSSetHidden(id rowOrColumn, int direction, BOOL hidden)
{
    enum { IWSHide = 0, IWSShow = 1, IWSHiddenByUser = 1 };
    if (!IWSCanChange(rowOrColumn)) return;
    id tableInfo = IWSTableInfo(rowOrColumn);
    id model = [tableInfo tableModel];
    IWSCellID origin = [rowOrColumn cellRange].origin;
    NSUInteger index = direction == IWSRows ? origin.row : origin.column;
    BOOL userHidden = (direction == IWSRows ? [model hidingStateForRow:index] : [model hidingStateForColumn:index]) & IWSHiddenByUser;
    if (userHidden == hidden) return;
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandHideShowColumnsOrRows") alloc] initWithTableInfo:tableInfo columnOrRow:direction hideOrShow:hidden ? IWSHide : IWSShow forAction:IWSHiddenByUser hidingIndex:index count:1]);
}

static void IWSResize(id rowOrColumn, int direction, double size)
{
    if (!IWSCanChange(rowOrColumn)) return;
    if (!(size >= 1 && size <= 5000)) {
        IWSFail(errAECoercionFail, direction == IWSRows ? @"The height of a row must be 1 point or more." : @"The width of a column must be 1 point or more.");
        return;
    }
    id tableInfo = IWSTableInfo(rowOrColumn);
    IWSCellRange cellRange = [rowOrColumn cellRange];
    NSUInteger index = direction == IWSRows ? cellRange.origin.row : cellRange.origin.column;
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandResizeColumnOrRow") alloc] initWithTableInfo:tableInfo rowOrColumn:direction atIndex:index count:1 toSize:size]);
}

@interface IWSTableRow : NSObject
@end

@implementation IWSTableRow

- (BOOL)scriptHidden { return IWSIsHidden(self, IWSRows); }
- (void)setScriptHidden:(BOOL)hidden { IWSSetHidden(self, IWSRows, hidden); }

// iWork's setter selects the row first.
- (void)setScriptHeight:(double)height { IWSResize(self, IWSRows, height); }

// delete row 3 of table 1, remove row 3 of table 1
- (id)scriptRemoveCommand:(NSScriptCommand *)command
{
    if (IWSCanChange(self)) IWSRemoveRows(IWSTableInfo(self), IWSRows, [NSIndexSet indexSetWithIndex:[self cellRange].origin.row]);
    return nil;
}

+ (void)load
{
    IWSAddMethods("IWSTableRow", "TMAScriptRowWrapper");
}

@end

@interface IWSTableColumn : NSObject
@end

@implementation IWSTableColumn

- (BOOL)scriptHidden { return IWSIsHidden(self, IWSColumns); }
- (void)setScriptHidden:(BOOL)hidden { IWSSetHidden(self, IWSColumns, hidden); }

- (void)setScriptWidth:(double)width { IWSResize(self, IWSColumns, width); }

- (id)scriptRemoveCommand:(NSScriptCommand *)command
{
    if (IWSCanChange(self)) IWSRemoveRows(IWSTableInfo(self), IWSColumns, [NSIndexSet indexSetWithIndex:[self cellRange].origin.column]);
    return nil;
}

+ (void)load
{
    IWSAddMethods("IWSTableColumn", "TMAScriptColumnWrapper");
}

@end

#pragma mark - Tables

@interface IWSTable : NSObject
@end

@implementation IWSTable

- (BOOL)scriptNameVisible
{
    return [[[self tableInfo] tableModel] tableNameEnabled];
}

- (void)setScriptNameVisible:(BOOL)visible
{
    if ([self isLocked]) { IWSFail(errAEEventFailed, @"The table is locked."); return; }
    if (visible == [self scriptNameVisible]) return;
    id tableInfo = [self tableInfo];
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandSetTableNameEnabled") alloc] initWithTableInfo:tableInfo tableNameEnabled:visible]);
}

- (BOOL)scriptAlternatingRows
{
    return [[[self tableInfo] tableModel] hasAlternatingRows];
}

- (void)setScriptAlternatingRows:(BOOL)flag
{
    if ([self isLocked]) { IWSFail(errAEEventFailed, @"The table is locked."); return; }
    id map = [NSClassFromString(@"TSSPropertyMap") propertyMap];
    [map setIntValue:flag forProperty:TSTBandedRows];
    id tableInfo = [self tableInfo];
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandStyleTable") alloc] initWithTableInfo:tableInfo properties:map]);
}

// A table's name is unique among the tables of its sheet (in Numbers), its
// slide (Keynote) or its document (Pages), whatever the case of its letters,
// as in the window.
- (void)setScriptName:(id)name
{
    if ([self isLocked]) { IWSFail(errAEEventFailed, @"The table is locked."); return; }
    id tableInfo = [self tableInfo], model = [tableInfo tableModel];
    NSString *current = [model tableName];
    if (![name isKindOfClass:[NSString class]]) { IWSFail(errAECoercionFail, @"A table's name is text."); return; }
    if ([name isEqualToString:current]) return;
    if (![[name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] length]) {
        IWSFail(errAEEventFailed, @"A table's name can't be empty.");
        return;
    }
    id root = IWSDocumentRoot(tableInfo);
    if ([name caseInsensitiveCompare:current] != NSOrderedSame && [root respondsToSelector:@selector(resolverContainerNameForResolver:)]) {
        id container = [root resolverContainerForName:[root resolverContainerNameForResolver:tableInfo] caseSensitive:YES];
        if ([container resolverNameIsUsed:name]) {
            IWSFail(errAEEventFailed, @"There is already a table named “%@”.", name);
            return;
        }
    }
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandSetTableName") alloc] initWithTableInfo:tableInfo tableName:name paragraphStyle:[model tableNameStyle] shapeStyle:[model tableNameShapeStyle]]);
}

#pragma mark Header and footer rows

// header row count, header column count, footer row count. As in the
// window: a table has at most 5 of each, keeps one row (or column) in its
// body, and cells merged across the line that would move keep it where it
// is. The cells that change sides take the styles of their new side.
- (void)iwsSetNumberOf:(int)kind to:(NSUInteger)number
{
    if ([self isLocked]) { IWSFail(errAEEventFailed, @"The table is locked."); return; }
    id tableInfo = [self tableInfo], model = [tableInfo tableModel];
    int direction = kind == IWSHeaderColumns ? IWSColumns : IWSRows;
    NSUInteger total = IWSCountOf(model, direction);
    NSUInteger current = kind == IWSHeaderRows ? [model numberOfHeaderRows] : kind == IWSHeaderColumns ? [model numberOfHeaderColumns] : [model numberOfFooterRows];
    NSUInteger others = kind == IWSHeaderRows ? [model numberOfFooterRows] : kind == IWSFooterRows ? [model numberOfHeaderRows] : 0;
    if (number == current) return;
    NSString *kinds = kind == IWSHeaderRows ? @"header rows" : kind == IWSHeaderColumns ? @"header columns" : @"footer rows";
    NSString *problem = nil;
    if (number > IWSMostHeaders) {
        problem = [NSString stringWithFormat:@"A table can have at most %d %@.", IWSMostHeaders, kinds];
    } else if (number + others >= total) {
        problem = direction == IWSRows ? @"A table keeps at least one row that isn't a header or footer row." : @"A table keeps at least one column that isn't a header column.";
    } else if (IWSMergeCrosses(model, direction, kind == IWSFooterRows ? total - number : number)) {
        problem = [NSString stringWithFormat:@"Merged cells would be split between the %@ and the body.", kinds];
    }
    if (problem) { IWSFail(errAEEventFailed, @"%@", problem); return; }
    IWSPerform(tableInfo, IWSCommandGroup(tableInfo, @[IWSSetNumberOfHeaders(tableInfo, kind, number),
        [[NSClassFromString(@"TSTCommandFixStylesInHeadersOrFooters") alloc] initWithTableInfo:tableInfo region:kind oldNumber:current newNumber:number]]));
}

- (void)setScriptHeaderRowCount:(NSUInteger)number { [self iwsSetNumberOf:IWSHeaderRows to:number]; }
- (void)setScriptHeaderColumnCount:(NSUInteger)number { [self iwsSetNumberOf:IWSHeaderColumns to:number]; }
- (void)setScriptFooterRowCount:(NSUInteger)number { [self iwsSetNumberOf:IWSFooterRows to:number]; }

#pragma mark Size

// A table is as wide as its columns and as high as its rows. iWork's setters
// of a table's width and height do resize the columns or the rows, but from
// sizes they remember: setting the height puts the columns back as they were
// before the width was set. Here every column or row that isn't hidden is
// resized in proportion, with the command for resizing one. (Dragging the
// handles of a table scales its name with it, which a script that asks for
// a height would not expect.) Numbers keeps a row as high as its content
// needs, so a table can end up higher than was asked for.
- (void)iwsResize:(int)direction toSize:(double)size
{
    id tableInfo = [self tableInfo];
    NSString *key = direction == IWSRows ? @"scriptHeight" : @"scriptWidth";
    NSUInteger count = direction == IWSRows ? [self countOfScriptRows] : [self countOfScriptColumns];
    NSMutableDictionary *sizes = [NSMutableDictionary dictionary];
    double sum = 0;
    for (NSUInteger index = 0; index < count; index++) {
        id rowOrColumn = direction == IWSRows ? [self objectInScriptRowsAtIndex:index] : [self objectInScriptColumnsAtIndex:index];
        if (IWSIsHidden(rowOrColumn, direction)) continue;
        sizes[@(index)] = [rowOrColumn valueForKey:key];
        sum += [sizes[@(index)] doubleValue];
    }
    // The table is a little larger than its rows or columns together, by the lines at its edges.
    CGSize raw = CGSizeZero, strokes = CGSizeZero;
    [[tableInfo masterLayout] calculateRawTableSize:&raw andStrokeDelta:&strokes];
    double edges = (direction == IWSRows ? raw.height + strokes.height : raw.width + strokes.width) - sum;
    double scale = sum > 0 ? (size - edges) / sum : 0;
    if (!(scale > 0) || size - edges < [sizes count]) {
        IWSFail(errAECoercionFail, direction == IWSRows ? @"The table can't be made that short." : @"The table can't be made that narrow.");
        return;
    }
    IWSPerformGrouped(IWSDocumentRoot(tableInfo), ^{
        for (NSNumber *index in [[sizes allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
            double scaled = MAX([sizes[index] doubleValue] * scale, 1);
            IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandResizeColumnOrRow") alloc] initWithTableInfo:tableInfo rowOrColumn:direction atIndex:[index unsignedIntegerValue] count:1 toSize:scaled]);
        }
    });
}

- (void)setScriptWidth:(long long)width
{
    [self iwsResize:IWSColumns toSize:width];
}

- (void)setScriptHeight:(long long)height
{
    [self iwsResize:IWSRows toSize:height];
}

// make new row at end of rows, at beginning of rows: iWork adds a row below
// the last row or above the first, as Add Row Below and Add Row Above do
// with that row selected, and so a table with footer rows gets one more
// footer row, and one with header rows one more header row. A row at the
// end or the beginning is added to the body instead: below its last row or
// above its first. The same goes for a column at the beginning of a table
// with header columns. (before and after a row or column stay as they are,
// what Add Row Above and the others do with that row or column selected.)
- (id)iwsMakeInBody:(NSCreateCommand *)command made:(BOOL *)made
{
    NSPositionalSpecifier *location = [[command evaluatedArguments] objectForKey:@"Location"];
    if (![location isKindOfClass:[NSPositionalSpecifier class]]) return nil;
    [location setInsertionClassDescription:[command createClassDescription]];
    [location evaluate];
    NSInsertionPosition position = [location position];
    if ([location insertionContainer] != self || (position != NSPositionBeginning && position != NSPositionEnd)) return nil;
    id model = [[self tableInfo] tableModel];
    FourCharCode code = [[command createClassDescription] appleEventCode];
    if (code == 'NMRw') {
        NSUInteger headers = [model numberOfHeaderRows], footers = [model numberOfFooterRows], count = [self countOfScriptRows];
        if (headers + footers >= count) return nil;
        if (position == NSPositionEnd && footers) {
            *made = YES;
            return [[self objectInScriptRowsAtIndex:count - footers - 1] scriptAddRowBelowCommand:command];
        }
        if (position == NSPositionBeginning && headers) {
            *made = YES;
            return [[self objectInScriptRowsAtIndex:headers] scriptAddRowAboveCommand:command];
        }
    } else if (code == 'NMCo') {
        NSUInteger headers = [model numberOfHeaderColumns];
        if (position == NSPositionBeginning && headers && headers < [self countOfScriptColumns]) {
            *made = YES;
            return [[self objectInScriptColumnsAtIndex:headers] scriptAddColumnBeforeCommand:command];
        }
    }
    return nil;
}

// row count, column count: rows are added to the end of the body, as high
// as its last row, and removed from there, as long as they are empty;
// columns likewise at the right. iWork refuses a count that it can't make
// with "Invalid row count" and no more. Its setters also keep only the last
// 16 bits of the count, which made 65537 rows 1 and 100000 rows 34464.
- (BOOL)iwsCanSetCount:(NSUInteger)count direction:(int)direction
{
    id model = [[self tableInfo] tableModel];
    IWSCellRange populated = [model minPopulatedCellRange];
    BOOL empty = populated.origin.row == 0xffff || populated.origin.column == 0xff;
    NSUInteger least, most = IWSMostOf(direction);
    if (direction == IWSRows) {
        least = (empty ? 0 : populated.origin.row + populated.size.rows) + [model numberOfFooterRows];
        least = MAX(least, (NSUInteger)[model numberOfHeaderRows] + [model numberOfFooterRows] + 1);
    } else {
        least = empty ? 0 : populated.origin.column + populated.size.columns;
        least = MAX(least, (NSUInteger)[model numberOfHeaderColumns] + 1);
    }
    if (count >= least && count <= most) return YES;
    NSString *format = direction == IWSRows ? @"The row count of this table can be from %lu to %lu: only empty rows at the end of its body can be removed." : @"The column count of this table can be from %lu to %lu: only empty columns at its right can be removed.";
    IWSFail(errAEEventFailed, format, (unsigned long)least, (unsigned long)most);
    return NO;
}

- (void)iwsSetCount:(NSUInteger)count direction:(int)direction
{
    if ([self isLocked]) { IWSFail(errAEEventFailed, @"The table is locked."); return; }
    id tableInfo = [self tableInfo], model = [tableInfo tableModel];
    NSUInteger total = IWSCountOf(model, direction);
    if (count == total || ![self iwsCanSetCount:count direction:direction]) return;
    NSUInteger last = total - (direction == IWSRows ? [model numberOfFooterRows] : 0) - 1;
    if (count > total) IWSAddRows(self, direction, last, count - total, NO);
    else IWSRemoveRows(tableInfo, direction, [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(last + 1 - (total - count), total - count)]);
}

- (void)setScriptRowCount:(NSUInteger)count { [self iwsSetCount:count direction:IWSRows]; }
- (void)setScriptColumnCount:(NSUInteger)count { [self iwsSetCount:count direction:IWSColumns]; }

// make new row/column: iWork's own handler adds the row. It takes no notice
// of "with properties" and "with data" (a list of values for the cells).
- (id)scriptHandleCreateCommand:(NSScriptCommand *)command
{
    id documentRoot = IWSDocumentRoot([self tableInfo]);
    NSDictionary *properties = [(NSCreateCommand *)command resolvedKeyDictionary];
    id data = [[command evaluatedArguments] objectForKey:@"ObjectData"];
    IWSOpenGroup(documentRoot);
    BOOL made = NO;
    id result = [self iwsMakeInBody:(NSCreateCommand *)command made:&made];
    if (!made) result = ZKOrig(id, command);
    id created = [result isKindOfClass:[NSScriptObjectSpecifier class]] ? [result objectsByEvaluatingSpecifier] : nil;
    if ([created isKindOfClass:NSClassFromString(@"TMAScriptCellRangeWrapper")]) {
        if (data) [created setScriptValue:data];
        @try {
            for (NSString *key in properties) [created setValue:[properties objectForKey:key] forKey:key];
        }
        @catch (NSException *exception) {
            IWSFail(errAEEventFailed, @"Some of the properties can't be set.");
        }
    }
    IWSCloseGroup(documentRoot);
    return result;
}

#pragma mark Sorting

// sort table 1 by {column 3 of table 1, column 1 of table 1} direction {descending, ascending}
// iWork's sort takes one column. With a list of columns the rows are sorted
// by the first, those alike in it by the second, and so on, as with several
// rules in the Sort pane; a direction goes with each column, or one with all
// of them. One column is a list of one. (iWork's own sort takes one column
// and sorts the rows selected in the window, of whichever table the window's
// editor has.)
- (id)scriptSortCommand:(NSScriptCommand *)command
{
    NSAppleEventDescriptor *by = [[command appleEvent] paramDescriptorForKeyword:'NMsb'];
    if (!by) return ZKOrig(id, command);
    if ([by descriptorType] != typeAEList) {
        NSAppleEventDescriptor *list = [NSAppleEventDescriptor listDescriptor];
        [list insertDescriptor:by atIndex:1];
        by = list;
    }
    if ([self isLocked]) return IWSFail(errAEEventFailed, @"The table is locked.");
    NSAppleEventDescriptor *directions = [[command appleEvent] paramDescriptorForKeyword:'NMsd'];
    BOOL eachHasDirection = [directions descriptorType] == typeAEList;
    if (eachHasDirection && [directions numberOfItems] != [by numberOfItems]) {
        return IWSFail(errAEEventFailed, @"Give one direction, or a list with a direction for every column.");
    }
    id tableInfo = [self tableInfo], model = [tableInfo tableModel];
    NSMutableArray *rules = [NSMutableArray array];
    NSMutableIndexSet *columns = [NSMutableIndexSet indexSet];
    for (NSInteger index = 1; index <= [by numberOfItems]; index++) {
        id column = [[NSScriptObjectSpecifier objectSpecifierWithDescriptor:[by descriptorAtIndex:index]] objectsByEvaluatingSpecifier];
        if (!IWSIsColumn(column) || [[column tableInfoProxy] tableInfo] != tableInfo || [columns containsIndex:[column cellRange].origin.column]) {
            return IWSFail(errAEEventFailed, @"The columns to sort by must be different columns of the table.");
        }
        NSAppleEventDescriptor *direction = eachHasDirection ? [directions descriptorAtIndex:index] : directions;
        FourCharCode code = direction ? [direction enumCodeValue] : 'ascn';
        if (code != 'ascn' && code != 'dscn') return IWSFail(errAECoercionFail, @"A direction is ascending or descending.");
        [columns addIndex:[column cellRange].origin.column];
        [rules addObject:[NSClassFromString(@"TSTTableSortRule") ruleWithColumnIndex:[column cellRange].origin.column direction:code == 'dscn']];
    }
    if (![rules count]) return IWSFail(errAEEventFailed, @"Give a column to sort by.");
    IWSCellRange body = [model bodyRowRange], rows = body;
    id inRows = [[command evaluatedArguments] objectForKey:@"inRows"];
    if (inRows) {
        if (![inRows isKindOfClass:NSClassFromString(@"TMAScriptCellRangeWrapper")] || [[inRows tableInfoProxy] tableInfo] != tableInfo) {
            return IWSFail(errAEEventFailed, @"The rows to sort must be a range of the table.");
        }
        rows = [inRows cellRange];
        if (rows.origin.row < body.origin.row || rows.origin.row + rows.size.rows > body.origin.row + body.size.rows) {
            return IWSFail(errAEEventFailed, @"Only rows of the body of the table can be sorted.");
        }
    }
    id mapping = [tableInfo mappingForSortWithRules:rules inRowRange:NSMakeRange(rows.origin.row, rows.size.rows)];
    if (!mapping) return IWSFail(errAEEventFailed, @"The rows can’t be sorted.");
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandSort") alloc] initWithTableInfo:tableInfo mapping:mapping]);
    return nil;
}

// range "A1:Z99" of a table that has fewer cells: iWork says only that "The
// range value cannot be retrieved". Without that error Cocoa reports that
// it can't get the range, and names it, as it does for a cell.
- (id)valueInScriptRangesWithName:(NSString *)name
{
    NSScriptCommand *command = [NSScriptCommand currentCommand];
    BOOL hadError = [command scriptErrorNumber] != noErr;
    id range = ZKOrig(id, name);
    if (!range && !hadError && [command scriptErrorNumber] == errAEEventFailed) {
        [command setScriptErrorNumber:noErr];
        [command setScriptErrorString:nil];
    }
    return range;
}

- (NSArray *)scriptMergedRanges
{
    NSMutableArray *ranges = [NSMutableArray array];
    id iterator = [IWSMergedRanges([[self tableInfo] tableModel]) iterator];
    while ([iterator hasNextMergeRegion]) [ranges addObject:IWSRangeWrapper(self, [iterator nextMergeRegion])];
    return ranges;
}

+ (void)load
{
    IWSAddMethods("IWSTable", "TMAScriptTableInfoProxy");
}

@end

#pragma mark - Properties that are lists of objects

// name of merged ranges of table 1, item 2 of merged ranges of table 1
// To Cocoa, a property whose value is a list of objects (merged ranges, and
// any other) has a type with no class, so a script can't ask for a property
// of the objects in it, or for one of them: "Can't make name of merged
// ranges of table 1 into type specifier." The type of such a list is given
// the class of its objects. A property of them is answered with a list, as
// it is for several elements ("name of every range"): Cocoa works out the
// type of an answer from the specifiers it goes through, and a property
// that is a list is counted as one that stands for several objects. And an
// item of the list is taken from the list (Cocoa would count the list as
// one item).
@interface IWSScriptListTypeDescription : NSObject
@end

@implementation IWSScriptListTypeDescription

- (NSClassDescription *)classDescription
{
    return ZKOrig(NSClassDescription *) ?: [[self elementTypeDescription] classDescription];
}

+ (void)load
{
    IWSAddMethods("IWSScriptListTypeDescription", "NSScriptListTypeDescription");
}

@end

@interface IWSPropertySpecifier : NSObject
@end

@implementation IWSPropertySpecifier

- (id)_moreCompleteVariantOfTypeDescription:(id)type
{
    id ownType = [self _typeDescription];
    if ([ownType isList] && type != ownType) type = [[NSClassFromString(@"NSScriptListTypeDescription") alloc] initWithElementTypeDescription:type];
    return ZKOrig(id, type);
}

+ (void)load
{
    IWSAddMethods("IWSPropertySpecifier", "NSPropertySpecifier");
}

@end

@interface IWSIndexSpecifier : NSObject
@end

@implementation IWSIndexSpecifier

static BOOL IWSIsItemOfListProperty(NSScriptObjectSpecifier *specifier)
{
    NSScriptObjectSpecifier *container = [specifier containerSpecifier];
    return ![[specifier key] length] && [container isKindOfClass:[NSPropertySpecifier class]] && [[container _typeDescription] isList];
}

- (id)objectsByEvaluatingWithContainers:(id)containers
{
    NSIndexSpecifier *specifier = (NSIndexSpecifier *)self;
    if (!IWSIsItemOfListProperty(specifier) || ![containers isKindOfClass:[NSArray class]]) return ZKOrig(id, containers);
    NSInteger index = [specifier index], count = [containers count];
    if (index < 0) index += count;
    if (index < 0 || index >= count) {
        [specifier setEvaluationErrorNumber:NSInvalidIndexSpecifierError];
        NSScriptCommand *command = [NSScriptCommand currentCommand];
        [command setScriptErrorNumber:errAEIllegalIndex];
        [command setScriptErrorOffendingObjectDescriptor:[specifier descriptor]];
        return nil;
    }
    return [containers objectAtIndex:index];
}

- (id)_typeDescription
{
    NSScriptObjectSpecifier *specifier = (NSScriptObjectSpecifier *)self;
    if (!IWSIsItemOfListProperty(specifier)) return ZKOrig(id);
    return [[[specifier containerSpecifier] _typeDescription] elementTypeDescription];
}

- (id)_moreCompleteVariantOfTypeDescription:(id)type
{
    NSScriptObjectSpecifier *specifier = (NSScriptObjectSpecifier *)self;
    if (!IWSIsItemOfListProperty(specifier)) return ZKOrig(id, type);
    // One item: the list it is in doesn't make it several.
    NSScriptObjectSpecifier *owner = [[specifier containerSpecifier] containerSpecifier];
    return owner ? [owner _moreCompleteVariantOfTypeDescription:type] : type;
}

+ (void)load
{
    IWSAddMethods("IWSIndexSpecifier", "NSIndexSpecifier");
}

@end
