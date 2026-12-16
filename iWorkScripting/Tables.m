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
//    several columns;
//  - the rules of conditional highlighting of cells, with their conditions
//    and styles (and the conditions of rules, which Numbers' filters share);
//  - the text of a cell as rich text: formatting of part of it, links and
//    several paragraphs.
//
//  iWork's scripting objects for the cells of a table (TMAScriptCellWrapper
//  and the others, all TMAScriptCellRangeWrapper) hold the table's proxy and
//  a cell range. Its setters for formatting select the range and then ask
//  the table editor to do what the inspector would. Here the commands are
//  made directly, with a selection object that is only used to name the
//  cells, so the selection the user sees stays where it is and no window is
//  needed. Some of iWork's setters are replaced for the same reason.
//
#import "Tables.h"
#import "Text.h"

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

// Formats, styles, borders and highlight rules pass over the cells of rows
// and columns that are hidden, by hand or by the filter, as the inspector
// does with cells selected across them. Cells that are all hidden would be
// passed over without a word.
static BOOL IWSCanFormat(id range)
{
    if (!IWSCanChange(range)) return NO;
    id model = IWSTableModel(range);
    IWSCellRange cells = [range cellRange];
    BOOL rowsHidden = YES, columnsHidden = YES;
    for (NSUInteger row = cells.origin.row; rowsHidden && row < (NSUInteger)cells.origin.row + cells.size.rows; row++) {
        rowsHidden = [model hidingStateForRow:row] != 0;
    }
    for (NSUInteger column = cells.origin.column; columnsHidden && column < (NSUInteger)cells.origin.column + cells.size.columns; column++) {
        columnsHidden = [model hidingStateForColumn:column] != 0;
    }
    if (!rowsHidden && !columnsHidden) return YES;
    IWSFail(errAEEventFailed, @"The cells are in hidden rows or columns, which formatting passes over, as in the window. Show them, or turn the table’s filter off, first.");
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

enum { IWSCurrentFormatIsExplicit = 0x10 };

// The format that the cell was given, as against one it has taken from its
// content (TSUFormatType; automatic for the latter).
static int IWSExplicitFormatType(id cell)
{
    IWSCellFields *fields = cell ? IWSFields(cell) : NULL;
    return fields && (fields->explicitFormatFlags & IWSCurrentFormatIsExplicit) ? fields->currentFormat.type : IWSFormatTypeAutomatic;
}

// The custom formats are the document's own, for numbers, text or dates.
static BOOL IWSIsCustomFormat(int type)
{
    return type >= IWSFormatTypeCustomNumber && type <= IWSFormatTypeCustomDateTime;
}

// A format that a cell with the automatic format takes from what was typed
// in it ("$5", "12%", "1h 30m", a date) or from its formula, and shows its
// value in. Plain numbers and text have none.
static BOOL IWSIsTakenFormat(int type)
{
    switch (type) {
        case IWSFormatTypeCurrency: case IWSFormatTypePercent: case IWSFormatTypeScientific:
        case IWSFormatTypeFraction: case IWSFormatTypeDateTime: case IWSFormatTypeDuration:
            return YES;
        default:
            return NO;
    }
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

// Whether the cell is in a row or column that is hidden, by hand or by the
// filter.
static BOOL IWSIsHiddenCell(id tableModel, NSUInteger row, NSUInteger column)
{
    return [tableModel hidingStateForRow:row] != 0 || [tableModel hidingStateForColumn:column] != 0;
}

// Empties the cells, as the Delete key does, keeping their formats and
// styles. The command passes over the cells of rows and columns that are
// hidden, as the window does with the cells selected there. A script that
// names cells means them, as when it sets their values: those are emptied
// as typing nothing into each would (see -[IWSTableCell setScriptValue:]).
static void IWSClearCells(id range)
{
    id tableInfo = IWSTableInfo(range), model = [tableInfo tableModel], proxy = [range tableInfoProxy];
    IWSCellRange cells = [range cellRange];
    NSMutableArray *hiddenCells = [NSMutableArray array];
    for (NSUInteger row = cells.origin.row; row < (NSUInteger)cells.origin.row + cells.size.rows; row++) {
        for (NSUInteger column = cells.origin.column; column < (NSUInteger)cells.origin.column + cells.size.columns; column++) {
            if (!IWSIsHiddenCell(model, row, column)) continue;
            id cellWrapper = IWSCellWrapper(proxy, row, column), cell = IWSCell(cellWrapper);
            // A pop-up menu keeps its choice, as with the Delete key.
            if (!cell || IWSPopUpMenuModel(cell)) continue;
            if (IWSFields(cell)->valueType != IWSCellValueEmpty || IWSFields(cell)->formula) [hiddenCells addObject:cellWrapper];
        }
    }
    id command = [[NSClassFromString(@"TSTCommandDeleteCellContents") alloc] initWithTableInfo:tableInfo selection:IWSSelection(range)];
    if (![hiddenCells count]) {
        IWSPerform(tableInfo, command);
        return;
    }
    IWSPerformGrouped(IWSDocumentRoot(tableInfo), ^{
        IWSPerform(tableInfo, command);
        for (id cellWrapper in hiddenCells) [cellWrapper setScriptValue:[NSNull null]];
    });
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
// A property of a style, or nil if the style doesn't have it (iWork answers
// NSNull).
static id IWSStyleValue(id style, int property)
{
    id value = [style boxedValueForProperty:property];
    return value == [NSNull null] ? nil : value;
}

static void IWSStyleCells(id range, void (^fill)(id map))
{
    if (!IWSCanFormat(range)) return;
    id map = [NSClassFromString(@"TSSPropertyMap") propertyMap];
    fill(map);
    id tableInfo = IWSTableInfo(range);
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandStyleCells") alloc] initWithTableInfo:tableInfo selection:IWSSelection(range) properties:map context:[tableInfo context]]);
}

static NSNumber *IWSEnumCode(int value, const FourCharCode *codes, int count)
{
    return @(codes[value >= 0 && value < count ? value : 0]);
}

static int IWSEnumValue(id code, const FourCharCode *codes, int count)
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
    // No color is no line, as a border with no line reads.
    if (color && IWSIsMissingValue(color)) return [NSClassFromString(@"TSDStroke") emptyStroke];
    if (color && ![color isKindOfClass:[NSColor class]]) return IWSFail(errAECoercionFail, @"The stroke color of a border must be a color, or missing value for no line.");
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
    if (!IWSCanFormat(range)) return;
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

// The most places a number in a numeral system is padded to.
enum { IWSMaximumBasePlaces = 30 };

// TSUMultipleChoiceListInitialValue: what a pop-up menu cell starts with.
enum { IWSPopUpStartsBlank = 0, IWSPopUpStartsWithFirstItem = 1 };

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
    if (!IWSCanFormat(range)) return;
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
    if (!IWSCanFormat(range)) return YES;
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
    if (direction == IWSRows && [model hasActiveFilters]) {
        // As in the window, where Add Row Above and Below are dimmed and the
        // handle for adding rows is gone while a filter is on.
        problem = @"Rows can’t be added to a table while it is filtered: set its filtered to false first.";
    } else if (total + count > IWSMostOf(direction)) {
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

#pragma mark Fills

// The ways of filling with an image of the Image Fill menu, in its order.
enum { IWSImageOriginalSize, IWSImageStretch, IWSImageTile, IWSImageScaleToFill, IWSImageScaleToFit };
static const FourCharCode IWSImageFillTypeCodes[] = { 'orsz', 'strc', 'tile', 'sclt', 'sclf' };
enum { IWSLinearGradient, IWSRadialGradient };
static const FourCharCode IWSGradientTypeCodes[] = { 'IWgl', 'IWgr' };

NSString * const IWSFillKindKey = @"scriptBackgroundFillType";
NSString * const IWSGradientStartColorKey = @"scriptGradientStartColor";
NSString * const IWSGradientEndColorKey = @"scriptGradientEndColor";
NSString * const IWSGradientAngleKey = @"scriptGradientAngle";
NSString * const IWSFillImageKey = @"scriptFillImage";
NSString * const IWSGradientStopsKey = @"scriptGradientStops";
NSString * const IWSGradientTypeKey = @"scriptGradientType";
NSString * const IWSImageFillTypeKey = @"scriptImageFillType";
NSString * const IWSImageScaleKey = @"scriptImageScale";
NSString * const IWSImageTintColorKey = @"scriptImageTintColor";
NSString * const IWSImageTintOpacityKey = @"scriptImageTintOpacity";

// The keys of a color stop record.
static NSString * const IWSStopColorKey = @"color";
static NSString * const IWSStopLocationKey = @"location";
static NSString * const IWSStopMidpointKey = @"midpoint";
static NSString * const IWSStopOpacityKey = @"opacity";

static double IWSRoundedPercent(double fraction)
{
    return round(fraction * 10000) / 100;
}

// The fill as choosing a kind in the Fill menu makes it from the one there
// was: what can be kept (colors, an angle, an image) is kept, the rest is
// the theme's.
static id IWSFillOfKind(id fill, long long kind, id theme)
{
    Class utilities = NSClassFromString(@"TMAFillInspectorUtilities");
    if (kind == IWSNoFill) return nil;
    if ([utilities fillTypeForFill:fill] == kind) return fill;
    return [utilities fillByCoercingFill:fill toFillType:(unsigned long long)kind theme:theme];
}

// A percentage a script gave, as a fraction; NO, with the script's error
// set, if it isn't a number from low to high.
static BOOL IWSPercentage(id value, double low, double high, NSString *message, double *fraction)
{
    if (![value isKindOfClass:[NSNumber class]] || [value doubleValue] < low || [value doubleValue] > high) {
        IWSFail(errAEEventFailed, @"%@", message);
        return NO;
    }
    *fraction = [value doubleValue] / 100;
    return YES;
}

// The stops of a gradient from color stop records, sorted by location.
// Without locations the stops are spread evenly, as Evenly Distribute does.
static NSMutableArray *IWSGradientStopsFromRecords(id records)
{
    NSString *usage = @"Gradient stops must be a list of two or more records, each with a color, and a location, a midpoint and an opacity from 0 to 100 if wanted.";
    if (![records isKindOfClass:[NSArray class]] || [records count] < 2) return IWSFail(errAEEventFailed, @"%@", usage);
    NSUInteger count = [records count], located = 0;
    for (id record in records) {
        if (![record isKindOfClass:[NSDictionary class]] || ![record[IWSStopColorKey] isKindOfClass:[NSColor class]]) return IWSFail(errAEEventFailed, @"%@", usage);
        if (record[IWSStopLocationKey]) located++;
    }
    if (located && located != count) return IWSFail(errAEEventFailed, @"Give every color stop a location, or none of them to spread them evenly.");
    NSMutableArray *stops = [NSMutableArray array];
    for (NSUInteger i = 0; i < count; i++) {
        NSDictionary *record = records[i];
        double location = (double)i / (count - 1), midpoint = 0.5, opacity = 1;
        if (located && !IWSPercentage(record[IWSStopLocationKey], 0, 100, @"The location of a color stop must be a percentage from 0 to 100.", &location)) return nil;
        if (record[IWSStopMidpointKey] && !IWSPercentage(record[IWSStopMidpointKey], 0, 100, @"The midpoint of a color stop must be a percentage from 0 to 100 of the way to the next stop.", &midpoint)) return nil;
        if (record[IWSStopOpacityKey] && !IWSPercentage(record[IWSStopOpacityKey], 0, 100, @"The opacity of a color stop must be a percentage from 0 to 100.", &opacity)) return nil;
        id color = IWSModelColor([record[IWSStopColorKey] colorWithAlphaComponent:opacity]);
        [stops addObject:[NSClassFromString(@"TSDGradientStop") gradientStopWithColor:color fraction:location inflection:midpoint]];
    }
    [stops sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(id one, id other) {
        return [one fraction] < [other fraction] ? NSOrderedAscending : [one fraction] > [other fraction] ? NSOrderedDescending : NSOrderedSame;
    }];
    return stops;
}

static id IWSGradientOfFill(id fill)
{
    return [fill isKindOfClass:NSClassFromString(@"TSDGradient")] ? fill : nil;
}

// The image of an image fill, as a file in the app's temporary folder named
// as the file it came from; it is written the first time it is asked for.
static NSURL *IWSFileOfImageFill(id fill)
{
    static NSMutableDictionary *copies;
    id data = [fill isKindOfClass:NSClassFromString(@"TSDImageFill")] ? [fill imageData] : nil;
    if (!data) return nil;
    if (!copies) copies = [NSMutableDictionary dictionary];
    NSString *key = [NSString stringWithFormat:@"%p-%p", [data context], data];
    NSURL *url = copies[key];
    if (url && [url checkResourceIsReachableAndReturnError:NULL]) return url;
    NSString *folder = [NSString stringWithFormat:@"%@iWork Scripting %d/%@", NSTemporaryDirectory(), getpid(), key];
    [[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
    url = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:[data filename] ?: @"Image"]];
    if (![data writeToURL:url error:NULL]) return nil;
    copies[key] = url;
    return url;
}

id IWSFillProperty(id fill, NSString *key)
{
    id gradient = IWSGradientOfFill(fill);
    id image = [fill isKindOfClass:NSClassFromString(@"TSDImageFill")] ? fill : nil;
    int technique = image ? [image technique] : -1;
    NSColor *tint = image ? IWSColorFromModel([image tintColor]) : nil;
    if ([key isEqualToString:IWSFillKindKey]) return @([NSClassFromString(@"TMAFillInspectorUtilities") fillTypeForFill:fill]);
    if ([key isEqualToString:IWSGradientStartColorKey]) return [IWSColorFromModel([gradient firstColor]) colorWithAlphaComponent:1.0];
    if ([key isEqualToString:IWSGradientEndColorKey]) return [IWSColorFromModel([gradient lastColor]) colorWithAlphaComponent:1.0];
    if ([key isEqualToString:IWSGradientAngleKey]) {
        if (!gradient) return nil;
        double degrees = fmod([gradient gradientAngleInDegrees], 360);
        return @(round((degrees < 0 ? degrees + 360 : degrees) * 100) / 100);
    }
    if ([key isEqualToString:IWSGradientStopsKey]) {
        if (!gradient) return nil;
        NSMutableArray *records = [NSMutableArray array];
        for (id stop in [gradient gradientStops]) {
            NSColor *color = IWSColorFromModel([stop color]) ?: [NSColor blackColor];
            [records addObject:@{ IWSStopColorKey: [color colorWithAlphaComponent:1.0], IWSStopLocationKey: @(IWSRoundedPercent([stop fraction])), IWSStopMidpointKey: @(IWSRoundedPercent([stop inflection])), IWSStopOpacityKey: @(lround([color alphaComponent] * 100)) }];
        }
        return records;
    }
    if ([key isEqualToString:IWSGradientTypeKey]) return gradient ? @(IWSGradientTypeCodes[[gradient gradientType] == IWSRadialGradient]) : nil;
    if ([key isEqualToString:IWSFillImageKey]) return IWSFileOfImageFill(image);
    if ([key isEqualToString:IWSImageFillTypeKey]) return technique >= IWSImageOriginalSize && technique <= IWSImageScaleToFit ? @(IWSImageFillTypeCodes[technique]) : nil;
    if ([key isEqualToString:IWSImageScaleKey]) return technique == IWSImageOriginalSize || technique == IWSImageTile ? @(lround([(id <TSDImageFill>)image scale] * 100)) : nil;
    if ([key isEqualToString:IWSImageTintColorKey]) return [tint colorWithAlphaComponent:1.0];
    if ([key isEqualToString:IWSImageTintOpacityKey]) return tint ? @(lround([tint alphaComponent] * 100)) : nil;
    return nil;
}

// The gradient for start color, end color and color angle to change. A fill
// that isn't a gradient becomes one from top to bottom, from and to its color
// (or white), as Gradient Fill makes it.
static id IWSPlainGradientToChange(id fill)
{
    id gradient = IWSGradientOfFill(fill);
    Class angleGradient = NSClassFromString(@"TSDAngleGradient");
    if ([gradient isKindOfClass:angleGradient]) return [gradient mutableCopy];
    if (gradient) {
        return [[angleGradient alloc] initWithGradientStops:[gradient gradientStops] type:[gradient gradientType] opacity:[(id <TSDGradient>)gradient opacity] angle:[gradient gradientAngleInDegrees] * M_PI / 180];
    }
    id color = [fill isKindOfClass:NSClassFromString(@"TSDColorFill")] ? [fill color] : IWSModelColor([NSColor whiteColor]);
    return [[angleGradient alloc] initWithStartColor:color endColor:color type:IWSLinearGradient angle:M_PI_2];
}

// An image file fills the object, scaled to fill it; missing value takes an
// image fill away. An image that replaces another keeps how it was shown,
// its scale and its tint, as choosing one in the inspector does.
static id IWSFillWithImageFile(id fill, id file, id documentRoot)
{
    Class imageFill = NSClassFromString(@"TSDImageFill");
    if (IWSIsMissingValue(file)) return [fill isKindOfClass:imageFill] ? [NSNull null] : fill;
    NSURL *url = [file isKindOfClass:[NSURL class]] ? file : [file isKindOfClass:[NSString class]] && [file hasPrefix:@"/"] ? [NSURL fileURLWithPath:file] : nil;
    if (!url) return IWSFail(errAECoercionFail, @"Fill image must be a file or missing value.");
    NSString *type = [[NSWorkspace sharedWorkspace] typeOfFile:[url path] error:NULL];
    id data = type && [NSImageRep imageRepClassForType:type] ? [NSClassFromString(@"TSPData") dataFromURL:url context:[documentRoot context]] : nil;
    if (!data) return IWSFail(errAEEventFailed, @"The file “%@” isn’t an image that can be read.", [url lastPathComponent]);
    if (![fill isKindOfClass:imageFill]) return [[imageFill alloc] initWithImageData:data technique:IWSImageScaleToFill tintColor:nil size:CGSizeZero originalImageData:nil];
    CGFloat scale = [(id <TSDImageFill>)fill scale];
    id image = [fill mutableCopy];
    [image setImageData:data];
    [image setScale:scale];
    return image;
}

id IWSFillWithProperty(id fill, NSString *key, id value, id documentRoot)
{
    Class utilities = NSClassFromString(@"TMAFillInspectorUtilities");
    id theme = [documentRoot theme];
    if ([key isEqualToString:IWSFillKindKey]) {
        long long kind = [value isKindOfClass:[NSNumber class]] ? [value longLongValue] : -1;
        if (kind < IWSNoFill || kind > IWSTintedImageFill) return IWSFail(errAEEventFailed, @"Background fill type must be no fill, color fill, gradient fill, advanced gradient fill, image fill or advanced image fill.");
        return IWSFillOfKind(fill, kind, theme) ?: [NSNull null];
    }
    if ([key isEqualToString:IWSGradientStartColorKey] || [key isEqualToString:IWSGradientEndColorKey]) {
        BOOL start = [key isEqualToString:IWSGradientStartColorKey];
        if (![value isKindOfClass:[NSColor class]]) return IWSFail(errAECoercionFail, @"%@", start ? @"Start color must be a color." : @"End color must be a color.");
        id gradient = IWSPlainGradientToChange(fill), color = IWSModelColor([value colorWithAlphaComponent:1.0]);
        if (start) [gradient setFirstColor:color];
        else [gradient setLastColor:color];
        return gradient;
    }
    if ([key isEqualToString:IWSGradientAngleKey]) {
        if (![value isKindOfClass:[NSNumber class]] || [value doubleValue] < 0 || [value doubleValue] > 360) return IWSFail(errAEEventFailed, @"Color angle must be a number of degrees between 0 and 360.");
        id gradient = IWSPlainGradientToChange(fill);
        [gradient setGradientAngle:[value doubleValue] * M_PI / 180];
        return gradient;
    }
    if ([key isEqualToString:IWSGradientStopsKey]) {
        NSArray *stops = IWSGradientStopsFromRecords(value);
        if (!stops) return nil;
        id gradient = [IWSFillOfKind(fill, IWSAdvancedGradientFill, theme) mutableCopy];
        [gradient setGradientStops:stops];
        return gradient;
    }
    if ([key isEqualToString:IWSGradientTypeKey]) {
        FourCharCode code = [value isKindOfClass:[NSNumber class]] ? (FourCharCode)[value unsignedIntValue] : 0;
        if (code != IWSGradientTypeCodes[IWSLinearGradient] && code != IWSGradientTypeCodes[IWSRadialGradient]) return IWSFail(errAEEventFailed, @"Gradient type must be linear or radial.");
        NSUInteger type = code == IWSGradientTypeCodes[IWSRadialGradient] ? IWSRadialGradient : IWSLinearGradient;
        if (IWSGradientOfFill(fill) && [fill gradientType] == type) return fill;
        // Linear and radial are in the Advanced Gradient Fill pane only.
        id gradient = [IWSFillOfKind(fill, IWSAdvancedGradientFill, theme) mutableCopy];
        [gradient setGradientType:type];
        return gradient;
    }
    if ([key isEqualToString:IWSFillImageKey]) return IWSFillWithImageFile(fill, value, documentRoot);
    // The rest change an image fill.
    if (![fill isKindOfClass:NSClassFromString(@"TSDImageFill")]) return IWSFail(errAEEventFailed, @"There is no image fill to change: set the fill image first.");
    id image = [fill mutableCopy];
    int technique = [fill technique];
    id tint = [fill tintColor];
    if ([key isEqualToString:IWSImageFillTypeKey]) {
        FourCharCode code = [value isKindOfClass:[NSNumber class]] ? (FourCharCode)[value unsignedIntValue] : 0;
        for (technique = IWSImageOriginalSize; technique <= IWSImageScaleToFit && IWSImageFillTypeCodes[technique] != code; technique++);
        if (technique > IWSImageScaleToFit) return IWSFail(errAEEventFailed, @"Image fill type must be original, stretch, tile, scale fill or scale fit.");
        [image setTechnique:technique];
    } else if ([key isEqualToString:IWSImageScaleKey]) {
        // The inspector offers a scale for these two only, from 10% to 200%.
        if (technique != IWSImageOriginalSize && technique != IWSImageTile) return IWSFail(errAEEventFailed, @"Only an image at its original size or tiled has a scale; set image fill type to original or tile first.");
        double scale;
        if (!IWSPercentage(value, 10, 200, @"Image scale must be a percentage from 10 to 200.", &scale)) return nil;
        [image setScale:scale];
    } else if ([key isEqualToString:IWSImageTintColorKey]) {
        if (IWSIsMissingValue(value)) return tint ? IWSFillOfKind(fill, IWSImageFill, theme) : fill;
        if (![value isKindOfClass:[NSColor class]]) return IWSFail(errAECoercionFail, @"Image tint color must be a color or missing value.");
        // A new tint has the opacity of the one Advanced Image Fill gives.
        if (!tint) tint = [[utilities fillByCoercingFill:fill toFillType:IWSTintedImageFill theme:theme] tintColor];
        CGFloat alpha = tint ? [IWSColorFromModel(tint) alphaComponent] : 1;
        [image setTintColor:IWSModelColor([value colorWithAlphaComponent:alpha])];
    } else if ([key isEqualToString:IWSImageTintOpacityKey]) {
        if (!tint) return IWSFail(errAEEventFailed, @"The image has no tint: set its image tint color first.");
        double opacity;
        if (!IWSPercentage(value, 0, 100, @"Image tint opacity must be a percentage from 0 to 100.", &opacity)) return nil;
        [image setTintColor:IWSModelColor([IWSColorFromModel(tint) colorWithAlphaComponent:opacity])];
    }
    return image;
}

// The fill properties of the dictionary, for the classes given them by
// IWSAddFillProperties, whose objects are IWSFillOwners. A value that leaves
// the fill as it was changes nothing.
@interface IWSFillScripting : NSObject
@end

@implementation IWSFillScripting

- (id)iwsFillValueForKey:(NSString *)key
{
    return IWSFillProperty([(id <IWSFillOwner>)self iwsFill], key);
}

- (void)iwsSetFillValue:(id)value forKey:(NSString *)key
{
    id <IWSFillOwner> owner = (id <IWSFillOwner>)self;
    if ([owner respondsToSelector:@selector(iwsCanChangeFill)] && ![owner iwsCanChangeFill]) return;
    id fill = [owner iwsFill];
    id root = [owner respondsToSelector:@selector(iwsFillDocumentRoot)] ? [owner iwsFillDocumentRoot] : IWSDocumentRootForScriptObject(owner);
    id changed = IWSFillWithProperty(fill, key, value, root);
    if (!changed) return;
    // A kind the fill doesn't have yet comes from the object's Fill menu.
    if ([key isEqualToString:IWSFillKindKey] && changed != fill && [owner respondsToSelector:@selector(iwsDefaultFillOfKind:)]) {
        changed = [owner iwsDefaultFillOfKind:[value longLongValue]];
    }
    if (changed == [NSNull null]) changed = nil;
    if (changed == fill) return;
    if ([owner respondsToSelector:@selector(iwsCanTakeFill:)] && ![owner iwsCanTakeFill:changed]) return;
    [owner iwsSetFill:changed];
}

- (id)scriptBackgroundFillType { return [self iwsFillValueForKey:IWSFillKindKey]; }
- (void)setScriptBackgroundFillType:(id)kind { [self iwsSetFillValue:kind forKey:IWSFillKindKey]; }
- (id)scriptGradientStartColor { return [self iwsFillValueForKey:IWSGradientStartColorKey]; }
- (void)setScriptGradientStartColor:(id)color { [self iwsSetFillValue:color forKey:IWSGradientStartColorKey]; }
- (id)scriptGradientEndColor { return [self iwsFillValueForKey:IWSGradientEndColorKey]; }
- (void)setScriptGradientEndColor:(id)color { [self iwsSetFillValue:color forKey:IWSGradientEndColorKey]; }
- (id)scriptGradientAngle { return [self iwsFillValueForKey:IWSGradientAngleKey]; }
- (void)setScriptGradientAngle:(id)angle { [self iwsSetFillValue:angle forKey:IWSGradientAngleKey]; }
- (id)scriptGradientStops { return [self iwsFillValueForKey:IWSGradientStopsKey]; }
- (void)setScriptGradientStops:(id)stops { [self iwsSetFillValue:stops forKey:IWSGradientStopsKey]; }
- (id)scriptGradientType { return [self iwsFillValueForKey:IWSGradientTypeKey]; }
- (void)setScriptGradientType:(id)type { [self iwsSetFillValue:type forKey:IWSGradientTypeKey]; }
- (id)scriptFillImage { return [self iwsFillValueForKey:IWSFillImageKey]; }
- (void)setScriptFillImage:(id)file { [self iwsSetFillValue:file forKey:IWSFillImageKey]; }
- (id)scriptImageFillType { return [self iwsFillValueForKey:IWSImageFillTypeKey]; }
- (void)setScriptImageFillType:(id)type { [self iwsSetFillValue:type forKey:IWSImageFillTypeKey]; }
- (id)scriptImageScale { return [self iwsFillValueForKey:IWSImageScaleKey]; }
- (void)setScriptImageScale:(id)scale { [self iwsSetFillValue:scale forKey:IWSImageScaleKey]; }
- (id)scriptImageTintColor { return [self iwsFillValueForKey:IWSImageTintColorKey]; }
- (void)setScriptImageTintColor:(id)color { [self iwsSetFillValue:color forKey:IWSImageTintColorKey]; }
- (id)scriptImageTintOpacity { return [self iwsFillValueForKey:IWSImageTintOpacityKey]; }
- (void)setScriptImageTintOpacity:(id)opacity { [self iwsSetFillValue:opacity forKey:IWSImageTintOpacityKey]; }

@end

void IWSAddFillProperties(const char *className)
{
    IWSCopyMethods("IWSFillScripting", className);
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

// The format the first cell shows its value in. iWork's getter gives
// automatic for a cell with the automatic format, as the Data Format menu
// does; but the menu goes on to show the details of the format the value
// took from what was typed (the decimals of "$5", the units of "1h 30m"),
// and that is the format given here.
- (id)scriptFormat
{
    id cell = IWSFirstCell(self);
    // iWork gives custom formats a code that isn't one of the formats; custom
    // format name tells which.
    if (cell && IWSIsCustomFormat(IWSFormat(self).type)) return nil;
    if (!cell || [self scriptAutomaticFormat] == NO) return ZKOrig(id);
    IWSCellFields *fields = IWSFields(cell);
    int type = fields->valueType == IWSCellValueDuration ? IWSFormatTypeDuration : fields->currentFormat.type;
    if (!IWSIsTakenFormat(type)) return ZKOrig(id);
    fields->currentFormat.type = type;
    fields->explicitFormatFlags |= IWSCurrentFormatIsExplicit;
    return [self p_scriptFormatValueForCell:cell];
}

// Whether the first cell has the automatic format, the one the Data Format
// menu calls Automatic: its values are shown as typed.
- (BOOL)scriptAutomaticFormat
{
    id cell = IWSFirstCell(self);
    return !cell || !(IWSFields(cell)->explicitFormatFlags & IWSCurrentFormatIsExplicit);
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
    return IWSEnumCode([IWSTextStyleValue(self, TSWPUnderline) intValue], IWSUnderlineCodes, 3);
}

- (void)setScriptUnderlineType:(id)code
{
    int value = IWSEnumValue(code, IWSUnderlineCodes, 3);
    if (value < 0) { IWSFail(errAECoercionFail, @"Not a kind of underline."); return; }
    IWSStyleCells(self, ^(id map) { [map setIntValue:value forProperty:TSWPUnderline]; });
}

- (id)scriptStrikethroughType
{
    return IWSEnumCode([IWSTextStyleValue(self, TSWPStrikethru) intValue], IWSStrikethroughCodes, 3);
}

- (void)setScriptStrikethroughType:(id)code
{
    int value = IWSEnumValue(code, IWSStrikethroughCodes, 3);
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
    int alignment = IWSEnumValue(code, codes, 5);
    if (alignment < 0) { ZKOrig(void, code); return; }
    IWSStyleCells(self, ^(id map) { [map setIntValue:alignment forProperty:TSWPAlignment]; });
}

- (void)setScriptVerticalAlignment:(id)code
{
    static const FourCharCode codes[] = { 'avtp', 'actr', 'avbt' };
    int alignment = IWSEnumValue(code, codes, 3);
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
    if (!IWSCanFormat(self)) return;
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

// missing value takes the fill away, as No Fill in the Cell inspector does,
// header cells included. (Without a fill of their own, cells have that of
// the table style, which for header cells is a color.)
- (void)setScriptFillColor:(id)color
{
    if (IWSIsMissingValue(color)) {
        if ([self iwsFill]) [self iwsSetFill:nil];
        return;
    }
    if (![color isKindOfClass:[NSColor class]]) { IWSFail(errAECoercionFail, @"A background color is a color or missing value."); return; }
    if (!IWSCanFormat(self)) return;
    id tableInfo = IWSTableInfo(self);
    id fill = [NSClassFromString(@"TSDColorFill") colorWithColor:IWSModelColor(color)];
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandSetFillProperty") alloc] initWithTableInfo:tableInfo selection:IWSSelection(self) fill:fill context:[tableInfo context]]);
}

// The space between the text of the cells and their edges, the same on all
// four sides, as Text Inset in the Text inspector sets it.
- (id)scriptTextInset
{
    id padding = IWSStyleValue([self p_cellStyle], TSTCellPadding);
    return padding ? @([padding topInset]) : nil;
}

- (void)setScriptTextInset:(id)inset
{
    if (![inset isKindOfClass:[NSNumber class]] || [inset doubleValue] < 0 || [inset doubleValue] > 1000) {
        IWSFail(errAEEventFailed, @"Text inset must be a number of points between 0 and 1000.");
        return;
    }
    CGFloat points = [inset doubleValue];
    id padding = [NSClassFromString(@"TSWPPadding") paddingWithTopInset:points leftInset:points bottomInset:points rightInset:points];
    IWSStyleCells(self, ^(id map) { [map setObject:padding forProperty:TSTCellPadding]; });
}

// Gradients and images, the other fills of the Cell inspector: the fill
// properties (IWSFillScripting). The fill read is that of the first cell; a
// fill set is for every cell.
- (id)iwsFill
{
    return IWSStyleValue([self p_cellStyle], TSTCellFill);
}

- (BOOL)iwsCanChangeFill
{
    return IWSCanFormat(self);
}

- (id)iwsFillDocumentRoot
{
    return IWSDocumentRoot(IWSTableInfo(self));
}

- (void)iwsSetFill:(id)fill
{
    if (!IWSCanFormat(self)) return;
    id tableInfo = IWSTableInfo(self);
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
    return IWSFormatHasDecimals(format.type) ? IWSEnumCode(format.number.negativeStyle, IWSNegativeStyleCodes, 4) : nil;
}

- (void)setScriptNegativeStyle:(id)code
{
    int style = IWSEnumValue(code, IWSNegativeStyleCodes, 4);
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
    int index = IWSEnumValue(code, IWSFractionAccuracyCodes, 9);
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
    return format.type == IWSFormatTypeDuration ? IWSEnumCode(format.duration.style, IWSDurationStyleCodes, 3) : nil;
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
    int unit = IWSEnumValue(code, IWSDurationUnitCodes, 6);
    if (unit < 0) { IWSFail(errAECoercionFail, @"Not a duration unit."); return; }
    [self iwsSetDurationFormat:^(IWSCellFormat *format) {
        format->duration.largestUnit = 1 << unit;
        format->duration.useAutomaticUnits = NO;
    }];
}

- (void)setScriptSmallestDurationUnit:(id)code
{
    int unit = IWSEnumValue(code, IWSDurationUnitCodes, 6);
    if (unit < 0) { IWSFail(errAECoercionFail, @"Not a duration unit."); return; }
    [self iwsSetDurationFormat:^(IWSCellFormat *format) {
        format->duration.smallestUnit = 1 << unit;
        format->duration.useAutomaticUnits = NO;
    }];
}

- (void)setScriptDurationStyle:(id)code
{
    int style = IWSEnumValue(code, IWSDurationStyleCodes, 3);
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

#pragma mark Numeral systems

- (id)scriptNumeralBase
{
    IWSCellFormat format = IWSFormat(self);
    return format.type == IWSFormatTypeBase ? @([IWSNumberFormat(format) base]) : nil;
}

- (void)setScriptNumeralBase:(id)value
{
    if (![value isKindOfClass:[NSNumber class]] || [value doubleValue] != [value integerValue] || [value integerValue] < 2 || [value integerValue] > 36) {
        IWSFail(errAECoercionFail, @"The base of a numeral system is a whole number from 2 to 36.");
        return;
    }
    IWSFormatCellsOfType(self, IWSFormatTypeBase, @"numeral system", ^id (id tableInfo, id selection, IWSCellFormat format) {
        return [[NSClassFromString(@"TSTCommandSetBase") alloc] initWithTableInfo:tableInfo selection:selection base:(unsigned char)[value integerValue]];
    });
}

- (id)scriptBasePlaces
{
    IWSCellFormat format = IWSFormat(self);
    return format.type == IWSFormatTypeBase ? @([IWSNumberFormat(format) basePlaces]) : nil;
}

- (void)setScriptBasePlaces:(id)value
{
    if (![value isKindOfClass:[NSNumber class]] || [value doubleValue] != [value integerValue] || [value integerValue] < 0 || [value integerValue] > IWSMaximumBasePlaces) {
        IWSFail(errAECoercionFail, @"The places of a numeral system are a whole number from 0 to %d.", IWSMaximumBasePlaces);
        return;
    }
    IWSFormatCellsOfType(self, IWSFormatTypeBase, @"numeral system", ^id (id tableInfo, id selection, IWSCellFormat format) {
        return [[NSClassFromString(@"TSTCommandSetBasePlaces") alloc] initWithTableInfo:tableInfo selection:selection basePlaces:(unsigned char)[value integerValue]];
    });
}

- (id)scriptTwosComplement
{
    IWSCellFormat format = IWSFormat(self);
    return format.type == IWSFormatTypeBase ? @(![IWSNumberFormat(format) baseUseMinusSign]) : nil;
}

// Two's complement is for the bases of binary, octal and hexadecimal
// numbers, as in the Numeral System inspector; cells in other bases keep
// the minus sign.
- (void)setScriptTwosComplement:(BOOL)flag
{
    BOOL found = IWSFormatCellsOfKind(self, ^id (IWSCellFormat format, int valueType) {
        if (format.type != IWSFormatTypeBase) return nil;
        NSUInteger base = [IWSNumberFormat(format) base];
        return !flag || base == 2 || base == 8 || base == 16 ? @YES : nil;
    }, ^id (id tableInfo, id selection, IWSCellFormat format, id kind) {
        return [[NSClassFromString(@"TSTCommandSetBaseUseMinusSign") alloc] initWithTableInfo:tableInfo selection:selection baseUseMinusSign:!flag];
    });
    if (!found) IWSFail(errAEEventFailed, flag ? @"Only cells with the numeral system format in base 2, 8 or 16 can show two's complement." : @"Set the format of the cells to numeral system first.");
}

#pragma mark Controls and pop-up menus

// How a slider or stepper shows its value: TSUFormatType and the codes of
// the format enumeration. A number is given as the class, as format gives it.
static const int IWSControlFormatTypes[] = { IWSFormatTypeNumber, IWSFormatTypeCurrency, IWSFormatTypePercent, IWSFormatTypeFraction, IWSFormatTypeScientific };
static const FourCharCode IWSControlFormatCodes[] = { 'nmbr', 'fcur', 'fper', 'ffra', 'fsci' };

- (id)scriptControlFormat
{
    IWSCellFormat format = IWSFormat(self);
    if (!IWSFormatIsControl(format.type)) return nil;
    for (int i = 0; i < 5; i++) {
        if (IWSControlFormatTypes[i] == format.control.displayFormatType) {
            return i == 0 ? [NSAppleEventDescriptor descriptorWithTypeCode:IWSControlFormatCodes[i]] : [NSAppleEventDescriptor descriptorWithEnumCode:IWSControlFormatCodes[i]];
        }
    }
    return nil;
}

- (void)setScriptControlFormat:(id)code
{
    int type = [self p_formatTypeForScriptFormatValue:code];
    BOOL valid = NO;
    for (int i = 0; i < 5; i++) if (IWSControlFormatTypes[i] == type) valid = YES;
    if (!valid) {
        IWSFail(errAECoercionFail, @"A slider or stepper shows its value as a number, currency, percent, fraction or scientific.");
        return;
    }
    BOOL found = IWSFormatCellsOfKind(self, ^id (IWSCellFormat format, int valueType) {
        return IWSFormatIsControl(format.type) ? @YES : nil;
    }, ^id (id tableInfo, id selection, IWSCellFormat format, id kind) {
        return [[NSClassFromString(@"TSTCommandSetControlCellsDisplayNumberFormat") alloc] initWithTableInfo:tableInfo selection:selection desiredFormatType:type];
    });
    if (!found) IWSFail(errAEEventFailed, @"Set the format of the cells to slider or stepper first.");
}

- (id)scriptPopUpMenuStartsBlank
{
    IWSCellFormat format = IWSFormat(self);
    return format.type == IWSFormatTypePopUpMenu ? @(format.multipleChoiceList.initialValue == IWSPopUpStartsBlank) : nil;
}

// As Start with Blank and Start with First Item do. The command is given
// the cells of the menu that show nothing now, which it gives back their
// blank when the menu starts with its first item again.
- (void)setScriptPopUpMenuStartsBlank:(BOOL)flag
{
    id proxy = [self tableInfoProxy];
    IWSFormatCellsOfType(self, IWSFormatTypePopUpMenu, @"pop up menu", ^id (id tableInfo, id selection, IWSCellFormat format) {
        NSMutableArray *blanks = [NSMutableArray array];
        IWSCellRange cells = [[selection cellRegion] boundingCellRange];
        for (NSUInteger row = cells.origin.row; row < cells.origin.row + cells.size.rows; row++) {
            for (NSUInteger column = cells.origin.column; column < cells.origin.column + cells.size.columns; column++) {
                id cell = IWSCell(IWSCellWrapper(proxy, row, column));
                if (!cell || IWSFields(cell)->currentFormat.type != IWSFormatTypePopUpMenu) continue;
                int valueType = IWSFields(cell)->valueType;
                if (valueType != IWSCellValueEmpty && !(valueType == IWSCellValueString && ![IWSFields(cell)->value.string.string length])) continue;
                [blanks addObject:@((unsigned int)row | (unsigned int)column << 16)];
            }
        }
        IWSPopUpMenuFormat menu = { format.multipleChoiceList.initialValue, format.multipleChoiceList.formatID, format.multipleChoiceList.data };
        return [[NSClassFromString(@"TSTCommandSetMultipleChoiceListFormatForInitialValue") alloc] initWithTableInfo:tableInfo selection:selection multipleChoiceListFormat:menu initialValue:flag ? IWSPopUpStartsBlank : IWSPopUpStartsWithFirstItem emptyCellIDsArray:blanks];
    });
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
    if (!IWSCanFormat(self)) return;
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

// A custom format is kept in the document's list, by the key in the format
// of the cell.
- (id)scriptCustomFormatName
{
    IWSCellFormat format = IWSFormat(self);
    if (!IWSIsCustomFormat(format.type)) return nil;
    return [[[IWSDocumentRoot(IWSTableInfo(self)) customFormatList] customFormatWrapperForKey:format.custom.formatID] formatName];
}

// As choosing one of the document's custom formats in the Data Format menu.
- (void)setScriptCustomFormatName:(id)name
{
    if (![name isKindOfClass:[NSString class]]) { IWSFail(errAECoercionFail, @"The name of a custom format is text."); return; }
    if (!IWSCanFormat(self)) return;
    id list = [IWSDocumentRoot(IWSTableInfo(self)) customFormatList];
    IWSCellFormat format;
    bzero(&format, sizeof(format));
    for (NSNumber *key in [list allNumberKeys]) {
        id wrapper = [list customFormatWrapperForKey:[key unsignedIntValue]];
        if (![[wrapper formatName] isEqualToString:name]) continue;
        format.type = [wrapper formatType];
        format.custom.formatID = [key unsignedIntValue];
        break;
    }
    if (!format.type) { IWSFail(errAEEventFailed, @"The document has no custom format named “%@”.", name); return; }
    IWSFormatCells(self, ^id (id tableInfo, id selection) {
        return [[NSClassFromString(@"TSTCommandSetMultipleCellsCustom") alloc] initWithTableInfo:tableInfo selection:selection desiredFormat:format];
    });
}

+ (void)load
{
    IWSAddMethods("IWSTableRange", "TMAScriptCellRangeWrapper");
    IWSAddFillProperties("TMAScriptCellRangeWrapper");
}

@end

#pragma mark - Custom formats

// A document's custom formats are kept in its list of them
// (TSTCustomFormatList), each under a key that the formats of cells and of
// chart labels refer to. A script defines one with a format code, as
// spreadsheets write formats, and it is made from that as the importer of
// spreadsheets makes one: EITNumberFormatParser reads the code, and
// EITNumberFormatMapper gives the definition of each of its sections. The
// exporter (EETNumberFormat) writes the code back.

_Static_assert(sizeof(IWSCustomFormatData) == 0x38, "TSUCustomFormatData layout");
_Static_assert(sizeof(IWSCustomFormatRule) == 0x48, "TSUCustomFormatCondition layout");
_Static_assert(sizeof(IWSCustomFormatDefinition) == 0x68, "TSUCustomFormat layout");

static void IWSRetain(id object) { if (object) CFRetain((__bridge CFTypeRef)object); }
static void IWSRelease(id object) { if (object) CFRelease((__bridge CFTypeRef)object); }

static void IWSFreeCustomFormatData(IWSCustomFormatData *data)
{
    IWSRelease(data->formatString);
    IWSRelease(data->interstitialStrings);
    IWSRelease(data->interstitialStringInsertionIndexes);
}

// Releases what IWSMakeCustomFormat put in a definition.
static void IWSFreeCustomFormat(IWSCustomFormatDefinition *format)
{
    IWSRelease(format->name);
    IWSFreeCustomFormatData(&format->defaultFormatData);
    for (IWSCustomFormatRule *rule = format->rules; rule < format->rulesEnd; rule++) IWSFreeCustomFormatData(&rule->data);
    free(format->rules);
    bzero(format, sizeof(*format));
}

// The definition of a custom format for dates or for text: its format
// string, retained, and nothing else, as the Custom Format sheet makes it.
static IWSCustomFormatData IWSPlainCustomFormatData(NSString *formatString)
{
    IWSCustomFormatData data;
    bzero(&data, sizeof(data));
    IWSRetain(formatString);
    data.formatString = formatString;
    data.scaleFactor = 1;
    data.fractionAccuracy = -3;
    data.flags = IWSCustomFormatDataDefaultFlags;
    return data;
}

// Text in a format string for dates is quoted; the parser gives the text
// before and after the code's date on their own.
static NSString *IWSQuotedText(NSString *text)
{
    return [NSString stringWithFormat:@"'%@'", [text stringByReplacingOccurrencesOfString:@"'" withString:@"''"]];
}

// A format string for text has its text as it is, around the character
// that stands for the cell's text.
static NSString *IWSUnquotedText(NSString *string)
{
    NSMutableString *text = [NSMutableString string];
    for (NSUInteger i = 0; i < [string length]; i++) {
        unichar c = [string characterAtIndex:i];
        if (c != '\'') {
            [text appendFormat:@"%C", c];
        } else if (i + 1 < [string length] && [string characterAtIndex:i + 1] == '\'') {
            [text appendString:@"'"];
            i++;
        }
    }
    return text;
}

// A hyphen in a format code for numbers is shown as it is, as spreadsheets
// show it; the importer shows one between digits twice unless it is escaped,
// as spreadsheets write it ("000\-00\-0000"). That of E- (scientific
// notation) stays.
static NSString *IWSEscapedHyphens(NSString *code)
{
    NSMutableString *result = [NSMutableString string];
    NSUInteger length = [code length];
    for (NSUInteger i = 0; i < length; i++) {
        unichar c = [code characterAtIndex:i];
        if (c == '"' || c == '[') {
            unichar end = c == '"' ? '"' : ']';
            NSUInteger j = i + 1;
            while (j < length && [code characterAtIndex:j] != end) j++;
            [result appendString:[code substringWithRange:NSMakeRange(i, MIN(j + 1, length) - i)]];
            i = j;
        } else if (c == '\\' && i + 1 < length) {
            [result appendString:[code substringWithRange:NSMakeRange(i, 2)]];
            i++;
        } else if (c == '-' && !(i > 0 && ([code characterAtIndex:i - 1] == 'E' || [code characterAtIndex:i - 1] == 'e'))) {
            [result appendString:@"\\-"];
        } else {
            [result appendFormat:@"%C", c];
        }
    }
    return result;
}

static BOOL IWSIsDigitPlaceholder(unichar c)
{
    return c == '0' || c == '#' || c == '?';
}

// The importer makes custom formats of sections for numbers but not of
// plain scientific notation, and its definition of a section with an
// exponent (E+00) counts the exponent as text after the last digit, so the
// digits go astray. The exponent ends in digits.
static void IWSCorrectExponent(IWSCustomFormatData *data)
{
    NSString *string = data->formatString;
    BOOL quoted = NO;
    for (NSUInteger i = 0; i + 2 < [string length]; i++) {
        unichar c = [string characterAtIndex:i], sign = [string characterAtIndex:i + 1];
        if (c == '\'') quoted = !quoted;
        if (quoted || (c != 'E' && c != 'e') || (sign != '+' && sign != '-')) continue;
        NSUInteger end = i + 2;
        while (end < [string length] && IWSIsDigitPlaceholder([string characterAtIndex:end])) end++;
        if (end == i + 2) continue;
        NSUInteger length = end - i;
        data->indexFromRightOfLastDigitPlaceholder = data->indexFromRightOfLastDigitPlaceholder > length ? data->indexFromRightOfLastDigitPlaceholder - length : 0;
        return;
    }
}

// The definition a format code gives, for a custom format of that name.
// Returns NO, having set the script's error, for a code that can't be one.
static BOOL IWSMakeCustomFormat(IWSCustomFormatDefinition *format, NSString *name, NSString *code)
{
    bzero(format, sizeof(*format));
    id parser = nil;
    @try {
        Class parserClass = NSClassFromString(@"EITNumberFormatParser");
        id converter = [NSClassFromString(@"ECCurrencyConverter") currencyConverter];
        parser = [parserClass parseNumberFormat:code currencyConverter:converter];
        if (parser && ![parser isDateTime] && [code rangeOfString:@"-"].length) parser = [parserClass parseNumberFormat:IWSEscapedHyphens(code) currencyConverter:converter];
    } @catch (NSException *exception) {
        parser = nil;
    }
    if (![code length] || !parser || ![parser isSupported] || ![parser branchCount]) {
        IWSFail(errAEEventFailed, @"“%@” isn't a format code that can be used.", code);
        return NO;
    }
    if ([parser isDuration]) {
        IWSFail(errAEEventFailed, @"A custom format is for numbers, for dates and times or for text; “%@” is a format for durations.", code);
        return NO;
    }
    IWSRetain(name);
    format->name = name;
    if ([parser isDateTime]) {
        NSString *string = [[[parser branchAtIndex:0] formatString] stringByReplacingOccurrencesOfString:@";" withString:@""];
        if ([[parser prefix] length]) string = [IWSQuotedText([parser prefix]) stringByAppendingString:string];
        if ([[parser suffix] length]) string = [string stringByAppendingString:IWSQuotedText([parser suffix])];
        format->formatType = IWSFormatTypeCustomDateTime;
        format->defaultFormatData = IWSPlainCustomFormatData(string);
    } else if ([parser isText]) {
        NSString *string = [NSString stringWithFormat:@"%@%@%@", [parser prefix] ?: @"", IWSUnquotedText([parser formatString] ?: @""), [parser suffix] ?: @""];
        format->formatType = IWSFormatTypeCustomText;
        format->defaultFormatData = IWSPlainCustomFormatData(string);
    } else {
        // Sections for numbers: the last without a condition of its own is the
        // definition for the numbers no rule takes, and the others are rules,
        // in order. The parser gives the conditions that spreadsheets imply for
        // sections without one (positive; negative; zero).
        NSMutableArray *sections = [NSMutableArray array];
        NSUInteger defaultSection = NSNotFound;
        for (unsigned long long i = 0; i < [parser branchCount]; i++) {
            id branch = [parser branchAtIndex:i];
            if (!branch || [branch isText]) continue;
            [sections addObject:@(i)];
            if (![branch hasCondition]) defaultSection = i;
        }
        if (defaultSection == NSNotFound) {
            IWSFail(errAEEventFailed, @"The last section of the format code “%@” needs to be one without a condition, for the numbers that meet none.", code);
            IWSFreeCustomFormat(format);
            return NO;
        }
        format->formatType = IWSFormatTypeCustomNumber;
        format->defaultFormatData = [NSClassFromString(@"EITNumberFormatMapper") mapCustomNumberFormatData:[parser branchAtIndex:defaultSection] isForChart:NO];
        IWSCorrectExponent(&format->defaultFormatData);
        format->rules = calloc([sections count], sizeof(IWSCustomFormatRule));
        format->rulesEnd = format->rulesCapacity = format->rules;
        for (NSNumber *section in sections) {
            NSUInteger i = [section unsignedIntegerValue];
            id <TSUPair> pair = [parser conditionValuePairAtBranch:i];
            if (i == defaultSection || !pair) continue;
            IWSCustomFormatRule *rule = format->rulesEnd++;
            format->rulesCapacity = format->rulesEnd;
            rule->conditionType = [[pair first] intValue];
            rule->conditionValue = [[pair second] doubleValue];
            rule->data = [NSClassFromString(@"EITNumberFormatMapper") mapCustomNumberFormatData:[parser branchAtIndex:i] isForChart:NO];
            IWSCorrectExponent(&rule->data);
            rule->data.formatName = name;
            rule->data.flags |= IWSCustomFormatDataIsCondition;
        }
    }
    format->defaultFormatData.formatName = name;
    format->defaultFormatData.flags &= ~IWSCustomFormatDataIsCondition;
    if (!format->defaultFormatData.formatString) {
        IWSFail(errAEEventFailed, @"“%@” isn't a format code that can be used.", code);
        IWSFreeCustomFormat(format);
        return NO;
    }
    return YES;
}

// What EETNumberFormat asks of the export it is part of when it writes the
// format code of a custom format.
@interface IWSFormatCodeExport : NSObject
- (id)currencyConverter;
@end

@implementation IWSFormatCodeExport
- (id)currencyConverter { return [NSClassFromString(@"ECCurrencyConverter") currencyConverter]; }
@end

// The exporter writes the commas that divide by a thousand just before the
// decimal point ("#,##0,.0"), where the importer doesn't take them for that;
// spreadsheets put them after the decimals ("#,##0.0,").
static NSString *IWSScaleCommasAfterDecimals(NSString *code)
{
    NSMutableString *result = [NSMutableString string];
    NSUInteger length = [code length];
    for (NSUInteger i = 0; i < length; i++) {
        unichar c = [code characterAtIndex:i];
        if (c == '"' || c == '[') {
            // Quoted text, or a condition or currency in brackets, as it is.
            unichar end = c == '"' ? '"' : ']';
            NSUInteger j = i + 1;
            while (j < length && [code characterAtIndex:j] != end) j++;
            [result appendString:[code substringWithRange:NSMakeRange(i, MIN(j + 1, length) - i)]];
            i = j;
            continue;
        }
        if (c == ',' && i > 0 && IWSIsDigitPlaceholder([code characterAtIndex:i - 1])) {
            NSUInteger point = i;
            while (point < length && [code characterAtIndex:point] == ',') point++;
            if (point < length && [code characterAtIndex:point] == '.') {
                NSUInteger end = point + 1;
                while (end < length && IWSIsDigitPlaceholder([code characterAtIndex:end])) end++;
                [result appendString:[code substringWithRange:NSMakeRange(point, end - point)]];
                [result appendString:[code substringWithRange:NSMakeRange(i, point - i)]];
                i = end - 1;
                continue;
            }
        }
        [result appendFormat:@"%C", c];
    }
    return result;
}

// The format code of a custom format, as exporting it to a spreadsheet
// writes it, but with every rule (a spreadsheet takes two at most).
static NSString *IWSCustomFormatCode(id wrapper)
{
    IWSCustomFormatDefinition *format = [wrapper pointerToTSUCustomFormat];
    if (!format) return nil;
    if (format->formatType == IWSFormatTypeCustomDateTime) {
        Class exporter = NSClassFromString(@"EETNumberFormat");
        return [NSClassFromString(@"TCNumberFormatUtilities") cleanDateTimeFormatString:format->defaultFormatData.formatString withMappings:[exporter dateTimeFormatTokenMappings]];
    }
    Class exporter = NSClassFromString(@"EETNumberFormat");
    IWSFormatCodeExport *export = [[IWSFormatCodeExport alloc] init];
    NSMutableArray *sections = [NSMutableArray array];
    for (IWSCustomFormatRule *rule = format->rules; rule < format->rulesEnd; rule++) {
        NSString *condition = [exporter mapCustomConditionAndValueToString:rule->conditionType value:rule->conditionValue];
        NSString *section = [exporter mapCustomNumberFormatStructureToString:&rule->data formatType:format->formatType state:export];
        [sections addObject:[NSString stringWithFormat:@"%@%@", condition ?: @"", section ?: @""]];
    }
    NSString *section = [exporter mapCustomNumberFormatStructureToString:&format->defaultFormatData formatType:format->formatType state:export];
    [sections addObject:section ?: @""];
    NSString *code = [sections componentsJoinedByString:@";"];
    return format->formatType == IWSFormatTypeCustomNumber ? IWSScaleCommasAfterDecimals(code) : code;
}

static NSDocument *IWSDocumentWithRoot(id root)
{
    for (NSDocument *document in [NSApp orderedDocuments]) {
        if ([document respondsToSelector:@selector(documentRoot)] && [document documentRoot] == root) return document;
    }
    return nil;
}

// The key of the custom format of that name, or 0.
static unsigned int IWSCustomFormatKey(id root, NSString *name)
{
    id list = [root customFormatList];
    for (NSNumber *key in [list allNumberKeys]) {
        if ([[[list customFormatWrapperForKey:[key unsignedIntValue]] formatName] isEqualToString:name]) return [key unsignedIntValue];
    }
    return 0;
}

@interface IWSCustomFormat : NSObject
@property (strong) id documentRoot;
@property unsigned int key;                 // 0 until the object is in a document
@property (copy) NSString *pendingName;
@property (copy) NSString *pendingCode;
@end

@implementation IWSCustomFormat

+ (id)customFormatWithKey:(unsigned int)key documentRoot:(id)root
{
    IWSCustomFormat *object = [[self alloc] init];
    object.key = key;
    object.documentRoot = root;
    return object;
}

- (id)iwsWrapper
{
    return _key ? [[_documentRoot customFormatList] customFormatWrapperForKey:_key] : nil;
}

- (BOOL)isEqual:(id)other
{
    return [other isKindOfClass:[IWSCustomFormat class]] && _key && [(IWSCustomFormat *)other key] == _key && [other documentRoot] == _documentRoot;
}

- (NSUInteger)hash
{
    return _key;
}

- (NSScriptObjectSpecifier *)objectSpecifier
{
    NSDocument *document = IWSDocumentWithRoot(_documentRoot);
    NSString *name = [[self iwsWrapper] formatName];
    if (!document || !name) return nil;
    NSScriptClassDescription *description = [NSScriptClassDescription classDescriptionForClass:[document class]];
    return [[NSNameSpecifier alloc] initWithContainerClassDescription:description containerSpecifier:[document objectSpecifier] key:@"scriptCustomFormats" name:name];
}

- (NSString *)name
{
    return _key ? [[self iwsWrapper] formatName] : _pendingName;
}

- (id)scriptFormat
{
    int type = _key ? [[self iwsWrapper] formatType] : 0;
    if (type == IWSFormatTypeCustomNumber) return [NSAppleEventDescriptor descriptorWithTypeCode:'nmbr'];
    if (type == IWSFormatTypeCustomText) return [NSAppleEventDescriptor descriptorWithTypeCode:'ctxt'];
    if (type == IWSFormatTypeCustomDateTime) return [NSAppleEventDescriptor descriptorWithEnumCode:'fdtm'];
    return nil;
}

- (NSString *)scriptFormatCode
{
    return _key ? IWSCustomFormatCode([self iwsWrapper]) : _pendingCode;
}

// As the Custom Format sheet changes a custom format it edits: the cells
// and labels in it show the change. Its kind stays.
- (void)iwsChangeName:(NSString *)name code:(NSString *)code
{
    id wrapper = [self iwsWrapper];
    if (!wrapper) { IWSFail(errAENoSuchObject, @"The custom format is no longer in the document."); return; }
    if (![name isEqualToString:[wrapper formatName]] && IWSCustomFormatKey(_documentRoot, name)) {
        IWSFail(errAEEventFailed, @"The document already has a custom format named “%@”.", name);
        return;
    }
    IWSCustomFormatDefinition format;
    if (!IWSMakeCustomFormat(&format, name, code)) return;
    if (format.formatType != [wrapper formatType]) {
        IWSFail(errAEEventFailed, @"A custom format keeps its kind: “%@” is for %@.", [wrapper formatName], [wrapper formatType] == IWSFormatTypeCustomNumber ? @"numbers" : [wrapper formatType] == IWSFormatTypeCustomText ? @"text" : @"dates and times");
        IWSFreeCustomFormat(&format);
        return;
    }
    id changed = [[NSClassFromString(@"TSUCustomFormatWrapper") alloc] initWithCustomFormat:&format];
    IWSEnqueue(_documentRoot, [[NSClassFromString(@"TSACommandUpdateCustomFormat") alloc] initWithContext:[_documentRoot context] customFormat:changed customFormatID:_key]);
    changed = nil;
    IWSFreeCustomFormat(&format);
}

- (void)setName:(NSString *)name
{
    if (![name isKindOfClass:[NSString class]] || ![name length]) { IWSFail(errAECoercionFail, @"A custom format needs a name."); return; }
    if (!_key) { self.pendingName = name; return; }
    if ([name isEqualToString:[self name]]) return;
    [self iwsChangeName:name code:IWSCustomFormatCode([self iwsWrapper])];
}

- (void)setScriptFormatCode:(NSString *)code
{
    if (![code isKindOfClass:[NSString class]]) { IWSFail(errAECoercionFail, @"A format code is text."); return; }
    if (!_key) { self.pendingCode = code; return; }
    [self iwsChangeName:[self name] code:code];
}

@end

@interface IWSDocumentCustomFormats : NSObject
@end

@implementation IWSDocumentCustomFormats

- (NSArray *)scriptCustomFormats
{
    id root = [(NSDocument *)self documentRoot];
    NSMutableArray *formats = [NSMutableArray array];
    NSArray *keys = [[[root customFormatList] allNumberKeys] sortedArrayUsingSelector:@selector(compare:)];
    for (NSNumber *key in keys) [formats addObject:[IWSCustomFormat customFormatWithKey:[key unsignedIntValue] documentRoot:root]];
    return formats;
}

// As Create Custom Format adds one, with the name the sheet would suggest
// when the script gives none.
static void IWSAddCustomFormat(NSDocument *document, IWSCustomFormat *object)
{
    id root = [(id)document documentRoot];
    if (object.key) { IWSFail(errAEEventFailed, @"The custom format is already in a document."); return; }
    if (![object.pendingCode length]) { IWSFail(errAEEventFailed, @"A new custom format needs a format code."); return; }
    NSString *name = object.pendingName;
    if (!name) {
        NSBundle *bundle = [NSBundle bundleForClass:NSClassFromString(@"TSADocumentRoot")];
        name = [bundle localizedStringForKey:@"Custom Format" value:@"" table:@"TSApplication"];
        NSString *numbered = [bundle localizedStringForKey:@"Custom Format %lu" value:@"" table:@"TSApplication"];
        for (unsigned long i = 1; IWSCustomFormatKey(root, name); i++) name = [NSString stringWithFormat:numbered, i];
    } else if (IWSCustomFormatKey(root, name)) {
        IWSFail(errAEEventFailed, @"The document already has a custom format named “%@”.", name);
        return;
    }
    IWSCustomFormatDefinition format;
    if (!IWSMakeCustomFormat(&format, name, object.pendingCode)) return;
    id wrapper = [[NSClassFromString(@"TSUCustomFormatWrapper") alloc] initWithCustomFormat:&format];
    IWSEnqueue(root, [[NSClassFromString(@"TSACommandAddCustomFormat") alloc] initWithContext:[root context] customFormat:wrapper forReplacement:NO]);
    wrapper = nil;
    IWSFreeCustomFormat(&format);
    object.key = IWSCustomFormatKey(root, name);
    object.documentRoot = root;
    if (!object.key) IWSFail(errAEEventFailed, @"The custom format “%@” couldn't be added.", name);
}

- (void)insertObject:(IWSCustomFormat *)format inScriptCustomFormatsAtIndex:(NSUInteger)index
{
    IWSAddCustomFormat((NSDocument *)self, format);
}

// As deleting it in the Custom Format sheet: what was in it gets the plain
// format of its kind (for numbers, the one the sheet works out from the
// definition), and the custom format leaves the list.
- (void)removeObjectFromScriptCustomFormatsAtIndex:(NSUInteger)index
{
    NSArray *formats = [self scriptCustomFormats];
    if (index >= [formats count]) return;
    id root = [(NSDocument *)self documentRoot];
    IWSCustomFormat *object = [formats objectAtIndex:index];
    id wrapper = [object iwsWrapper];
    IWSCellFormat replacement;
    bzero(&replacement, sizeof(replacement));
    id format = nil;
    if ([wrapper formatType] == IWSFormatTypeCustomDateTime) {
        format = [NSClassFromString(@"TSUFormatObject") defaultDateFormat];
    } else if ([wrapper formatType] == IWSFormatTypeCustomText) {
        replacement.type = IWSFormatTypeText;
    } else {
        IWSCellFormat custom;
        bzero(&custom, sizeof(custom));
        custom.type = IWSFormatTypeCustomNumber;
        custom.custom.formatID = object.key;
        custom.custom.data = &[wrapper pointerToTSUCustomFormat]->defaultFormatData;
        IWSCellFormat (*makeDefault)(id, SEL, IWSCellFormat) = (void *)class_getMethodImplementation(NSClassFromString(@"TSTCommandSetAutomaticFormat"), @selector(p_makeADefaultNumberFormat:));
        replacement = makeDefault(nil, @selector(p_makeADefaultNumberFormat:), custom);
    }
    if (!format) format = [[NSClassFromString(@"TSUFormatObject") alloc] initWithTSUFormatFormatStruct:replacement];
    IWSEnqueue(root, [[NSClassFromString(@"TSACommandReplaceCustomFormat") alloc] initWithContext:[root context] customFormat:wrapper replacementFormat:format]);
}

+ (void)load
{
    for (NSString *class in @[@"TPMacDocument", @"KNMacDocument", @"TNMacDocument"]) {
        if (NSClassFromString(class)) IWSCopyMethods("IWSDocumentCustomFormats", [class UTF8String]);
    }
    // make new custom format at document 1 with properties {name:…, format code:…}
    IWSRegisterCreator('TbXf', ^id(NSCreateCommand *command, id container) {
        if ([container isKindOfClass:[IWSCustomFormat class]]) container = IWSDocumentWithRoot([container documentRoot]);
        if (![container isKindOfClass:[NSDocument class]] || ![container respondsToSelector:@selector(scriptCustomFormats)]) return nil;
        IWSCustomFormat *format = [[IWSCustomFormat alloc] init];
        IWSApplyProperties(command, format);
        if ([command scriptErrorNumber] == noErr) IWSAddCustomFormat(container, format);
        return [command scriptErrorNumber] == noErr ? [format objectSpecifier] : nil;
    });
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
        IWSCellID cellID = [self cellRange].origin;
        if (!IWSIsHiddenCell(IWSTableModel(self), cellID.row, cellID.column)) {
            IWSClearCells(self);
            return;
        }
        // The command of the Delete key passes over a cell in a hidden row
        // or column; typing nothing into it empties it all the same.
        value = @"";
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

- (id)scriptCommentAuthor
{
    id cell = IWSCell(self);
    id storage = cell ? IWSFields(cell)->commentStorage : nil;
    return [[storage author] name];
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
        // A comment that is changed keeps its author, as it does when it is
        // changed by hand.
        id author = [current author] ?: IWSCurrentAuthor(documentRoot, nil);
        // A line of a comment ends in a line feed, as one typed does.
        storage = [[NSClassFromString(@"TSDCommentStorage") alloc] initWithContext:[tableInfo context] text:IWSNormalizedText(text) creationDate:[NSDate date] author:author];
        // Shown by its marker, without opening the comment's popover.
        IWSNoteScriptAnnotation(storage);
    }
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandApplyCellComment") alloc] initWithTableInfo:tableInfo cellID:[self cellRange].origin commentStorage:storage]);
    IWSCloseGroup(documentRoot);
}

+ (void)load
{
    IWSAddMethods("IWSTableCell", "TMAScriptCellWrapper");
}

@end

#pragma mark - Text of a cell

// The text of a cell, with formatting on part of it, links and several
// paragraphs, is a TSWPStorage of the cell (a rich text cell); other cells
// have a string. A script reads and changes a storage made as the cell
// editor makes its own: a copy of the cell's, or a new one with its string.
// That storage stays out of the document. After each change its text goes
// into the cell. Formatting of all of the text, with the text as it was, is
// formatting of the cell, as when the cell is formatted without being
// edited (so that a number stays one). Otherwise text that has no formatting
// of its own goes in as typed (so that "12" is a number), and other text as
// a copy of the storage, in a copy of the cell that replaces the cell. Undo
// puts the old cell back.

static char IWSCellTextKey;

@interface IWSCellText : NSObject
@property (nonatomic, strong) id cellWrapper;
@property (nonatomic, strong) id original;
@property (nonatomic, strong) id paragraphStyle;
@property (nonatomic) BOOL cellIsRichText;
@property (nonatomic) BOOL committing;
@end

@implementation IWSCellText
@end

static id IWSCellTextStorage(id cellWrapper)
{
    id tableInfo = IWSTableInfo(cellWrapper);
    id storage = nil;
    @try {
        storage = [[tableInfo editingState] storageForCellID:[cellWrapper cellRange].origin];
    }
    @catch (NSException *exception) {
        storage = nil;
    }
    if (!storage) return nil;
    // iWork's own setters of text properties find the document by the
    // storage.
    [storage setDocumentRoot:IWSDocumentRoot(tableInfo)];
    IWSCellText *text = [[IWSCellText alloc] init];
    text.cellWrapper = cellWrapper;
    text.original = [storage copyWithContext:[storage context]];
    text.paragraphStyle = [storage paragraphStyleAtCharIndex:0 effectiveRange:NULL];
    id cell = IWSCell(cellWrapper);
    text.cellIsRichText = cell && IWSFields(cell)->valueType == IWSCellValueRichText;
    objc_setAssociatedObject(storage, &IWSCellTextKey, text, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return storage;
}

// Whether the text of the storage needs a rich text cell: it has formatting
// of its own, or more than one paragraph.
static BOOL IWSIsRichCellText(IWSCellText *text, id storage)
{
    id payload = [[NSClassFromString(@"TSTRichTextPayload") alloc] initWithStorage:storage];
    return [payload requiresRichText] || ![[storage paragraphStyleAtCharIndex:0 effectiveRange:NULL] isEqual:text.paragraphStyle];
}

// Whether all of the text has the same formatting, which a cell can have
// without rich text: one paragraph, no named character style and no link.
static BOOL IWSIsUniformCellText(id storage)
{
    NSUInteger length = [storage length];
    if (length == 0) return YES;
    NSRange characters = NSMakeRange(0, 0), paragraph = NSMakeRange(0, 0);
    id characterStyle = [storage characterStyleAtCharIndex:0 effectiveRange:&characters];
    [storage paragraphStyleAtCharIndex:0 effectiveRange:&paragraph];
    if (NSMaxRange(characters) < length || NSMaxRange(paragraph) < length || [characterStyle name]) return NO;
    // A link on any part of the text, as on all of it, needs rich text.
    return [[storage smartFieldsWithAttributeKind:TSWPSmartFieldAttribute intersectingRange:NSMakeRange(0, length)] count] == 0;
}

// The character and paragraph properties that the text has now and didn't
// have before, as a map for the style of the cell.
static id IWSChangedTextProperties(id before, id after)
{
    static const int ranges[][2] = { { TSWPFontName, TSWPLigatures }, { TSWPFirstLineIndent, TSWPListStyleProperty } };
    id map = [NSClassFromString(@"TSSPropertyMap") propertyMap];
    for (size_t i = 0; i < sizeof(ranges) / sizeof(ranges[0]); i++) {
        for (int property = ranges[i][0]; property <= ranges[i][1]; property++) {
            id old = nil, new = nil;
            @try {
                old = [before length] ? [before valueForProperty:property atCharIndex:0 effectiveRange:NULL] : [[before paragraphStyleAtCharIndex:0 effectiveRange:NULL] boxedValueForProperty:property];
                new = [after length] ? [after valueForProperty:property atCharIndex:0 effectiveRange:NULL] : [[after paragraphStyleAtCharIndex:0 effectiveRange:NULL] boxedValueForProperty:property];
            }
            @catch (NSException *exception) {
                continue;
            }
            if (old == new || [old isEqual:new]) continue;
            [map setBoxedObject:new ?: [NSNull null] forProperty:property];
        }
    }
    return map;
}

// A copy of the cell with a copy of the storage as its rich text.
static id IWSCellWithRichText(IWSCellText *text, id storage)
{
    id cellWrapper = text.cellWrapper, tableInfo = IWSTableInfo(cellWrapper);
    id cell = IWSCell(cellWrapper) ?: [[NSClassFromString(@"TSTCell") alloc] init];
    id cellStorage = [storage copyWithContext:[tableInfo context]];
    [cellStorage setParentInfo:tableInfo];
    id payload = [[NSClassFromString(@"TSTRichTextPayload") alloc] initWithStorage:cellStorage];
    // Typing over the copy rids it of a formula and of what came with it,
    // and leaves its formats and styles; its text is then replaced.
    NSAttributedString *typed = [[NSAttributedString alloc] initWithString:@"x"];
    [tableInfo updateCell:cell atCellID:[cellWrapper cellRange].origin fromAttributedString:typed andTextTableBlock:nil pasteSource:0 pasteAsPlainTextRules:NO];
    IWSCellFields *fields = IWSFields(cell);
    if (fields->formula) return nil;
    // The cell owns what its fields point to.
    if (fields->valueType == IWSCellValueString) {
        if (fields->value.string.string) CFRelease((__bridge CFTypeRef)fields->value.string.string);
    } else if (fields->valueType != IWSCellValueRichText) {
        return nil;
    }
    if (fields->richTextPayload) CFRelease((__bridge CFTypeRef)fields->richTextPayload);
    fields->value.number = 0;
    fields->valueType = IWSCellValueRichText;
    fields->richTextPayloadID = 0;
    fields->richTextPayload = (__bridge id)CFBridgingRetain(payload);
    return cell;
}

@interface IWSCellTextCell : NSObject
@end

@implementation IWSCellTextCell

- (id)scriptObjectText
{
    id storage = IWSCellTextStorage(self);
    if (!storage) return nil;
    return [[NSClassFromString(@"TMAScriptTextStorage") alloc] initWithStorage:storage container:self key:@"scriptObjectText" rangeProvider:^NSRange {
        return NSMakeRange(0, [storage length]);
    }];
}

// The new text has the formatting of the start of the old.
- (void)setScriptObjectText:(id)value
{
    NSString *string = IWSStringFromScriptValue(value);
    if (!string) {
        IWSFail(errAECoercionFail, @"The text of a cell can only be set to text.");
        return;
    }
    id storage = IWSCellTextStorage(self);
    if (!storage) {
        IWSFail(errAEEventFailed, @"The text of the cell can’t be changed.");
        return;
    }
    IWSReplaceText(storage, NSMakeRange(0, [storage length]), string);
}

+ (void)load
{
    IWSAddMethods("IWSCellTextCell", "TMAScriptCellWrapper");
}

@end

// Every command reaches the document by this. One that changes the text of
// a cell is followed by the command that puts the text in the cell, in the
// same step for Undo.
@interface IWSCellTextCommandController : NSObject
@end

@implementation IWSCellTextCommandController

- (void)enqueueCommand:(id)command
{
    id storage = [command respondsToSelector:@selector(storage)] ? [command storage] : nil;
    // Some text commands (that of Define as Text Placeholder) keep their
    // storage without a method for it.
    Ivar storageIvar = storage ? NULL : class_getInstanceVariable([command class], "_storage");
    if (storageIvar) storage = object_getIvar(command, storageIvar);
    IWSCellText *text = storage ? objc_getAssociatedObject(storage, &IWSCellTextKey) : nil;
    if (!text || text.committing) {
        ZKOrig(void, command);
        return;
    }
    id cellWrapper = text.cellWrapper, tableInfo = IWSTableInfo(cellWrapper);
    if (!IWSCanChange(cellWrapper)) return;
    // Define as Text Placeholder is dimmed while a cell is being edited.
    if ([command isKindOfClass:NSClassFromString(@"TSWPApplyPlaceholderTextCommand")]) {
        IWSFail(errAEEventFailed, @"The text of a cell can’t be placeholder text, as in the window; that of a shape or text box can.");
        return;
    }
    text.committing = YES;
    [(id)self openGroup];
    [(id)self enableProgressiveEnqueuingInCurrentGroup];
    @try {
        ZKOrig(void, command);
        id style = [storage paragraphStyleAtCharIndex:0 effectiveRange:NULL];
        BOOL uniform = !text.cellIsRichText && [[storage string] isEqualToString:[text.original string]] && IWSIsUniformCellText(storage);
        // A list style (Bullets & Lists) is kept by the text, not by the
        // cell's style: a cell with one has rich text, as when it is chosen
        // while the cell is being edited.
        id listStyle = [storage length] ? [storage listStyleAtCharIndex:0 effectiveRange:NULL] : nil;
        if (uniform && listStyle && ![listStyle isEqual:[text.original listStyleAtCharIndex:0 effectiveRange:NULL]]) uniform = NO;
        if (uniform && !IWSCanFormat(cellWrapper)) {
            // Formatting all of the text formats the cell.
        } else if (uniform && style && ![style isEqual:text.paragraphStyle] && ![style isVariation]) {
            // A named paragraph style for all of the text is the text style
            // of the cell, as when it is chosen with the cell selected.
            id region = [NSClassFromString(@"TSTCellRegion") regionFromRange:[cellWrapper cellRange]];
            ZKOrig(void, [[NSClassFromString(@"TSTCommandSetTextStyle") alloc] initWithTableInfo:tableInfo region:region style:style]);
        } else if (uniform) {
            id map = IWSChangedTextProperties(text.original, storage);
            ZKOrig(void, [[NSClassFromString(@"TSTCommandStyleCells") alloc] initWithTableInfo:tableInfo selection:IWSSelection(cellWrapper) properties:map context:[tableInfo context]]);
        } else if (!IWSIsRichCellText(text, storage)) {
            // Text without formatting of its own goes in as typed.
            [cellWrapper setScriptValue:[storage string]];
        } else {
            id cell = IWSCellWithRichText(text, storage);
            if (cell) {
                ZKOrig(void, [[NSClassFromString(@"TSTCommandSetCell") alloc] initWithTableInfo:tableInfo newCell:cell cellID:[cellWrapper cellRange].origin]);
            } else {
                IWSFail(errAEEventFailed, @"The cell can’t have rich text.");
            }
        }
    }
    @finally {
        [(id)self closeGroup];
        text.committing = NO;
    }
}

+ (void)load
{
    IWSAddMethods("IWSCellTextCommandController", "TSKCommandController");
}

@end

#pragma mark - Conditions

// Conditional highlighting and the filters of Numbers test cells with a
// TSTFormulaPredicate: a type (the kind of test), up to two arguments to
// compare with (values, or other cells), and two qualifiers, which hold the
// unit of a date counted from today and whether it is counted back, or
// whether "top" counts values or percent. Scripts see the kinds of the
// inspector's menus, a value, a second value and a unit. The inspector shows
// "the date", "before", "after" and "between" for both a date and a number
// of days (or weeks…) from today: the model has a type for each.
//
// A rule of conditional highlighting that compares with a cell does so
// from each cell of its range with the cell as far from it, unless the
// reference keeps its row or its column (Preserve Row and Preserve Column of
// the reference in the inspector, which then shows it as H$2, $H2 or
// $H$2). A script names such a cell as a formula does, with $: cell "$H$2",
// and reads it back so.

NSString * const IWSConditionKey = @"scriptCondition";
NSString * const IWSConditionValueKey = @"scriptValue";
NSString * const IWSConditionSecondValueKey = @"scriptSecondValue";
NSString * const IWSConditionUnitKey = @"scriptUnit";
NSString * const IWSConditionAgoKey = @"scriptAgo";

BOOL IWSIsConditionKey(NSString *key)
{
    return [@[IWSConditionKey, IWSConditionValueKey, IWSConditionSecondValueKey, IWSConditionUnitKey, IWSConditionAgoKey] containsObject:key];
}

enum { IWSValuesNone, IWSValuesText, IWSValuesNumber, IWSValuesDate, IWSValuesDuration };
enum { IWSUnitNone, IWSUnitCalendar, IWSUnitRank };

typedef struct {
    FourCharCode code;
    int type;           // the predicate's type
    int relativeType;   // its type for a number of days (or weeks…) from today, or 0
    int count;          // how many values it compares with
    int values;         // what kind of values
    int unit;           // what kind of unit it has, if any
} IWSConditionKind;

static const IWSConditionKind IWSConditionKinds[] = {
    { 'CKte', 36, 0, 1, IWSValuesText, IWSUnitNone },
    { 'CKtn', 37, 0, 1, IWSValuesText, IWSUnitNone },
    { 'CKts', 1, 0, 1, IWSValuesText, IWSUnitNone },
    { 'CKtx', 2, 0, 1, IWSValuesText, IWSUnitNone },
    { 'CKtc', 3, 0, 1, IWSValuesText, IWSUnitNone },
    { 'CKtd', 4, 0, 1, IWSValuesText, IWSUnitNone },
    { 'CKne', 5, 0, 1, IWSValuesNumber, IWSUnitNone },
    { 'CKnn', 6, 0, 1, IWSValuesNumber, IWSUnitNone },
    { 'CKng', 7, 0, 1, IWSValuesNumber, IWSUnitNone },
    { 'CKnG', 8, 0, 1, IWSValuesNumber, IWSUnitNone },
    { 'CKnl', 9, 0, 1, IWSValuesNumber, IWSUnitNone },
    { 'CKnL', 10, 0, 1, IWSValuesNumber, IWSUnitNone },
    { 'CKnb', 13, 0, 2, IWSValuesNumber, IWSUnitNone },
    { 'CKnB', 32, 0, 2, IWSValuesNumber, IWSUnitNone },
    { 'CKna', 11, 0, 0, IWSValuesNone, IWSUnitNone },
    { 'CKnu', 12, 0, 0, IWSValuesNone, IWSUnitNone },
    { 'CKnt', 30, 0, 1, IWSValuesNumber, IWSUnitRank },
    { 'CKnm', 31, 0, 1, IWSValuesNumber, IWSUnitRank },
    { 'CKdt', 17, 0, 0, IWSValuesNone, IWSUnitNone },
    { 'CKdy', 18, 0, 0, IWSValuesNone, IWSUnitNone },
    { 'CKdm', 19, 0, 0, IWSValuesNone, IWSUnitNone },
    { 'CKdh', 33, 0, 0, IWSValuesNone, IWSUnitCalendar },
    { 'CKdn', 24, 0, 1, IWSValuesNumber, IWSUnitCalendar },
    { 'CKdl', 25, 0, 1, IWSValuesNumber, IWSUnitCalendar },
    { 'CKde', 20, 26, 1, IWSValuesDate, IWSUnitNone },
    { 'CKdb', 21, 27, 1, IWSValuesDate, IWSUnitNone },
    { 'CKda', 22, 28, 1, IWSValuesDate, IWSUnitNone },
    { 'CKdB', 23, 29, 2, IWSValuesDate, IWSUnitNone },
    { 'CKue', 38, 0, 1, IWSValuesDuration, IWSUnitNone },
    { 'CKun', 39, 0, 1, IWSValuesDuration, IWSUnitNone },
    { 'CKug', 40, 0, 1, IWSValuesDuration, IWSUnitNone },
    { 'CKuG', 41, 0, 1, IWSValuesDuration, IWSUnitNone },
    { 'CKul', 42, 0, 1, IWSValuesDuration, IWSUnitNone },
    { 'CKuL', 43, 0, 1, IWSValuesDuration, IWSUnitNone },
    { 'CKub', 44, 0, 2, IWSValuesDuration, IWSUnitNone },
    { 'CKuB', 45, 0, 2, IWSValuesDuration, IWSUnitNone },
    { 'CKua', 46, 0, 0, IWSValuesNone, IWSUnitNone },
    { 'CKuu', 47, 0, 0, IWSValuesNone, IWSUnitNone },
    { 'CKut', 48, 0, 1, IWSValuesNumber, IWSUnitRank },
    { 'CKum', 49, 0, 1, IWSValuesNumber, IWSUnitRank },
    { 'CKbl', 34, 0, 0, IWSValuesNone, IWSUnitNone },
    { 'CKbn', 35, 0, 0, IWSValuesNone, IWSUnitNone },
};

static const IWSConditionKind *IWSConditionKindForCode(FourCharCode code)
{
    for (size_t i = 0; i < sizeof(IWSConditionKinds) / sizeof(*IWSConditionKinds); i++) {
        if (IWSConditionKinds[i].code == code) return &IWSConditionKinds[i];
    }
    return NULL;
}

static const IWSConditionKind *IWSConditionKindForType(int type)
{
    for (size_t i = 0; i < sizeof(IWSConditionKinds) / sizeof(*IWSConditionKinds); i++) {
        if (IWSConditionKinds[i].type == type || (IWSConditionKinds[i].relativeType && IWSConditionKinds[i].relativeType == type)) return &IWSConditionKinds[i];
    }
    return NULL;
}

// The first qualifier: the unit of a date counted from today, or what "top"
// and "bottom" count. The second: whether a date is counted back from today.
static const FourCharCode IWSCalendarUnitCodes[] = { 'CUdy', 'CUwk', 'CUmo', 'CUqt', 'CUyr' };
static const int IWSCalendarUnits[] = { 2, 3, 4, 8, 5 };
enum { IWSRankPercent = 9, IWSRankValues = 10 };
enum { IWSDaysAgo = 6, IWSDaysFromNow = 7 };
enum { IWSRankValuesCode = 'CUrv', IWSRankPercentCode = 'fper' };

// The table with this ID: tableProxy's, or one next to it (on its sheet or
// slide, or in its group or document).
static id IWSTableProxyWithID(id tableProxy, CFUUIDRef tableID)
{
    if (!tableID) return nil;
    if (CFEqual([[[tableProxy tableInfo] tableModel] tableID], tableID)) return tableProxy;
    id container = [[[tableProxy objectSpecifier] containerSpecifier] objectsByEvaluatingSpecifier];
    if (![container respondsToSelector:@selector(scriptAllTables)]) return nil;
    for (id table in [container scriptAllTables]) {
        if (CFEqual([[[table tableInfo] tableModel] tableID], tableID)) return table;
    }
    return nil;
}

// What of a cell reference is kept, held by the cell's object.
enum { IWSPreserveColumn = 1, IWSPreserveRow = 2 };
static char IWSPreservedKey;

// The parts of a cell's name, like "$H$2", that a $ keeps; 0 for any other
// name.
static NSUInteger IWSPreservedParts(NSString *name)
{
    NSScanner *scanner = [NSScanner scannerWithString:name];
    [scanner setCharactersToBeSkipped:nil];
    NSCharacterSet *letters = [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"];
    NSUInteger parts = 0;
    if ([scanner scanString:@"$" intoString:NULL]) parts |= IWSPreserveColumn;
    if (![scanner scanCharactersFromSet:letters intoString:NULL]) return 0;
    if ([scanner scanString:@"$" intoString:NULL]) parts |= IWSPreserveRow;
    NSInteger row = 0;
    if (![scanner scanInteger:&row] || row < 1 || ![scanner isAtEnd]) return 0;
    return parts;
}

static NSUInteger IWSPreservedPartsOfCell(id cell)
{
    return [objc_getAssociatedObject(cell, &IWSPreservedKey) unsignedIntegerValue];
}

static void IWSSetPreservedPartsOfCell(id cell, NSUInteger parts)
{
    objc_setAssociatedObject(cell, &IWSPreservedKey, parts ? @(parts) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// What a script gave for a value: a number, text, a date, a cell (which
// holds what its name kept with $), or nil for missing value.
static id IWSConditionValue(id value)
{
    if ([value isKindOfClass:[NSAppleEventDescriptor class]]) {
        if ([value descriptorType] == typeObjectSpecifier) value = [NSScriptObjectSpecifier objectSpecifierWithDescriptor:value];
        else value = IWSObjectForDescriptor(value);
    }
    NSUInteger preserved = 0;
    if ([value isKindOfClass:[NSNameSpecifier class]]) preserved = IWSPreservedParts([(NSNameSpecifier *)value name]);
    if ([value isKindOfClass:[NSScriptObjectSpecifier class]]) value = [value objectsByEvaluatingSpecifier];
    if ([value isKindOfClass:[NSArray class]] && [value count] == 1) value = [value firstObject];
    if (preserved && [value isKindOfClass:NSClassFromString(@"TMAScriptCellRangeWrapper")]) IWSSetPreservedPartsOfCell(value, preserved);
    return IWSIsMissingValue(value) ? nil : value;
}

static BOOL IWSIsNumber(id value)
{
    return [value isKindOfClass:[NSNumber class]] && !IWSIsBoolean(value);
}

static BOOL IWSIsCell(id value)
{
    if (![value isKindOfClass:NSClassFromString(@"TMAScriptCellRangeWrapper")]) return NO;
    IWSCellRange range = [value cellRange];
    return range.size.rows == 1 && range.size.columns == 1;
}

static BOOL IWSValueSuits(id value, int kind)
{
    switch (kind) {
        case IWSValuesText: return [value isKindOfClass:[NSString class]];
        case IWSValuesNumber:
        case IWSValuesDuration: return IWSIsNumber(value);
        case IWSValuesDate: return [value isKindOfClass:[NSDate class]];
    }
    return NO;
}

static NSString *IWSValueKindDescription(int kind)
{
    switch (kind) {
        case IWSValuesText: return @"text";
        case IWSValuesDuration: return @"a duration, as a number of seconds";
        case IWSValuesDate: return @"a date, or a number of days, weeks, months, quarters or years from today (with a unit)";
    }
    return @"a number";
}

// value is held by the caller for as long as the argument is used; a date is
// the model's (IWSModelDate).
static IWSPredicateArgument IWSArgumentForValue(id value, int kind)
{
    IWSPredicateArgument argument;
    memset(&argument, 0, sizeof(argument));
    if (IWSIsCell(value)) {
        argument.type = IWSPredicateArgumentReference;
        argument.reference.row = [value cellRange].origin.row;
        argument.reference.column = [value cellRange].origin.column;
        argument.reference.tableID = [[[[value tableInfoProxy] tableInfo] tableModel] tableID];
        argument.reference.columnIsAbsolute = (IWSPreservedPartsOfCell(value) & IWSPreserveColumn) != 0;
        argument.reference.rowIsAbsolute = (IWSPreservedPartsOfCell(value) & IWSPreserveRow) != 0;
    } else if (kind == IWSValuesText) {
        argument.type = IWSPredicateArgumentString;
        argument.object = value;
    } else if (kind == IWSValuesDate) {
        argument.type = IWSPredicateArgumentDate;
        argument.object = value;
    } else if (kind == IWSValuesDuration) {
        argument.type = IWSPredicateArgumentDuration;
        argument.duration.seconds = [value doubleValue];
    } else {
        argument.type = IWSPredicateArgumentNumber;
        argument.object = value;
    }
    return argument;
}

static id IWSValueOfArgument(const IWSPredicateArgument *argument, id tableProxy)
{
    if (!argument) return nil;
    switch (argument->type) {
        case IWSPredicateArgumentNumber: return argument->object;
        case IWSPredicateArgumentString: return [argument->object copy];
        case IWSPredicateArgumentDate: return argument->object ? IWSScriptDate(argument->object) : nil;
        case IWSPredicateArgumentDuration: return @(argument->duration.seconds);
        case IWSPredicateArgumentReference: {
            id table = IWSTableProxyWithID(tableProxy, argument->reference.tableID);
            id cell = table ? IWSCellWrapper(table, argument->reference.row, argument->reference.column) : nil;
            if (cell) IWSSetPreservedPartsOfCell(cell, (argument->reference.columnIsAbsolute ? IWSPreserveColumn : 0) | (argument->reference.rowIsAbsolute ? IWSPreserveRow : 0));
            return cell;
        }
    }
    return nil;
}

// A value of a condition for a script (its property's type is any, which
// Cocoa answers only with a descriptor): a whole number as an integer, a cell
// as a reference to it, by a name with $ where the reference keeps its
// column or row.
NSAppleEventDescriptor *IWSConditionDescriptor(id value)
{
    if (IWSIsNumber(value) && [value doubleValue] == floor([value doubleValue]) && fabs([value doubleValue]) < INT32_MAX) {
        return [NSAppleEventDescriptor descriptorWithInt32:[value intValue]];
    }
    if (IWSIsCell(value)) {
        NSScriptObjectSpecifier *specifier = [value objectSpecifier];
        NSUInteger preserved = IWSPreservedPartsOfCell(value);
        if (preserved && [specifier isKindOfClass:[NSNameSpecifier class]]) {
            NSString *name = [(NSNameSpecifier *)specifier name];
            NSUInteger digits = [name rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet]].location;
            if (digits != NSNotFound && digits > 0) {
                name = [NSString stringWithFormat:@"%@%@%@%@", preserved & IWSPreserveColumn ? @"$" : @"", [name substringToIndex:digits], preserved & IWSPreserveRow ? @"$" : @"", [name substringFromIndex:digits]];
                specifier = [[NSNameSpecifier alloc] initWithContainerClassDescription:[specifier containerClassDescription] containerSpecifier:[specifier containerSpecifier] key:[specifier key] name:name];
            }
        }
        return [specifier descriptor] ?: IWSDescriptor(nil);
    }
    return IWSDescriptor(value);
}

NSDictionary *IWSConditionOfPredicate(id predicate, IWSCellID host, id tableProxy)
{
    NSMutableDictionary *condition = [NSMutableDictionary dictionary];
    int type = [predicate predicateType];
    const IWSConditionKind *kind = predicate ? IWSConditionKindForType(type) : NULL;
    if (!kind) return condition;
    BOOL relative = type == kind->relativeType;
    condition[IWSConditionKey] = @(kind->code);
    if (kind->count > 0) {
        id value = IWSValueOfArgument([predicate predicateArg1atHostCoordinate:host], tableProxy);
        if (value) condition[IWSConditionValueKey] = value;
    }
    if (kind->count > 1) {
        id value = IWSValueOfArgument([predicate predicateArg2atHostCoordinate:host], tableProxy);
        if (value) condition[IWSConditionSecondValueKey] = value;
    }
    int unit = [predicate qualifier1];
    if (kind->unit == IWSUnitCalendar || relative) {
        for (int i = 0; i < 5; i++) if (IWSCalendarUnits[i] == unit) condition[IWSConditionUnitKey] = @(IWSCalendarUnitCodes[i]);
    } else if (kind->unit == IWSUnitRank) {
        condition[IWSConditionUnitKey] = @(unit == IWSRankPercent ? IWSRankPercentCode : IWSRankValuesCode);
    }
    condition[IWSConditionAgoKey] = [NSNumber numberWithBool:relative && [predicate qualifier2] == IWSDaysAgo];
    return condition;
}

id IWSPredicateWithCondition(NSDictionary *given, NSDictionary *current, IWSCellReference subject, IWSCellID host, id tableProxy, BOOL allowCells)
{
    id code = IWSConditionValue(given[IWSConditionKey] ?: current[IWSConditionKey]);
    const IWSConditionKind *kind = IWSIsNumber(code) ? IWSConditionKindForCode([code unsignedIntValue]) : NULL;
    if (!kind) return IWSFail(code ? errAECoercionFail : errAEParamMissed, code ? @"Not a kind of condition." : @"A rule needs a condition.");
    // The unit, and whether the values are dates or numbers of days from today.
    id unit = IWSConditionValue(given[IWSConditionUnitKey] ?: current[IWSConditionUnitKey]);
    if (unit && !IWSIsNumber(unit)) return IWSFail(errAECoercionFail, @"Not a unit of a condition.");
    int calendarUnit = unit ? IWSEnumValue(unit, IWSCalendarUnitCodes, 5) : -1;
    id values[2] = { nil, nil };
    for (int i = 0; i < kind->count; i++) {
        NSString *key = i ? IWSConditionSecondValueKey : IWSConditionValueKey;
        values[i] = IWSConditionValue(given[key] ?: current[key]);
    }
    BOOL relative = kind->relativeType && (IWSIsNumber(values[0]) || (IWSIsCell(values[0]) && calendarUnit >= 0));
    int valueKind = relative ? IWSValuesNumber : kind->values;
    for (int i = 0; i < kind->count; i++) {
        NSString *key = i ? IWSConditionSecondValueKey : IWSConditionValueKey;
        id value = values[i];
        BOOL fits = IWSIsCell(value) || IWSValueSuits(value, valueKind);
        if (!fits && current && !given[key]) {
            // What the rule had compared with before its kind changed.
            values[i] = value = valueKind == IWSValuesText ? @"" : valueKind == IWSValuesDate ? [NSDate date] : @0;
            fits = YES;
        }
        if (!value) return IWSFail(errAEParamMissed, i ? @"This condition compares with two values: it needs a second value." : @"This condition compares with a value: it needs one.");
        if (!fits) return IWSFail(errAECoercionFail, @"The %@ of this condition must be %@%@.", i ? @"second value" : @"value", IWSValueKindDescription(valueKind), allowCells ? @", or a cell" : @"");
        if (IWSIsCell(value) && !allowCells) return IWSFail(errAECoercionFail, @"A filter rule compares with values, not with cells.");
        if (IWSIsCell(value) && !IWSTableProxyWithID(tableProxy, [[[[value tableInfoProxy] tableInfo] tableModel] tableID])) {
            return IWSFail(errAECoercionFail, @"A rule can compare with a cell of its own table or of a table next to it.");
        }
    }
    int qualifier1 = 0, qualifier2 = 0;
    BOOL unitGiven = given[IWSConditionUnitKey] && unit;
    if (kind->unit == IWSUnitCalendar || relative) {
        if (calendarUnit < 0 && unitGiven) return IWSFail(errAECoercionFail, @"The unit of this condition is calendar days, weeks, months, quarters or years.");
        qualifier1 = IWSCalendarUnits[calendarUnit < 0 ? 0 : calendarUnit];
    } else if (kind->unit == IWSUnitRank) {
        FourCharCode rank = [unit unsignedIntValue];
        if (unitGiven && rank != IWSRankValuesCode && rank != IWSRankPercentCode) return IWSFail(errAECoercionFail, @"The unit of this condition is ranked values or percent.");
        qualifier1 = rank == IWSRankPercentCode ? IWSRankPercent : IWSRankValues;
    } else if (unitGiven) {
        return IWSFail(errAECoercionFail, @"This condition has no unit.");
    }
    if (relative) qualifier2 = [IWSConditionValue(given[IWSConditionAgoKey] ?: current[IWSConditionAgoKey]) boolValue] ? IWSDaysAgo : IWSDaysFromNow;
    IWSPredicateArgument arguments[2];
    for (int i = 0; i < 2; i++) {
        if (valueKind == IWSValuesDate && [values[i] isKindOfClass:[NSDate class]]) values[i] = IWSModelDate(values[i]);
        if (i < kind->count) arguments[i] = IWSArgumentForValue(values[i], valueKind);
        else memset(&arguments[i], 0, sizeof(arguments[i]));
    }
    id predicate = nil;
    @try {
        predicate = [[NSClassFromString(@"TSTFormulaPredicate") alloc] initWithPredicateType:relative ? kind->relativeType : kind->type arg1:arguments[0] arg2:arguments[1] qualifier1:qualifier1 qualifier2:qualifier2 argumentCellReference:subject hostCell:host];
    } @catch (NSException *exception) {
        predicate = nil;
    }
    return predicate ?: IWSFail(errAEEventFailed, @"The condition couldn't be made.");
}

#pragma mark - Conditional highlighting

// Each cell has a set of rules (TSTConditionalStyleSet), each a condition
// with the styles a cell takes while it meets it: a text style, and a cell
// style for its fill. The rules of a range are those of its cells: where
// the cells have different ones, all of them, in the order of the cells,
// as the inspector's Combine Rules puts them together. A change gives every
// cell of the range the changed rules, in one command (as the inspector
// does for the cells selected). A rule that compares with another cell does
// so from the range's first cell, and from each other cell with the cell as
// far from it.
//
// The inspector offers twelve styles (Italic, Bold, Red Text, …, Blue Fill)
// as paragraph styles that have the fill too; a rule gets a copy, with the
// fill moved to a cell style. Changing the bold, color and so on of a rule
// makes it a custom style, as it does in the inspector.

static NSArray *IWSHighlightRules(id range)
{
    IWSCellRange cellRange = [range cellRange];
    id proxy = [range tableInfoProxy];
    NSMutableArray *rules = [NSMutableArray array];
    NSMutableSet *sets = [NSMutableSet set];
    for (NSUInteger row = 0; row < cellRange.size.rows; row++) {
        for (NSUInteger column = 0; column < cellRange.size.columns; column++) {
            @autoreleasepool {
                id cell = IWSCell(IWSCellWrapper(proxy, cellRange.origin.row + row, cellRange.origin.column + column));
                id set = cell ? IWSFields(cell)->conditionalStyleSet : nil;
                if (!set || [sets containsObject:set]) continue;
                [sets addObject:set];
                for (id rule in [set rules]) if (![rules containsObject:rule]) [rules addObject:rule];
            }
        }
    }
    return rules;
}

static void IWSSetHighlightRules(id range, NSArray *rules)
{
    id tableInfo = IWSTableInfo(range), context = [tableInfo context];
    id set = [rules count] ? [[NSClassFromString(@"TSTConditionalStyleSet") alloc] initWithContext:context rules:rules] : nil;
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandApplyConditionalStyleSet") alloc] initWithTableInfo:tableInfo selection:IWSSelection(range) conditionalStyleSet:set context:context]);
}

// The cell that a rule's condition tests, and the cell it is seen from.
static IWSCellID IWSHighlightHost(id range)
{
    return [range cellRange].origin;
}

static IWSCellReference IWSHighlightSubject(id range)
{
    return (IWSCellReference){ [range cellRange].origin, [IWSTableModel(range) tableID] };
}

static const FourCharCode IWSHighlightStyleCodes[] = { 'HSit', 'HSbo', 'NSrd', 'HSgt', 'HSbt', 'HSgy', 'HSrf', 'HSof', 'HSyf', 'HSgf', 'HStf', 'HSbf' };
enum { IWSCustomStyleCode = 'IWcu' };

static NSArray *IWSHighlightStyleNames(void)
{
    return @[@"Italic", @"Bold", @"Red Text", @"Green Text", @"Blue Text", @"Gray Text", @"Red Fill", @"Orange Fill", @"Yellow Fill", @"Green Fill", @"Teal Fill", @"Blue Fill"];
}

static id IWSPresetHighlightStyle(NSString *name)
{
    return [[NSClassFromString(@"TMAConditionalStyleCellStyleInspectorPaneController") namedStyleMap] objectForKey:name];
}

static NSString *IWSCustomStyleName(void)
{
    return [[NSBundle mainBundle] localizedStringForKey:@"Custom Style" value:@"Custom Style" table:@"TSApplication"];
}

// How a rule makes a cell look, as a paragraph style that has the fill too,
// like the inspector's styles.
static id IWSLookOfRule(id rule, id context)
{
    id style = [[rule textStyle] copyWithContext:context];
    if (!style) style = [[NSClassFromString(@"TSWPParagraphStyle") alloc] initWithContext:context name:IWSCustomStyleName() overridePropertyMap:[NSClassFromString(@"TSSPropertyMap") propertyMap] isVariation:NO];
    id fill = IWSStyleValue([rule cellStyle], TSTCellFill);
    if ([fill isKindOfClass:NSClassFromString(@"TSDColorFill")] && [fill color]) [style setValue:[fill color] forProperty:TSWPParagraphFill];
    return style;
}

static id IWSRuleWithLook(id predicate, id look, id context)
{
    id textStyle = [look copyWithContext:context];
    id cellStyle = [[NSClassFromString(@"TSTCellStyle") alloc] initWithContext:context];
    id fill = IWSStyleValue(textStyle, TSWPParagraphFill);
    if (fill) {
        [cellStyle setValue:[NSClassFromString(@"TSDColorFill") colorWithColor:fill] forProperty:TSTCellFill];
        [textStyle removeValueForProperty:TSWPParagraphFill];
    }
    return [[NSClassFromString(@"TSTConditionalStyleRule") alloc] initWithPredicate:predicate cellStyle:cellStyle textStyle:textStyle];
}

static int IWSLookValue(id look, int property)
{
    int value = [IWSStyleValue(look, property) intValue];
    return value > 0 ? value : 0;
}

static BOOL IWSLooksAlike(id look, id other)
{
    static const int properties[] = { TSWPBold, TSWPItalic, TSWPUnderline, TSWPStrikethru };
    for (int i = 0; i < 4; i++) {
        if (IWSLookValue(look, properties[i]) != IWSLookValue(other, properties[i])) return NO;
    }
    for (int i = 0; i < 2; i++) {
        int property = i ? TSWPParagraphFill : TSWPFontColor;
        NSColor *color = IWSColorFromModel(IWSStyleValue(look, property)), *otherColor = IWSColorFromModel(IWSStyleValue(other, property));
        if (!color != !otherColor || (color && ![color isEqual:otherColor])) return NO;
    }
    return YES;
}

static NSArray *IWSHighlightStyleKeys(void)
{
    return @[@"scriptHighlightStyle", @"scriptBold", @"scriptItalic", @"scriptUnderlineType", @"scriptStrikethroughType", @"scriptTextColor", @"scriptBackgroundColor"];
}

// A look changed by the properties a script gave: a style of the inspector's,
// then bold, color and the like, which make it a custom style. With neither,
// a new rule gets the style the inspector gives one of its type.
static id IWSLookWithProperties(NSDictionary *given, id look, int type, id context)
{
    id code = IWSConditionValue(given[@"scriptHighlightStyle"]);
    NSMutableDictionary *custom = [NSMutableDictionary dictionary];
    for (NSString *key in IWSHighlightStyleKeys()) if (given[key] && ![key isEqualToString:@"scriptHighlightStyle"]) custom[key] = given[key];
    BOOL isCustom = [custom count] > 0;
    if (code) {
        // custom keeps the look the rule has, as its own style.
        int preset = IWSIsNumber(code) ? IWSEnumValue(code, IWSHighlightStyleCodes, 12) : -1;
        if (preset < 0 && (!IWSIsNumber(code) || [code unsignedIntValue] != IWSCustomStyleCode)) return IWSFail(errAECoercionFail, @"Not a highlight style.");
        if (preset >= 0) look = IWSPresetHighlightStyle(IWSHighlightStyleNames()[preset]);
        else isCustom = YES;
    } else if (!look && !isCustom) {
        NSString *name = [[NSClassFromString(@"TMAConditionalStyleRuleInspectorPaneController") defaultStyleMap] objectForKey:@(type)];
        look = IWSPresetHighlightStyle(name ?: @"Red Fill");
    }
    look = look ? [look copyWithContext:context] : [[NSClassFromString(@"TSWPParagraphStyle") alloc] initWithContext:context name:IWSCustomStyleName() overridePropertyMap:[NSClassFromString(@"TSSPropertyMap") propertyMap] isVariation:NO];
    if (!look) return IWSFail(errAEEventFailed, @"The style couldn't be made.");
    if (!isCustom) return look;
    for (NSString *key in custom) {
        id value = IWSConditionValue(custom[key]);
        int property = 0, intValue = 0;
        if ([key isEqualToString:@"scriptTextColor"] || [key isEqualToString:@"scriptBackgroundColor"]) {
            property = [key isEqualToString:@"scriptTextColor"] ? TSWPFontColor : TSWPParagraphFill;
            if (value && ![value isKindOfClass:[NSColor class]]) return IWSFail(errAECoercionFail, @"A color is a list of three numbers from 0 to 65535 (red, green, blue), or missing value for none.");
            if (value) [look setValue:IWSModelColor(value) forProperty:property];
            else [look removeValueForProperty:property];
            continue;
        }
        if ([key isEqualToString:@"scriptBold"] || [key isEqualToString:@"scriptItalic"]) {
            property = [key isEqualToString:@"scriptBold"] ? TSWPBold : TSWPItalic;
            if (value && ![value isKindOfClass:[NSNumber class]]) return IWSFail(errAECoercionFail, @"Bold and italic are true or false.");
            intValue = [value boolValue];
        } else {
            BOOL underline = [key isEqualToString:@"scriptUnderlineType"];
            property = underline ? TSWPUnderline : TSWPStrikethru;
            intValue = !value ? 0 : IWSIsNumber(value) ? IWSEnumValue(value, underline ? IWSUnderlineCodes : IWSStrikethroughCodes, 3) : -1;
            if (intValue < 0) return IWSFail(errAECoercionFail, underline ? @"Not a kind of underline." : @"Not a kind of strikethrough.");
        }
        if (intValue) [look setIntValue:intValue forProperty:property];
        else [look removeValueForProperty:property];
    }
    [(id <TSSStyle>)look setName:IWSCustomStyleName()];
    return look;
}

@interface IWSHighlightRule : NSObject
{
    id _range;
    NSUInteger _index;
    id _rule;   // while all its properties are read at once
}
- (id)initWithRange:(id)range index:(NSUInteger)index;
@end

@implementation IWSHighlightRule

- (id)initWithRange:(id)range index:(NSUInteger)index
{
    if ((self = [super init])) {
        _range = range;
        _index = index;
    }
    return self;
}

- (NSScriptObjectSpecifier *)objectSpecifier
{
    NSScriptObjectSpecifier *range = [_range objectSpecifier];
    return [[NSIndexSpecifier alloc] initWithContainerClassDescription:[range keyClassDescription] containerSpecifier:range key:@"scriptHighlightRules" index:_index];
}

- (id)iwsDocumentRoot
{
    return IWSDocumentRoot(IWSTableInfo(_range));
}

- (id)iwsRange
{
    return _range;
}

- (NSUInteger)iwsIndex
{
    return _index;
}

- (id)iwsRule
{
    if (_rule) return _rule;
    NSArray *rules = IWSHighlightRules(_range);
    return _index < [rules count] ? rules[_index] : IWSFail(errAENoSuchObject, @"The range has no such highlight rule.");
}

- (NSDictionary *)iwsCondition
{
    id rule = [self iwsRule];
    return rule ? IWSConditionOfPredicate([rule predicate], IWSHighlightHost(_range), [_range tableInfoProxy]) : nil;
}

- (id)iwsLook
{
    id rule = [self iwsRule];
    return rule ? IWSLookOfRule(rule, [IWSTableInfo(_range) context]) : nil;
}

// Replaces the rule with one changed by the properties given, in every cell
// of the range.
- (void)iwsChange:(NSDictionary *)given
{
    if (!IWSCanFormat(_range)) return;
    NSMutableArray *rules = [IWSHighlightRules(_range) mutableCopy];
    if (_index >= [rules count]) {
        IWSFail(errAENoSuchObject, @"The range has no such highlight rule.");
        return;
    }
    id rule = rules[_index], context = [IWSTableInfo(_range) context];
    NSMutableDictionary *condition = [NSMutableDictionary dictionary], *style = [NSMutableDictionary dictionary];
    for (NSString *key in given) {
        if (IWSIsConditionKey(key)) condition[key] = given[key];
        else if ([IWSHighlightStyleKeys() containsObject:key]) style[key] = given[key];
    }
    id predicate = [rule predicate];
    if ([condition count]) {
        NSDictionary *current = IWSConditionOfPredicate(predicate, IWSHighlightHost(_range), [_range tableInfoProxy]);
        predicate = IWSPredicateWithCondition(condition, current, IWSHighlightSubject(_range), IWSHighlightHost(_range), [_range tableInfoProxy], YES);
        if (!predicate) return;
    }
    id look = IWSLookOfRule(rule, context);
    if ([style count] && !(look = IWSLookWithProperties(style, look, [predicate predicateType], context))) return;
    rules[_index] = [style count] ? IWSRuleWithLook(predicate, look, context) : [[NSClassFromString(@"TSTConditionalStyleRule") alloc] initWithPredicate:predicate cellStyle:[rule cellStyle] textStyle:[rule textStyle]];
    IWSSetHighlightRules(_range, rules);
}

// Read in one go, rather than finding the rule again for each property. A
// unit or a color that the rule doesn't have is left out (Cocoa can't put
// missing value in a record for a property of those types).
- (NSDictionary *)scriptingProperties
{
    NSMutableDictionary *properties = [NSMutableDictionary dictionary];
    if (!(_rule = [self iwsRule])) return nil;
    for (NSString *key in [@[@"classCode", IWSConditionKey, IWSConditionValueKey, IWSConditionSecondValueKey, IWSConditionUnitKey, IWSConditionAgoKey] arrayByAddingObjectsFromArray:IWSHighlightStyleKeys()]) {
        id value = [self valueForKey:key];
        if (value) properties[key] = value;
    }
    _rule = nil;
    return properties;
}

- (void)setScriptingProperties:(NSDictionary *)properties
{
    NSMutableDictionary *coerced = [NSMutableDictionary dictionary];
    for (NSString *key in properties) {
        id value = [self coerceValue:properties[key] forKey:key];
        if (value) coerced[key] = value;
    }
    [self iwsChange:coerced];
}

- (id)scriptCondition { return [self iwsCondition][IWSConditionKey]; }
- (void)setScriptCondition:(id)value { [self iwsChange:@{IWSConditionKey: value ?: [NSNull null]}]; }

- (id)scriptValue { return IWSConditionDescriptor([self iwsCondition][IWSConditionValueKey]); }
- (void)setScriptValue:(id)value { [self iwsChange:@{IWSConditionValueKey: value ?: [NSNull null]}]; }

- (id)scriptSecondValue { return IWSConditionDescriptor([self iwsCondition][IWSConditionSecondValueKey]); }
- (void)setScriptSecondValue:(id)value { [self iwsChange:@{IWSConditionSecondValueKey: value ?: [NSNull null]}]; }

- (id)scriptUnit { return [self iwsCondition][IWSConditionUnitKey]; }
- (void)setScriptUnit:(id)value { [self iwsChange:@{IWSConditionUnitKey: value ?: [NSNull null]}]; }

- (BOOL)scriptAgo { return [[self iwsCondition][IWSConditionAgoKey] boolValue]; }
- (void)setScriptAgo:(BOOL)flag { [self iwsChange:@{IWSConditionAgoKey: [NSNumber numberWithBool:flag]}]; }

- (id)scriptHighlightStyle
{
    id look = [self iwsLook];
    if (!look) return nil;
    NSArray *names = IWSHighlightStyleNames();
    for (NSUInteger i = 0; i < [names count]; i++) {
        if (IWSLooksAlike(look, IWSPresetHighlightStyle(names[i]))) return @(IWSHighlightStyleCodes[i]);
    }
    return @(IWSCustomStyleCode);
}

- (void)setScriptHighlightStyle:(id)code { [self iwsChange:@{@"scriptHighlightStyle": code ?: [NSNull null]}]; }

- (BOOL)scriptBold { return IWSLookValue([self iwsLook], TSWPBold) != 0; }
- (void)setScriptBold:(BOOL)flag { [self iwsChange:@{@"scriptBold": [NSNumber numberWithBool:flag]}]; }

- (BOOL)scriptItalic { return IWSLookValue([self iwsLook], TSWPItalic) != 0; }
- (void)setScriptItalic:(BOOL)flag { [self iwsChange:@{@"scriptItalic": [NSNumber numberWithBool:flag]}]; }

- (id)scriptUnderlineType { return IWSEnumCode(IWSLookValue([self iwsLook], TSWPUnderline), IWSUnderlineCodes, 3); }
- (void)setScriptUnderlineType:(id)code { [self iwsChange:@{@"scriptUnderlineType": code ?: [NSNull null]}]; }

- (id)scriptStrikethroughType { return IWSEnumCode(IWSLookValue([self iwsLook], TSWPStrikethru), IWSStrikethroughCodes, 3); }
- (void)setScriptStrikethroughType:(id)code { [self iwsChange:@{@"scriptStrikethroughType": code ?: [NSNull null]}]; }

- (id)scriptTextColor { return IWSColorFromModel(IWSStyleValue([self iwsLook], TSWPFontColor)); }
- (void)setScriptTextColor:(id)color { [self iwsChange:@{@"scriptTextColor": color ?: [NSNull null]}]; }

- (id)scriptBackgroundColor { return IWSColorFromModel(IWSStyleValue([self iwsLook], TSWPParagraphFill)); }
- (void)setScriptBackgroundColor:(id)color { [self iwsChange:@{@"scriptBackgroundColor": color ?: [NSNull null]}]; }

@end

@interface IWSHighlightedRange : NSObject
@end

@implementation IWSHighlightedRange

- (NSArray *)scriptHighlightRules
{
    NSUInteger count = [IWSHighlightRules(self) count];
    NSMutableArray *rules = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger index = 0; index < count; index++) [rules addObject:[[IWSHighlightRule alloc] initWithRange:self index:index]];
    return rules;
}

// make new highlight rule at end of highlight rules of range "B2:B9" of table 1 with properties {condition: number greater than, value: 100, highlight style: green fill}
- (id)iwsMakeHighlightRule:(NSCreateCommand *)command
{
    if (!IWSCanFormat(self)) return nil;
    NSDictionary *properties = [command resolvedKeyDictionary];
    IWSHighlightRule *prototype = [[IWSHighlightRule alloc] initWithRange:self index:0];
    NSMutableDictionary *condition = [NSMutableDictionary dictionary], *style = [NSMutableDictionary dictionary];
    for (NSString *key in properties) {
        id value = [prototype coerceValue:properties[key] forKey:key] ?: [NSNull null];
        if (IWSIsConditionKey(key)) condition[key] = value;
        else if ([IWSHighlightStyleKeys() containsObject:key]) style[key] = value;
    }
    id predicate = IWSPredicateWithCondition(condition, nil, IWSHighlightSubject(self), IWSHighlightHost(self), [self tableInfoProxy], YES);
    if (!predicate) return nil;
    id context = [IWSTableInfo(self) context];
    id look = IWSLookWithProperties(style, nil, [predicate predicateType], context);
    if (!look) return nil;
    NSMutableArray *rules = [IWSHighlightRules(self) mutableCopy];
    NSUInteger index = [rules count];
    NSPositionalSpecifier *location = [[command arguments] objectForKey:@"Location"];
    if ([location isKindOfClass:[NSPositionalSpecifier class]] && [[location insertionKey] isEqualToString:@"scriptHighlightRules"]) {
        NSInteger at = [location insertionIndex];
        if (at >= 0 && (NSUInteger)at < index) index = at;
    }
    [rules insertObject:IWSRuleWithLook(predicate, look, context) atIndex:index];
    IWSSetHighlightRules(self, rules);
    return [[[IWSHighlightRule alloc] initWithRange:self index:index] objectSpecifier];
}

+ (void)load
{
    IWSAddMethods("IWSHighlightedRange", "TMAScriptCellRangeWrapper");
    IWSRegisterCreator('TbHR', ^id (NSCreateCommand *command, id container) {
        if (![container isKindOfClass:NSClassFromString(@"TMAScriptCellRangeWrapper")]) {
            return IWSFail(errAEEventFailed, @"A highlight rule is made in a range: make new highlight rule at end of highlight rules of range \"B2:B9\" of table 1 with properties {…}.");
        }
        return [container iwsMakeHighlightRule:command];
    });
    // delete highlight rule 2 of range "B2:B9" of table 1; delete every highlight rule of column 3 of table 1
    IWSRegisterCommandHandler([NSDeleteCommand class], ^BOOL (id command) {
        id ranges = [command evaluatedReceivers];
        id objects = ranges ? [[command keySpecifier] objectsByEvaluatingWithContainers:ranges] : nil;
        NSMutableArray *rules = [NSMutableArray array];
        for (id object in [objects isKindOfClass:[NSArray class]] ? objects : objects ? @[objects] : @[]) {
            if ([object isKindOfClass:[NSArray class]]) [rules addObjectsFromArray:object];
            else [rules addObject:object];
        }
        if (![rules count]) return NO;
        for (id rule in rules) if (![rule isKindOfClass:[IWSHighlightRule class]]) return NO;
        // The rules of each range go together.
        NSMutableArray *done = [NSMutableArray array];
        for (IWSHighlightRule *rule in rules) {
            id range = [rule iwsRange];
            if ([done indexOfObjectIdenticalTo:range] != NSNotFound) continue;
            [done addObject:range];
            if (!IWSCanFormat(range)) return YES;
            NSMutableArray *remaining = [IWSHighlightRules(range) mutableCopy];
            NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
            for (IWSHighlightRule *each in rules) {
                if ([each iwsRange] == range && [each iwsIndex] < [remaining count]) [indexes addIndex:[each iwsIndex]];
            }
            [remaining removeObjectsAtIndexes:indexes];
            IWSSetHighlightRules(range, remaining);
        }
        return YES;
    });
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

// The name of a row or a column is its coordinates ("3", "C"), as the name
// of a range is. iWork's getter writes it as a formula would refer to the
// row or column, after its header cell if that has a value ("Total"), and
// that name is also how iWork's references to rows and columns find them
// again: such a reference stopped working when the header was changed, and
// led to the wrong column when two headers were alike. Rows and columns
// can still be found by the value of their header (column "Total").
static NSString *IWSCoordinatesName(id rowOrColumn, NSString *(^name)(void))
{
    id configuration = [NSClassFromString(@"TSTConfiguration") sharedTableConfiguration];
    BOOL wasDisabled = [configuration disableImplicitNaming];
    NSString *coordinates = nil;
    @try {
        [configuration setDisableImplicitNaming:YES];
        coordinates = name();
    }
    @finally {
        [configuration setDisableImplicitNaming:wasDisabled];
    }
    return coordinates;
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

- (id)scriptName { return IWSCoordinatesName(self, ^NSString *{ return ZKOrig(id); }); }

// iWork's getter reads the layout of the table, which is brought up to date
// when the table is drawn: on a sheet that isn't showing it would still have
// the height from before a change.
- (double)scriptHeight
{
    [[IWSTableInfo(self) masterLayout] validate];
    return ZKOrig(double);
}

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

- (id)scriptName { return IWSCoordinatesName(self, ^NSString *{ return ZKOrig(id); }); }

- (double)scriptWidth
{
    [[IWSTableInfo(self) masterLayout] validate];
    return ZKOrig(double);
}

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

// make new table with properties {column count:1, header column count:0},
// set properties of table 1 to {…}: the numbers of rows and columns and of
// header and footer rows depend on one another, and come in no order. Fewer
// headers are set before the rows and columns, so that the table can then
// have fewer of those; more headers after, once there is room for them. They
// go on as one property, with the others that aren't of the layout (see
// -[IWSItem setScriptingProperties:]), before the width and height.
- (void)setScriptingProperties:(NSDictionary *)properties
{
    id model = [[self tableInfo] tableModel];
    NSDictionary *headers = @{ @"scriptHeaderRowCount": @([model numberOfHeaderRows]), @"scriptHeaderColumnCount": @([model numberOfHeaderColumns]), @"scriptFooterRowCount": @([model numberOfFooterRows]) };
    NSMutableArray *order = [NSMutableArray array], *later = [NSMutableArray array];
    for (NSString *key in headers) {
        id value = properties[key];
        if (!value) continue;
        if ([value isKindOfClass:[NSNumber class]] && [value compare:headers[key]] == NSOrderedDescending) [later addObject:key];
        else [order addObject:key];
    }
    for (NSString *key in @[@"scriptRowCount", @"scriptColumnCount"]) if (properties[key]) [order addObject:key];
    [order addObjectsFromArray:later];
    if ([order count] < 2) {
        ZKOrig(void, properties);
        return;
    }
    NSMutableDictionary *others = [properties mutableCopy];
    [others removeObjectsForKeys:order];
    NSMutableArray *counts = [NSMutableArray array];
    for (NSString *key in order) [counts addObject:@[key, properties[key]]];
    others[@"iwsCounts"] = counts;
    ZKOrig(void, others);
}

- (void)setIwsCounts:(NSArray *)counts
{
    for (NSArray *count in counts) {
        if ([[NSScriptCommand currentCommand] scriptErrorNumber] != noErr) break;
        if (![count[1] isKindOfClass:[NSNumber class]]) {
            IWSFail(errAECoercionFail, @"The numbers of rows, columns, header rows, header columns and footer rows are whole numbers.");
            break;
        }
        [self setValue:count[1] forKey:count[0]];
    }
}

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
    if ([[(NSCreateCommand *)command createClassDescription] appleEventCode] == 'NMRw' && [[[self tableInfo] tableModel] hasActiveFilters]) {
        return IWSFail(errAEEventFailed, @"Rows can’t be added to a table while it is filtered: set its filtered to false first.");
    }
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

#pragma mark Merged ranges

// merged ranges of table 1 whose name contains "B", merged range 2 of
// table 1: the merged cells as elements of the table, from the top row
// down and from left to right in a row. They are ranges, and answer as
// ranges ("range "B2:C3" of table 1 of …"). (They were a property whose
// value was a list, of which a script could only ask for one item or all.)
- (NSArray *)scriptMergedRanges
{
    NSMutableArray *ranges = [NSMutableArray array];
    id iterator = [IWSMergedRanges([[self tableInfo] tableModel]) iterator];
    while ([iterator hasNextMergeRegion]) {
        IWSCellRange merged = [iterator nextMergeRegion];
        [ranges addObject:@[@(merged.origin.row), @(merged.origin.column), [NSValue valueWithBytes:&merged objCType:@encode(IWSCellRange)]]];
    }
    [ranges sortUsingComparator:^NSComparisonResult (NSArray *one, NSArray *other) {
        NSComparisonResult byRow = [one[0] compare:other[0]];
        return byRow != NSOrderedSame ? byRow : [one[1] compare:other[1]];
    }];
    NSMutableArray *wrappers = [NSMutableArray array];
    for (NSArray *each in ranges) {
        IWSCellRange merged;
        [each[2] getValue:&merged];
        [wrappers addObject:IWSRangeWrapper(self, merged)];
    }
    return wrappers;
}

- (id)valueInScriptMergedRangesWithName:(NSString *)name
{
    for (id range in [self scriptMergedRanges]) if ([[range valueForKey:@"scriptName"] caseInsensitiveCompare:name] == NSOrderedSame) return range;
    return nil;
}

#pragma mark The Table inspector

// The rest of the Table inspector: the outline, the grid lines, the color of
// the alternating rows and "Resize rows to fit cell contents" are values of
// the table's own style, changed with the command that restyles a table
// (TSTCommandStyleTable), as the inspector changes them. The font, the font
// size, the outline of the name and the headers that repeat on each page
// have commands of their own.

- (BOOL)iwsCanRestyle
{
    if (![self isLocked]) return YES;
    IWSFail(errAEEventFailed, @"The table is locked.");
    return NO;
}

- (id)iwsStyleCommand:(id)map
{
    return [[NSClassFromString(@"TSTCommandStyleTable") alloc] initWithTableInfo:[self tableInfo] properties:map];
}

- (BOOL)iwsStyleFlag:(int)property
{
    return [[[[self tableInfo] tableModel] tableStyle] intValueForProperty:property] != 0;
}

- (void)iwsSetStyleFlag:(int)property to:(BOOL)flag
{
    if (![self iwsCanRestyle] || flag == [self iwsStyleFlag:property]) return;
    id map = [NSClassFromString(@"TSSPropertyMap") propertyMap];
    [map setIntValue:flag forProperty:property];
    IWSPerform([self tableInfo], [self iwsStyleCommand:map]);
}

// The two buttons of Grid Lines for the body (the lines between its rows,
// between its columns) and the three for the headers and footer (between
// the rows of the header columns, between the columns of the header rows,
// between the columns of the footer rows).
#define IWS_TABLE_FLAG(Name, Property) \
    - (BOOL)script##Name { return [self iwsStyleFlag:Property]; } \
    - (void)setScript##Name:(BOOL)flag { [self iwsSetStyleFlag:Property to:flag]; }

IWS_TABLE_FLAG(HorizontalGridlines, TSTTableHorizontalStrokesVisible)
IWS_TABLE_FLAG(VerticalGridlines, TSTTableVerticalStrokesVisible)
IWS_TABLE_FLAG(HeaderColumnGridlines, TSTTableHeaderColHorizontalsVisible)
IWS_TABLE_FLAG(HeaderRowGridlines, TSTTableHeaderRowVerticalsVisible)
IWS_TABLE_FLAG(FooterRowGridlines, TSTTableFooterVerticalsVisible)
// Resize rows to fit cell contents.
IWS_TABLE_FLAG(AutoFitRows, TSTAutoResize)
// Table Direction (shown when a right-to-left language is one of the
// Mac's): the first column on the right.
IWS_TABLE_FLAG(RightToLeft, TSTTableWritingDirection)

// The Table Styles at the top of the pane: the document's six table
// presets. The table remembers which it was last given.
- (NSArray *)iwsTableStyles
{
    return [[IWSDocumentRoot([self tableInfo]) theme] presetsOfKind:@"TSSTableStylePresetKind"];
}

- (NSInteger)scriptTableStyle
{
    return (NSInteger)[[[self tableInfo] tableModel] presetID] + 1;
}

- (void)setScriptTableStyle:(NSInteger)number
{
    NSUInteger count = [[self iwsTableStyles] count];
    if (number < 1 || (NSUInteger)number > count) {
        IWSFail(errAEEventFailed, @"A table style is a number from 1 to %lu.", (unsigned long)count);
        return;
    }
    if (![self iwsCanRestyle]) return;
    id tableInfo = [self tableInfo];
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandApplyTableStylePreset") alloc] initWithTableInfo:tableInfo presetIndex:number - 1 clearAndApply:NO forceClearAndApplyFlag:NO context:[tableInfo context]]);
}

// The color well beside Alternating Row Color. A table style can have
// another kind of fill there, which has no color: missing value.
- (id)scriptAlternatingRowColor
{
    id fill = [[[self tableInfo] tableModel] bandedFillObject];
    return [fill isKindOfClass:NSClassFromString(@"TSDColorFill")] ? IWSColorFromModel([fill color]) : nil;
}

- (void)setScriptAlternatingRowColor:(id)color
{
    if (![color isKindOfClass:[NSColor class]]) { IWSFail(errAECoercionFail, @"An alternating row color is a color."); return; }
    if (![self iwsCanRestyle]) return;
    id map = [NSClassFromString(@"TSSPropertyMap") propertyMap];
    [map setObject:[NSClassFromString(@"TSDColorFill") colorWithColor:IWSModelColor(color)] forProperty:TSTBandedCellFill];
    IWSPerform([self tableInfo], [self iwsStyleCommand:map]);
}

// Table Outline: one line all around the table, the same at the edges of
// its body, header rows, header columns and footer rows. missing value (or
// a border of no stroke) takes it away, and the name's outline with it.
- (id)scriptOutline
{
    id model = [[self tableInfo] tableModel];
    id stroke = [model hasTableBorder] ? [model borderStrokeEvenIfNotVisible] : nil;
    return IWSStrokeIsVisible(stroke) ? IWSBorderForStroke(stroke) : nil;
}

- (void)setScriptOutline:(id)border
{
    if (![self iwsCanRestyle]) return;
    id tableInfo = [self tableInfo], model = [tableInfo tableModel];
    id stroke = [NSClassFromString(@"TSDStroke") emptyStroke];
    if (!IWSIsMissingValue(border)) {
        if (![border isKindOfClass:[NSDictionary class]]) {
            IWSFail(errAECoercionFail, @"An outline is a record with stroke color, stroke width and stroke type, or missing value for none.");
            return;
        }
        // As in the inspector, an outline put back has the color and width it
        // had before it was taken away, unless they are given.
        id current = [model borderStrokeEvenIfNotVisible];
        stroke = IWSStrokeForBorder(border, IWSStrokeIsVisible(current) ? current : nil);
        if (!stroke) return;
    }
    id map = [NSClassFromString(@"TSSPropertyMap") propertyMap];
    if (!IWSStrokeIsVisible(stroke)) {
        [map setIntValue:0 forProperty:TSTTableBorderStrokesVisible];
        IWSPerform(tableInfo, IWSCommandGroup(tableInfo, @[[self iwsStyleCommand:map],
            [[NSClassFromString(@"TSTCommandSetTableName") alloc] initWithTableInfo:tableInfo borderEnabled:NO context:nil]]));
        return;
    }
    for (NSNumber *edge in @[@(TSTBodyCellsHorizontalBorderStroke), @(TSTBodyCellsVerticalBorderStroke), @(TSTHeaderColumnBorderStroke), @(TSTHeaderRowBorderStroke), @(TSTFooterRowBorderStroke)]) {
        [map setObject:stroke forProperty:[edge intValue]];
    }
    [map setIntValue:1 forProperty:TSTTableBorderStrokesVisible];
    IWSPerform(tableInfo, [self iwsStyleCommand:map]);
}

// "Outline table name": the outline goes around the name too.
- (BOOL)scriptNameOutlined
{
    return [[[self tableInfo] tableModel] tableNameBorderEnabled];
}

- (void)setScriptNameOutlined:(BOOL)flag
{
    if (![self iwsCanRestyle] || flag == [self scriptNameOutlined]) return;
    id tableInfo = [self tableInfo];
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandSetTableName") alloc] initWithTableInfo:tableInfo borderEnabled:flag context:nil]);
}

// The font of the whole table: every cell and the name. A family
// ("Georgia") keeps each cell's bold and italic. The name of one font
// ("Georgia-Bold") is the family and a typeface, as the Text inspector
// chooses them with the table selected: the table takes the family, which
// leaves the bold of its header and footer rows in its styles, and then
// every cell and the name take the typeface, bold and italic as it is. (The
// font set in the table's styles instead takes the bold out of them, and
// what a script makes bold there afterwards is lost when a paragraph style
// of the document changes.) The table answers with the family.
- (NSString *)scriptFontName
{
    return [(id <TSSStyle>)[[[self tableInfo] tableModel] tableStyle] valueForProperty:TSTTableMasterFontFamily];
}

- (void)setScriptFontName:(id)name
{
    NSFont *font = [name isKindOfClass:[NSString class]] ? [NSFont fontWithName:name size:12] : nil;
    BOOL isFamily = [[[NSFontManager sharedFontManager] availableFontFamilies] containsObject:name];
    if (!font && !isFamily) { IWSFail(errAEEventFailed, @"There is no font named “%@”.", name); return; }
    if (![self iwsCanRestyle]) return;
    id tableInfo = [self tableInfo];
    if (isFamily) {
        IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandSetTableFontName") alloc] initWithTableInfo:tableInfo fontName:name preserveFace:YES context:nil]);
        return;
    }
    NSFontSymbolicTraits traits = [[font fontDescriptor] symbolicTraits];
    id map = [NSClassFromString(@"TSSPropertyMap") propertyMap];
    [map setObject:[font fontName] forProperty:TSWPFontName];
    [map setIntValue:(traits & NSFontBoldTrait) != 0 forProperty:TSWPBold];
    [map setIntValue:(traits & NSFontItalicTrait) != 0 forProperty:TSWPItalic];
    id model = [tableInfo tableModel];
    IWSCellRange cells = { { 0, 0, 0 }, { (unsigned short)[model numberOfColumns], (unsigned short)[model numberOfRows] } };
    IWSPerformGrouped(IWSDocumentRoot(tableInfo), ^{
        IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandSetTableFontName") alloc] initWithTableInfo:tableInfo fontName:[font familyName] preserveFace:YES context:nil]);
        IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandStyleCells") alloc] initWithTableInfo:tableInfo selection:IWSSelectionForRange(tableInfo, cells) properties:map context:[tableInfo context]]);
        IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandSetTableName") alloc] initWithTableInfo:tableInfo tableName:[model tableName] stylePropertyMap:map context:[tableInfo context]]);
    });
}

// The size of the body text in the table's style. Setting it scales all
// the text of the table, cells, headers and name, as the Table Font Size
// buttons do (they make it 20% larger or smaller).
- (double)scriptFontSize
{
    return [[[[self tableInfo] tableModel] bodyTextStyle] floatValueForProperty:TSWPFontSize];
}

- (void)setScriptFontSize:(double)size
{
    double current = [self scriptFontSize];
    if (!(size >= 1 && size <= 1638)) { IWSFail(errAECoercionFail, @"A font size is from 1 to 1638 points."); return; }
    if (![self iwsCanRestyle] || !(current > 0) || fabs(size - current) < 0.01) return;
    id tableInfo = [self tableInfo];
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandSetTableFontSize") alloc] initWithTableInfo:tableInfo scaleFactor:size / current resizeRichTextCells:YES context:nil]);
}

// "Repeat Header Rows on Each Page" and "Repeat Header Columns on Each
// Page", of the Headers & Footer menus: when the table runs over more than
// one printed page.
- (BOOL)scriptHeaderRowsRepeated { return [[[self tableInfo] tableModel] repeatingHeaderRowsEnabled]; }
- (BOOL)scriptHeaderColumnsRepeated { return [[[self tableInfo] tableModel] repeatingHeaderColumnsEnabled]; }

- (void)iwsRepeatHeaders:(int)direction flag:(BOOL)flag
{
    id tableInfo = [self tableInfo];
    if (![self iwsCanRestyle] || flag == (direction == IWSRows ? [self scriptHeaderRowsRepeated] : [self scriptHeaderColumnsRepeated])) return;
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandSetRepeatingHeaderEnabled") alloc] initWithTableInfo:tableInfo enableRepeatingHeader:flag inDirection:direction context:[tableInfo context]]);
}

- (void)setScriptHeaderRowsRepeated:(BOOL)flag { [self iwsRepeatHeaders:IWSRows flag:flag]; }
- (void)setScriptHeaderColumnsRepeated:(BOOL)flag { [self iwsRepeatHeaders:IWSColumns flag:flag]; }

+ (void)load
{
    IWSAddMethods("IWSTable", "TMAScriptTableInfoProxy");
    // delete range "B2:C3" of table 1 (or delete selection range of table
    // 1): the cells of a table stay, and iWork would say only that it can't
    // get the range.
    IWSRegisterCommandHandler([NSDeleteCommand class], ^BOOL (id command) {
        NSString *key = [[command keySpecifier] key];
        if ([key isEqualToString:@"scriptRanges"]) {
            IWSFail(errAEEventFailed, @"A range of cells can’t be deleted; clear it, or delete its rows or columns.");
            return YES;
        }
        if ([key isEqualToString:@"scriptMergedRanges"]) {
            IWSFail(errAEEventFailed, @"A merged range can’t be deleted; unmerge it, or clear it.");
            return YES;
        }
        return NO;
    });
}

@end

// The class of merged ranges in the dictionary. Its objects are ranges
// (TMAScriptCellRangeWrapper); none of this class is ever made.
@interface IWSMergedRange : NSObject
@end

@implementation IWSMergedRange
@end

#pragma mark - Fitting rows and columns to their content

// fit height rows 2 thru 5 of table 1, fit width column "B" of table 1
// Table > Resize Row (Column) to Fit Content, and the Fit buttons of Row &
// Column Size in the Table inspector: the rows that the cells go across are
// made as high as what is in them needs, or their columns as wide. iWork
// measures that in the table's master layout, which needs no window, so a
// table on a sheet that isn't showing is fitted where it is.

// The commands that the menu item makes for the rows or columns of a range
// (TSTTableEditor's fitRowContentInSelection: and fitColumnContentIn-
// Selection:): to the size measured, with half the lines on either side, for
// each row or column that isn't that size already.
static NSArray *IWSFittingCommands(id tableInfo, IWSCellRange cellRange, int direction)
{
    enum { IWSRowsFitText = 3, IWSWholeLine = 0x7ffffffe };
    id model = [tableInfo tableModel], layout = [tableInfo masterLayout];
    [layout validate];
    if (direction == IWSColumns) [layout validateFittingWidthsForRegion:[NSClassFromString(@"TSTCellRegion") regionFromRange:cellRange]];
    id cache = [layout widthHeightCache];
    NSArray *sizes = direction == IWSRows ? [model rowHeights] : [model columnWidths];
    NSUInteger first = direction == IWSRows ? cellRange.origin.row : cellRange.origin.column;
    NSUInteger end = MIN(first + (direction == IWSRows ? cellRange.size.rows : cellRange.size.columns), [sizes count]);
    NSMutableArray *commands = [NSMutableArray array];
    for (NSUInteger index = first; index < end; index++) {
        double size, now = [sizes[index] doubleValue];
        if (direction == IWSRows) {
            size = [cache getFitHeightForRow:(unsigned short)index];
            if ([layout tableRowsBehavior] != IWSRowsFitText) {
                size += ([layout strokeHeightOfGridRow:(unsigned int)index beginColumn:0 endColumn:IWSWholeLine] + [layout strokeHeightOfGridRow:(unsigned int)index + 1 beginColumn:0 endColumn:IWSWholeLine]) / 2;
            }
            if (fabs(now - size) < 0.01) continue;
        } else {
            // An empty column has no width to fit; it stays as it is.
            size = [cache getFitWidthForCol:(unsigned char)index];
            if (!(size > 0)) continue;
            size = ceil(size + ([layout strokeWidthOfGridColumn:(unsigned int)index beginRow:0 endRow:IWSWholeLine] + [layout strokeWidthOfGridColumn:(unsigned int)index + 1 beginRow:0 endRow:IWSWholeLine]) / 2);
            if (fabs(now - size) <= 1) continue;
        }
        id command = [[NSClassFromString(@"TSTCommandResizeColumnOrRow") alloc] initWithTableInfo:tableInfo rowOrColumn:direction atIndex:(unsigned short)index toSize:size];
        [command setShouldRunSynchronously:YES];
        [commands addObject:command];
    }
    return commands;
}

// The receivers that Cocoa hands a command are made again each time it is
// asked for them (those of every row of table 1 are new objects), so they
// are told apart by what they stand for.
static BOOL IWSIsSameRange(id one, id other)
{
    if (one == other) return YES;
    Class table = NSClassFromString(@"TMAScriptTableInfoProxy"), range = NSClassFromString(@"TMAScriptCellRangeWrapper");
    if ([one isKindOfClass:table] && [other isKindOfClass:table]) return [one tableInfo] == [other tableInfo];
    if (![one isKindOfClass:range] || ![other isKindOfClass:range] || IWSTableInfo(one) != IWSTableInfo(other)) return NO;
    IWSCellRange a = [one cellRange], b = [other cellRange];
    return a.origin.row == b.origin.row && a.origin.column == b.origin.column && a.size.rows == b.size.rows && a.size.columns == b.size.columns;
}

// Cocoa sends a command for several objects (every row of table 1) to each
// in turn. The first fits them all, so that they are one step for Undo, and
// the others have nothing left to do.
static id IWSFitToContent(id receiver, NSScriptCommand *command, int direction)
{
    id receivers = [command evaluatedReceivers];
    NSArray *objects = [receivers isKindOfClass:[NSArray class]] ? receivers : @[receiver];
    NSUInteger index = [objects indexOfObjectPassingTest:^BOOL(id object, NSUInteger each, BOOL *stop) {
        return IWSIsSameRange(object, receiver);
    }];
    if (index == NSNotFound) objects = @[receiver];
    else if (index > 0) return nil;
    NSMutableArray *tables = [NSMutableArray array], *ranges = [NSMutableArray array];
    for (id object in objects) {
        BOOL isTable = [object isKindOfClass:NSClassFromString(@"TMAScriptTableInfoProxy")];
        id proxy = isTable ? object : [object tableInfoProxy];
        if (!proxy) continue;
        if ([proxy isLocked]) return IWSFail(errAEEventFailed, @"The table is locked.");
        IWSCellRange cellRange = { { 0, 0, 0 }, { 0, 0 } };
        if (isTable) {
            cellRange.size.rows = (unsigned short)[[[proxy tableInfo] tableModel] numberOfRows];
            cellRange.size.columns = (unsigned short)[[[proxy tableInfo] tableModel] numberOfColumns];
        } else {
            cellRange = [object cellRange];
        }
        [tables addObject:[proxy tableInfo]];
        [ranges addObject:[NSValue valueWithBytes:&cellRange objCType:@encode(IWSCellRange)]];
    }
    if (![tables count]) return nil;
    IWSPerformGrouped(IWSDocumentRoot([tables firstObject]), ^{
        [tables enumerateObjectsUsingBlock:^(id tableInfo, NSUInteger each, BOOL *stop) {
            IWSCellRange cellRange;
            [ranges[each] getValue:&cellRange];
            NSArray *commands = IWSFittingCommands(tableInfo, cellRange, direction);
            if (![commands count]) return;
            IWSKeepingSelection(tableInfo, ^{
                IWSPerform(tableInfo, IWSCommandGroup(tableInfo, commands));
            });
        }];
    });
    return nil;
}

@interface IWSFittedRange : NSObject
@end

@implementation IWSFittedRange

- (id)handleFitHeightScriptCommand:(NSScriptCommand *)command { return IWSFitToContent(self, command, IWSRows); }
- (id)handleFitWidthScriptCommand:(NSScriptCommand *)command { return IWSFitToContent(self, command, IWSColumns); }

+ (void)load
{
    IWSAddMethods("IWSFittedRange", "TMAScriptCellRangeWrapper");
}

@end

// fit width table 1: every row or column of it, as the menu items do with
// the table selected.
@interface IWSFittedTable : NSObject
@end

@implementation IWSFittedTable

- (id)handleFitHeightScriptCommand:(NSScriptCommand *)command { return IWSFitToContent(self, command, IWSRows); }
- (id)handleFitWidthScriptCommand:(NSScriptCommand *)command { return IWSFitToContent(self, command, IWSColumns); }

+ (void)load
{
    IWSAddMethods("IWSFittedTable", "TMAScriptTableInfoProxy");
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

// The type of such a property: a list, or one of two kinds of list that it
// can be set to ("list of paragraph style | list of text", for the included
// styles of a table of contents), of which it answers with the first.
static id IWSListType(id type)
{
    if ([type isList]) return type;
    if (![type respondsToSelector:@selector(alternativeTypeDescriptions)]) return nil;
    id first = [[type alternativeTypeDescriptions] firstObject];
    return [first isList] ? first : nil;
}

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
    id ownType = [self _typeDescription], listType = IWSListType(ownType);
    if (listType && type != ownType && type != listType) type = [[NSClassFromString(@"NSScriptListTypeDescription") alloc] initWithElementTypeDescription:type];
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
    return ![[specifier key] length] && [container isKindOfClass:[NSPropertySpecifier class]] && IWSListType([container _typeDescription]);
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
    return [IWSListType([[specifier containerSpecifier] _typeDescription]) elementTypeDescription];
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

// items 1 thru 2 of merged ranges of table 1, items 2 thru -1 of rows of
// table 1. Cocoa reads "item 2 of rows of table 1" as an index into the list
// that "rows of table 1" gives (with no key: the elements aren't called
// items), but refuses "items 1 thru 2" of it as it reads the event. Such a
// range is read the same way here, and its items taken from the list.
@interface IWSItemsRangeSpecifier : NSObject
@end

@implementation IWSItemsRangeSpecifier

// Where an end of the range ("item 2", "item -1") is among count items.
static NSInteger IWSItemIndex(NSScriptObjectSpecifier *end, NSInteger count)
{
    if (![end isKindOfClass:[NSIndexSpecifier class]] || [[end key] length]) return NSNotFound;
    NSInteger index = [(NSIndexSpecifier *)end index];
    if (index < 0) index += count;
    return index >= 0 && index < count ? index : NSNotFound;
}

- (id)objectsByEvaluatingWithContainers:(id)containers
{
    NSRangeSpecifier *specifier = (NSRangeSpecifier *)self;
    if ([[specifier key] length] || ![containers isKindOfClass:[NSArray class]]) return ZKOrig(id, containers);
    NSInteger count = [containers count];
    NSInteger start = IWSItemIndex([specifier startSpecifier], count), end = IWSItemIndex([specifier endSpecifier], count);
    if (start == NSNotFound || end == NSNotFound) {
        [specifier setEvaluationErrorNumber:NSInvalidIndexSpecifierError];
        NSScriptCommand *command = [NSScriptCommand currentCommand];
        [command setScriptErrorNumber:errAEIllegalIndex];
        [command setScriptErrorOffendingObjectDescriptor:[specifier descriptor]];
        return nil;
    }
    return [containers subarrayWithRange:NSMakeRange(MIN(start, end), labs(end - start) + 1)];
}

// The items are of the class, and the type, of the list they are taken from,
// as an item is (NSIndexSpecifier does the same for "item 2").
- (NSScriptClassDescription *)keyClassDescription
{
    NSRangeSpecifier *specifier = (NSRangeSpecifier *)self;
    if ([[specifier key] length] || ![specifier containerSpecifier]) return ZKOrig(NSScriptClassDescription *);
    return [[specifier containerSpecifier] keyClassDescription];
}

- (id)_typeDescription
{
    NSRangeSpecifier *specifier = (NSRangeSpecifier *)self;
    if ([[specifier key] length] || ![specifier containerSpecifier]) return ZKOrig(id);
    return [[specifier containerSpecifier] _typeDescription];
}

- (id)_moreCompleteVariantOfTypeDescription:(id)type
{
    NSRangeSpecifier *specifier = (NSRangeSpecifier *)self;
    if ([[specifier key] length] || ![specifier containerSpecifier]) return ZKOrig(id, type);
    return [[specifier containerSpecifier] _moreCompleteVariantOfTypeDescription:type];
}

+ (void)load
{
    IWSAddMethods("IWSItemsRangeSpecifier", "NSRangeSpecifier");
    // NSIndexSpecifier's way of reading the container of "item" (a method of
    // Foundation's own, found with class-dump), for ranges too.
    SEL selector = NSSelectorFromString(@"_fromContainerInfo:andKeyCode:getAdjustedContainerInfo:andKey:");
    Method method = class_getClassMethod([NSIndexSpecifier class], selector);
    if (method) class_addMethod(object_getClass([NSRangeSpecifier class]), selector, method_getImplementation(method), method_getTypeEncoding(method));
}

@end

// The ends of such a range ("item 1", "item 2" of the range's container) each
// name one item. Cocoa doesn't take an item with no key for one object
// (another method of Foundation's own), and turns down the range.
@interface IWSItemsRangeEnd : NSObject
@end

@implementation IWSItemsRangeEnd

- (BOOL)_specifiesSingleIndexedObjectPerContainer
{
    NSIndexSpecifier *specifier = (NSIndexSpecifier *)self;
    if (![[specifier key] length] && [specifier containerIsRangeContainerObject]) return YES;
    return ZKOrig(BOOL);
}

+ (void)load
{
    IWSAddMethods("IWSItemsRangeEnd", "NSIndexSpecifier");
}

@end

// Cocoa takes the range, and each of its ends, for elements of a container
// by their key, and turns them down as it reads the event if the container
// has no such elements. Items, with no key, are the items of whatever list
// the container is.
@interface IWSItemsKey : NSObject
@end

@implementation IWSItemsKey

- (BOOL)hasOrderedToManyRelationshipForKey:(NSString *)key
{
    if (key && ![key length]) return YES;
    return ZKOrig(BOOL, key);
}

+ (void)load
{
    IWSAddMethods("IWSItemsKey", "NSScriptClassDescription");
}

@end
