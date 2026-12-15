//
//  Tables.m
//  Tables and their cells, in every iWork app.
//
//  The apps' own dictionary has tables, ranges, cells, rows and columns with
//  the basic properties. This adds:
//  - formulas that can be set, and values that keep their type (dates,
//    booleans);
//  - value, formula and formatted value of a whole range, row or column as
//    lists, read or written in one event and undone in one step;
//  - bold, italic, underline and strikethrough of cells;
//  - cell borders;
//  - the details of cell formats (decimal places, currency, date format,
//    slider range, pop-up menu items, …);
//  - hidden rows and columns, merged ranges, comments on cells;
//  - whether a table shows its name and has alternating rows;
//  - "make new row" and "make new column" with properties, with data, and
//    outside a tell block.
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

static NSString *IWSCellFormula(id cellWrapper)
{
    id cell = IWSCell(cellWrapper);
    if (!cell || !IWSFields(cell)->formula) return nil;
    id formula = [NSClassFromString(@"TSTFormula") formulaForCell:cell atCellID:[cellWrapper cellRange].origin inTable:IWSTableInfo(cellWrapper)];
    NSString *text = [formula formulaDetokenizedText];
    return text ? [@"=" stringByAppendingString:text] : nil;
}

// What the text would become if it were typed into the cell.
static id IWSCellFromText(id cellWrapper, NSString *text)
{
    id cell = [[NSClassFromString(@"TSTCell") alloc] init];
    NSAttributedString *string = [[NSAttributedString alloc] initWithString:text];
    [IWSTableInfo(cellWrapper) updateCell:cell atCellID:[cellWrapper cellRange].origin fromAttributedString:string andTextTableBlock:nil pasteSource:0 pasteAsPlainTextRules:NO];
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
        BOOL cellIsCheckbox = cell && IWSFields(cell)->currentFormat.type == IWSFormatTypeCheckbox;
        if (IWSIsBoolean(value) && !cellIsBoolean) {
            NSString *word = [value boolValue] ? @"TRUE" : @"FALSE";
            value = [[NSBundle mainBundle] localizedStringForKey:word value:word table:@"TSTables"];
        } else if (!IWSIsBoolean(value) && cellIsBoolean && !cellIsCheckbox) {
            NSNumberFormatter *formatter = [[NSNumberFormatter alloc] init];
            [formatter setNumberStyle:NSNumberFormatterDecimalStyle];
            [formatter setUsesGroupingSeparator:NO];
            [formatter setMaximumFractionDigits:15];
            value = [formatter stringFromNumber:value];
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
    IWSCellFields *fields = IWSFields(cell);
    fields->valueType = IWSCellValueNumber;
    fields->value.number = index;
    id tableInfo = IWSTableInfo(self);
    IWSPerform(tableInfo, [[NSClassFromString(@"TSTCommandSetCell") alloc] initWithTableInfo:tableInfo newCell:cell cellID:[self cellRange].origin]);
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
        storage = [[NSClassFromString(@"TSDCommentStorage") alloc] initWithContext:[tableInfo context] text:text creationDate:[NSDate date] author:author];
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

// make new row/column: iWork's own handler adds the row. It takes no notice
// of "with properties" and "with data" (a list of values for the cells).
- (id)scriptHandleCreateCommand:(NSScriptCommand *)command
{
    id documentRoot = IWSDocumentRoot([self tableInfo]);
    NSDictionary *properties = [(NSCreateCommand *)command resolvedKeyDictionary];
    id data = [[command evaluatedArguments] objectForKey:@"ObjectData"];
    IWSOpenGroup(documentRoot);
    id result = ZKOrig(id, command);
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
