//
//  Charts.m
//  Charts: their type, data, title, legend, axes and series.
//
//  Adds to charts their type; their data, as the Chart Data editor shows it
//  (the names of the rows and columns, the values, and whether the rows or
//  the columns are the series); title, legend, chart style, font and
//  background; their axes and their series as objects with properties of
//  their own. Makes "make new chart" give a chart of the type and with the
//  data asked for, in one step for Undo.
//
//  A chart on a page is a TSCHChartDrawableInfo, which owns a TSCHChartInfo:
//  the chart type, a model (a grid of values with row and column names, cut
//  into series along its rows or its columns) and the chart's looks.
//
//  The looks are style properties, as elsewhere in iWork, but of four kinds
//  of owner: the chart itself, its legend, each axis and each series. Every
//  owner answers valueForProperty: for the "generic" properties used here
//  (it maps them to the ones of its chart type, so that the fill of a bar
//  series and of a pie wedge are one property to ask for), and the Format
//  inspector changes them with a TSCHCommandMutateProperties. The grid is
//  changed with the commands of the Chart Data editor. Nothing here selects
//  the chart or opens the editor.
//
//  In Pages and Keynote the grid is the chart's own. In Numbers it mirrors
//  cells of tables: a "mediator" (TNChartMediator) holds a formula for every
//  name and every row of values. There a chart is made from a range of a
//  table (make new chart with data range "A1:D5" of table 1), as the Chart
//  menu makes one from the selected cells; its series and its category
//  labels tell which cells they show, as references to ranges, and can be
//  given others; and data and names that a script sets are written to the
//  cells they come from.
//

#import "iWorkScripting.h"

#pragma mark Helpers

static id IWSChartOfInfo(id drawableInfo)
{
    return [drawableInfo chart];
}

// The object that ties a chart in Numbers to the cells it shows; nil in the
// other apps, where a chart has data of its own.
static id IWSChartFormulaMediator(id chart)
{
    id mediator = [chart mediator];
    return [mediator isKindOfClass:NSClassFromString(@"TNChartMediator")] ? mediator : nil;
}

static id IWSChartValue(id owner, int property)
{
    id value = [(id <TSSStyle>)owner valueForProperty:property];
    return value == [NSNull null] ? nil : value;
}

static BOOL IWSChartFlag(id owner, int property)
{
    return [owner intValueForProperty:property defaultValue:0] != 0;
}

// Changes a property of a chart, legend, axis or series the way the Format
// inspector does.
static void IWSChartSetValue(id owner, id value, int property)
{
    id command = [NSClassFromString(@"TSCHCommandMutateProperties") commandToSetBoxedValue:value ?: [NSNull null] forProperty:property onStyleOwner:owner];
    if (!command) { IWSFail(errAEEventFailed, @"This chart doesn't have that property."); return; }
    IWSEnqueue(IWSDocumentRoot(owner), command);
}

static BOOL IWSChartIsNumber(id value, double minimum, double maximum)
{
    return [value isKindOfClass:[NSNumber class]] && [value doubleValue] >= minimum && [value doubleValue] <= maximum;
}

static id IWSChartNilForNull(id value)
{
    if (value == [NSNull null]) return nil;
    if ([value isKindOfClass:[NSAppleEventDescriptor class]] && [value descriptorType] == typeType && [value typeCodeValue] == 'msng') return nil;
    return value;
}

// A list with missing values in it has to be answered as a descriptor:
// Cocoa has no object that it turns into a missing value inside a list.
// Numbers, dates, text, NSNull (for missing value) and lists of those.
static NSAppleEventDescriptor *IWSChartDescriptor(id value)
{
    if ([value isKindOfClass:[NSArray class]]) {
        NSAppleEventDescriptor *list = [NSAppleEventDescriptor listDescriptor];
        for (id element in value) [list insertDescriptor:IWSChartDescriptor(element) atIndex:0];
        return list;
    }
    if ([value isKindOfClass:[NSNumber class]]) {
        if (CFNumberIsFloatType((__bridge CFNumberRef)value) || llabs([value longLongValue]) > INT32_MAX) {
            double number = [value doubleValue];
            return [NSAppleEventDescriptor descriptorWithDescriptorType:typeIEEE64BitFloatingPoint bytes:&number length:sizeof(number)];
        }
        return [NSAppleEventDescriptor descriptorWithInt32:[value intValue]];
    }
    if ([value isKindOfClass:[NSDate class]]) {
        // An AppleScript date counts seconds from 1904, by the local clock.
        LongDateTime seconds = (LongDateTime)floor([value timeIntervalSinceReferenceDate] + kCFAbsoluteTimeIntervalSince1904 + [[NSTimeZone localTimeZone] secondsFromGMTForDate:value]);
        return [NSAppleEventDescriptor descriptorWithDescriptorType:typeLongDateTime bytes:&seconds length:sizeof(seconds)];
    }
    if ([value isKindOfClass:[NSString class]]) return [NSAppleEventDescriptor descriptorWithString:value];
    return [NSAppleEventDescriptor descriptorWithTypeCode:'msng'];
}

// The reverse. A script's list that has a missing value in it (or a list in
// it that has) arrives as the descriptor it was sent as.
static id IWSChartObject(id value)
{
    if ([value isKindOfClass:[NSArray class]]) {
        NSMutableArray *array = [NSMutableArray array];
        for (id element in value) [array addObject:IWSChartObject(element) ?: [NSNull null]];
        return array;
    }
    if (![value isKindOfClass:[NSAppleEventDescriptor class]]) return value;
    NSAppleEventDescriptor *descriptor = value;
    switch ([descriptor descriptorType]) {
        case typeAEList: {
            NSMutableArray *array = [NSMutableArray array];
            for (NSInteger index = 1; index <= [descriptor numberOfItems]; index++) {
                [array addObject:IWSChartObject([descriptor descriptorAtIndex:index]) ?: [NSNull null]];
            }
            return array;
        }
        case typeSInt16: case typeSInt32:
            return @([descriptor int32Value]);
        case typeUInt32: case typeSInt64: case typeIEEE32BitFloatingPoint: case typeIEEE64BitFloatingPoint: {
            NSData *data = [[descriptor coerceToDescriptorType:typeIEEE64BitFloatingPoint] data];
            return [data length] == sizeof(double) ? @(*(const double *)[data bytes]) : nil;
        }
        case typeLongDateTime: {
            NSData *data = [descriptor data];
            if ([data length] != sizeof(LongDateTime)) return nil;
            NSTimeInterval local = *(const LongDateTime *)[data bytes] - kCFAbsoluteTimeIntervalSince1904;
            NSDate *date = [NSDate dateWithTimeIntervalSinceReferenceDate:local];
            return [date dateByAddingTimeInterval:-[[NSTimeZone localTimeZone] secondsFromGMTForDate:date]];
        }
        case typeType:
            return [descriptor typeCodeValue] == 'msng' ? [NSNull null] : descriptor;
        case typeTrue: return @YES;
        case typeFalse: return @NO;
    }
    return [descriptor stringValue] ?: descriptor;
}

#pragma mark - Chart types

// The scripting codes of the chart types, and the class methods of
// TSCHChartType that make them.
static NSDictionary *IWSChartTypeSelectors(void)
{
    static NSDictionary *selectors;
    if (!selectors) selectors = @{
        @((FourCharCode)'ICcl'): @"columnChart", @((FourCharCode)'ICsc'): @"stackedColumnChart",
        @((FourCharCode)'ICbr'): @"barChart", @((FourCharCode)'ICsb'): @"stackedBarChart",
        @((FourCharCode)'ICar'): @"areaChart", @((FourCharCode)'ICsa'): @"stackedAreaChart",
        @((FourCharCode)'ICln'): @"lineChart", @((FourCharCode)'ICpi'): @"pieChart",
        @((FourCharCode)'ICst'): @"scatterChart", @((FourCharCode)'ICmx'): @"mixedChart",
        @((FourCharCode)'IC2a'): @"twoYAxisChart", @((FourCharCode)'ICbb'): @"bubbleChart",
        @((FourCharCode)'I3cl'): @"columnChart3D", @((FourCharCode)'I3sc'): @"stackedColumnChart3D",
        @((FourCharCode)'I3br'): @"barChart3D", @((FourCharCode)'I3sb'): @"stackedBarChart3D",
        @((FourCharCode)'I3ar'): @"areaChart3D", @((FourCharCode)'I3sa'): @"stackedAreaChart3D",
        @((FourCharCode)'I3ln'): @"lineChart3D", @((FourCharCode)'I3pi'): @"pieChart3D",
        @((FourCharCode)'IIcl'): @"multiDataColumnChart", @((FourCharCode)'IIbr'): @"multiDataBarChart",
        @((FourCharCode)'IIst'): @"multiDataScatterChart", @((FourCharCode)'IIbb'): @"multiDataBubbleChart",
    };
    return selectors;
}

static id IWSChartTypeForCode(FourCharCode code)
{
    NSString *selector = IWSChartTypeSelectors()[@(code)];
    Class chartType = NSClassFromString(@"TSCHChartType");
    if (!selector || ![chartType respondsToSelector:NSSelectorFromString(selector)]) return nil;
    return [chartType valueForKey:selector];
}

// Chart types are shared objects, one of each.
static FourCharCode IWSCodeForChartType(id chartType)
{
    NSDictionary *selectors = IWSChartTypeSelectors();
    for (NSNumber *code in selectors) {
        if ([IWSChartTypeForCode([code unsignedIntValue]) isEqual:chartType]) return [code unsignedIntValue];
    }
    return 0;
}

#pragma mark - The grid

enum { IWSGroupByRow = 'KCgr', IWSGroupByColumn = 'KCgc' };

// TSCHChartGridDirection
enum { IWSGridSeriesInRows = 1, IWSGridSeriesInColumns = 2 };

// A value of the grid for a script: numbers and dates are NSNumbers and
// NSDates there, durations objects of the grid's own, an empty cell NSNull.
static id IWSScriptValueForGridValue(id value)
{
    if ([value isKindOfClass:[NSNumber class]] || [value isKindOfClass:[NSDate class]]) return value;
    // A duration, in seconds.
    if ([value respondsToSelector:@selector(doubleValue)]) return @([value doubleValue]);
    return [NSNull null];
}

// The reverse; nil if a script's value is nothing a chart can plot.
static id IWSGridValueForScriptValue(id value)
{
    if (!IWSChartNilForNull(value)) return [NSNull null];
    if ([value isKindOfClass:[NSNumber class]]) return value;
    if ([value isKindOfClass:[NSDate class]]) return value;
    return nil;
}

static NSArray *IWSGridNames(id grid, BOOL rows)
{
    NSMutableArray *names = [NSMutableArray array];
    NSUInteger count = rows ? [grid numberOfRows] : [grid numberOfColumns];
    for (NSUInteger index = 0; index < count; index++) {
        [names addObject:(rows ? [grid nameForRow:index] : [grid nameForColumn:index]) ?: @""];
    }
    return names;
}

static NSArray *IWSGridRows(id grid)
{
    NSMutableArray *rows = [NSMutableArray array];
    for (NSUInteger row = 0; row < [grid numberOfRows]; row++) {
        NSMutableArray *values = [NSMutableArray array];
        for (NSUInteger column = 0; column < [grid numberOfColumns]; column++) {
            [values addObject:[grid valueForRow:row column:column] ?: [NSNull null]];
        }
        [rows addObject:values];
    }
    return rows;
}

// Gives the grid of a chart new contents: rows of values and the names of
// the rows and columns, nil for what is to stay as it is. A grid that is to
// have fewer rows or columns loses the last ones; one that grows gets empty
// cells and the names the Chart Data editor would give. The commands are
// those of the editor, where the one for pasting replaces values and names
// from the top left corner and adds the rows and columns it needs.
static void IWSSetGrid(id info, NSArray *rows, NSArray *rowNames, NSArray *columnNames)
{
    id grid = [[IWSChartOfInfo(info) model] grid];
    id root = IWSDocumentRoot(info);
    NSUInteger oldRows = [grid numberOfRows], oldColumns = [grid numberOfColumns];
    NSUInteger rowCount = rows ? [rows count] : rowNames ? [rowNames count] : oldRows;
    NSUInteger columnCount = rows ? [rows[0] count] : columnNames ? [columnNames count] : oldColumns;
    if (rowCount < oldRows) {
        IWSEnqueue(root, [[NSClassFromString(@"TSCHCommandDeleteRows") alloc] initWithChartInfo:info rowRange:NSMakeRange(rowCount, oldRows - rowCount)]);
    }
    if (columnCount < oldColumns) {
        IWSEnqueue(root, [[NSClassFromString(@"TSCHCommandDeleteColumns") alloc] initWithChartInfo:info columnRange:NSMakeRange(columnCount, oldColumns - columnCount)]);
    }
    NSArray *current = IWSGridRows(grid);
    NSMutableArray *newRows = [NSMutableArray array], *newRowNames = [NSMutableArray array], *newColumnNames = [NSMutableArray array];
    for (NSUInteger row = 0; row < rowCount; row++) {
        NSMutableArray *values = [NSMutableArray array];
        for (NSUInteger column = 0; column < columnCount; column++) {
            id value = rows ? rows[row][column] : (row < [current count] && column < [current[row] count]) ? current[row][column] : [NSNull null];
            [values addObject:value];
        }
        [newRows addObject:values];
        [newRowNames addObject:row < [rowNames count] ? rowNames[row] : row < [grid numberOfRows] ? ([grid nameForRow:row] ?: @"") : [grid getNewRowName]];
    }
    for (NSUInteger column = 0; column < columnCount; column++) {
        [newColumnNames addObject:column < [columnNames count] ? columnNames[column] : column < [grid numberOfColumns] ? ([grid nameForColumn:column] ?: @"") : [grid getNewColumnName]];
    }
    id command = [[NSClassFromString(@"TSCHCommandReplaceGridValues") alloc] initWithChartInfo:info row:0 column:0 dataRows:newRows rowNames:newRowNames columnNames:newColumnNames];
    IWSEnqueue(root, command);
}

// A list of names from a script, or nil (with the error set) if it isn't one.
static NSArray *IWSChartNamesFromScript(id value, NSString *what)
{
    value = IWSChartObject(value);
    if ([value isKindOfClass:[NSString class]]) value = @[value];
    if (![value isKindOfClass:[NSArray class]] || [value count] == 0) return IWSFail(errAECoercionFail, @"%@ must be a list of one or more names.", what);
    NSMutableArray *names = [NSMutableArray array];
    for (id name in value) {
        if ([name isKindOfClass:[NSNumber class]]) [names addObject:[name stringValue]];
        else if ([name isKindOfClass:[NSString class]]) [names addObject:name];
        else return IWSFail(errAECoercionFail, @"%@ must be a list of one or more names.", what);
    }
    return names;
}

// The rows of values of a script's list of lists, as the grid keeps them, or
// nil (with the error set). One list of values is one row.
static NSArray *IWSChartRowsFromScript(id value)
{
    value = IWSChartObject(value);
    if (![value isKindOfClass:[NSArray class]] || [value count] == 0) return IWSFail(errAECoercionFail, @"The data of a chart is a list of rows, each a list of numbers.");
    if (![[value objectAtIndex:0] isKindOfClass:[NSArray class]]) value = @[value];
    NSMutableArray *rows = [NSMutableArray array];
    for (id scriptRow in value) {
        if (![scriptRow isKindOfClass:[NSArray class]]) return IWSFail(errAECoercionFail, @"The data of a chart is a list of rows, each a list of numbers.");
        if ([scriptRow count] == 0) return IWSFail(errAEEventFailed, @"A chart needs at least one column of data.");
        if ([rows count] && [scriptRow count] != [rows[0] count]) return IWSFail(errAEEventFailed, @"Every row of a chart's data must have the same number of values.");
        NSMutableArray *row = [NSMutableArray array];
        for (id scriptValue in scriptRow) {
            id gridValue = IWSGridValueForScriptValue(scriptValue);
            if (!gridValue) return IWSFail(errAECoercionFail, @"The values of a chart are numbers, dates or missing value.");
            [row addObject:gridValue];
        }
        [rows addObject:row];
    }
    return rows;
}

#pragma mark - Charts of table cells

// A chart in Numbers keeps lists of formulas (TNChartFormulaStorage): one for
// each row of its grid, which gives the values, and one for each row name
// and column name. A formula names cells, as "Table 1::B2:B5" does, or is a
// value of its own (a name typed into the chart). The grid there always has
// a series in each row; the storage's direction tells whether the series
// are rows or columns of the tables, and scripts see the data that way
// round, as the tables have it.
//
// Whatever changes the formulas ends in a TNCommandChartMediatorSetEditingState,
// the command of the chart's reference editor, with a new storage.
enum { IWSFormulasData = 1, IWSFormulasRowLabels = 2, IWSFormulasColumnLabels = 3 };

enum { IWSEveryRow = 0xffff, IWSEveryColumn = 0xff };

// A chart that was made without cells to show has sample data, until it is
// given cells ("phantom").
static id IWSChartLinkedMediator(id chart)
{
    id mediator = IWSChartFormulaMediator(chart);
    return mediator && ![mediator isPhantom] ? mediator : nil;
}

static BOOL IWSChartSeriesAreColumns(id mediator)
{
    return [mediator direction] == IWSGridSeriesInColumns;
}

// The chart's values follow the cells when the formulas have been worked
// out again, which happens in the background.
static void IWSChartWaitForCells(id chart)
{
    [[IWSChartFormulaMediator(chart) calculationEngine] blockUntilRecalcIsCompleteWithTimeout:5];
}

static void IWSChartSetFormulas(id info, id storage)
{
    IWSEnqueue(IWSDocumentRoot(info), [[NSClassFromString(@"TNCommandChartMediatorSetEditingState") alloc] initWithChartInfo:info formulas:storage]);
}

static NSValue *IWSChartReferenceValue(IWSRangeReference reference)
{
    return [NSValue valueWithBytes:&reference objCType:@encode(IWSRangeReference)];
}

static IWSRangeReference IWSChartReference(NSValue *value)
{
    IWSRangeReference reference;
    [value getValue:&reference];
    return reference;
}

static id IWSChartTableInfo(id mediator, IWSRangeReference reference)
{
    id tableInfo = [[mediator calculationEngine] resolverForTableID:reference.tableID];
    return [tableInfo isKindOfClass:NSClassFromString(@"TSTTableInfo")] ? tableInfo : nil;
}

// The cells that a reference stands for now: all the body cells of a column
// or a row are those that are neither header nor footer. NO if there are none.
static BOOL IWSChartResolveReference(id tableInfo, IWSRangeReference *reference)
{
    id model = [tableInfo tableModel];
    // A table model counts its rows and columns in 16 bits (a chart's grid, which has the same methods, in 64).
    int rows = (unsigned short)[model numberOfRows], columns = (unsigned short)[model numberOfColumns];
    if (reference->topLeft.row == IWSEveryRow) {
        int first = [model numberOfHeaderRows], last = rows - [model numberOfFooterRows] - 1;
        if (last < first) return NO;
        reference->topLeft.row = first;
        reference->bottomRight.row = last;
    }
    if (reference->topLeft.column == IWSEveryColumn) {
        int first = [model numberOfHeaderColumns];
        if (columns - 1 < first) return NO;
        reference->topLeft.column = first;
        reference->bottomRight.column = columns - 1;
    }
    return tableInfo && reference->topLeft.row <= reference->bottomRight.row && reference->topLeft.column <= reference->bottomRight.column
        && reference->bottomRight.row < rows && reference->bottomRight.column < columns;
}

static id IWSChartTableProxyIn(id container, id tableInfo)
{
    for (id proxy in [container scriptAllTables]) {
        if ([proxy tableInfo] == tableInfo) return proxy;
    }
    for (id group in [container scriptAllGroups]) {
        id proxy = IWSChartTableProxyIn(group, tableInfo);
        if (proxy) return proxy;
    }
    return nil;
}

// The scripting object of a table, which may be on another sheet than the chart.
static id IWSChartTableProxy(id tableInfo)
{
    id root = IWSDocumentRoot(tableInfo);
    for (id document in [[NSDocumentController sharedDocumentController] documents]) {
        if (![document respondsToSelector:@selector(documentRoot)] || [document documentRoot] != root) continue;
        for (id sheet in [document scriptAllSheets]) {
            id proxy = IWSChartTableProxyIn(sheet, tableInfo);
            if (proxy) return proxy;
        }
    }
    return nil;
}

// The cells of a reference for a script: a cell or a range of a table.
static id IWSChartCells(id mediator, IWSRangeReference reference)
{
    id tableInfo = IWSChartTableInfo(mediator, reference);
    if (!IWSChartResolveReference(tableInfo, &reference)) return nil;
    id proxy = IWSChartTableProxy(tableInfo);
    if (!proxy) return nil;
    IWSCellRange range = { reference.topLeft, { reference.bottomRight.column - reference.topLeft.column + 1, reference.bottomRight.row - reference.topLeft.row + 1 } };
    if (range.size.columns == 1 && range.size.rows == 1) return [[NSClassFromString(@"TMAScriptCellWrapper") alloc] initWithTableInfoProxy:proxy cellID:range.origin];
    return [NSClassFromString(@"TMAScriptCellRangeWrapper") rangeWrapperWithTableInfoProxy:proxy cellRange:range];
}

// The cells that a formula names, in its order, or nil if it has values of
// its own instead of cells, or with them.
static NSArray *IWSChartReferencesOfFormula(id mediator, id formula)
{
    id <NSFastEnumeration> arguments = [formula argumentCollectionWithCalcEngine:[mediator calculationEngine] inTable:[mediator entityID]];
    NSMutableArray *references = [NSMutableArray array];
    for (id argument in arguments) {
        if ([argument isRangeReference]) {
            [references addObject:IWSChartReferenceValue([argument rangeReference])];
        } else if ([argument isCellReference]) {
            IWSCellReference cell = [argument cellReference];
            [references addObject:IWSChartReferenceValue((IWSRangeReference){ cell.coordinate, cell.coordinate, cell.tableID })];
        } else {
            return nil;
        }
    }
    return [references count] ? references : nil;
}

// References that follow one another down a column or along a row, as the
// cells of a chart's category labels do, are given as one.
static NSArray *IWSChartJoinedReferences(NSArray *references)
{
    NSMutableArray *joined = [NSMutableArray array];
    for (NSValue *value in references) {
        IWSRangeReference next = IWSChartReference(value);
        if ([joined count]) {
            IWSRangeReference last = IWSChartReference([joined lastObject]);
            BOOL plain = last.topLeft.row != IWSEveryRow && last.topLeft.column != IWSEveryColumn && next.topLeft.row != IWSEveryRow && next.topLeft.column != IWSEveryColumn;
            BOOL below = last.topLeft.column == last.bottomRight.column && next.topLeft.column == last.topLeft.column && next.bottomRight.column == last.topLeft.column && next.topLeft.row == last.bottomRight.row + 1;
            BOOL beside = last.topLeft.row == last.bottomRight.row && next.topLeft.row == last.topLeft.row && next.bottomRight.row == last.topLeft.row && next.topLeft.column == last.bottomRight.column + 1;
            if (plain && CFEqual(last.tableID, next.tableID) && (below || beside)) {
                last.bottomRight = next.bottomRight;
                [joined replaceObjectAtIndex:[joined count] - 1 withObject:IWSChartReferenceValue(last)];
                continue;
            }
        }
        [joined addObject:value];
    }
    return joined;
}

// What a script gets for the cells of a formula: a cell or a range, or a
// list of them. nil if any of the cells is gone.
static id IWSChartCellsForScript(id mediator, NSArray *references)
{
    NSMutableArray *list = [NSMutableArray array];
    for (NSValue *value in references) {
        id cells = IWSChartCells(mediator, IWSChartReference(value));
        if (!cells) return nil;
        [list addObject:cells];
    }
    if ([list count] == 0) return nil;
    return [list count] == 1 ? list[0] : list;
}

// The ranges that a script named: a reference, a list of them, or objects
// already evaluated. NO if there is anything else among them.
static BOOL IWSChartCollectRanges(id value, NSMutableArray *ranges)
{
    if ([value isKindOfClass:[NSAppleEventDescriptor class]]) {
        NSAppleEventDescriptor *descriptor = value;
        if ([descriptor descriptorType] == typeAEList) {
            for (NSInteger index = 1; index <= [descriptor numberOfItems]; index++) {
                if (!IWSChartCollectRanges([descriptor descriptorAtIndex:index], ranges)) return NO;
            }
            return YES;
        }
        if ([descriptor descriptorType] != typeObjectSpecifier) return NO;
        value = [NSScriptObjectSpecifier objectSpecifierWithDescriptor:descriptor];
    }
    if ([value isKindOfClass:[NSScriptObjectSpecifier class]]) value = [value objectsByEvaluatingSpecifier];
    if ([value isKindOfClass:[NSArray class]]) {
        for (id element in value) {
            if (!IWSChartCollectRanges(element, ranges)) return NO;
        }
        return YES;
    }
    if (![value isKindOfClass:NSClassFromString(@"TMAScriptCellRangeWrapper")]) return NO;
    [ranges addObject:value];
    return YES;
}

// The reference for a range that a script gave for the values of a series.
// As when a chart is made from a selection, a column or row of the table,
// or all the body cells of one, is a reference to the column or row, so
// that the chart takes in the rows or columns the table gets later.
static IWSRangeReference IWSChartReferenceForRange(id range, BOOL forValues)
{
    id model = [[[range tableInfoProxy] tableInfo] tableModel];
    IWSCellRange cells = [range cellRange];
    IWSRangeReference reference = { cells.origin, cells.origin, [model tableID] };
    reference.bottomRight.row += cells.size.rows - 1;
    reference.bottomRight.column += cells.size.columns - 1;
    if (!forValues) return reference;
    int firstRow = [model numberOfHeaderRows], lastRow = (unsigned short)[model numberOfRows] - [model numberOfFooterRows] - 1;
    int firstColumn = [model numberOfHeaderColumns], lastColumn = (unsigned short)[model numberOfColumns] - 1;
    BOOL isColumn = [range isKindOfClass:NSClassFromString(@"TMAScriptColumnWrapper")], isRow = [range isKindOfClass:NSClassFromString(@"TMAScriptRowWrapper")];
    if (cells.size.columns == 1 && cells.origin.column >= firstColumn && (isColumn || (reference.topLeft.row == firstRow && reference.bottomRight.row == lastRow))) {
        reference.topLeft.row = reference.bottomRight.row = IWSEveryRow;
    } else if (cells.size.rows == 1 && cells.origin.row >= firstRow && cells.origin.row <= lastRow && (isRow || (reference.topLeft.column == firstColumn && reference.bottomRight.column == lastColumn))) {
        reference.topLeft.column = reference.bottomRight.column = IWSEveryColumn;
    }
    return reference;
}

// A formula for the cells that a script gave, or nil with the error set.
// Several ranges make one formula if they are in one table.
static id IWSChartFormulaForScriptValue(id value, BOOL forValues)
{
    NSMutableArray *ranges = [NSMutableArray array];
    if (!IWSChartCollectRanges(value, ranges) || [ranges count] == 0) return IWSFail(errAECoercionFail, @"The cells of a chart are given as a range or a cell of a table, or a list of them.");
    Class wrapper = NSClassFromString(@"TNChartFormulaWrapper");
    if ([ranges count] == 1) return [wrapper chartFormulaForRangeReference:IWSChartReferenceForRange(ranges[0], forValues)];
    id tableInfo = [[ranges[0] tableInfoProxy] tableInfo], region = nil;
    for (id range in ranges) {
        if ([[range tableInfoProxy] tableInfo] != tableInfo) return IWSFail(errAEEventFailed, @"The ranges must be in one table.");
        region = region ? [NSClassFromString(@"TSTCellRegion") region:region addingRange:[range cellRange]] : [NSClassFromString(@"TSTCellRegion") regionFromRange:[range cellRange]];
    }
    return [wrapper chartFormulaForCellRegion:region inTable:[tableInfo tableModel]];
}

// The ranges, of one table, as a selection of that table: what a chart is
// made from. nil, with the error set, if they are of several tables.
static id IWSChartSelectionForRanges(NSArray *ranges, id *tableInfo)
{
    id info = [[ranges[0] tableInfoProxy] tableInfo], region = nil;
    for (id range in ranges) {
        if ([[range tableInfoProxy] tableInfo] != info) return IWSFail(errAEEventFailed, @"The ranges must be in one table.");
        region = region ? [NSClassFromString(@"TSTCellRegion") region:region addingRange:[range cellRange]] : [NSClassFromString(@"TSTCellRegion") regionFromRange:[range cellRange]];
    }
    id selection = [[NSClassFromString(@"TSTTableSelection") alloc] initWithTableModel:[info tableModel] cellRegion:region];
    if (!info || !selection) return IWSFail(errAEEventFailed, @"The chart can't show those cells.");
    *tableInfo = info;
    return selection;
}

// The cells that a formula names, one for each value of the grid, as
// scripting objects; nil if it doesn't name as many cells as that.
static NSArray *IWSChartCellsOfFormula(id mediator, id formula, NSUInteger count)
{
    NSMutableArray *cells = [NSMutableArray array];
    for (NSValue *value in IWSChartReferencesOfFormula(mediator, formula)) {
        IWSRangeReference reference = IWSChartReference(value);
        id tableInfo = IWSChartTableInfo(mediator, reference);
        id proxy = IWSChartResolveReference(tableInfo, &reference) ? IWSChartTableProxy(tableInfo) : nil;
        if (!proxy) return nil;
        for (unsigned row = reference.topLeft.row; row <= reference.bottomRight.row; row++) {
            for (unsigned column = reference.topLeft.column; column <= reference.bottomRight.column; column++) {
                IWSCellID cellID = { (unsigned short)row, (unsigned char)column, 0 };
                [cells addObject:[[NSClassFromString(@"TMAScriptCellWrapper") alloc] initWithTableInfoProxy:proxy cellID:cellID]];
            }
        }
    }
    return [cells count] == count ? cells : nil;
}

#pragma mark - Number formats

// The labels of an axis and the value labels of a series have a number
// format (TSCHNumberFormat) and, beside it, a kind of format, which starts
// out in Numbers as "same as source data": the format only shows once the
// kind is "number".
enum { IWSLabelFormatSameAsSource = 1, IWSLabelFormatNumber = 2 };

// TSCHNumberFormat's number of decimal places for "as many as needed".
enum { IWSAutomaticDecimalPlaces = 253 };

static id IWSChartNumberFormat(id owner, int property)
{
    id format = IWSChartValue(owner, property);
    return [format isKindOfClass:NSClassFromString(@"TSCHNumberFormat")] ? format : nil;
}

static void IWSChangeChartNumberFormat(id owner, int property, int typeProperty, void (^change)(id format))
{
    id format = [IWSChartNumberFormat(owner, property) mutableCopy] ?: [[NSClassFromString(@"TSCHNumberFormat") defaultDecimalNumberFormat] mutableCopy];
    if (!format) { IWSFail(errAEEventFailed, @"These labels have no number format."); return; }
    change(format);
    IWSChartSetValue(owner, [format copy], property);
    if ([owner intValueForProperty:typeProperty defaultValue:IWSLabelFormatNumber] <= IWSLabelFormatSameAsSource) IWSChartSetValue(owner, @(IWSLabelFormatNumber), typeProperty);
}

static id IWSChartDecimalPlaces(id owner, int property)
{
    id format = IWSChartNumberFormat(owner, property);
    if (!format || [format decimalPlaces] >= IWSAutomaticDecimalPlaces) return nil;
    return @([format decimalPlaces]);
}

static void IWSSetChartDecimalPlaces(id owner, id value, int property, int typeProperty)
{
    value = IWSChartNilForNull(value);
    if (value && !IWSChartIsNumber(value, 0, 30)) { IWSFail(errAEEventFailed, @"Decimal places must be a number between 0 and 30, or missing value for as many as needed."); return; }
    IWSChangeChartNumberFormat(owner, property, typeProperty, ^(id format) {
        [format setDecimalPlaces:value ? [value unsignedIntValue] : IWSAutomaticDecimalPlaces];
    });
}

static void IWSSetChartAffix(id owner, id value, BOOL prefix, int property, int typeProperty)
{
    if (![value isKindOfClass:[NSString class]]) { IWSFail(errAECoercionFail, @"A prefix or suffix is text."); return; }
    IWSChangeChartNumberFormat(owner, property, typeProperty, ^(id format) {
        if (prefix) [format setPrefixString:value];
        else [format setSuffixString:value];
    });
}

#pragma mark - Axes

enum { IWSValueAxis, IWSCategoryAxis, IWSSecondValueAxis };

// TSCHChartAxisType
enum { IWSAxisTypeX = 1, IWSAxisTypeY = 2, IWSAxisTypePie = 3, IWSAxisTypeSize = 4 };

enum { IWSScaleLinear = 'IClS', IWSScaleLogarithmic = 'ICgS', IWSScalePercentage = 'ICpS' };

// An axis of a chart, for a script: `value axis of chart 1`. The model makes
// its axis objects anew when the chart's type changes, so this keeps the
// chart and which of its axes is meant.
@interface IWSChartAxis : NSObject
@property (strong) id chart;    // the TMAScriptChartInfoProxy
@property int role;
+ (id)axisOfChart:(id)chart role:(int)role;
@end

// The model's axis for one of the three a script can ask for. A chart with
// a category axis (columns, bars, lines, areas) has one value axis, or two;
// a scatter or bubble chart has two value axes, of which x is given as its
// category axis; a pie chart has neither.
static id IWSChartModelAxis(id chart, int role)
{
    id model = [chart model];
    id category = [[model categoryAxisList] count] ? [model categoryAxisList][0] : nil;
    NSMutableArray *values = [NSMutableArray array];
    for (id axis in [model valueAxisList]) {
        int type = [(id <TSCHChartAxisID>)[axis axisID] type];
        if (type != IWSAxisTypeX && type != IWSAxisTypeY) continue;
        if (!category && type == IWSAxisTypeX && ![[model categoryAxisList] count]) category = axis;
        else [values addObject:axis];
    }
    if (role == IWSCategoryAxis) return category;
    NSUInteger index = role == IWSSecondValueAxis ? 1 : 0;
    return index < [values count] ? values[index] : nil;
}

@implementation IWSChartAxis

+ (id)axisOfChart:(id)chart role:(int)role
{
    if (!IWSChartModelAxis(IWSChartOfInfo([chart info]), role)) return nil;
    IWSChartAxis *axis = [[self alloc] init];
    axis.chart = chart;
    axis.role = role;
    return axis;
}

- (id)iws_axis
{
    return IWSChartModelAxis(IWSChartOfInfo([_chart info]), _role);
}

- (id)iwsDocumentRoot
{
    return IWSDocumentRoot([_chart info]);
}

- (NSScriptObjectSpecifier *)objectSpecifier
{
    NSString *key = _role == IWSCategoryAxis ? @"scriptCategoryAxis" : _role == IWSSecondValueAxis ? @"scriptSecondValueAxis" : @"scriptValueAxis";
    NSScriptClassDescription *description = [NSScriptClassDescription classDescriptionForClass:[_chart class]];
    return [[NSPropertySpecifier alloc] initWithContainerClassDescription:description containerSpecifier:[_chart objectSpecifier] key:key];
}

// The axis to change, or nil with the error set.
- (id)iws_axisToChange:(BOOL)valuesOnly
{
    id axis = [self iws_axis];
    if (!axis) return IWSFail(errAENoSuchObject, @"The chart no longer has this axis.");
    if ([_chart isLocked]) return IWSFail(errAEEventFailed, @"You can't change the properties of a locked iWork item.");
    if (valuesOnly && [axis isCategory]) return IWSFail(errAEEventFailed, @"A category axis has no scale.");
    return axis;
}

- (void)iws_setFlag:(BOOL)flag forProperty:(int)property
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSChartSetValue(axis, @(flag), property);
}

- (id)scriptTitle { return IWSChartValue([self iws_axis], TSCHChartAxisTitle) ?: @""; }

- (void)setScriptTitle:(id)title
{
    if (![title isKindOfClass:[NSString class]]) { IWSFail(errAECoercionFail, @"The title of an axis is text."); return; }
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSChartSetValue(axis, title, TSCHChartAxisTitle);
}

- (BOOL)scriptTitleShowing { return IWSChartFlag([self iws_axis], TSCHChartAxisShowTitle); }
- (void)setScriptTitleShowing:(BOOL)flag { [self iws_setFlag:flag forProperty:TSCHChartAxisShowTitle]; }
- (BOOL)scriptLabelsShowing { return IWSChartFlag([self iws_axis], TSCHChartAxisShowLabels); }
- (void)setScriptLabelsShowing:(BOOL)flag { [self iws_setFlag:flag forProperty:TSCHChartAxisShowLabels]; }
- (BOOL)scriptGridlinesShowing { return IWSChartFlag([self iws_axis], TSCHChartAxisShowMajorGridlines); }
- (void)setScriptGridlinesShowing:(BOOL)flag { [self iws_setFlag:flag forProperty:TSCHChartAxisShowMajorGridlines]; }
- (BOOL)scriptMinorGridlinesShowing { return IWSChartFlag([self iws_axis], TSCHChartAxisShowMinorGridlines); }
- (void)setScriptMinorGridlinesShowing:(BOOL)flag { [self iws_setFlag:flag forProperty:TSCHChartAxisShowMinorGridlines]; }

// What the user typed for the ends of the axis; nothing if they are left to
// the chart.
- (id)scriptMinimum { return IWSChartValue([self iws_axis], TSCHChartAxisUserMin); }
- (id)scriptMaximum { return IWSChartValue([self iws_axis], TSCHChartAxisUserMax); }

- (void)iws_setLimit:(id)value forProperty:(int)property
{
    value = IWSChartNilForNull(value);
    if (value && ![value isKindOfClass:[NSNumber class]]) { IWSFail(errAECoercionFail, @"The minimum and maximum of an axis are numbers, or missing value to have the chart choose."); return; }
    id axis = [self iws_axisToChange:YES];
    if (axis) IWSChartSetValue(axis, value ? @([value doubleValue]) : nil, property);
}

- (void)setScriptMinimum:(id)value { [self iws_setLimit:value forProperty:TSCHChartAxisUserMin]; }
- (void)setScriptMaximum:(id)value { [self iws_setLimit:value forProperty:TSCHChartAxisUserMax]; }

- (id)scriptMajorSteps { return IWSChartValue([self iws_axis], TSCHChartAxisNumberOfMajorGridlines); }
- (id)scriptMinorSteps { return IWSChartValue([self iws_axis], TSCHChartAxisNumberOfMinorGridlines); }

- (void)iws_setSteps:(id)value forProperty:(int)property
{
    if (!IWSChartIsNumber(value, 1, 100)) { IWSFail(errAEEventFailed, @"The steps of an axis are a number between 1 and 100."); return; }
    id axis = [self iws_axisToChange:YES];
    if (axis) IWSChartSetValue(axis, @([value intValue]), property);
}

- (void)setScriptMajorSteps:(id)value { [self iws_setSteps:value forProperty:TSCHChartAxisNumberOfMajorGridlines]; }
- (void)setScriptMinorSteps:(id)value { [self iws_setSteps:value forProperty:TSCHChartAxisNumberOfMinorGridlines]; }

// TSCHChartAxisScale: 1 linear, 2 logarithmic, 3 percentage (the value axis
// of a stacked chart can show each stack as 100%).
- (id)scriptScale
{
    id axis = [self iws_axis];
    if ([axis isCategory]) return nil;
    switch ([axis intValueForProperty:TSCHChartAxisScale defaultValue:1]) {
        case 2: return @(IWSScaleLogarithmic);
        case 3: return @(IWSScalePercentage);
    }
    return @(IWSScaleLinear);
}

- (void)setScriptScale:(id)value
{
    FourCharCode code = [value unsignedIntValue];
    int scale = code == IWSScaleLinear ? 1 : code == IWSScaleLogarithmic ? 2 : code == IWSScalePercentage ? 3 : 0;
    id axis = [self iws_axisToChange:YES];
    if (!axis) return;
    if (![[[IWSChartOfInfo([_chart info]) chartType] supportedAxisScales] containsObject:@(scale)]) { IWSFail(errAEEventFailed, @"This type of chart doesn't have that scale."); return; }
    IWSChartSetValue(axis, @(scale), TSCHChartAxisScale);
}

#pragma mark Labels

- (id)scriptDecimalPlaces { return IWSChartDecimalPlaces([self iws_axis], TSCHChartAxisNumberFormat); }
- (NSString *)scriptPrefix { return [IWSChartNumberFormat([self iws_axis], TSCHChartAxisNumberFormat) prefixString] ?: @""; }
- (NSString *)scriptSuffix { return [IWSChartNumberFormat([self iws_axis], TSCHChartAxisNumberFormat) suffixString] ?: @""; }
- (BOOL)scriptThousandsSeparator { return [IWSChartNumberFormat([self iws_axis], TSCHChartAxisNumberFormat) showThousandsSeparator]; }

- (void)setScriptDecimalPlaces:(id)value
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSSetChartDecimalPlaces(axis, value, TSCHChartAxisNumberFormat, TSCHChartAxisNumberFormatType);
}

- (void)setScriptPrefix:(id)value
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSSetChartAffix(axis, value, YES, TSCHChartAxisNumberFormat, TSCHChartAxisNumberFormatType);
}

- (void)setScriptSuffix:(id)value
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSSetChartAffix(axis, value, NO, TSCHChartAxisNumberFormat, TSCHChartAxisNumberFormatType);
}

- (void)setScriptThousandsSeparator:(BOOL)flag
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSChangeChartNumberFormat(axis, TSCHChartAxisNumberFormat, TSCHChartAxisNumberFormatType, ^(id format) { [format setShowThousandsSeparator:flag]; });
}

@end

#pragma mark - Series

// A series of a chart, for a script: `series 2 of chart 1`. In a pie chart
// each series is a wedge.
@interface IWSChartSeries : NSObject
@property (strong) id chart;    // the TMAScriptChartInfoProxy
@property NSUInteger index;
- (id)initWithChart:(id)chart index:(NSUInteger)index;
@end

enum { IWSSymbolNone = 'ICs0', IWSLineNone = 'ICl0', IWSLineStraight = 'ICl1', IWSLineCurved = 'ICl2' };

// The scripting codes of the data symbols, in the order of TSCHChartSymbolType.
static const FourCharCode IWSSymbolCodes[] = { IWSSymbolNone, 'ICs1', 'ICs2', 'ICs3', 'ICs4', 'ICs5', 'ICs6', 'ICs7' };

@implementation IWSChartSeries

- (id)initWithChart:(id)chart index:(NSUInteger)index
{
    if ((self = [super init])) {
        _chart = chart;
        _index = index;
    }
    return self;
}

- (id)iws_chartInfo
{
    return IWSChartOfInfo([_chart info]);
}

- (id)iws_series
{
    id model = [[self iws_chartInfo] model];
    return _index < [model numberOfSeries] ? [model seriesAtIndex:_index] : nil;
}

- (id)iwsDocumentRoot
{
    return IWSDocumentRoot([_chart info]);
}

- (NSScriptObjectSpecifier *)objectSpecifier
{
    NSScriptClassDescription *description = [NSScriptClassDescription classDescriptionForClass:[_chart class]];
    return [[NSIndexSpecifier alloc] initWithContainerClassDescription:description containerSpecifier:[_chart objectSpecifier] key:@"scriptSeries" index:_index];
}

- (id)iws_seriesToChange
{
    id series = [self iws_series];
    if (!series) return IWSFail(errAENoSuchObject, @"The chart no longer has this series.");
    if ([_chart isLocked]) return IWSFail(errAEEventFailed, @"You can't change the properties of a locked iWork item.");
    return series;
}

- (NSString *)scriptName { return [[self iws_series] name] ?: @""; }

- (void)setScriptName:(id)name
{
    if (![name isKindOfClass:[NSString class]]) { IWSFail(errAECoercionFail, @"The name of a series is text."); return; }
    if (![self iws_seriesToChange]) return;
    id command = [[self iws_chartInfo] commandSetSeriesName:name forSeriesIndex:_index];
    if (!command) { IWSFail(errAEEventFailed, @"The name of this series can't be changed."); return; }
    IWSEnqueue([self iwsDocumentRoot], command);
}

- (NSInteger)scriptIndex { return _index + 1; }

#pragma mark Values

// The values of the series along one kind of axis. An interactive chart has
// a value for each of its data sets.
- (id)iws_valuesForAxisType:(int)type
{
    id series = [self iws_series];
    id axisID = type ? [series axisIDForAxisType:type] : nil;
    if (!axisID) return nil;
    IWSChartWaitForCells([self iws_chartInfo]);
    NSMutableArray *values = [NSMutableArray array];
    NSUInteger count = [series numberOfValues];
    for (NSUInteger index = 0; index < count; index++) {
        [values addObject:IWSScriptValueForGridValue([series valueForAxisID:axisID index:index])];
    }
    return IWSChartDescriptor(values);
}

- (int)iws_valueAxisType
{
    id chartType = [[self iws_chartInfo] chartType];
    if ([chartType isScatter] || [chartType isBubble]) return IWSAxisTypeY;
    return [(id <TSCHChartAxisID>)[[chartType valueAxisIDs] firstObject] type];
}

- (id)scriptValues { return [self iws_valuesForAxisType:[self iws_valueAxisType]]; }
- (id)scriptXValues { return [self iws_valuesForAxisType:[self iws_xAxisType]]; }
- (id)scriptSizeValues { return [self iws_valuesForAxisType:IWSAxisTypeSize]; }

#pragma mark Cells

// In Numbers, the formula that the series takes its values of a kind from,
// and where in the list of them it is.
- (id)iws_formulaForAxisType:(int)type index:(NSUInteger *)formulaIndex
{
    id mediator = IWSChartLinkedMediator([self iws_chartInfo]);
    if (!mediator || !type || ![[self iws_series] axisIDForAxisType:type]) return nil;
    id dimension = [NSClassFromString(@"TSCHSeriesDimension") seriesDimensionWithSeriesIndex:_index axisType:type];
    NSUInteger index = [mediator formulaIndexForSeriesDimension:dimension];
    NSArray *formulas = [[mediator formulaStorage] formulaListForType:IWSFormulasData];
    if (index >= [formulas count]) return nil;
    if (formulaIndex) *formulaIndex = index;
    return formulas[index];
}

// The names of the series are the column names when the series are columns.
- (id)iws_nameFormulaInList:(int *)list index:(NSUInteger *)formulaIndex
{
    id mediator = IWSChartLinkedMediator([self iws_chartInfo]);
    if (!mediator || ![self iws_series]) return nil;
    int type = IWSChartSeriesAreColumns(mediator) ? IWSFormulasColumnLabels : IWSFormulasRowLabels;
    NSUInteger index = [mediator p_labelIndexForSeriesNameSeriesIndex:_index];
    NSArray *formulas = [[mediator formulaStorage] formulaListForType:type];
    if (index >= [formulas count]) return nil;
    if (list) *list = type;
    if (formulaIndex) *formulaIndex = index;
    return formulas[index];
}

- (id)iws_cellsOfFormula:(id)formula
{
    id mediator = IWSChartLinkedMediator([self iws_chartInfo]);
    return formula ? IWSChartCellsForScript(mediator, IWSChartReferencesOfFormula(mediator, formula)) : nil;
}

- (int)iws_xAxisType
{
    return [self iws_valueAxisType] == IWSAxisTypeY && ![[[[self iws_chartInfo] model] categoryAxisList] count] ? IWSAxisTypeX : 0;
}

- (id)scriptNameReference { return [self iws_cellsOfFormula:[self iws_nameFormulaInList:NULL index:NULL]]; }
- (id)scriptValuesReference { return [self iws_cellsOfFormula:[self iws_formulaForAxisType:[self iws_valueAxisType] index:NULL]]; }
- (id)scriptXValuesReference { return [self iws_cellsOfFormula:[self iws_formulaForAxisType:[self iws_xAxisType] index:NULL]]; }
- (id)scriptSizeValuesReference { return [self iws_cellsOfFormula:[self iws_formulaForAxisType:IWSAxisTypeSize index:NULL]]; }

- (void)iws_failForNoCells:(NSString *)message
{
    id chart = [self iws_chartInfo];
    if (!IWSChartFormulaMediator(chart)) message = @"Only in Numbers do the series of a chart show the cells of a table.";
    else if (!IWSChartLinkedMediator(chart)) message = @"This chart has no cells to show yet; set its data to a range of a table.";
    IWSFail(errAEEventFailed, @"%@", message);
}

// Puts a formula in the place of one of the chart's.
- (void)iws_setFormula:(id)formula inList:(int)list index:(NSUInteger)index
{
    id storage = [[[self iws_chartInfo] mediator] formulaStorage];
    NSMutableArray *formulas = [[storage formulaListForType:list] mutableCopy];
    storage = [storage mutableCopy];
    [formulas replaceObjectAtIndex:index withObject:formula];
    [storage setFormulaList:formulas forKey:list];
    IWSChartSetFormulas([_chart info], storage);
}

- (void)iws_setCells:(id)value forAxisType:(int)type
{
    if (![self iws_seriesToChange]) return;
    NSUInteger index = 0;
    if (![self iws_formulaForAxisType:type index:&index]) {
        [self iws_failForNoCells:@"This series has no such values."];
        return;
    }
    id formula = IWSChartFormulaForScriptValue(value, YES);
    if (formula) [self iws_setFormula:formula inList:IWSFormulasData index:index];
}

- (void)setScriptValuesReference:(id)value { [self iws_setCells:value forAxisType:[self iws_valueAxisType]]; }
- (void)setScriptXValuesReference:(id)value { [self iws_setCells:value forAxisType:[self iws_xAxisType]]; }
- (void)setScriptSizeValuesReference:(id)value { [self iws_setCells:value forAxisType:IWSAxisTypeSize]; }

// The name is a cell's, or with missing value the series' own again: the
// name it has now, until a script or the user gives it another.
- (void)setScriptNameReference:(id)value
{
    if (![self iws_seriesToChange]) return;
    int list = 0;
    NSUInteger index = 0;
    if (![self iws_nameFormulaInList:&list index:&index]) {
        [self iws_failForNoCells:@"This series has no name."];
        return;
    }
    if (!IWSChartNilForNull(value)) {
        [self setScriptName:[self scriptName]];
        return;
    }
    NSMutableArray *ranges = [NSMutableArray array];
    if (!IWSChartCollectRanges(value, ranges) || [ranges count] != 1 || [ranges[0] cellRange].size.rows != 1 || [ranges[0] cellRange].size.columns != 1) {
        IWSFail(errAECoercionFail, @"The name of a series is taken from one cell of a table.");
        return;
    }
    IWSRangeReference reference = IWSChartReferenceForRange(ranges[0], NO);
    id formula = [NSClassFromString(@"TNChartFormulaWrapper") chartFormulaForCellReference:(IWSCellReference){ reference.topLeft, reference.tableID }];
    [self iws_setFormula:formula inList:list index:index];
}

#pragma mark Looks

- (id)scriptFillColor
{
    id fill = IWSChartValue([self iws_series], TSCHChartSeriesFill);
    return [fill isKindOfClass:NSClassFromString(@"TSDColorFill")] ? [IWSColorFromModel([fill color]) colorWithAlphaComponent:1.0] : nil;
}

- (void)setScriptFillColor:(id)color
{
    color = IWSChartNilForNull(color);
    if (color && ![color isKindOfClass:[NSColor class]]) { IWSFail(errAECoercionFail, @"Fill color must be a color or missing value."); return; }
    id series = [self iws_seriesToChange];
    if (!series) return;
    id fill = color ? [NSClassFromString(@"TSDColorFill") colorWithColor:IWSModelColor([color colorWithAlphaComponent:1.0])] : nil;
    IWSChartSetValue(series, fill, TSCHChartSeriesFill);
}

- (id)iws_stroke
{
    id stroke = IWSChartValue([self iws_series], TSCHChartSeriesStroke);
    return stroke && ![stroke isNullStroke] ? stroke : nil;
}

- (id)iws_mutableStroke
{
    id stroke = IWSChartValue([self iws_series], TSCHChartSeriesStroke) ?: [NSClassFromString(@"TSDStroke") strokeWithColor:IWSModelColor([NSColor blackColor]) width:1];
    stroke = [stroke mutableCopy];
    if ([stroke isNullStroke]) [stroke setPattern:[NSClassFromString(@"TSDStrokePattern") solidPattern]];
    return stroke;
}

- (id)scriptStrokeColor { return [IWSColorFromModel([[self iws_stroke] color]) colorWithAlphaComponent:1.0]; }
- (double)scriptStrokeWidth { return [[self iws_stroke] width]; }

- (void)setScriptStrokeColor:(id)color
{
    if (![color isKindOfClass:[NSColor class]]) { IWSFail(errAECoercionFail, @"Stroke color must be a color."); return; }
    id series = [self iws_seriesToChange];
    if (!series) return;
    id stroke = [self iws_mutableStroke];
    [stroke setColor:IWSModelColor([color colorWithAlphaComponent:1.0])];
    IWSChartSetValue(series, stroke, TSCHChartSeriesStroke);
}

- (void)setScriptStrokeWidth:(id)width
{
    if (!IWSChartIsNumber(width, 0, 1000)) { IWSFail(errAEEventFailed, @"Stroke width must be a number of points between 0 and 1000."); return; }
    id series = [self iws_seriesToChange];
    if (!series) return;
    id stroke = [self iws_mutableStroke];
    if ([width doubleValue] > 0) [stroke setWidth:[width doubleValue]];
    else [stroke setPattern:[NSClassFromString(@"TSDStrokePattern") emptyPattern]];
    IWSChartSetValue(series, stroke, TSCHChartSeriesStroke);
}

- (BOOL)scriptValueLabelsShowing { return IWSChartFlag([self iws_series], TSCHChartSeriesShowValueLabels); }

- (void)setScriptValueLabelsShowing:(BOOL)flag
{
    id series = [self iws_seriesToChange];
    if (series) IWSChartSetValue(series, @(flag), TSCHChartSeriesShowValueLabels);
}

- (id)scriptDecimalPlaces { return IWSChartDecimalPlaces([self iws_series], TSCHChartSeriesNumberFormat); }
- (NSString *)scriptPrefix { return [IWSChartNumberFormat([self iws_series], TSCHChartSeriesNumberFormat) prefixString] ?: @""; }
- (NSString *)scriptSuffix { return [IWSChartNumberFormat([self iws_series], TSCHChartSeriesNumberFormat) suffixString] ?: @""; }
- (BOOL)scriptThousandsSeparator { return [IWSChartNumberFormat([self iws_series], TSCHChartSeriesNumberFormat) showThousandsSeparator]; }

- (void)setScriptDecimalPlaces:(id)value
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartDecimalPlaces(series, value, TSCHChartSeriesNumberFormat, TSCHChartSeriesNumberFormatType);
}

- (void)setScriptPrefix:(id)value
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartAffix(series, value, YES, TSCHChartSeriesNumberFormat, TSCHChartSeriesNumberFormatType);
}

- (void)setScriptSuffix:(id)value
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartAffix(series, value, NO, TSCHChartSeriesNumberFormat, TSCHChartSeriesNumberFormatType);
}

- (void)setScriptThousandsSeparator:(BOOL)flag
{
    id series = [self iws_seriesToChange];
    if (series) IWSChangeChartNumberFormat(series, TSCHChartSeriesNumberFormat, TSCHChartSeriesNumberFormatType, ^(id format) { [format setShowThousandsSeparator:flag]; });
}

#pragma mark Kind of series

// A series is drawn as its chart's type says, except in a mixed or two-axis
// chart, where each is a column, line or area series.
static NSDictionary *IWSMixedSeriesTypes(void)
{
    return @{@"TSCHChartSeriesTypeMixedColumn": @((FourCharCode)'ICcl'), @"TSCHChartSeriesTypeMixedLine": @((FourCharCode)'ICln'), @"TSCHChartSeriesTypeMixedArea": @((FourCharCode)'ICar')};
}

- (id)scriptSeriesType
{
    NSNumber *mixed = IWSMixedSeriesTypes()[NSStringFromClass([[[self iws_series] seriesType] class])];
    if (mixed) return mixed;
    FourCharCode code = IWSCodeForChartType([[self iws_chartInfo] chartType]);
    return code ? @(code) : nil;
}

- (void)setScriptSeriesType:(id)value
{
    if ([[self scriptSeriesType] isEqual:value]) return;
    id series = [self iws_seriesToChange];
    if (!series) return;
    id chartType = [[self iws_chartInfo] chartType];
    if (![chartType supportsMultipleSeriesTypes]) { IWSFail(errAEEventFailed, @"Only the series of a mixed chart or a two axis chart can be of a type of their own."); return; }
    for (id seriesType in [chartType supportedSeriesTypes]) {
        if (![IWSMixedSeriesTypes()[NSStringFromClass([seriesType class])] isEqual:value]) continue;
        // The property is a number that stands for the series type.
        id number = [[NSClassFromString(@"TSCHChartSeriesTypeValueTransformer") sharedTransformer] reverseTransformedValue:seriesType];
        IWSChartSetValue(series, number, TSCHChartSeriesSeriesType);
        return;
    }
    IWSFail(errAEEventFailed, @"A series of a mixed chart is a column chart, line chart or area chart.");
}

- (BOOL)scriptOnSecondAxis
{
    return [[[self iws_series] axisIDForAxisType:IWSAxisTypeY] ordinal] == 1;
}

- (void)setScriptOnSecondAxis:(BOOL)flag
{
    if (flag == [self scriptOnSecondAxis]) return;
    id series = [self iws_seriesToChange];
    if (!series) return;
    if (![[[self iws_chartInfo] chartType] requiresYAxisOrdinal]) { IWSFail(errAEEventFailed, @"Only a two axis chart has a second value axis."); return; }
    IWSChartSetValue(series, @(flag ? 1 : 0), TSCHChartSeriesYAxisOrdinal);
}

#pragma mark Lines, symbols and wedges

- (BOOL)iws_has:(int)property
{
    return IWSChartValue([self iws_series], property) != nil;
}

- (id)scriptSymbolType
{
    if (![self iws_has:TSCHChartSeriesSymbolType]) return nil;
    id series = [self iws_series];
    int type = IWSChartFlag(series, TSCHChartSeriesShowSymbol) ? [series intValueForProperty:TSCHChartSeriesSymbolType defaultValue:0] : 0;
    return @(IWSSymbolCodes[type >= 0 && type < 8 ? type : 0]);
}

- (void)setScriptSymbolType:(id)value
{
    int type = -1;
    for (int index = 0; index < 8; index++) if (IWSSymbolCodes[index] == [value unsignedIntValue]) type = index;
    if (type < 0) { IWSFail(errAECoercionFail, @"That is not a symbol type."); return; }
    id series = [self iws_seriesToChange];
    if (!series) return;
    if (![self iws_has:TSCHChartSeriesSymbolType]) { IWSFail(errAEEventFailed, @"This series has no data symbols."); return; }
    if (type > 0) IWSChartSetValue(series, @(type), TSCHChartSeriesSymbolType);
    IWSChartSetValue(series, @(type > 0), TSCHChartSeriesShowSymbol);
}

- (id)scriptSymbolSize
{
    if (![self iws_has:TSCHChartSeriesSymbolType]) return nil;
    float size = [[self iws_series] floatValueForProperty:TSCHChartSeriesSymbolSize defaultValue:0];
    // The largest float stands for a size that follows the line's width.
    return size > 0 && size < 10000 ? @(size) : nil;
}

- (void)setScriptSymbolSize:(id)size
{
    if (!IWSChartIsNumber(size, 1, 1000)) { IWSFail(errAEEventFailed, @"Symbol size must be a number of points between 1 and 1000."); return; }
    id series = [self iws_seriesToChange];
    if (!series) return;
    if (![self iws_has:TSCHChartSeriesSymbolType]) { IWSFail(errAEEventFailed, @"This series has no data symbols."); return; }
    IWSChartSetValue(series, @([size floatValue]), TSCHChartSeriesSymbolSize);
}

// TSCHChartLineType: 0 no line, 1 straight, 2 curved. A scatter series has
// a flag for its line as well.
- (id)scriptLineType
{
    if (![self iws_has:TSCHChartSeriesLineType]) return nil;
    id series = [self iws_series];
    int type = [series intValueForProperty:TSCHChartSeriesLineType defaultValue:1];
    if ([self iws_has:TSCHChartSeriesShowLine] && !IWSChartFlag(series, TSCHChartSeriesShowLine)) type = 0;
    return @(type == 0 ? IWSLineNone : type == 2 ? IWSLineCurved : IWSLineStraight);
}

- (void)setScriptLineType:(id)value
{
    FourCharCode code = [value unsignedIntValue];
    if (code != IWSLineNone && code != IWSLineStraight && code != IWSLineCurved) { IWSFail(errAECoercionFail, @"That is not a line type."); return; }
    id series = [self iws_seriesToChange];
    if (!series) return;
    if (![self iws_has:TSCHChartSeriesLineType]) { IWSFail(errAEEventFailed, @"This series has no connecting line."); return; }
    BOOL hasFlag = [self iws_has:TSCHChartSeriesShowLine];
    if (code != IWSLineNone || !hasFlag) IWSChartSetValue(series, @(code == IWSLineNone ? 0 : code == IWSLineCurved ? 2 : 1), TSCHChartSeriesLineType);
    if (hasFlag) IWSChartSetValue(series, @(code != IWSLineNone), TSCHChartSeriesShowLine);
}

// How far a wedge of a pie chart is pulled out, as a percentage of the
// pie's radius.
- (id)scriptWedgeExplosion
{
    if (![[[self iws_chartInfo] chartType] isPie]) return nil;
    return @(round([[self iws_series] floatValueForProperty:TSCHChartSeriesWedgeExplosion defaultValue:0] * 10000) / 100);
}

- (void)setScriptWedgeExplosion:(id)value
{
    if (!IWSChartIsNumber(value, 0, 100)) { IWSFail(errAEEventFailed, @"Wedge explosion must be a percentage between 0 and 100."); return; }
    if (![self iws_seriesToChange]) return;
    if (![[[self iws_chartInfo] chartType] isPie]) { IWSFail(errAEEventFailed, @"Only the series of a pie chart are wedges."); return; }
    id info = [_chart info];
    id controller = [[_chart container] interactiveCanvasControllerForInfoProxy:_chart];
    // The chart's own command for it, which also keeps the pie in its frame.
    id command = [[NSClassFromString(@"TSCHCommandSetPieWedgeExplosion") alloc] initWithChartInfo:info seriesIndexedPieWedgeExplosions:@{@(_index): @([value floatValue] / 100)} interactiveCanvasController:controller];
    IWSEnqueue([self iwsDocumentRoot], command);
}

@end

#pragma mark - Making charts

// The properties of a new chart that are set before the others, in this
// order: the chart style, which brings looks of its own; the data before
// the names, which may be fewer or more than the chart's sample data has.
static NSArray *IWSChartDataKeys(void)
{
    return @[@"scriptChartStyle", @"scriptChartData", @"scriptRowNames", @"scriptColumnNames", @"scriptGroupBy", @"scriptSharedXValues"];
}

// The place and size of a new chart, and of its legend. iWork's own setters
// of position, width and height do what the Arrange inspector does to the
// selected item of a window, one at a time; for a chart being made the
// frame is dealt with here. A chart's frame is that of all it draws, title,
// labels and legend too, and so depends on the rest.
static NSArray *IWSChartFrameKeys(void)
{
    return @[@"scriptPosition", @"scriptWidth", @"scriptHeight"];
}

static NSArray *IWSChartLegendKeys(void)
{
    return @[@"scriptLegendWidth", @"scriptLegendHeight", @"scriptLegendPosition"];
}

// The frame a script wants for a new chart: the one the chart has, with
// the position, width and height that the script gave. NO, with the error
// set, if those aren't a point and numbers.
static BOOL IWSGetChartFrame(CGRect *frame, id info, NSDictionary *properties)
{
    *frame = [info visibleBoundsForPositioning];
    id width = properties[@"scriptWidth"], height = properties[@"scriptHeight"];
    if (properties[@"scriptPosition"] && ![NSClassFromString(@"TMAScriptUtilities") getPoint:&frame->origin forScriptValue:properties[@"scriptPosition"]]) {
        IWSFail(errAECoercionFail, @"The position of a chart is a point.");
        return NO;
    }
    if ((width && !IWSChartIsNumber(width, 1, 100000)) || (height && !IWSChartIsNumber(height, 1, 100000))) {
        IWSFail(errAEEventFailed, @"The width and height of a chart are numbers of points, 1 or more.");
        return NO;
    }
    if (width) frame->size.width = [width doubleValue];
    if (height) frame->size.height = [height doubleValue];
    return YES;
}

static BOOL IWSChartFrameIs(id info, CGRect frame)
{
    CGRect bounds = [info visibleBoundsForPositioning];
    return fabs(bounds.origin.x - frame.origin.x) < 0.5 && fabs(bounds.origin.y - frame.origin.y) < 0.5
        && fabs(bounds.size.width - frame.size.width) < 0.5 && fabs(bounds.size.height - frame.size.height) < 0.5;
}

// The legend's frame for a chart that is given another size. Its frame is
// kept relative to the middle of the chart's. It is resized in proportion,
// as when a chart is dragged to another size; a legend that is above the
// chart, where a new one is, also stays as far above it as it was, and as
// tall as its labels need at its new width.
static CGRect IWSLegendFrameForChartSize(id info, CGSize newSize)
{
    id chart = IWSChartOfInfo(info);
    id legend = [chart legend];
    CGRect old = { [legend legendOffset], [legend legendSize] };
    CGSize oldSize = [[info geometry] size];
    CGRect frame = [chart resizedLegendFrame:old oldChartSize:oldSize newChartSize:newSize];
    CGFloat gap = -oldSize.height / 2 - CGRectGetMaxY(old);
    if (gap < 0) return frame;
    CGSize size = [NSClassFromString(@"TSCHChartLayout") legendSizeForChartInfo:chart initialWidth:frame.size.width];
    if (size.width <= 0 || size.height <= 0) return frame;
    return CGRectMake(CGRectGetMidX(frame) - size.width / 2, -newSize.height / 2 - gap - size.height, size.width, size.height);
}

// Moves and resizes a chart that is in a document so that its frame is
// that. The chart works out the geometry for a frame from the legend it has,
// which changes with the chart's size; so with a legend showing it takes a
// few rounds to get there.
static void IWSSetChartFrame(id info, CGRect frame)
{
    id chart = IWSChartOfInfo(info);
    id root = IWSDocumentRoot(info);
    id desired = [[NSClassFromString(@"TSDInfoGeometry") alloc] initWithPosition:frame.origin size:frame.size angle:0];
    for (int round = 0; round < 8 && !IWSChartFrameIs(info, frame); round++) {
        id geometry = [chart infoGeometryForDesiredLayoutGeometry:desired];
        if (!geometry) { IWSFail(errAEEventFailed, @"The chart couldn't be given that size."); return; }
        CGRect legendFrame = IWSLegendFrameForChartSize(info, [geometry size]);
        IWSEnqueue(root, [[NSClassFromString(@"TSDInfoGeometryCommand") alloc] initWithInfo:info newGeometry:geometry context:[info context]]);
        IWSEnqueue(root, [[NSClassFromString(@"TSCHCommandSetLegendFrame") alloc] initWithChartInfo:info legendOffset:legendFrame.origin legendSize:legendFrame.size]);
    }
}

static void IWSSetChartProperties(NSScriptCommand *command, id chart, NSMutableDictionary *properties, NSArray *keys)
{
    for (NSString *key in keys) {
        id value = properties[key];
        if (value && [command scriptErrorNumber] == noErr) [chart setValue:[chart coerceValue:value forKey:key] forKey:key];
    }
    [properties removeObjectsForKeys:keys];
}

// Puts a new chart or table into a slide, sheet or page as iWork's own
// "make" does: by its canvas editor, with nothing selected, where the
// editor finds room.
static void IWSInsertNewInfo(id container, id info)
{
    id editor = [[container interactiveCanvasControllerForInfoProxy:container] canvasEditor];
    id context = [NSClassFromString(@"TSDInsertionContext") nonInteractiveFloatingInsertionContext];
    [container becomeSelected];
    [editor setSelection:[NSClassFromString(@"TSDCanvasSelection") emptySelection]];
    [editor prepareGeometryForInsertingDrawables:@[info] withInsertionContext:context];
    [editor insertDrawables:@[info] withInsertionContext:context];
}

// A chart in Numbers shows cells. For one that is made with data of its
// own, as in Pages and Keynote, this makes a table to hold the data, with
// the names in a header row and a header column, and answers its cells.
static id IWSMakeTableForChart(id container, NSArray *rows, NSArray *rowNames, NSArray *columnNames)
{
    id root = IWSDocumentRootForScriptObject(container);
    // The first prototype of the factory has a header row and a header column.
    id tableInfo = [[root drawableFactory] tableInfoWithPrototypeIndex:0 stylePreset:[[root theme] presetOfKind:@"TSSTableStylePresetKind" index:0]];
    if (!tableInfo) return IWSFail(errAEEventFailed, @"The table for the chart's data couldn't be made.");
    IWSInsertNewInfo(container, tableInfo);
    id table = IWSChartTableProxyIn(container, tableInfo);
    if (!table) return IWSFail(errAEEventFailed, @"The table for the chart's data couldn't be made.");
    NSUInteger columnCount = [rows[0] count];
    [table setScriptRowCount:[rows count] + 1];
    [table setScriptColumnCount:columnCount + 1];
    if ([[NSScriptCommand currentCommand] scriptErrorNumber] != noErr) return nil;
    NSMutableArray *cells = [NSMutableArray array], *header = [NSMutableArray arrayWithObject:[NSNull null]];
    for (NSUInteger column = 0; column < columnCount; column++) [header addObject:column < [columnNames count] ? columnNames[column] : [NSNull null]];
    [cells addObject:header];
    [rows enumerateObjectsUsingBlock:^(NSArray *row, NSUInteger index, BOOL *stop) {
        [cells addObject:[@[index < [rowNames count] ? rowNames[index] : [NSNull null]] arrayByAddingObjectsFromArray:row]];
    }];
    id range = [table scriptCellRange];
    [range setValue:cells forKey:@"scriptValue"];
    return [[NSScriptCommand currentCommand] scriptErrorNumber] == noErr ? range : nil;
}

// "make new chart at slide 1 with properties {chart type:pie chart}".
// iWork's own "make" inserts a column chart and then sets the properties one
// by one. This inserts a chart of the type asked for, as the Chart menu
// does, with the sample data of that type, and then sets the rest.
//
// In Numbers the Chart menu makes a chart of the cells that are selected in
// a table, and "with data" names the cells: with data range "A1:D5" of
// table 1. Without cells the menu makes a chart that shows sample data until
// it is given some, and so does this.
static id IWSMakeChart(NSCreateCommand *command, id container)
{
    if ([container isLocked]) return IWSFail(errAEEventFailed, @"You can't make a new item in a locked iWork item.");

    NSMutableDictionary *properties = [[command resolvedKeyDictionary] mutableCopy] ?: [NSMutableDictionary dictionary];
    id chartType = [NSClassFromString(@"TSCHChartType") columnChart];
    if (properties[@"scriptChartType"]) {
        chartType = IWSChartTypeForCode([properties[@"scriptChartType"] unsignedIntValue]);
        if (!chartType) return IWSFail(errAECoercionFail, @"That is not a chart type.");
        [properties removeObjectForKey:@"scriptChartType"];
    }
    // "with data" is the chart's data, or in Numbers the cells to chart.
    id source = [command arguments][@"ObjectData"];
    NSMutableArray *ranges = [NSMutableArray array];
    if (source && (!IWSChartCollectRanges(source, ranges) || [ranges count] == 0)) {
        if (properties[@"scriptChartData"]) return IWSFail(errAEEventFailed, @"Give the data of a new chart once, with data or as its data property.");
        properties[@"scriptChartData"] = source;
        [ranges removeAllObjects];
    }
    if ([ranges count] && !IWSIsNumbers()) return IWSFail(errAEEventFailed, @"Only in Numbers can a chart show the cells of a table; give the chart its data as a list.");
    if ([ranges count] && (properties[@"scriptChartData"] || properties[@"scriptRowNames"] || properties[@"scriptColumnNames"])) return IWSFail(errAEEventFailed, @"A chart of the cells of a table takes its data and names from the table.");
    // Data that can't be used is turned down before there is a chart.
    NSArray *rows = properties[@"scriptChartData"] ? IWSChartRowsFromScript(properties[@"scriptChartData"]) : nil;
    NSArray *rowNames = properties[@"scriptRowNames"] ? IWSChartNamesFromScript(properties[@"scriptRowNames"], @"Row names") : nil;
    NSArray *columnNames = properties[@"scriptColumnNames"] ? IWSChartNamesFromScript(properties[@"scriptColumnNames"], @"Column names") : nil;
    if ([command scriptErrorNumber] != noErr) return nil;
    if (IWSIsNumbers() && (rows || rowNames || columnNames)) {
        if (!rows) return IWSFail(errAEEventFailed, @"A chart in Numbers takes its names from the cells of a table; make the chart with data a range of a table, or with data of its own to have a table made for it.");
        id range = IWSMakeTableForChart(container, rows, rowNames, columnNames);
        if (!range) return nil;
        [ranges addObject:range];
        // The rows of the data are the series, as in the other apps, unless the script says otherwise.
        if (!properties[@"scriptGroupBy"]) properties[@"scriptGroupBy"] = @(IWSGroupByRow);
        [properties removeObjectsForKeys:@[@"scriptChartData", @"scriptRowNames", @"scriptColumnNames"]];
    }
    id table = nil, selection = nil;
    if ([ranges count]) {
        selection = IWSChartSelectionForRanges(ranges, &table);
        if (!selection) return nil;
    }
    id root = IWSDocumentRootForScriptObject(container);
    id info = nil;
    @try {
        info = [[root drawableFactory] chartInfoWithType:chartType stylePresetIndex:0 drawable:table selection:selection];
    }
    @catch (NSException *exception) {
        info = nil;
    }
    if (!info) return IWSFail(errAEEventFailed, @"The chart couldn't be made.");

    CGRect frame = CGRectZero;
    BOOL hasFrame = properties[@"scriptPosition"] || properties[@"scriptWidth"] || properties[@"scriptHeight"];
    IWSInsertNewInfo(container, info);
    id chart = nil;
    for (id proxy in [container scriptAllCharts]) {
        if ([proxy info] == info) chart = proxy;
    }
    if (!chart) return IWSFail(errAEEventFailed, @"The chart couldn't be made.");

    IWSSetChartProperties(command, chart, properties, IWSChartDataKeys());
    NSMutableDictionary *layout = [NSMutableDictionary dictionary];
    for (NSString *key in [IWSChartFrameKeys() arrayByAddingObjectsFromArray:IWSChartLegendKeys()]) {
        if (properties[key]) layout[key] = properties[key];
    }
    [properties removeObjectsForKeys:[layout allKeys]];
    if ([properties count] && [command scriptErrorNumber] == noErr) [chart setScriptingProperties:properties];
    if (hasFrame && [command scriptErrorNumber] == noErr && IWSGetChartFrame(&frame, info, layout)) IWSSetChartFrame(info, frame);
    IWSSetChartProperties(command, chart, layout, IWSChartLegendKeys());
    return [command scriptErrorNumber] == noErr ? [chart objectSpecifier] : nil;
}

#pragma mark - Charts

@interface IWSChartItem : NSObject
@end

@implementation IWSChartItem

- (id)iws_chart
{
    return IWSChartOfInfo([self info]);
}

- (id)iws_grid
{
    return [[[self iws_chart] model] grid];
}

#pragma mark Type

- (id)scriptChartType
{
    FourCharCode code = IWSCodeForChartType([[self iws_chart] chartType]);
    return code ? @(code) : nil;
}

- (void)setScriptChartType:(id)value
{
    id chartType = IWSChartTypeForCode([value unsignedIntValue]);
    if (!chartType) { IWSFail(errAECoercionFail, @"That is not a chart type."); return; }
    id info = [self info];
    if ([chartType isEqual:[[self iws_chart] chartType]]) return;
    id controller = [[self container] interactiveCanvasControllerForInfoProxy:self];
    id command = [[NSClassFromString(@"TSCHCommandSetChartType") alloc] initWithChartInfo:info chartType:chartType interactiveCanvasController:controller];
    IWSEnqueue(IWSDocumentRoot(info), command);
}

#pragma mark Data

// In Numbers the series are in the rows of the grid, whichever way the
// chart cuts the tables; a script sees the data as the tables have it.
- (BOOL)iws_gridIsTransposed
{
    id mediator = IWSChartLinkedMediator([self iws_chart]);
    return mediator && IWSChartSeriesAreColumns(mediator);
}

- (id)scriptGroupBy
{
    id mediator = IWSChartLinkedMediator([self iws_chart]);
    int direction = mediator ? [mediator direction] : [[self iws_grid] direction];
    return @(direction == IWSGridSeriesInColumns ? IWSGroupByColumn : IWSGroupByRow);
}

- (void)setScriptGroupBy:(id)value
{
    FourCharCode grouping = [value unsignedIntValue];
    if (grouping != IWSGroupByRow && grouping != IWSGroupByColumn) { IWSFail(errAECoercionFail, @"A chart is grouped by chart row or chart column."); return; }
    if (grouping == [[self scriptGroupBy] unsignedIntValue]) return;
    id info = [self info];
    id root = IWSDocumentRoot(info);
    int direction = grouping == IWSGroupByColumn ? IWSGridSeriesInColumns : IWSGridSeriesInRows;
    id mediator = IWSChartFormulaMediator([self iws_chart]);
    if (mediator && !IWSChartLinkedMediator([self iws_chart])) { IWSFail(errAEEventFailed, @"This chart has no cells to show yet; set its data to a range of a table."); return; }
    // A chart of table cells has its series' formulas rearranged.
    id command = [mediator commandToSetChartGridDirection:direction documentRoot:root];
    IWSEnqueue(root, command ?: [[NSClassFromString(@"TSCHCommandSetGridDirection") alloc] initWithChartInfo:info gridDirection:direction]);
}

- (id)scriptRowNames
{
    IWSChartWaitForCells([self iws_chart]);
    return IWSGridNames([self iws_grid], ![self iws_gridIsTransposed]);
}

- (id)scriptColumnNames
{
    IWSChartWaitForCells([self iws_chart]);
    return IWSGridNames([self iws_grid], [self iws_gridIsTransposed]);
}

- (id)scriptChartData
{
    IWSChartWaitForCells([self iws_chart]);
    NSArray *gridRows = IWSGridRows([self iws_grid]);
    BOOL transposed = [self iws_gridIsTransposed];
    NSUInteger rowCount = transposed ? [[gridRows firstObject] count] : [gridRows count];
    NSUInteger columnCount = transposed ? [gridRows count] : [[gridRows firstObject] count];
    NSMutableArray *rows = [NSMutableArray array];
    for (NSUInteger row = 0; row < rowCount; row++) {
        NSMutableArray *values = [NSMutableArray array];
        for (NSUInteger column = 0; column < columnCount; column++) {
            [values addObject:IWSScriptValueForGridValue(transposed ? gridRows[column][row] : gridRows[row][column])];
        }
        [rows addObject:values];
    }
    return IWSChartDescriptor(rows);
}

// A chart in Numbers has no data of its own to set. Its values and names are
// written to the cells they come from, if every one comes from a cell.
- (BOOL)iws_ownsData
{
    return !IWSChartFormulaMediator([self iws_chart]);
}

- (id)iws_linkedMediatorToChange
{
    id mediator = IWSChartLinkedMediator([self iws_chart]);
    if (!mediator) return IWSFail(errAEEventFailed, @"This chart has no cells to show yet; set its data to a range of a table.");
    return mediator;
}

// The names of the grid's rows (the series) or columns, written to the
// cells they are taken from; a name that is the chart's own is changed in
// the chart.
- (void)iws_setLinkedNames:(NSArray *)names ofGridRows:(BOOL)gridRows what:(NSString *)what
{
    id mediator = [self iws_linkedMediatorToChange];
    if (!mediator) return;
    id grid = [self iws_grid];
    id info = [self info];
    NSUInteger count = gridRows ? [grid numberOfRows] : [grid numberOfColumns];
    if ([names count] != count) { IWSFail(errAEEventFailed, @"This chart has %lu %@; to chart other cells, set its data to a range of a table.", (unsigned long)count, what); return; }
    // The row labels name the grid's rows when the series are rows of the tables.
    int list = gridRows == IWSChartSeriesAreColumns(mediator) ? IWSFormulasColumnLabels : IWSFormulasRowLabels;
    for (NSUInteger index = 0; index < count && [[NSScriptCommand currentCommand] scriptErrorNumber] == noErr; index++) {
        NSArray *formulas = [[mediator formulaStorage] formulaListForType:list];
        NSArray *cells = index < [formulas count] ? IWSChartCellsOfFormula(mediator, formulas[index], 1) : nil;
        if (cells) {
            [cells[0] setScriptValue:names[index]];
        } else if (index < [formulas count]) {
            NSMutableArray *changed = [formulas mutableCopy];
            id storage = [[mediator formulaStorage] mutableCopy];
            [changed replaceObjectAtIndex:index withObject:[NSClassFromString(@"TNChartFormulaWrapper") chartFormulaForString:names[index]]];
            [storage setFormulaList:changed forKey:list];
            IWSChartSetFormulas(info, storage);
        }
    }
}

- (void)setScriptRowNames:(id)value
{
    NSArray *names = IWSChartNamesFromScript(value, @"Row names");
    if (!names) return;
    if ([self iws_ownsData]) IWSSetGrid([self info], nil, names, nil);
    else [self iws_setLinkedNames:names ofGridRows:![self iws_gridIsTransposed] what:@"row names"];
}

- (void)setScriptColumnNames:(id)value
{
    NSArray *names = IWSChartNamesFromScript(value, @"Column names");
    if (!names) return;
    if ([self iws_ownsData]) IWSSetGrid([self info], nil, nil, names);
    else [self iws_setLinkedNames:names ofGridRows:[self iws_gridIsTransposed] what:@"column names"];
}

// set data of chart 1 to range "A1:D5" of table 1
// Gives a chart in Numbers other cells to show, as choosing them in the
// tables does while the chart's references are edited.
- (void)iws_setLinkedCells:(NSArray *)ranges
{
    id info = [self info];
    id mediator = IWSChartFormulaMediator([self iws_chart]);
    id tableInfo = nil;
    id selection = IWSChartSelectionForRanges(ranges, &tableInfo);
    if (!selection) return;
    id storage = nil;
    @try {
        storage = [mediator formulaStorageFromTable:tableInfo selection:selection direction:[mediator isPhantom] ? 0 : [mediator direction]];
    }
    @catch (NSException *exception) {
        storage = nil;
    }
    if (!storage || ![[storage formulaListForType:IWSFormulasData] count]) { IWSFail(errAEEventFailed, @"The chart can't show those cells."); return; }
    IWSChartSetFormulas(info, storage);
}

// The values of the grid, written to the cells they come from.
- (void)iws_setLinkedData:(NSArray *)rows
{
    id mediator = [self iws_linkedMediatorToChange];
    if (!mediator) return;
    id grid = [self iws_grid];
    BOOL transposed = [self iws_gridIsTransposed];
    NSUInteger gridRows = [grid numberOfRows], gridColumns = [grid numberOfColumns];
    NSUInteger rowCount = transposed ? gridColumns : gridRows, columnCount = transposed ? gridRows : gridColumns;
    if ([rows count] != rowCount || [rows[0] count] != columnCount) {
        IWSFail(errAEEventFailed, @"This chart shows %lu rows and %lu columns of table cells, and its data must have as many; to chart other cells, set its data to a range of a table.", (unsigned long)rowCount, (unsigned long)columnCount);
        return;
    }
    NSArray *formulas = [[mediator formulaStorage] formulaListForType:IWSFormulasData];
    NSMutableArray *cells = [NSMutableArray array];
    for (NSUInteger index = 0; index < gridRows; index++) {
        NSArray *cellsOfRow = index < [formulas count] ? IWSChartCellsOfFormula(mediator, formulas[index], gridColumns) : nil;
        if (!cellsOfRow) { IWSFail(errAEEventFailed, @"The values of this chart can't be set here, because they don't each come from a cell of their own (some of the cells may be hidden); change the cells of the tables instead."); return; }
        for (id cell in cellsOfRow) {
            if ([[cell tableInfoProxy] isLocked]) { IWSFail(errAEEventFailed, @"The table is locked."); return; }
        }
        [cells addObject:cellsOfRow];
    }
    for (NSUInteger row = 0; row < gridRows; row++) {
        for (NSUInteger column = 0; column < gridColumns; column++) {
            if ([[NSScriptCommand currentCommand] scriptErrorNumber] != noErr) return;
            [cells[row][column] setScriptValue:transposed ? rows[column][row] : rows[row][column]];
        }
    }
}

- (void)setScriptChartData:(id)value
{
    NSMutableArray *ranges = [NSMutableArray array];
    if (IWSChartCollectRanges(value, ranges) && [ranges count]) {
        if (!IWSChartFormulaMediator([self iws_chart])) { IWSFail(errAEEventFailed, @"Only in Numbers can a chart show the cells of a table; give the chart its data as a list."); return; }
        [self iws_setLinkedCells:ranges];
        return;
    }
    NSArray *rows = IWSChartRowsFromScript(value);
    if (!rows) return;
    if ([self iws_ownsData]) IWSSetGrid([self info], rows, nil, nil);
    else [self iws_setLinkedData:rows];
}

// A scatter or bubble chart takes the x values of all its series from the
// first row or column of its data, or has one of x values before each of y
// values (TSCHScatterFormat 2 and 1).
- (BOOL)scriptSharedXValues
{
    return [[[self iws_chart] chartType] supportsSharedAndSeparateX] && [[[self iws_chart] model] scatterFormat] == 2;
}

- (void)setScriptSharedXValues:(BOOL)flag
{
    if (flag == [self scriptSharedXValues]) return;
    if (![[[self iws_chart] chartType] supportsSharedAndSeparateX]) { IWSFail(errAEEventFailed, @"Only scatter charts and bubble charts have x values."); return; }
    id info = [self info];
    IWSEnqueue(IWSDocumentRoot(info), [[NSClassFromString(@"TSCHCommandSetScatterFormat") alloc] initWithChartInfo:info scatterFormat:flag ? 2 : 1]);
}

// An interactive chart shows one of its sets of data at a time.
- (id)scriptCurrentDataSet
{
    id chart = [self iws_chart];
    return [[chart chartType] isMultiData] ? @([[chart model] multiDataSetIndex] + 1) : nil;
}

- (void)setScriptCurrentDataSet:(id)value
{
    id model = [[self iws_chart] model];
    if (![[[self iws_chart] chartType] isMultiData]) { IWSFail(errAEEventFailed, @"Only an interactive chart shows one set of data at a time."); return; }
    NSUInteger count = [model numberOfMultiDataSets];
    if (!IWSChartIsNumber(value, 1, count)) { IWSFail(errAEEventFailed, @"This chart has %lu sets of data.", (unsigned long)count); return; }
    id info = [self info];
    IWSEnqueue(IWSDocumentRoot(info), [[NSClassFromString(@"TSCHCommandSetMultiDataSetIndex") alloc] initWithChartInfo:info multiDataSetIndex:[value unsignedIntegerValue] - 1]);
}

// In Numbers, the cells that the category labels come from: there is a
// formula for each label.
- (id)scriptCategoryLabelsReference
{
    id mediator = IWSChartLinkedMediator([self iws_chart]);
    if (!mediator) return nil;
    NSMutableArray *references = [NSMutableArray array];
    for (id formula in [[mediator formulaStorage] formulaListForType:IWSChartSeriesAreColumns(mediator) ? IWSFormulasRowLabels : IWSFormulasColumnLabels]) {
        NSArray *cells = IWSChartReferencesOfFormula(mediator, formula);
        if (!cells) return nil;
        [references addObjectsFromArray:cells];
    }
    return IWSChartCellsForScript(mediator, IWSChartJoinedReferences(references));
}

- (void)setScriptCategoryLabelsReference:(id)value
{
    id mediator = IWSChartFormulaMediator([self iws_chart]);
    if (!mediator) { IWSFail(errAEEventFailed, @"Only in Numbers does a chart show the cells of a table."); return; }
    if (![self iws_linkedMediatorToChange]) return;
    NSMutableArray *ranges = [NSMutableArray array], *formulas = [NSMutableArray array];
    if (!IWSChartCollectRanges(value, ranges) || [ranges count] == 0) { IWSFail(errAECoercionFail, @"The cells of a chart are given as a range or a cell of a table, or a list of them."); return; }
    for (id range in ranges) {
        IWSRangeReference reference = IWSChartReferenceForRange(range, NO);
        for (unsigned row = reference.topLeft.row; row <= reference.bottomRight.row; row++) {
            for (unsigned column = reference.topLeft.column; column <= reference.bottomRight.column; column++) {
                IWSCellReference cell = { { (unsigned short)row, (unsigned char)column, 0 }, reference.tableID };
                [formulas addObject:[NSClassFromString(@"TNChartFormulaWrapper") chartFormulaForCellReference:cell]];
            }
        }
    }
    NSUInteger count = [[self iws_grid] numberOfColumns];
    if ([formulas count] != count) { IWSFail(errAEEventFailed, @"This chart has %lu categories, and needs a cell for the label of each.", (unsigned long)count); return; }
    id storage = [[mediator formulaStorage] mutableCopy];
    [storage setFormulaList:formulas forKey:IWSChartSeriesAreColumns(mediator) ? IWSFormulasRowLabels : IWSFormulasColumnLabels];
    IWSChartSetFormulas([self info], storage);
}

#pragma mark Looks

// The chart styles of the theme, as the Format inspector shows them.
- (NSArray *)iws_chartStyles
{
    return [[IWSDocumentRoot([self info]) theme] presetsOfKind:@"TSSChartStylePresetKind"];
}

- (id)scriptChartStyle
{
    id preset = [[self iws_chart] preset];
    NSUInteger index = preset ? [[self iws_chartStyles] indexOfObject:preset] : NSNotFound;
    return index == NSNotFound ? nil : @(index + 1);
}

- (void)setScriptChartStyle:(id)value
{
    NSArray *styles = [self iws_chartStyles];
    if (!IWSChartIsNumber(value, 1, [styles count])) { IWSFail(errAEEventFailed, @"The theme of this document has %lu chart styles.", (unsigned long)[styles count]); return; }
    id info = [self info];
    IWSEnqueue(IWSDocumentRoot(info), [[NSClassFromString(@"TSCHCommandChartApplyPreset") alloc] initWithChartInfo:info preset:styles[[value unsignedIntegerValue] - 1]]);
}

- (id)scriptFontName
{
    return [[self iws_chart] masterFontNameForInspectors];
}

- (void)setScriptFontName:(id)name
{
    if (![name isKindOfClass:[NSString class]] || ![NSFont fontWithName:name size:12]) { IWSFail(errAEEventFailed, @"There is no font of that name."); return; }
    id command = [[self iws_chart] commandToChangeAllChartFontsToFamilyName:[[NSFont fontWithName:name size:12] familyName]];
    if (!command) { IWSFail(errAEEventFailed, @"The font of this chart can't be changed."); return; }
    IWSEnqueue(IWSDocumentRoot([self info]), command);
}

- (id)scriptBackgroundColor
{
    id fill = IWSChartValue([self iws_chart], TSCHChartInfoBackgroundFill);
    if (![fill isKindOfClass:NSClassFromString(@"TSDColorFill")]) return nil;
    // A chart without a background has a clear one.
    NSColor *color = IWSColorFromModel([fill color]);
    return [color alphaComponent] > 0 ? [color colorWithAlphaComponent:1.0] : nil;
}

- (void)setScriptBackgroundColor:(id)color
{
    color = IWSChartNilForNull(color);
    if (color && ![color isKindOfClass:[NSColor class]]) { IWSFail(errAECoercionFail, @"Background color must be a color or missing value."); return; }
    id fill = color ? [NSClassFromString(@"TSDColorFill") colorWithColor:IWSModelColor([color colorWithAlphaComponent:1.0])] : nil;
    IWSChartSetValue([self iws_chart], fill, TSCHChartInfoBackgroundFill);
}

- (BOOL)scriptBorderShowing { return IWSChartFlag([self iws_chart], TSCHChartInfoShowBorder); }
- (void)setScriptBorderShowing:(BOOL)flag { IWSChartSetValue([self iws_chart], @(flag), TSCHChartInfoShowBorder); }

// The gaps of a bar or column chart, as percentages of the width of a bar.
- (double)scriptBarGap { return [[self iws_chart] floatValueForProperty:TSCHChartInfoInterBarGap defaultValue:0]; }
- (double)scriptSetGap { return [[self iws_chart] floatValueForProperty:TSCHChartInfoInterSetGap defaultValue:0]; }

- (void)iws_setGap:(id)value forProperty:(int)property
{
    if (!IWSChartIsNumber(value, 0, 500)) { IWSFail(errAEEventFailed, @"A gap is a percentage between 0 and 500."); return; }
    IWSChartSetValue([self iws_chart], @([value floatValue]), property);
}

- (void)setScriptBarGap:(id)value { [self iws_setGap:value forProperty:TSCHChartInfoInterBarGap]; }
- (void)setScriptSetGap:(id)value { [self iws_setGap:value forProperty:TSCHChartInfoInterSetGap]; }

#pragma mark Title and legend

- (id)scriptChartTitle
{
    return IWSChartValue([self iws_chart], TSCHChartInfoTitle) ?: @"";
}

- (void)setScriptChartTitle:(id)title
{
    if (![title isKindOfClass:[NSString class]]) { IWSFail(errAECoercionFail, @"The title of a chart is text."); return; }
    IWSChartSetValue([self iws_chart], title, TSCHChartInfoTitle);
}

- (BOOL)scriptTitleShowing { return IWSChartFlag([self iws_chart], TSCHChartInfoShowTitle); }
- (void)setScriptTitleShowing:(BOOL)flag { IWSChartSetValue([self iws_chart], @(flag), TSCHChartInfoShowTitle); }
- (BOOL)scriptLegendShowing { return IWSChartFlag([self iws_chart], TSCHChartInfoShowLegend); }
- (void)setScriptLegendShowing:(BOOL)flag { IWSChartSetValue([self iws_chart], @(flag), TSCHChartInfoShowLegend); }

// The legend's frame is kept relative to the middle of the chart's body (the
// chart without its title, labels and legend), which is where the model's
// geometry of the chart says. In Pages the position of a chart is where its
// layout is on its page, and the body is placed from there too: the model's
// geometry of a chart in the text is no place on the page. NO in Keynote and
// Numbers.
- (BOOL)iws_getPlace:(CGPoint *)place body:(CGPoint *)body
{
    __block BOOL found = NO;
    IWSWithPageLayout([self info], ^(id layout, CGPoint pageOrigin) {
        if (![layout respondsToSelector:@selector(chartLayout)]) return;
        CGAffineTransform transform = [layout transformInRoot];
        CGPoint origin = CGPointApplyAffineTransform(CGPointZero, transform);
        CGPoint bodyOrigin = CGPointApplyAffineTransform([[layout chartLayout] chartBodyFrame].origin, transform);
        if (place) *place = CGPointMake(origin.x - pageOrigin.x, origin.y - pageOrigin.y);
        if (body) *body = CGPointMake(bodyOrigin.x - pageOrigin.x, bodyOrigin.y - pageOrigin.y);
        found = YES;
    });
    return found;
}

- (CGRect)iws_legendFrame
{
    id legend = [[self iws_chart] legend];
    CGPoint offset = [legend legendOffset], origin;
    if (![self iws_getPlace:NULL body:&origin]) origin = [(id <TSDInfoGeometry>)[[self info] geometry] position];
    CGSize size = [legend legendSize], chartSize = [[[self info] geometry] size];
    return CGRectMake(origin.x + chartSize.width / 2 + offset.x, origin.y + chartSize.height / 2 + offset.y, size.width, size.height);
}

// A chart in the text keeps its place in the line, and its body moves down
// when the legend goes above it and up when the legend leaves; the chart
// may also go to another line, or page, as its size changes. Its legend is
// put where it was asked for from where the chart was, from where the chart
// is then.
- (void)iws_setLegendFrame:(CGRect)frame
{
    id info = [self info], root = IWSDocumentRoot(info);
    CGPoint first = CGPointZero;
    BOOL inText = [info owningAttachmentNoRecurse] && [self iws_getPlace:&first body:NULL];
    IWSPerformGrouped(root, ^{
        for (int round = 0; round < 4; round++) {
            if (round > 0 && !inText) break;
            CGRect now = [self iws_legendFrame];
            CGPoint place = first;
            if (inText) [self iws_getPlace:&place body:NULL];
            CGPoint target = CGPointMake(frame.origin.x + place.x - first.x, frame.origin.y + place.y - first.y);
            if (round > 0 && fabs(now.origin.x - target.x) < 0.5 && fabs(now.origin.y - target.y) < 0.5) break;
            CGPoint offset = [[[self iws_chart] legend] legendOffset];
            offset = CGPointMake(offset.x + target.x - now.origin.x, offset.y + target.y - now.origin.y);
            IWSEnqueue(root, [[NSClassFromString(@"TSCHCommandSetLegendFrame") alloc] initWithChartInfo:info legendOffset:offset legendSize:frame.size]);
        }
    });
}

- (id)scriptLegendPosition
{
    CGRect frame = [self iws_legendFrame];
    return [NSClassFromString(@"TMAScriptUtilities") scriptValueForPoint:frame.origin];
}

- (void)setScriptLegendPosition:(id)value
{
    CGPoint point;
    if (![NSClassFromString(@"TMAScriptUtilities") getPoint:&point forScriptValue:value]) { IWSFail(errAECoercionFail, @"The position of a legend is a point."); return; }
    CGRect frame = [self iws_legendFrame];
    frame.origin = point;
    [self iws_setLegendFrame:frame];
}

- (double)scriptLegendWidth { return [self iws_legendFrame].size.width; }
- (double)scriptLegendHeight { return [self iws_legendFrame].size.height; }

- (void)setScriptLegendWidth:(id)width
{
    if (!IWSChartIsNumber(width, 1, 10000)) { IWSFail(errAEEventFailed, @"The width of a legend is a number of points, 1 or more."); return; }
    CGRect frame = [self iws_legendFrame];
    frame.size.width = [width doubleValue];
    [self iws_setLegendFrame:frame];
}

- (void)setScriptLegendHeight:(id)height
{
    if (!IWSChartIsNumber(height, 1, 10000)) { IWSFail(errAEEventFailed, @"The height of a legend is a number of points, 1 or more."); return; }
    CGRect frame = [self iws_legendFrame];
    frame.size.height = [height doubleValue];
    [self iws_setLegendFrame:frame];
}

#pragma mark Axes and series

- (id)scriptValueAxis { return [IWSChartAxis axisOfChart:self role:IWSValueAxis]; }
- (id)scriptCategoryAxis { return [IWSChartAxis axisOfChart:self role:IWSCategoryAxis]; }
- (id)scriptSecondValueAxis { return [IWSChartAxis axisOfChart:self role:IWSSecondValueAxis]; }

- (NSArray *)scriptSeries
{
    NSMutableArray *series = [NSMutableArray array];
    NSUInteger count = [[[self iws_chart] model] numberOfSeries];
    for (NSUInteger index = 0; index < count; index++) [series addObject:[[IWSChartSeries alloc] initWithChart:self index:index]];
    return series;
}

+ (void)load
{
    IWSAddMethods("IWSChartItem", "TMAScriptChartInfoProxy");
}

@end

// Slides, sheets and pages make the items a script asks for. They make the
// charts here, in one step for Undo.
@interface IWSChartContainer : NSObject
@end

@implementation IWSChartContainer

- (id)scriptHandleCreateCommand:(NSScriptCommand *)command
{
    NSString *className = [[(NSCreateCommand *)command createClassDescription] implementationClassName];
    if (![className isEqualToString:@"TMAScriptChartInfoProxy"]) return ZKOrig(id, command);
    __block id result = nil;
    IWSPerformGrouped(IWSDocumentRootForScriptObject(self), ^{
        result = IWSMakeChart((NSCreateCommand *)command, self);
    });
    return result;
}

+ (void)load
{
    IWSAddMethods("IWSChartContainer", "TMAScriptDrawableContainerInfoProxy");
}

@end
