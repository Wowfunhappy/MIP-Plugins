//
//  Charts.m
//  Charts: their type, data, title, legend, axes and series.
//
//  Adds to charts their type; their data, as the Chart Data editor shows it
//  (the names of the rows and columns, the values, and whether the rows or
//  the columns are the series); title, legend, chart style, font and
//  background; their axes and their series as objects with properties of
//  their own; and the fills of the chart, its plot area, its legend, its
//  series and their data symbols, with the same properties as the fills of
//  cells. Makes "make new chart" give a chart of the type and with the data
//  asked for, in one step for Undo.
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

#import "Tables.h"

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

// Changes several properties of one owner in one step for Undo, as the
// inspector does when one control stands for more than one property (the
// kind of a trendline and whether there is one). The values are keyed by
// property number; NSNull is none.
static void IWSChartSetValues(id owner, NSDictionary *values)
{
    id map = [NSClassFromString(@"TSSPropertyMap") propertyMap];
    for (NSNumber *property in values) [map setBoxedObject:values[property] forProperty:[property intValue]];
    id command = [NSClassFromString(@"TSCHCommandMutateProperties") commandToMutateStyleOwner:owner withPropertyMap:map];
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

// The lists of the cells that custom error bars take their lengths from:
// one formula for each series, or an empty one.
enum { IWSFormulasPositiveErrors = 4, IWSFormulasNegativeErrors = 5, IWSFormulasXPositiveErrors = 6, IWSFormulasXNegativeErrors = 7 };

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

// Numbers charts the body cells of a selection, with the header cells as
// names; a footer row is charted only when it is all that is selected. Cells
// that give no values make, from the Chart menu, a chart of sample data,
// which a script would take for a chart of the cells.
static id IWSChartFailNoValues(void)
{
    return IWSFail(errAEEventFailed, @"Those cells give the chart no values: header cells only name them, and a footer row is charted only when it is given by itself (its names then come from the header row).");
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

// The labels of an axis and the value labels of a series have a kind of
// format (TSCHLabelFormatType, the Data Format pop-up menu), which starts
// out in Numbers as "same as source data", and a format for each kind: a
// number format (TSCHNumberFormat) for numbers, currencies, percentages,
// scientific notation and fractions, and format objects (TSUFormatObject)
// for dates and times and for durations. A format only shows once the
// labels have its kind; setting a part of one gives them that kind, as
// choosing the kind in the inspector shows the controls of its format.
enum {
    IWSLabelFormatSameAsSource = 1, IWSLabelFormatNumber = 2, IWSLabelFormatCurrency = 3,
    IWSLabelFormatPercentage = 4, IWSLabelFormatScientific = 5, IWSLabelFormatDateTime = 7,
    IWSLabelFormatFraction = 8, IWSLabelFormatCustom = 9, IWSLabelFormatDuration = 10,
    IWSLabelFormatPredefinedCustom = 11
};

// The kinds of format a script can give labels, with the scripting codes of
// the stock format enumeration and the number format's own kind of format
// (TSUFormatType) for each; the custom formats of the document (kinds 9 and
// 11) are not among them, but are given by name.
static const int IWSLabelFormatKinds[] = { IWSLabelFormatSameAsSource, IWSLabelFormatNumber, IWSLabelFormatCurrency, IWSLabelFormatPercentage, IWSLabelFormatScientific, IWSLabelFormatDateTime, IWSLabelFormatFraction, IWSLabelFormatDuration };
static const FourCharCode IWSLabelFormatCodes[] = { 'faut', 'nmbr', 'fcur', 'fper', 'fsci', 'fdtm', 'ffra', 'fdur' };
static const int IWSLabelNumberFormatTypes[] = { 0, 256, 257, 258, 259, 0, 262, 0 };
enum { IWSLabelFormatCount = 8 };

// TSCHNumberFormat's number of decimal places for "as many as needed".
enum { IWSAutomaticDecimalPlaces = 253 };

// The properties that hold the formats of the labels of an axis and of the
// value labels of a series.
typedef struct {
    int number, kind, date, duration;
} IWSLabelFormatProperties;

static const IWSLabelFormatProperties IWSAxisLabelFormats = { TSCHChartAxisNumberFormat, TSCHChartAxisNumberFormatType, TSCHChartAxisDateFormat, TSCHChartAxisDurationFormat };
static const IWSLabelFormatProperties IWSValueLabelFormats = { TSCHChartSeriesNumberFormat, TSCHChartSeriesNumberFormatType, TSCHChartSeriesDateFormat, TSCHChartSeriesDurationFormat };

// The negative number styles and fraction accuracies, by the codes of the
// Table Additions' enumerations. Charts show negative numbers with a minus
// sign or in parentheses, not in red. A fraction accuracy is a denominator,
// or minus the number of digits it may have.
static const FourCharCode IWSChartNegativeStyleCodes[] = { 'NSmi', 'NSrd', 'NSpa', 'NSrp' };
static const FourCharCode IWSChartFractionCodes[] = { 'FAd1', 'FAd2', 'FAd3', 'FAh2', 'FAh4', 'FAh8', 'FA16', 'FA10', 'FA1C' };
static const int IWSChartFractionAccuracies[] = { -1, -2, -3, 2, 4, 8, 16, 10, 100 };
static const FourCharCode IWSChartDurationUnitCodes[] = { 'DUwk', 'DUdy', 'DUhr', 'DUmn', 'DUsc', 'DUms' };
static const FourCharCode IWSChartDurationStyleCodes[] = { 'DSno', 'DSsh', 'DSlg' };

static int IWSChartIndexOfCode(id value, const FourCharCode *codes, int count)
{
    if (![value isKindOfClass:[NSNumber class]]) return -1;
    for (int index = 0; index < count; index++) if (codes[index] == [value unsignedIntValue]) return index;
    return -1;
}

static int IWSChartLabelFormatKind(id owner, IWSLabelFormatProperties properties)
{
    return [owner intValueForProperty:properties.kind defaultValue:IWSLabelFormatSameAsSource];
}

static id IWSChartNumberFormat(id owner, int property)
{
    id format = IWSChartValue(owner, property);
    return [format isKindOfClass:NSClassFromString(@"TSCHNumberFormat")] ? format : nil;
}

// The number format of labels whose kind of format uses one; nil for the
// others.
static id IWSChartNumberFormatShown(id owner, IWSLabelFormatProperties properties, int kind)
{
    int current = IWSChartLabelFormatKind(owner, properties);
    if (kind ? current != kind : (current == IWSLabelFormatSameAsSource || current == IWSLabelFormatDateTime || current == IWSLabelFormatDuration)) return nil;
    return IWSChartNumberFormat(owner, properties.number);
}

// Changes the number format of labels and, in the same step, gives them a
// kind of format: the one asked for, or, for labels that show the source
// data's format, the number format's own kind.
static void IWSChangeChartNumberFormat(id owner, IWSLabelFormatProperties properties, int kind, void (^change)(id format))
{
    id format = [IWSChartNumberFormat(owner, properties.number) mutableCopy] ?: [[NSClassFromString(@"TSCHNumberFormat") defaultDecimalNumberFormat] mutableCopy];
    if (!format) { IWSFail(errAEEventFailed, @"These labels have no number format."); return; }
    for (int index = 0; index < IWSLabelFormatCount; index++) {
        if (kind && IWSLabelFormatKinds[index] == kind && IWSLabelNumberFormatTypes[index]) [format setFormatType:IWSLabelNumberFormatTypes[index]];
    }
    change(format);
    NSMutableDictionary *values = [NSMutableDictionary dictionaryWithObject:[format copy] forKey:@(properties.number)];
    if (!kind && IWSChartLabelFormatKind(owner, properties) <= IWSLabelFormatSameAsSource) {
        kind = [NSClassFromString(@"TSCHNumberFormat") supportsFormatType:[format formatType]] ? [NSClassFromString(@"TSCHNumberFormat") labelFormatTypeFromTSUFormatType:[format formatType]] : IWSLabelFormatNumber;
    }
    if (kind) values[@(properties.kind)] = @(kind);
    IWSChartSetValues(owner, values);
}

// The same for the format of dates and times or of durations.
static void IWSChangeChartFormatObject(id owner, IWSLabelFormatProperties properties, int kind, void (^change)(id format))
{
    int property = kind == IWSLabelFormatDateTime ? properties.date : properties.duration;
    id format = IWSChartValue(owner, property);
    if (![format isKindOfClass:NSClassFromString(@"TSUFormatObject")]) {
        Class formats = NSClassFromString(@"TSUFormatObject");
        format = kind == IWSLabelFormatDateTime ? [formats defaultDateFormat] : [formats defaultDurationFormat];
    }
    format = [format mutableCopy];
    if (!format) { IWSFail(errAEEventFailed, @"These labels have no format for that."); return; }
    change(format);
    IWSChartSetValues(owner, @{ @(property): [format copy], @(properties.kind): @(kind) });
}

// "number" is answered as the class of that name, which is what a script
// compiles the word to, as the stock format property of cells does.
static id IWSChartLabelFormat(id owner, IWSLabelFormatProperties properties)
{
    int kind = IWSChartLabelFormatKind(owner, properties);
    for (int index = 0; index < IWSLabelFormatCount; index++) {
        if (IWSLabelFormatKinds[index] != kind) continue;
        return kind == IWSLabelFormatNumber ? [NSAppleEventDescriptor descriptorWithTypeCode:'nmbr'] : @(IWSLabelFormatCodes[index]);
    }
    return nil;
}

static void IWSSetChartLabelFormat(id owner, IWSLabelFormatProperties properties, id value)
{
    FourCharCode code = [value isKindOfClass:[NSAppleEventDescriptor class]] ? [value typeCodeValue] : [value isKindOfClass:[NSNumber class]] ? [value unsignedIntValue] : 0;
    if (code == 'fdcm') code = 'nmbr';
    int index = IWSChartIndexOfCode(@(code), IWSLabelFormatCodes, IWSLabelFormatCount);
    if (index < 0) { IWSFail(errAEEventFailed, @"The labels of a chart can have the format automatic (that of the data), number, currency, percent, scientific, fraction, date and time, or duration."); return; }
    int kind = IWSLabelFormatKinds[index];
    if (IWSLabelNumberFormatTypes[index]) {
        IWSChangeChartNumberFormat(owner, properties, kind, ^(id format) { });
    } else if (kind == IWSLabelFormatDateTime || kind == IWSLabelFormatDuration) {
        IWSChangeChartFormatObject(owner, properties, kind, ^(id format) { });
    } else {
        IWSChartSetValue(owner, @(kind), properties.kind);
    }
}

static id IWSChartDecimalPlaces(id owner, int property)
{
    id format = IWSChartNumberFormat(owner, property);
    if (!format || [format decimalPlaces] >= IWSAutomaticDecimalPlaces) return nil;
    return @([format decimalPlaces]);
}

static void IWSSetChartDecimalPlaces(id owner, id value, IWSLabelFormatProperties properties)
{
    value = IWSChartNilForNull(value);
    if (value && !IWSChartIsNumber(value, 0, 30)) { IWSFail(errAEEventFailed, @"Decimal places must be a number between 0 and 30, or missing value for as many as needed."); return; }
    IWSChangeChartNumberFormat(owner, properties, 0, ^(id format) {
        [format setDecimalPlaces:value ? [value unsignedIntValue] : IWSAutomaticDecimalPlaces];
    });
}

static void IWSSetChartAffix(id owner, id value, BOOL prefix, IWSLabelFormatProperties properties)
{
    if (![value isKindOfClass:[NSString class]]) { IWSFail(errAECoercionFail, @"A prefix or suffix is text."); return; }
    IWSChangeChartNumberFormat(owner, properties, 0, ^(id format) {
        if (prefix) [format setPrefixString:value];
        else [format setSuffixString:value];
    });
}

// Numbers, currencies and percentages have a style for negative numbers.
static id IWSChartNegativeStyle(id owner, IWSLabelFormatProperties properties)
{
    int kind = IWSChartLabelFormatKind(owner, properties);
    if (kind != IWSLabelFormatNumber && kind != IWSLabelFormatCurrency && kind != IWSLabelFormatPercentage) return nil;
    int style = [IWSChartNumberFormat(owner, properties.number) negativeStyle];
    return style >= 0 && style < 4 ? @(IWSChartNegativeStyleCodes[style]) : nil;
}

static void IWSSetChartNegativeStyle(id owner, IWSLabelFormatProperties properties, id value)
{
    int style = IWSChartIndexOfCode(value, IWSChartNegativeStyleCodes, 4);
    if (style < 0) { IWSFail(errAECoercionFail, @"Not a style for negative numbers."); return; }
    if (style != 0 && style != 2) { IWSFail(errAEEventFailed, @"Charts show negative numbers with a minus sign or in parentheses."); return; }
    IWSChangeChartNumberFormat(owner, properties, 0, ^(id format) { [format setNegativeStyle:style]; });
}

static id IWSChartCurrencyCode(id owner, IWSLabelFormatProperties properties)
{
    return [IWSChartNumberFormatShown(owner, properties, IWSLabelFormatCurrency) currencyCode];
}

static void IWSSetChartCurrencyCode(id owner, IWSLabelFormatProperties properties, id code)
{
    Class formatter = NSClassFromString(@"TSUNumberFormatter");
    if (![code isKindOfClass:[NSString class]] || ![[formatter availableCurrencyCodes] containsObject:[code uppercaseString]]) {
        IWSFail(errAECoercionFail, @"The currency code must be the three letters of a currency, like “USD”.");
        return;
    }
    IWSChangeChartNumberFormat(owner, properties, IWSLabelFormatCurrency, ^(id format) { [format setCurrencyCode:[code uppercaseString]]; });
}

static BOOL IWSChartAccountingStyle(id owner, IWSLabelFormatProperties properties)
{
    return [IWSChartNumberFormatShown(owner, properties, IWSLabelFormatCurrency) useAccountingStyle];
}

static void IWSSetChartAccountingStyle(id owner, IWSLabelFormatProperties properties, BOOL flag)
{
    IWSChangeChartNumberFormat(owner, properties, IWSLabelFormatCurrency, ^(id format) { [format setUseAccountingStyle:flag]; });
}

static id IWSChartFractionAccuracy(id owner, IWSLabelFormatProperties properties)
{
    id format = IWSChartNumberFormatShown(owner, properties, IWSLabelFormatFraction);
    if (!format) return nil;
    for (int index = 0; index < 9; index++) if (IWSChartFractionAccuracies[index] == [format fractionAccuracy]) return @(IWSChartFractionCodes[index]);
    return nil;
}

static void IWSSetChartFractionAccuracy(id owner, IWSLabelFormatProperties properties, id value)
{
    int index = IWSChartIndexOfCode(value, IWSChartFractionCodes, 9);
    if (index < 0) { IWSFail(errAECoercionFail, @"Not a fraction accuracy."); return; }
    IWSChangeChartNumberFormat(owner, properties, IWSLabelFormatFraction, ^(id format) { [format setFractionAccuracy:IWSChartFractionAccuracies[index]]; });
}

static id IWSChartFormatObjectShown(id owner, IWSLabelFormatProperties properties, int kind)
{
    if (IWSChartLabelFormatKind(owner, properties) != kind) return nil;
    id format = IWSChartValue(owner, kind == IWSLabelFormatDateTime ? properties.date : properties.duration);
    return [format isKindOfClass:NSClassFromString(@"TSUFormatObject")] ? format : nil;
}

static id IWSChartDateOrTimeFormat(id owner, IWSLabelFormatProperties properties, BOOL time)
{
    id format = IWSChartFormatObjectShown(owner, properties, IWSLabelFormatDateTime);
    NSString *pattern = time ? [format timeFormat] : [format dateFormat];
    return [pattern length] ? pattern : nil;
}

static void IWSSetChartDateOrTimeFormat(id owner, IWSLabelFormatProperties properties, id value, BOOL time)
{
    value = IWSChartNilForNull(value);
    if (value && ![value isKindOfClass:[NSString class]]) {
        IWSFail(errAECoercionFail, @"A date or time format is a pattern like “M/d/yy” or “h:mm a”, or missing value for none.");
        return;
    }
    IWSChangeChartFormatObject(owner, properties, IWSLabelFormatDateTime, ^(id format) {
        if (time) [format setTimeFormat:value ?: @""];
        else [format setDateFormat:value ?: @""];
    });
}

// The units of a duration format are bits: weeks 1, days 2, … milliseconds 32.
static id IWSChartDurationUnit(id owner, IWSLabelFormatProperties properties, BOOL largest)
{
    id format = IWSChartFormatObjectShown(owner, properties, IWSLabelFormatDuration);
    if (!format) return nil;
    int unit = [(largest ? [format durationUnitLargest] : [format durationUnitSmallest]) intValue];
    for (int index = 0; index < 6; index++) if (unit == 1 << index) return @(IWSChartDurationUnitCodes[index]);
    return nil;
}

static void IWSSetChartDurationUnit(id owner, IWSLabelFormatProperties properties, id value, BOOL largest)
{
    int index = IWSChartIndexOfCode(value, IWSChartDurationUnitCodes, 6);
    if (index < 0) { IWSFail(errAECoercionFail, @"Not a duration unit."); return; }
    id current = IWSChartFormatObjectShown(owner, properties, IWSLabelFormatDuration) ?: [NSClassFromString(@"TSUFormatObject") defaultDurationFormat];
    int other = [(largest ? [current durationUnitSmallest] : [current durationUnitLargest]) intValue];
    if (largest ? (1 << index) > other : (1 << index) < other) { IWSFail(errAEEventFailed, @"The smallest duration unit can't be larger than the largest."); return; }
    IWSChangeChartFormatObject(owner, properties, IWSLabelFormatDuration, ^(id format) {
        if (largest) [format setDurationUnitLargest:@(1 << index)];
        else [format setDurationUnitSmallest:@(1 << index)];
        [format setDurationUnitsAutomatic:@NO];
    });
}

static id IWSChartDurationStyle(id owner, IWSLabelFormatProperties properties)
{
    id format = IWSChartFormatObjectShown(owner, properties, IWSLabelFormatDuration);
    int style = [[format durationStyle] intValue];
    return format && style >= 0 && style < 3 ? @(IWSChartDurationStyleCodes[style]) : nil;
}

static void IWSSetChartDurationStyle(id owner, IWSLabelFormatProperties properties, id value)
{
    int style = IWSChartIndexOfCode(value, IWSChartDurationStyleCodes, 3);
    if (style < 0) { IWSFail(errAECoercionFail, @"Not a style of duration."); return; }
    IWSChangeChartFormatObject(owner, properties, IWSLabelFormatDuration, ^(id format) { [format setDurationStyle:@(style)]; });
}

static BOOL IWSChartAutomaticDurationUnits(id owner, IWSLabelFormatProperties properties)
{
    return [[IWSChartFormatObjectShown(owner, properties, IWSLabelFormatDuration) durationUnitsAutomatic] boolValue];
}

static void IWSSetChartAutomaticDurationUnits(id owner, IWSLabelFormatProperties properties, BOOL flag)
{
    IWSChangeChartFormatObject(owner, properties, IWSLabelFormatDuration, ^(id format) { [format setDurationUnitsAutomatic:@(flag)]; });
}

// A custom format of the document (one made with the Custom Format sheet,
// for cells or for a chart): the labels' format then refers to it by its
// key in the document's list. A custom format for numbers is the number
// format of the labels, one for dates and times their date format.
// TSCHChartGridValueType: what the values of the chart's data are.
enum { IWSChartGridValueDate = 2 };

static id IWSChartCustomFormatName(id owner, IWSLabelFormatProperties properties)
{
    int kind = IWSChartLabelFormatKind(owner, properties);
    if (kind != IWSLabelFormatCustom && kind != IWSLabelFormatPredefinedCustom) return nil;
    for (NSNumber *property in @[ @(properties.number), @(properties.date) ]) {
        id format = IWSChartValue(owner, [property intValue]);
        if (![format respondsToSelector:@selector(isCustom)] || ![format isCustom]) continue;
        return [[[IWSDocumentRoot(owner) customFormatList] customFormatWrapperForKey:[format customFormatListKey]] formatName];
    }
    return nil;
}

static void IWSSetChartCustomFormatName(id owner, IWSLabelFormatProperties properties, id name)
{
    if (![name isKindOfClass:[NSString class]]) { IWSFail(errAECoercionFail, @"The name of a custom format is text."); return; }
    id list = [IWSDocumentRoot(owner) customFormatList];
    id wrapper = nil;
    unsigned key = 0;
    for (NSNumber *number in [list allNumberKeys]) {
        id candidate = [list customFormatWrapperForKey:[number unsignedIntValue]];
        if (![[candidate formatName] isEqualToString:name]) continue;
        wrapper = candidate;
        key = [number unsignedIntValue];
        break;
    }
    if (!wrapper) { IWSFail(errAEEventFailed, @"The document has no custom format named \"%@\".", name); return; }
    IWSCellFormat format;
    memset(&format, 0, sizeof(format));
    format.type = [wrapper formatType];
    format.custom.formatID = key;
    // As in the Data Format menu: custom formats for dates and times for
    // labels of dates, for numbers for the others.
    BOOL dates = [owner gridValueType] == IWSChartGridValueDate;
    if ((format.type == IWSFormatTypeCustomNumber && dates) || (format.type == IWSFormatTypeCustomDateTime && !dates)) {
        IWSFail(errAEEventFailed, dates ? @"These labels are dates; give them a custom format for dates and times." : @"These labels are numbers; give them a custom format for numbers.");
        return;
    }
    if (format.type == IWSFormatTypeCustomNumber) {
        id current = IWSChartNumberFormat(owner, properties.number);
        id numberFormat = [NSClassFromString(@"TSCHNumberFormat") numberFormatWithFormatStruct:format prefixString:[current prefixString] ?: @"" suffixString:[current suffixString] ?: @""];
        IWSChartSetValues(owner, @{ @(properties.kind): @(IWSLabelFormatCustom), @(properties.number): numberFormat });
    } else if (format.type == IWSFormatTypeCustomDateTime) {
        id dateFormat = [[NSClassFromString(@"TSUFormatObject") alloc] initWithTSUFormatFormatStruct:format];
        IWSChartSetValues(owner, @{ @(properties.kind): @(IWSLabelFormatCustom), @(properties.date): dateFormat });
    } else {
        IWSFail(errAEEventFailed, @"A custom format for text doesn't format the labels of a chart.");
    }
}

#pragma mark - Lines

// A line that a chart draws for a series (its trendline, its error bars)
// is a TSDStroke property of the series; one that isn't drawn has a null
// stroke.
static id IWSChartStroke(id owner, int property)
{
    id stroke = IWSChartValue(owner, property);
    return stroke && ![stroke isNullStroke] ? stroke : nil;
}

static id IWSChartStrokeColor(id owner, int property)
{
    id stroke = IWSChartStroke(owner, property);
    return stroke ? [IWSColorFromModel([(id <TSDStroke>)stroke color]) colorWithAlphaComponent:1.0] : nil;
}

static double IWSChartStrokeWidth(id owner, int property)
{
    return [(id <TSDStroke>)IWSChartStroke(owner, property) width];
}

// The kinds of line of the stroke kind enumeration that the inspector's
// stroke pop-up menu has.
static id IWSChartStrokeType(id owner, int property)
{
    id stroke = IWSChartStroke(owner, property);
    if (!stroke) return @((FourCharCode)'noST');
    id pattern = [(id <TSDStroke>)stroke pattern];
    Class patterns = NSClassFromString(@"TSDStrokePattern");
    if ([pattern isEqual:[patterns shortDashPattern]]) return @((FourCharCode)'dshs');
    if ([pattern isEqual:[patterns longDashPattern]]) return @((FourCharCode)'dshl');
    if ([pattern isRoundDash]) return @((FourCharCode)'IWrd');
    if ([pattern isDash]) return @((FourCharCode)'dshm');
    return @((FourCharCode)'sold');
}

// Changes a line, which starts as a solid black line one point wide if
// there is none.
static void IWSChangeChartStroke(id owner, int property, void (^change)(id stroke))
{
    id stroke = IWSChartValue(owner, property) ?: [NSClassFromString(@"TSDStroke") strokeWithColor:IWSModelColor([NSColor blackColor]) width:1];
    stroke = [stroke mutableCopy];
    if ([stroke isNullStroke]) [stroke setPattern:[NSClassFromString(@"TSDStrokePattern") solidPattern]];
    change(stroke);
    IWSChartSetValue(owner, stroke, property);
}

// A color, or missing value for no line, as the color reads when there is
// none.
static void IWSSetChartStrokeColor(id owner, int property, id color)
{
    if (!color || color == [NSNull null] || ([color isKindOfClass:[NSAppleEventDescriptor class]] && [color typeCodeValue] == 'msng')) {
        if (IWSChartStroke(owner, property)) IWSChangeChartStroke(owner, property, ^(id stroke) { [stroke setPattern:[NSClassFromString(@"TSDStrokePattern") emptyPattern]]; });
        return;
    }
    if (![color isKindOfClass:[NSColor class]]) { IWSFail(errAECoercionFail, @"The color of a line must be a color, or missing value for none."); return; }
    IWSChangeChartStroke(owner, property, ^(id stroke) { [stroke setColor:IWSModelColor([color colorWithAlphaComponent:1.0])]; });
}

static void IWSSetChartStrokeWidth(id owner, int property, id width)
{
    if (!IWSChartIsNumber(width, 0, 1000)) { IWSFail(errAEEventFailed, @"The width of a line must be a number of points between 0 and 1000."); return; }
    IWSChangeChartStroke(owner, property, ^(id stroke) {
        if ([width doubleValue] > 0) [stroke setWidth:[width doubleValue]];
        else [stroke setPattern:[NSClassFromString(@"TSDStrokePattern") emptyPattern]];
    });
}

static void IWSSetChartStrokeType(id owner, int property, id value)
{
    Class patterns = NSClassFromString(@"TSDStrokePattern");
    id pattern = nil;
    switch ([value isKindOfClass:[NSNumber class]] ? [value unsignedIntValue] : 0) {
        case 'noST': pattern = [patterns emptyPattern]; break;
        case 'sold': pattern = [patterns solidPattern]; break;
        case 'dshs': pattern = [patterns shortDashPattern]; break;
        case 'dshm': pattern = [patterns mediumDashPattern]; break;
        case 'dshl': pattern = [patterns longDashPattern]; break;
        case 'IWrd': pattern = [patterns roundDashPattern]; break;
    }
    if (!pattern) { IWSFail(errAEEventFailed, @"The lines of a chart are solid, dashed (short, medium or long dash), dotted (round dash), or no stroke."); return; }
    IWSChangeChartStroke(owner, property, ^(id stroke) { [stroke setPattern:pattern]; });
}

#pragma mark - Shadows

// The shadows a chart casts (of its series, its legend, the trendlines and
// error bars of a series, and of the text of its labels) are TSDShadow
// properties; one that isn't cast is null. To a script such a shadow is a
// "chart shadow" record, or missing value for none; the shadow of a series
// is given by the shadow properties of items instead.
static NSString *const IWSChartShadowAngleKey = @"shadowAngle";
static NSString *const IWSChartShadowBlurKey = @"shadowBlur";
static NSString *const IWSChartShadowColorKey = @"shadowColor";
static NSString *const IWSChartShadowOffsetKey = @"shadowOffset";
static NSString *const IWSChartShadowOpacityKey = @"shadowOpacity";

static id IWSChartShadowOfValue(id shadow)
{
    return [shadow isKindOfClass:NSClassFromString(@"TSDShadow")] && [shadow isEnabled] ? shadow : nil;
}

static id IWSChartShadow(id owner, int property)
{
    return IWSChartShadowOfValue([(id <TSSStyle>)owner valueForProperty:property]);
}

// The shadow that the Shadow checkbox of the Format inspector gives.
static id IWSDefaultChartShadow(void)
{
    CGColorRef black = [[NSClassFromString(@"TSUColor") blackColor] CGColor];
    return [NSClassFromString(@"TSDShadow") shadowWithAngle:315 offset:6 radius:10 opacity:0.75 color:black enabled:YES];
}

static id IWSChartShadowRecord(id shadow)
{
    if (!shadow) return [NSNull null];
    NSColor *color = [IWSColorFromModel([shadow TSUColor]) colorWithAlphaComponent:1.0];
    return @{
        IWSChartShadowAngleKey: @([shadow angle]), IWSChartShadowBlurKey: @([shadow radius]),
        IWSChartShadowColorKey: color ?: [NSColor blackColor], IWSChartShadowOffsetKey: @([shadow offset]),
        IWSChartShadowOpacityKey: @(round([(id <TSDShadow>)shadow opacity] * 100)),
    };
}

// A shadow changed by one value of a record, or by one of the shadow
// properties of a series; NO, with the error set, for a bad value.
static BOOL IWSChangeChartShadow(id shadow, NSString *key, id value)
{
    if ([key isEqualToString:IWSChartShadowColorKey]) {
        if (![value isKindOfClass:[NSColor class]]) { IWSFail(errAECoercionFail, @"Shadow color must be a color."); return NO; }
        // The shadow's color carries its opacity too.
        CGFloat opacity = [(id <TSDShadow>)shadow opacity];
        [shadow setTSUColor:IWSModelColor([value colorWithAlphaComponent:1.0])];
        [(id <TSDShadow>)shadow setOpacity:opacity];
        return YES;
    }
    double maximum = [key isEqualToString:IWSChartShadowAngleKey] ? 360 : [key isEqualToString:IWSChartShadowOpacityKey] ? 100 : 1000;
    if (!IWSChartIsNumber(value, 0, maximum)) {
        NSString *name = [key isEqualToString:IWSChartShadowAngleKey] ? @"Shadow angle" : [key isEqualToString:IWSChartShadowBlurKey] ? @"Shadow blur" : [key isEqualToString:IWSChartShadowOffsetKey] ? @"Shadow offset" : @"Shadow opacity";
        IWSFail(errAEEventFailed, @"%@ must be a number from 0 to %g.", name, maximum);
        return NO;
    }
    double number = [value doubleValue];
    if ([key isEqualToString:IWSChartShadowAngleKey]) [shadow setAngle:number];
    else if ([key isEqualToString:IWSChartShadowBlurKey]) [shadow setRadius:number];
    else if ([key isEqualToString:IWSChartShadowOffsetKey]) [shadow setOffset:number];
    else [(id <TSDShadow>)shadow setOpacity:number / 100];
    return YES;
}

// The shadow (or NSNull) for a chart shadow record or missing value,
// starting from the shadow there is; nil, with the error set, for a bad
// record. What the record leaves out stays as it is.
static id IWSChartShadowFromRecord(id value, id current)
{
    value = IWSChartNilForNull(value);
    if (!value) return [NSNull null];
    if (![value isKindOfClass:[NSDictionary class]]) return IWSFail(errAECoercionFail, @"A shadow is a record of shadow angle, shadow blur, shadow color, shadow offset and shadow opacity, or missing value for none.");
    id shadow = [current ?: IWSDefaultChartShadow() mutableCopy];
    [shadow setEnabled:YES];
    for (NSString *key in @[ IWSChartShadowAngleKey, IWSChartShadowBlurKey, IWSChartShadowColorKey, IWSChartShadowOffsetKey, IWSChartShadowOpacityKey ]) {
        if (value[key] && !IWSChangeChartShadow(shadow, key, value[key])) return nil;
    }
    return shadow;
}

static void IWSSetChartShadow(id owner, int property, id value)
{
    id shadow = IWSChartShadowFromRecord(value, IWSChartShadow(owner, property));
    if (shadow) IWSChartSetValue(owner, shadow, property);
}

#pragma mark - Text

// The text of a chart's title and legend, of the labels and title of an
// axis and of the value labels of a series has a paragraph style that the
// chart keeps in a list of its own; the owner of the text names it by its
// index. The text inspector changes it with a TSCHCommandStyleSwap, which
// puts a variation of the style in the list and points the owner at it, so
// that other text that had the same style keeps it.
//
// To a script the looks of such text are a "chart font" record.
static NSString *const IWSChartFontNameKey = @"fontName";
static NSString *const IWSChartFontSizeKey = @"fontSize";
static NSString *const IWSChartTextColorKey = @"textColor";
static NSString *const IWSChartBoldKey = @"bold";
static NSString *const IWSChartItalicKey = @"italic";
static NSString *const IWSChartUnderlineKey = @"underlineType";
static NSString *const IWSChartStrikethroughKey = @"strikethroughType";
static NSString *const IWSChartTextBackgroundKey = @"characterBackgroundColor";
static NSString *const IWSChartAlignmentKey = @"alignment";
static NSString *const IWSChartTextShadowKey = @"textShadow";

static const FourCharCode IWSChartUnderlineCodes[] = { 'noUT', 'sngl', 'dubl' };
static const FourCharCode IWSChartStrikethroughCodes[] = { 'noSU', 'sStk', 'dStk' };
// TSWPAlignment: left, right, center, justified, natural.
static const FourCharCode IWSChartAlignmentCodes[] = { 'alft', 'arit', 'actr', 'ajst', 'aaut' };

static id IWSChartParagraphStyle(id chart, id owner, int indexProperty)
{
    int index = [owner intValueForProperty:indexProperty defaultValue:-1];
    NSArray *styles = [chart paragraphStyles];
    return index >= 0 && index < (int)[styles count] ? styles[index] : nil;
}

static NSDictionary *IWSChartFont(id chart, id owner, int indexProperty)
{
    id style = IWSChartParagraphStyle(chart, owner, indexProperty);
    if (!style) return nil;
    NSMutableDictionary *font = [NSMutableDictionary dictionary];
    id name = [(id <TSSStyle>)style valueForProperty:TSWPFontName];
    if ([name isKindOfClass:[NSString class]]) font[IWSChartFontNameKey] = name;
    font[IWSChartFontSizeKey] = @(round([style floatValueForProperty:TSWPFontSize] * 100) / 100);
    NSColor *color = IWSColorFromModel([(id <TSSStyle>)style valueForProperty:TSWPFontColor]);
    if (color) font[IWSChartTextColorKey] = color;
    font[IWSChartBoldKey] = @([style intValueForProperty:TSWPBold] != 0);
    font[IWSChartItalicKey] = @([style intValueForProperty:TSWPItalic] != 0);
    int underline = [style intValueForProperty:TSWPUnderline], strikethrough = [style intValueForProperty:TSWPStrikethru];
    font[IWSChartUnderlineKey] = @(IWSChartUnderlineCodes[underline >= 0 && underline < 3 ? underline : 0]);
    font[IWSChartStrikethroughKey] = @(IWSChartStrikethroughCodes[strikethrough >= 0 && strikethrough < 3 ? strikethrough : 0]);
    id background = [(id <TSSStyle>)style valueForProperty:TSWPTextBackground];
    font[IWSChartTextBackgroundKey] = (background && background != [NSNull null] ? IWSColorFromModel(background) : nil) ?: [NSNull null];
    int alignment = [style intValueForProperty:TSWPAlignment];
    font[IWSChartAlignmentKey] = @(IWSChartAlignmentCodes[alignment >= 0 && alignment < 5 ? alignment : 4]);
    font[IWSChartTextShadowKey] = IWSChartShadowRecord(IWSChartShadowOfValue([(id <TSSStyle>)style valueForProperty:TSWPTextShadow]));
    return font;
}

// The paragraph style properties for a chart font record, given the style
// there is; nil, with the error set, for a bad record. What the record
// leaves out stays as it is.
static NSDictionary *IWSChartFontMutations(id value, id style)
{
    if (![value isKindOfClass:[NSDictionary class]]) {
        return IWSFail(errAECoercionFail, @"A chart font is a record of font name, font size, text color, bold, italic, underline type, strikethrough type, character background color, alignment and text shadow.");
    }
    NSMutableDictionary *mutations = [NSMutableDictionary dictionary];
    id name = value[IWSChartFontNameKey];
    if (name) {
        NSFont *font = [name isKindOfClass:[NSString class]] ? [NSFont fontWithName:name size:12] : nil;
        if (!font) return IWSFail(errAEEventFailed, @"There is no font of that name.");
        mutations[@(TSWPFontName)] = [font fontName];
    }
    id size = value[IWSChartFontSizeKey];
    if (size) {
        if (!IWSChartIsNumber(size, 1, 2000)) return IWSFail(errAEEventFailed, @"The font size must be a number of points, 1 or more.");
        mutations[@(TSWPFontSize)] = @([size floatValue]);
    }
    id color = value[IWSChartTextColorKey];
    if (color) {
        if (![color isKindOfClass:[NSColor class]]) return IWSFail(errAECoercionFail, @"A text color is a color.");
        mutations[@(TSWPFontColor)] = IWSModelColor(color);
    }
    NSDictionary *flags = @{ IWSChartBoldKey: @(TSWPBold), IWSChartItalicKey: @(TSWPItalic) };
    for (NSString *key in flags) {
        id flag = value[key];
        if (!flag) continue;
        if (![flag isKindOfClass:[NSNumber class]]) return IWSFail(errAECoercionFail, @"Bold and italic are true or false.");
        mutations[flags[key]] = @([flag boolValue] ? 1 : 0);
    }
    if (value[IWSChartUnderlineKey]) {
        int underline = IWSChartIndexOfCode(value[IWSChartUnderlineKey], IWSChartUnderlineCodes, 3);
        if (underline < 0) return IWSFail(errAECoercionFail, @"Not a kind of underline.");
        mutations[@(TSWPUnderline)] = @(underline);
    }
    if (value[IWSChartStrikethroughKey]) {
        int strikethrough = IWSChartIndexOfCode(value[IWSChartStrikethroughKey], IWSChartStrikethroughCodes, 3);
        if (strikethrough < 0) return IWSFail(errAECoercionFail, @"Not a kind of strikethrough.");
        mutations[@(TSWPStrikethru)] = @(strikethrough);
    }
    id background = value[IWSChartTextBackgroundKey];
    if (background) {
        background = IWSChartNilForNull(background);
        if (background && ![background isKindOfClass:[NSColor class]]) return IWSFail(errAECoercionFail, @"A character background color is a color, or missing value for none.");
        mutations[@(TSWPTextBackground)] = background ? IWSModelColor(background) : [NSNull null];
    }
    if (value[IWSChartAlignmentKey]) {
        int alignment = IWSChartIndexOfCode(value[IWSChartAlignmentKey], IWSChartAlignmentCodes, 5);
        if (alignment < 0) return IWSFail(errAECoercionFail, @"Not an alignment.");
        mutations[@(TSWPAlignment)] = @(alignment);
    }
    if (value[IWSChartTextShadowKey]) {
        id shadow = IWSChartShadowFromRecord(value[IWSChartTextShadowKey], IWSChartShadowOfValue([(id <TSSStyle>)style valueForProperty:TSWPTextShadow]));
        if (!shadow) return nil;
        // Text without a shadow has a disabled one; a paragraph style can't
        // keep a null.
        mutations[@(TSWPTextShadow)] = shadow == [NSNull null] ? [NSClassFromString(@"TSDShadow") defaultDisabledShadow] : shadow;
    }
    return mutations;
}

static void IWSSetChartFont(id chart, id owner, int indexProperty, id value)
{
    id style = IWSChartParagraphStyle(chart, owner, indexProperty);
    NSDictionary *mutations = IWSChartFontMutations(value, style);
    if (![mutations count]) return;
    if (!style) { IWSFail(errAEEventFailed, @"This text of the chart has no style to change."); return; }
    NSArray *tuples = [NSClassFromString(@"TSCHChartInfo") swapTuplesForParagraphStyleMutations:mutations forReferencingProperty:indexProperty forStyleOwner:owner];
    if (![tuples count]) return;
    IWSEnqueue(IWSDocumentRoot(chart), [[NSClassFromString(@"TSCHCommandStyleSwap") alloc] initWithTuples:tuples]);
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
- (BOOL)scriptAxisLineShowing { return IWSChartFlag([self iws_axis], TSCHChartAxisShowAxis); }
- (void)setScriptAxisLineShowing:(BOOL)flag { [self iws_setFlag:flag forProperty:TSCHChartAxisShowAxis]; }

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

// The number of decades a logarithmic value axis shows.
- (id)scriptDecades
{
    id axis = [self iws_axis];
    return [self iws_has:TSCHChartAxisNumberOfDecades] ? @([axis intValueForProperty:TSCHChartAxisNumberOfDecades defaultValue:2]) : nil;
}

- (void)setScriptDecades:(id)value
{
    if (!IWSChartIsNumber(value, 1, 10)) { IWSFail(errAEEventFailed, @"The decades of an axis are a number from 1 to 10."); return; }
    id axis = [self iws_axisToChange:YES];
    if (axis) IWSChartSetValue(axis, @([value intValue]), TSCHChartAxisNumberOfDecades);
}

#pragma mark Tick marks, labels and gridlines

// Whether the axis has a property: each property belongs to some kinds of
// axis only (the label interval to a category axis, the decades to a value
// axis), and the model has none for the others.
- (BOOL)iws_has:(int)property
{
    return [(id <TSSStyle>)[self iws_axis] valueForProperty:property] != nil;
}

- (id)iws_axisToChange:(BOOL)valuesOnly having:(int)property message:(NSString *)message
{
    id axis = [self iws_axisToChange:valuesOnly];
    if (axis && ![self iws_has:property]) return IWSFail(errAEEventFailed, @"%@", message);
    return axis;
}

// The Tick Marks menu: None leaves ShowMajorTickmarks off; the others turn
// it on and give the TSCHChartAxisTickmarkLocation: 1 inside, 2 centered,
// 3 outside.
static const FourCharCode IWSTickMarkCodes[] = { 'ITkn', 'IVin', 'ITkc', 'IVou' };

- (id)scriptTickMarks
{
    id axis = [self iws_axis];
    if (!IWSChartFlag(axis, TSCHChartAxisShowMajorTickmarks)) return @(IWSTickMarkCodes[0]);
    int location = [axis intValueForProperty:TSCHChartAxisTickmarkLocation defaultValue:2];
    return @(IWSTickMarkCodes[location >= 1 && location <= 3 ? location : 2]);
}

- (void)setScriptTickMarks:(id)value
{
    int index = IWSChartIndexOfCode(value, IWSTickMarkCodes, 4);
    if (index < 0) { IWSFail(errAECoercionFail, @"The tick marks of an axis are no tick marks, inside, centered or outside."); return; }
    id axis = [self iws_axisToChange:NO];
    if (!axis) return;
    if (index == 0) IWSChartSetValue(axis, @NO, TSCHChartAxisShowMajorTickmarks);
    else IWSChartSetValues(axis, @{ @(TSCHChartAxisShowMajorTickmarks): @YES, @(TSCHChartAxisTickmarkLocation): @(index) });
}

- (BOOL)scriptMinorTickMarksShowing { return IWSChartFlag([self iws_axis], TSCHChartAxisShowMinorTickmarks); }
- (void)setScriptMinorTickMarksShowing:(BOOL)flag { [self iws_setFlag:flag forProperty:TSCHChartAxisShowMinorTickmarks]; }

// The angle of the labels, in degrees: 0 is Horizontal, 45 Left Diagonal,
// 90 Left Vertical, 270 Right Vertical, 315 Right Diagonal.
- (double)scriptLabelAngle { return [[self iws_axis] floatValueForProperty:TSCHChartAxisLabelsOrientation defaultValue:0]; }

- (void)setScriptLabelAngle:(id)value
{
    if (!IWSChartIsNumber(value, 0, 360)) { IWSFail(errAEEventFailed, @"The angle of the labels is a number of degrees from 0 to 360."); return; }
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSChartSetValue(axis, @((float)fmod([value doubleValue], 360)), TSCHChartAxisLabelsOrientation);
}

// Which category labels show: the spacing is 0 for Auto-Fit, 1 for all of
// them and n for every nth one (Custom Category Intervals). It is a
// property of the axis across the chart, which is the vertical one in a bar
// chart.
- (int)iws_spacingProperty
{
    return [(id <TSCHChartAxisID>)[[self iws_axis] axisID] type] == IWSAxisTypeY ? TSCHChartAxisVerticalSpacing : TSCHChartAxisHorizontalSpacing;
}

- (id)scriptLabelInterval
{
    if (![self iws_has:[self iws_spacingProperty]]) return nil;
    int spacing = [[self iws_axis] intValueForProperty:[self iws_spacingProperty] defaultValue:0];
    return spacing > 0 ? @(spacing) : nil;
}

- (void)setScriptLabelInterval:(id)value
{
    value = IWSChartNilForNull(value);
    if (value && !IWSChartIsNumber(value, 1, 50)) { IWSFail(errAEEventFailed, @"The label interval is a number from 1 to 50, or missing value to fit the labels in."); return; }
    id axis = [self iws_axisToChange:NO having:[self iws_spacingProperty] message:@"Only a category axis has a label interval."];
    if (axis) IWSChartSetValue(axis, @(value ? [value intValue] : 0), [self iws_spacingProperty]);
}

- (id)iws_flag:(int)property { return [self iws_has:property] ? @(IWSChartFlag([self iws_axis], property)) : nil; }

- (void)iws_setFlag:(id)value forProperty:(int)property message:(NSString *)message
{
    if (![value isKindOfClass:[NSNumber class]]) { IWSFail(errAECoercionFail, @"Not true or false."); return; }
    id axis = [self iws_axisToChange:NO having:property message:message];
    if (axis) IWSChartSetValue(axis, @([value boolValue]), property);
}

- (id)scriptLastLabelShowing { return [self iws_flag:TSCHChartAxisShowLastLabel]; }
- (id)scriptPlottedToEdges { return [self iws_flag:TSCHChartAxisPlotToEdges]; }
- (id)scriptSeriesNamesShowing { return [self iws_flag:TSCHChartAxisShowSeriesLabels]; }
- (id)scriptMinimumLabelShowing { return [self iws_flag:TSCHChartAxisShowMinimumLabel]; }

- (void)setScriptLastLabelShowing:(id)value { [self iws_setFlag:value forProperty:TSCHChartAxisShowLastLabel message:@"Only a category axis shows its last label on purpose."]; }
- (void)setScriptPlottedToEdges:(id)value { [self iws_setFlag:value forProperty:TSCHChartAxisPlotToEdges message:@"Only the series along a category axis are plotted to its edges."]; }
- (void)setScriptMinimumLabelShowing:(id)value { [self iws_setFlag:value forProperty:TSCHChartAxisShowMinimumLabel message:@"Only a value axis has a minimum value to label."]; }

- (void)setScriptSeriesNamesShowing:(id)value
{
    if (![[IWSChartOfInfo([_chart info]) chartType] supportsCategoryAxisSeriesNames]) { IWSFail(errAEEventFailed, @"Only the category axis of a column or bar chart shows the names of the series."); return; }
    [self iws_setFlag:value forProperty:TSCHChartAxisShowSeriesLabels message:@"Only the category axis of a column or bar chart shows the names of the series."];
}

// Where a 3D chart puts the labels of a value axis (TSCHChartAxis3DLabelPosition):
// 1 automatic, 2 left (top for the horizontal axis of a 3D bar chart), 3
// right (bottom).
- (BOOL)iws_has3DLabels
{
    id chart = IWSChartOfInfo([_chart info]);
    return [[chart chartType] isKindOfClass:NSClassFromString(@"TSCH3DChartType")] && ![[self iws_axis] isCategory] && [self iws_has:TSCHChartAxis3DLabelPosition];
}

- (id)scriptLabelLocation
{
    if (![self iws_has3DLabels]) return nil;
    BOOL horizontal = [[IWSChartOfInfo([_chart info]) chartType] isHorizontal];
    switch ([[self iws_axis] intValueForProperty:TSCHChartAxis3DLabelPosition defaultValue:1]) {
        case 2: return @((FourCharCode)(horizontal ? 'avtp' : 'alft'));
        case 3: return @((FourCharCode)(horizontal ? 'avbt' : 'arit'));
    }
    return @((FourCharCode)'faut');
}

- (void)setScriptLabelLocation:(id)value
{
    BOOL horizontal = [[IWSChartOfInfo([_chart info]) chartType] isHorizontal];
    FourCharCode code = [value isKindOfClass:[NSNumber class]] ? [value unsignedIntValue] : 0;
    int position = code == 'faut' ? 1 : code == (horizontal ? 'avtp' : 'alft') ? 2 : code == (horizontal ? 'avbt' : 'arit') ? 3 : 0;
    if (![self iws_has3DLabels]) { IWSFail(errAEEventFailed, @"Only the value axis of a 3D chart has a label location."); return; }
    if (!position) { IWSFail(errAEEventFailed, horizontal ? @"The labels of this axis are at the top, at the bottom or automatic." : @"The labels of this axis are at the left, at the right or automatic."); return; }
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSChartSetValue(axis, @(position), TSCHChartAxis3DLabelPosition);
}

// The major gridlines of a 3D chart are another property.
- (int)iws_gridlineProperty
{
    return [[IWSChartOfInfo([_chart info]) chartType] isKindOfClass:NSClassFromString(@"TSCH3DChartType")] ? TSCHChartAxis3DGridlineStroke : TSCHChartAxisMajorGridlineStroke;
}

- (id)scriptGridlineColor { return IWSChartStrokeColor([self iws_axis], [self iws_gridlineProperty]); }
- (double)scriptGridlineWidth { return IWSChartStrokeWidth([self iws_axis], [self iws_gridlineProperty]); }
- (id)scriptGridlineStrokeType { return IWSChartStrokeType([self iws_axis], [self iws_gridlineProperty]); }
- (id)scriptMinorGridlineColor { return IWSChartStrokeColor([self iws_axis], TSCHChartAxisMinorGridlineStroke); }
- (double)scriptMinorGridlineWidth { return IWSChartStrokeWidth([self iws_axis], TSCHChartAxisMinorGridlineStroke); }
- (id)scriptMinorGridlineStrokeType { return IWSChartStrokeType([self iws_axis], TSCHChartAxisMinorGridlineStroke); }

- (id)iws_axisForLine:(int)property
{
    return [self iws_axisToChange:NO having:property message:@"This axis has no gridlines."];
}

- (void)setScriptGridlineColor:(id)color { id axis = [self iws_axisForLine:[self iws_gridlineProperty]]; if (axis) IWSSetChartStrokeColor(axis, [self iws_gridlineProperty], color); }
- (void)setScriptGridlineWidth:(id)width { id axis = [self iws_axisForLine:[self iws_gridlineProperty]]; if (axis) IWSSetChartStrokeWidth(axis, [self iws_gridlineProperty], width); }
- (void)setScriptGridlineStrokeType:(id)value { id axis = [self iws_axisForLine:[self iws_gridlineProperty]]; if (axis) IWSSetChartStrokeType(axis, [self iws_gridlineProperty], value); }
- (void)setScriptMinorGridlineColor:(id)color { id axis = [self iws_axisForLine:TSCHChartAxisMinorGridlineStroke]; if (axis) IWSSetChartStrokeColor(axis, TSCHChartAxisMinorGridlineStroke, color); }
- (void)setScriptMinorGridlineWidth:(id)width { id axis = [self iws_axisForLine:TSCHChartAxisMinorGridlineStroke]; if (axis) IWSSetChartStrokeWidth(axis, TSCHChartAxisMinorGridlineStroke, width); }
- (void)setScriptMinorGridlineStrokeType:(id)value { id axis = [self iws_axisForLine:TSCHChartAxisMinorGridlineStroke]; if (axis) IWSSetChartStrokeType(axis, TSCHChartAxisMinorGridlineStroke, value); }

#pragma mark Labels

- (id)scriptDecimalPlaces { return IWSChartDecimalPlaces([self iws_axis], TSCHChartAxisNumberFormat); }
- (NSString *)scriptPrefix { return [IWSChartNumberFormat([self iws_axis], TSCHChartAxisNumberFormat) prefixString] ?: @""; }
- (NSString *)scriptSuffix { return [IWSChartNumberFormat([self iws_axis], TSCHChartAxisNumberFormat) suffixString] ?: @""; }
- (BOOL)scriptThousandsSeparator { return [IWSChartNumberFormat([self iws_axis], TSCHChartAxisNumberFormat) showThousandsSeparator]; }

- (void)setScriptDecimalPlaces:(id)value
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSSetChartDecimalPlaces(axis, value, IWSAxisLabelFormats);
}

- (void)setScriptPrefix:(id)value
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSSetChartAffix(axis, value, YES, IWSAxisLabelFormats);
}

- (void)setScriptSuffix:(id)value
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSSetChartAffix(axis, value, NO, IWSAxisLabelFormats);
}

- (void)setScriptThousandsSeparator:(BOOL)flag
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSChangeChartNumberFormat(axis, IWSAxisLabelFormats, 0, ^(id format) { [format setShowThousandsSeparator:flag]; });
}

- (id)scriptFormat { return IWSChartLabelFormat([self iws_axis], IWSAxisLabelFormats); }
- (id)scriptNegativeStyle { return IWSChartNegativeStyle([self iws_axis], IWSAxisLabelFormats); }
- (id)scriptCurrencyCode { return IWSChartCurrencyCode([self iws_axis], IWSAxisLabelFormats); }
- (BOOL)scriptAccountingStyle { return IWSChartAccountingStyle([self iws_axis], IWSAxisLabelFormats); }
- (id)scriptFractionAccuracy { return IWSChartFractionAccuracy([self iws_axis], IWSAxisLabelFormats); }
- (id)scriptDateFormat { return IWSChartDateOrTimeFormat([self iws_axis], IWSAxisLabelFormats, NO); }
- (id)scriptTimeFormat { return IWSChartDateOrTimeFormat([self iws_axis], IWSAxisLabelFormats, YES); }
- (id)scriptLargestDurationUnit { return IWSChartDurationUnit([self iws_axis], IWSAxisLabelFormats, YES); }
- (id)scriptSmallestDurationUnit { return IWSChartDurationUnit([self iws_axis], IWSAxisLabelFormats, NO); }
- (id)scriptDurationStyle { return IWSChartDurationStyle([self iws_axis], IWSAxisLabelFormats); }
- (BOOL)scriptAutomaticDurationUnits { return IWSChartAutomaticDurationUnits([self iws_axis], IWSAxisLabelFormats); }

- (void)setScriptFormat:(id)value
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSSetChartLabelFormat(axis, IWSAxisLabelFormats, value);
}

- (void)setScriptNegativeStyle:(id)value
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSSetChartNegativeStyle(axis, IWSAxisLabelFormats, value);
}

- (void)setScriptCurrencyCode:(id)value
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSSetChartCurrencyCode(axis, IWSAxisLabelFormats, value);
}

- (void)setScriptAccountingStyle:(BOOL)flag
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSSetChartAccountingStyle(axis, IWSAxisLabelFormats, flag);
}

- (void)setScriptFractionAccuracy:(id)value
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSSetChartFractionAccuracy(axis, IWSAxisLabelFormats, value);
}

- (void)setScriptDateFormat:(id)value
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSSetChartDateOrTimeFormat(axis, IWSAxisLabelFormats, value, NO);
}

- (void)setScriptTimeFormat:(id)value
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSSetChartDateOrTimeFormat(axis, IWSAxisLabelFormats, value, YES);
}

- (void)setScriptLargestDurationUnit:(id)value
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSSetChartDurationUnit(axis, IWSAxisLabelFormats, value, YES);
}

- (void)setScriptSmallestDurationUnit:(id)value
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSSetChartDurationUnit(axis, IWSAxisLabelFormats, value, NO);
}

- (void)setScriptDurationStyle:(id)value
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSSetChartDurationStyle(axis, IWSAxisLabelFormats, value);
}

- (void)setScriptAutomaticDurationUnits:(BOOL)flag
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSSetChartAutomaticDurationUnits(axis, IWSAxisLabelFormats, flag);
}

- (id)scriptCustomFormatName { return IWSChartCustomFormatName([self iws_axis], IWSAxisLabelFormats); }

- (void)setScriptCustomFormatName:(id)value
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSSetChartCustomFormatName(axis, IWSAxisLabelFormats, value);
}

#pragma mark Text

- (id)scriptLabelsFont { return IWSChartFont(IWSChartOfInfo([_chart info]), [self iws_axis], TSCHChartAxisLabelParagraphStyleIndex); }
- (id)scriptTitleFont { return IWSChartFont(IWSChartOfInfo([_chart info]), [self iws_axis], TSCHChartAxisTitleParagraphStyleIndex); }

- (void)setScriptLabelsFont:(id)value
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSSetChartFont(IWSChartOfInfo([_chart info]), axis, TSCHChartAxisLabelParagraphStyleIndex, value);
}

- (void)setScriptTitleFont:(id)value
{
    id axis = [self iws_axisToChange:NO];
    if (axis) IWSSetChartFont(IWSChartOfInfo([_chart info]), axis, TSCHChartAxisTitleParagraphStyleIndex, value);
}

@end

#pragma mark - Fills

// The fills of a chart have the properties of the fills of cells (see
// IWSAddFillProperties): the chart's own background, the plot area, the
// legend, every series and the data symbols of a series. The plot area, the
// legend and the symbols aren't objects of their own for a script; their
// fills are, as a "chart fill": `plot area fill of chart 1`.
enum { IWSPlotAreaFill, IWSLegendFill, IWSSymbolFill };

@interface IWSChartFill : NSObject <IWSFillOwner>
@property (strong) id container;    // the TMAScriptChartInfoProxy, or the IWSChartSeries of the symbols
@property int part;
+ (id)fillOfPart:(int)part container:(id)container;
@end

static id IWSChartFillAtIndex(NSArray *fills, NSUInteger index)
{
    return [fills count] ? fills[index % [fills count]] : nil;
}

// The fill that the Fill menu of a pane of the Format inspector gives for a
// kind (TMAChartFillSupportingInspectorPaneController): the theme's first
// default fill of that kind, or for a series the one at its index. An
// advanced image has a tint of the color fill's color at 25% opacity. The
// Background pane, of the plot area, gives white, and white to black from
// top to bottom, in place of the theme's color and gradients.
static id IWSChartMenuFill(long long kind, id theme, NSUInteger index, BOOL plotArea)
{
    Class objects = NSClassFromString(@"TSDDefaultRenderingObjects");
    id white = IWSModelColor([NSColor whiteColor]);
    if (kind == IWSColorFill) {
        return plotArea ? [NSClassFromString(@"TSDColorFill") colorWithColor:white] : IWSChartFillAtIndex([objects defaultColorFillsForTheme:theme], index);
    }
    if (kind == IWSGradientFill || kind == IWSAdvancedGradientFill) {
        id gradient = plotArea ? [[NSClassFromString(@"TSDMutableAngleGradient") alloc] initWithStartColor:white endColor:IWSModelColor([NSColor blackColor]) type:0 angle:3 * M_PI_2] : [IWSChartFillAtIndex([objects defaultGradientFillsForTheme:theme], index) mutableCopy];
        [gradient setIsAdvancedGradient:kind == IWSAdvancedGradientFill];
        return [gradient copy];
    }
    if (kind == IWSImageFill || kind == IWSTintedImageFill) {
        id image = [IWSChartFillAtIndex([objects defaultImageFillsForTheme:theme], index) mutableCopy];
        id color = [IWSChartFillAtIndex([objects defaultColorFillsForTheme:theme], index) color];
        [image setTintColor:kind == IWSTintedImageFill && color ? IWSModelColor([IWSColorFromModel(color) colorWithAlphaComponent:0.25]) : nil];
        return [image copy];
    }
    return nil;
}

#pragma mark - Chart Colors

// The sets of fills of the Chart Colors menu of the Chart inspector, by the
// tabs of its popover: colors, images and textures. A set has a fill for
// each index of series, from the first; a texture becomes an image in a 2D
// chart. The Fill pane of a series offers the same sets, one fill at a time.
enum { IWSColorSets, IWSImageSets, IWSTextureSets };

static NSArray *IWSFillSets(int kind)
{
    id registry = [NSClassFromString(@"TSCHFillSetRegistry") sharedInstance];
    if (kind == IWSColorSets) return [registry colorFillSets];
    return kind == IWSImageSets ? [registry imageFillSets] : [registry textureFillSets];
}

// The set of a kind with a name (in any case), or at an index from 1 in the
// order of its tab.
static id IWSFillSetNamed(int kind, id value)
{
    NSArray *sets = IWSFillSets(kind);
    if ([value isKindOfClass:[NSNumber class]]) {
        NSInteger index = [value integerValue];
        return index >= 1 && index <= (NSInteger)[sets count] && index == [value doubleValue] ? sets[index - 1] : nil;
    }
    if (![value isKindOfClass:[NSString class]]) return nil;
    for (id set in sets) {
        if ([[set identifier] caseInsensitiveCompare:value] == NSOrderedSame) return set;
    }
    return nil;
}

static void IWSFailFillSetName(int kind)
{
    NSString *tabs[] = { @"colors", @"images", @"textures" };
    NSString *names = [[IWSFillSets(kind) valueForKey:@"identifier"] componentsJoinedByString:@", "];
    IWSFail(errAEEventFailed, @"The %@ of Chart Colors, by name or by index from 1, are: %@.", tabs[kind], names);
}

// Does every series of a chart have the fill a set gives it, as applying
// the set leaves it (a texture made an image for a 2D series)?
static BOOL IWSChartHasFillSet(id chart, id set, id context)
{
    id model = [chart model];
    NSUInteger count = [model numberOfSeries];
    for (NSUInteger index = 0; index < count; index++) {
        id series = [model seriesAtIndex:index];
        id type = [series seriesType];
        id fill = [[set fillForSeriesIndex:index seriesType:type context:context] convertForChartSeriesType:type context:context];
        id current = IWSChartValue(series, TSCHChartSeriesFill);
        if (current != fill && ![current isEqual:fill]) return NO;
    }
    return count > 0;
}

// The set of a kind whose fills the series of a chart have, if any. The
// chart doesn't keep the set it was given, so it is found from the fills.
// A texture names its set: as a 3D fill, or as the image of a 2D series,
// which is named after the set; only that set needs comparing.
static id IWSChartFillSet(id chart, int kind)
{
    id model = [chart model];
    if ([model numberOfSeries] == 0) return nil;
    id fill = IWSChartValue([model seriesAtIndex:0], TSCHChartSeriesFill);
    id context = [IWSDocumentRoot(chart) context];
    if (kind == IWSTextureSets) {
        NSString *name = nil;
        if ([fill isKindOfClass:NSClassFromString(@"TSCH3DFill")]) name = [[fill identifier] textureSetID];
        else if ([fill isKindOfClass:NSClassFromString(@"TSDImageFill")]) name = [[[fill imageData] filename] stringByDeletingPathExtension];
        id set = name ? IWSFillSetNamed(kind, name) : nil;
        return set && IWSChartHasFillSet(chart, set, context) ? set : nil;
    }
    if (![fill isKindOfClass:NSClassFromString(kind == IWSColorSets ? @"TSDColorFill" : @"TSDImageFill")]) return nil;
    for (id set in IWSFillSets(kind)) {
        if (IWSChartHasFillSet(chart, set, context)) return set;
    }
    return nil;
}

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

// The scripting codes of the kinds of trendline (TSCHTrendLineType), of the
// error bar settings (TSCHErrorBarSetting) and of the kinds of error bar
// (TSCHErrorBarType, from 1), in the model's order.
static const FourCharCode IWSTrendlineCodes[] = { 'ITno', 'ITli', 'ITlg', 'ITpo', 'ITpw', 'ITex', 'ITma' };
static const FourCharCode IWSErrorBarSettingCodes[] = { 'IEno', 'IEpn', 'IEpo', 'IEng' };
static const FourCharCode IWSErrorBarKindCodes[] = { 'IEfx', 'IEpc', 'IEsd', 'IEse', 'IEcv' };

// The properties of a series' error bars along its values, and of those
// along its x values.
typedef struct {
    int show, setting, type, fixedValue, percentage, deviations;
} IWSErrorBarProperties;

static const IWSErrorBarProperties IWSValueErrorBars = {
    TSCHChartSeriesShowErrorBar, TSCHChartSeriesErrorBarSetting, TSCHChartSeriesErrorBarType,
    TSCHChartSeriesErrorBarFixedValue, TSCHChartSeriesErrorBarPercentValue, TSCHChartSeriesErrorBarStdDevValue
};
static const IWSErrorBarProperties IWSXErrorBars = {
    TSCHChartSeriesShowErrorBarScatterX, TSCHChartSeriesErrorBarSettingScatterX, TSCHChartSeriesErrorBarTypeScatterX,
    TSCHChartSeriesErrorBarFixedValueScatterX, TSCHChartSeriesErrorBarPercentValueScatterX, TSCHChartSeriesErrorBarStdDevValueScatterX
};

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

// The rest of the Fill menu of the series (IWSFillScripting). It offers
// gradients for 2D columns, bars, areas, wedges and bubbles only, and for a
// 3D series a texture (TSCH3DFill) in their place, which is a kind of its
// own (see scriptTexture).
- (id)iwsFill
{
    return IWSChartValue([self iws_series], TSCHChartSeriesFill);
}

- (BOOL)iwsCanChangeFill
{
    return [self iws_seriesToChange] != nil;
}

- (BOOL)iwsCanTakeFill:(id)fill
{
    if (![fill isKindOfClass:NSClassFromString(@"TSDGradient")] || [[[self iws_series] seriesType] supportsSeriesGradientFill]) return YES;
    IWSFail(errAEEventFailed, @"A series of this type of chart can't have a gradient fill.");
    return NO;
}

- (id)iwsDefaultFillOfKind:(long long)kind
{
    return IWSChartMenuFill(kind, [[self iwsDocumentRoot] theme], _index, NO);
}

- (void)iwsSetFill:(id)fill
{
    IWSChartSetValue([self iws_series], fill, TSCHChartSeriesFill);
}

- (id)scriptBackgroundFillType
{
    id fill = [self iwsFill];
    return [fill isKindOfClass:NSClassFromString(@"TSCH3DFill")] ? nil : IWSFillProperty(fill, IWSFillKindKey);
}

// A texture, as the Textures tab of the Fill pane's popover gives one to a
// 2D or 3D series: a texture of a set of Chart Colors, by the name of the
// set and its index in it.
- (id)iws_textureIdentifier
{
    id fill = [self iwsFill];
    return [fill isKindOfClass:NSClassFromString(@"TSCH3DFill")] ? [fill identifier] : nil;
}

- (id)scriptTexture { return [[self iws_textureIdentifier] textureSetID]; }

- (id)scriptTextureIndex
{
    id identifier = [self iws_textureIdentifier];
    return identifier ? @([identifier seriesIndex] + 1) : nil;
}

// The textures the chart's style gives its series, or for a chart without
// one those of the theme's first chart style, which the Texture Fill menu
// item takes its texture from.
- (id)iws_styleTextureSet
{
    id preset = [[self iws_chartInfo] preset];
    if (!preset) preset = [[[[self iwsDocumentRoot] theme] presetsOfKind:@"TSSChartStylePresetKind"] firstObject];
    id fill = IWSChartValue([[preset seriesStyles] firstObject], TSCHChartSeries3DColumnFill);
    return [fill isKindOfClass:NSClassFromString(@"TSCH3DFill")] ? IWSFillSetNamed(IWSTextureSets, [[fill identifier] textureSetID]) : nil;
}

- (void)iws_setTextureOfSet:(id)set index:(NSUInteger)index
{
    id series = [self iws_seriesToChange];
    if (!series) return;
    id type = [series seriesType];
    NSUInteger count = [set countOfDefinedSeriesForSeriesType:type];
    if (index >= count) { IWSFail(errAEEventFailed, @"The textures of %@ go from 1 to %lu.", [set identifier], (unsigned long)count); return; }
    id fill = [set fillForSeriesIndex:index seriesType:type context:[[self iwsDocumentRoot] context]];
    if (![fill isKindOfClass:NSClassFromString(@"TSCH3DFill")]) { IWSFail(errAEEventFailed, @"This series can't have a texture."); return; }
    [self iwsSetFill:fill];
}

// A new set keeps the index of the texture, or for a series without one
// takes its own, as the Texture Fill menu item does.
- (void)setScriptTexture:(id)value
{
    id set = IWSFillSetNamed(IWSTextureSets, value);
    if (!set) { IWSFailFillSetName(IWSTextureSets); return; }
    id identifier = [self iws_textureIdentifier];
    NSUInteger index = identifier ? [identifier seriesIndex] : _index;
    NSUInteger count = [set countOfDefinedSeriesForSeriesType:[[self iws_series] seriesType]];
    [self iws_setTextureOfSet:set index:count ? index % count : index];
}

// A new index keeps the set, or for a series without a texture takes the
// textures of the chart's style.
- (void)setScriptTextureIndex:(id)value
{
    if (!IWSChartIsNumber(value, 1, 1000) || [value doubleValue] != floor([value doubleValue])) { IWSFail(errAEEventFailed, @"The index of a texture is a whole number, from 1."); return; }
    id identifier = [self iws_textureIdentifier];
    id set = identifier ? IWSFillSetNamed(IWSTextureSets, [identifier textureSetID]) : [self iws_styleTextureSet];
    if (!set) { IWSFail(errAEEventFailed, @"The chart's style has no textures; set the texture of the series by name."); return; }
    [self iws_setTextureOfSet:set index:[value unsignedIntegerValue] - 1];
}

// The opacity of the series, in percent. The Format inspector has no
// control for it; Paste Style gives a series the opacity of a shape.
- (NSInteger)scriptOpacity
{
    return lround([[self iws_series] floatValueForProperty:TSCHChartSeriesOpacity defaultValue:1] * 100);
}

- (void)setScriptOpacity:(id)value
{
    if (!IWSChartIsNumber(value, 0, 100)) { IWSFail(errAEEventFailed, @"An opacity is a percentage from 0 to 100."); return; }
    id series = [self iws_seriesToChange];
    if (series) IWSChartSetValue(series, @([value floatValue] / 100), TSCHChartSeriesOpacity);
}

- (id)scriptStrokeColor { return IWSChartStrokeColor([self iws_series], TSCHChartSeriesStroke); }
- (double)scriptStrokeWidth { return IWSChartStrokeWidth([self iws_series], TSCHChartSeriesStroke); }
- (id)scriptStrokeType { return IWSChartStrokeType([self iws_series], TSCHChartSeriesStroke); }

- (void)setScriptStrokeColor:(id)color
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartStrokeColor(series, TSCHChartSeriesStroke, color);
}

- (void)setScriptStrokeWidth:(id)width
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartStrokeWidth(series, TSCHChartSeriesStroke, width);
}

- (void)setScriptStrokeType:(id)value
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartStrokeType(series, TSCHChartSeriesStroke, value);
}

- (BOOL)scriptValueLabelsShowing { return IWSChartFlag([self iws_series], TSCHChartSeriesShowValueLabels); }

- (void)setScriptValueLabelsShowing:(BOOL)flag
{
    id series = [self iws_seriesToChange];
    if (series) IWSChartSetValue(series, @(flag), TSCHChartSeriesShowValueLabels);
}

- (id)scriptValueLabelsFont { return IWSChartFont([self iws_chartInfo], [self iws_series], TSCHChartSeriesLabelParagraphStyleIndex); }

- (void)setScriptValueLabelsFont:(id)value
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartFont([self iws_chartInfo], series, TSCHChartSeriesLabelParagraphStyleIndex, value);
}

#pragma mark Value labels' format

- (id)scriptDecimalPlaces { return IWSChartDecimalPlaces([self iws_series], TSCHChartSeriesNumberFormat); }
- (NSString *)scriptPrefix { return [IWSChartNumberFormat([self iws_series], TSCHChartSeriesNumberFormat) prefixString] ?: @""; }
- (NSString *)scriptSuffix { return [IWSChartNumberFormat([self iws_series], TSCHChartSeriesNumberFormat) suffixString] ?: @""; }
- (BOOL)scriptThousandsSeparator { return [IWSChartNumberFormat([self iws_series], TSCHChartSeriesNumberFormat) showThousandsSeparator]; }
- (id)scriptFormat { return IWSChartLabelFormat([self iws_series], IWSValueLabelFormats); }
- (id)scriptNegativeStyle { return IWSChartNegativeStyle([self iws_series], IWSValueLabelFormats); }
- (id)scriptCurrencyCode { return IWSChartCurrencyCode([self iws_series], IWSValueLabelFormats); }
- (BOOL)scriptAccountingStyle { return IWSChartAccountingStyle([self iws_series], IWSValueLabelFormats); }
- (id)scriptFractionAccuracy { return IWSChartFractionAccuracy([self iws_series], IWSValueLabelFormats); }
- (id)scriptDateFormat { return IWSChartDateOrTimeFormat([self iws_series], IWSValueLabelFormats, NO); }
- (id)scriptTimeFormat { return IWSChartDateOrTimeFormat([self iws_series], IWSValueLabelFormats, YES); }
- (id)scriptLargestDurationUnit { return IWSChartDurationUnit([self iws_series], IWSValueLabelFormats, YES); }
- (id)scriptSmallestDurationUnit { return IWSChartDurationUnit([self iws_series], IWSValueLabelFormats, NO); }
- (id)scriptDurationStyle { return IWSChartDurationStyle([self iws_series], IWSValueLabelFormats); }
- (BOOL)scriptAutomaticDurationUnits { return IWSChartAutomaticDurationUnits([self iws_series], IWSValueLabelFormats); }

- (void)setScriptDecimalPlaces:(id)value
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartDecimalPlaces(series, value, IWSValueLabelFormats);
}

- (void)setScriptPrefix:(id)value
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartAffix(series, value, YES, IWSValueLabelFormats);
}

- (void)setScriptSuffix:(id)value
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartAffix(series, value, NO, IWSValueLabelFormats);
}

- (void)setScriptThousandsSeparator:(BOOL)flag
{
    id series = [self iws_seriesToChange];
    if (series) IWSChangeChartNumberFormat(series, IWSValueLabelFormats, 0, ^(id format) { [format setShowThousandsSeparator:flag]; });
}

- (void)setScriptFormat:(id)value
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartLabelFormat(series, IWSValueLabelFormats, value);
}

- (void)setScriptNegativeStyle:(id)value
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartNegativeStyle(series, IWSValueLabelFormats, value);
}

- (void)setScriptCurrencyCode:(id)value
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartCurrencyCode(series, IWSValueLabelFormats, value);
}

- (void)setScriptAccountingStyle:(BOOL)flag
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartAccountingStyle(series, IWSValueLabelFormats, flag);
}

- (void)setScriptFractionAccuracy:(id)value
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartFractionAccuracy(series, IWSValueLabelFormats, value);
}

- (void)setScriptDateFormat:(id)value
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartDateOrTimeFormat(series, IWSValueLabelFormats, value, NO);
}

- (void)setScriptTimeFormat:(id)value
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartDateOrTimeFormat(series, IWSValueLabelFormats, value, YES);
}

- (void)setScriptLargestDurationUnit:(id)value
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartDurationUnit(series, IWSValueLabelFormats, value, YES);
}

- (void)setScriptSmallestDurationUnit:(id)value
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartDurationUnit(series, IWSValueLabelFormats, value, NO);
}

- (void)setScriptDurationStyle:(id)value
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartDurationStyle(series, IWSValueLabelFormats, value);
}

- (void)setScriptAutomaticDurationUnits:(BOOL)flag
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartAutomaticDurationUnits(series, IWSValueLabelFormats, flag);
}

- (id)scriptCustomFormatName { return IWSChartCustomFormatName([self iws_series], IWSValueLabelFormats); }

- (void)setScriptCustomFormatName:(id)value
{
    id series = [self iws_seriesToChange];
    if (series) IWSSetChartCustomFormatName(series, IWSValueLabelFormats, value);
}

#pragma mark Trendline

// A trendline is drawn when the series' flag for it is on and it has a
// kind (TSCHTrendLineType: 0 none, 1 linear, 2 logarithmic, 3 polynomial,
// 4 power, 5 exponential, 6 moving average); the Trendlines pop-up menu
// sets both.
- (BOOL)iws_hasTrendline
{
    return [[[self iws_chartInfo] chartType] supportsTrendLines];
}

- (id)iws_seriesForTrendline
{
    id series = [self iws_seriesToChange];
    if (series && ![self iws_hasTrendline]) return IWSFail(errAEEventFailed, @"This type of chart has no trendlines.");
    return series;
}

- (id)scriptTrendline
{
    if (![self iws_hasTrendline]) return nil;
    id series = [self iws_series];
    int type = IWSChartFlag(series, TSCHChartSeriesShowTrendLine) ? [series intValueForProperty:TSCHChartSeriesTrendLineType defaultValue:0] : 0;
    return @(IWSTrendlineCodes[type >= 0 && type < 7 ? type : 0]);
}

- (void)setScriptTrendline:(id)value
{
    int type = IWSChartIndexOfCode(value, IWSTrendlineCodes, 7);
    if (type < 0) { IWSFail(errAECoercionFail, @"Not a kind of trendline."); return; }
    id series = [self iws_seriesForTrendline];
    if (!series) return;
    if (type == 0) IWSChartSetValue(series, @NO, TSCHChartSeriesShowTrendLine);
    else IWSChartSetValues(series, @{ @(TSCHChartSeriesShowTrendLine): @YES, @(TSCHChartSeriesTrendLineType): @(type) });
}

- (NSInteger)scriptTrendlineOrder { return [[self iws_series] intValueForProperty:TSCHChartSeriesTrendLineOrder defaultValue:2]; }
- (NSInteger)scriptTrendlinePeriod { return [[self iws_series] intValueForProperty:TSCHChartSeriesTrendLinePeriod defaultValue:2]; }

// The order of a polynomial trendline is 2 to 6; the period of a moving
// average is 2 or more, and no more than the number of values.
- (void)setScriptTrendlineOrder:(id)value
{
    if (!IWSChartIsNumber(value, 2, 6) || [value doubleValue] != [value intValue]) { IWSFail(errAEEventFailed, @"The order of a trendline is a whole number from 2 to 6."); return; }
    id series = [self iws_seriesForTrendline];
    if (series) IWSChartSetValue(series, @([value intValue]), TSCHChartSeriesTrendLineOrder);
}

- (void)setScriptTrendlinePeriod:(id)value
{
    id series = [self iws_seriesForTrendline];
    if (!series) return;
    NSUInteger most = MAX([series numberOfValues], (NSUInteger)2);
    if (!IWSChartIsNumber(value, 2, most) || [value doubleValue] != [value intValue]) { IWSFail(errAEEventFailed, @"The period of a moving average is a whole number from 2 to the number of values (%lu).", (unsigned long)most); return; }
    IWSChartSetValue(series, @([value intValue]), TSCHChartSeriesTrendLinePeriod);
}

- (BOOL)scriptTrendlineEquationShowing { return IWSChartFlag([self iws_series], TSCHChartSeriesTrendLineShowEquation); }
- (BOOL)scriptTrendlineRSquaredShowing { return IWSChartFlag([self iws_series], TSCHChartSeriesTrendLineShowR2Value); }
- (BOOL)scriptTrendlineNameShowing { return IWSChartFlag([self iws_series], TSCHChartSeriesTrendLineShowLabel); }

- (void)iws_setTrendlineFlag:(BOOL)flag forProperty:(int)property
{
    id series = [self iws_seriesForTrendline];
    if (series) IWSChartSetValue(series, @(flag), property);
}

- (void)setScriptTrendlineEquationShowing:(BOOL)flag { [self iws_setTrendlineFlag:flag forProperty:TSCHChartSeriesTrendLineShowEquation]; }
- (void)setScriptTrendlineRSquaredShowing:(BOOL)flag { [self iws_setTrendlineFlag:flag forProperty:TSCHChartSeriesTrendLineShowR2Value]; }
- (void)setScriptTrendlineNameShowing:(BOOL)flag { [self iws_setTrendlineFlag:flag forProperty:TSCHChartSeriesTrendLineShowLabel]; }

// The name of the trendline in the legend; without one of its own the
// legend names it after the series.
- (id)scriptTrendlineName
{
    id name = IWSChartValue([self iws_series], TSCHChartSeriesTrendLineLabelString);
    return [name isKindOfClass:[NSString class]] && [name length] ? name : nil;
}

- (void)setScriptTrendlineName:(id)value
{
    value = IWSChartNilForNull(value);
    if (value && ![value isKindOfClass:[NSString class]]) { IWSFail(errAECoercionFail, @"The name of a trendline is text, or missing value for the series' name."); return; }
    id series = [self iws_seriesForTrendline];
    // No name of its own is an empty one: the document can't keep a null
    // for text.
    if (series) IWSChartSetValue(series, [value length] ? value : @"", TSCHChartSeriesTrendLineLabelString);
}

// The text of the equation and of the R² value.
- (id)scriptTrendlineEquationFont { return IWSChartFont([self iws_chartInfo], [self iws_series], TSCHChartSeriesTrendlineEquationParagraphStyleIndex); }
- (id)scriptTrendlineRSquaredFont { return IWSChartFont([self iws_chartInfo], [self iws_series], TSCHChartSeriesTrendlineRSquaredParagraphStyleIndex); }

- (void)setScriptTrendlineEquationFont:(id)value
{
    id series = [self iws_seriesForTrendline];
    if (series) IWSSetChartFont([self iws_chartInfo], series, TSCHChartSeriesTrendlineEquationParagraphStyleIndex, value);
}

- (void)setScriptTrendlineRSquaredFont:(id)value
{
    id series = [self iws_seriesForTrendline];
    if (series) IWSSetChartFont([self iws_chartInfo], series, TSCHChartSeriesTrendlineRSquaredParagraphStyleIndex, value);
}

- (id)scriptTrendlineColor { return IWSChartStrokeColor([self iws_series], TSCHChartSeriesTrendLineStroke); }
- (double)scriptTrendlineWidth { return IWSChartStrokeWidth([self iws_series], TSCHChartSeriesTrendLineStroke); }
- (id)scriptTrendlineStrokeType { return IWSChartStrokeType([self iws_series], TSCHChartSeriesTrendLineStroke); }

- (void)setScriptTrendlineColor:(id)color
{
    id series = [self iws_seriesForTrendline];
    if (series) IWSSetChartStrokeColor(series, TSCHChartSeriesTrendLineStroke, color);
}

- (void)setScriptTrendlineWidth:(id)width
{
    id series = [self iws_seriesForTrendline];
    if (series) IWSSetChartStrokeWidth(series, TSCHChartSeriesTrendLineStroke, width);
}

- (void)setScriptTrendlineStrokeType:(id)value
{
    id series = [self iws_seriesForTrendline];
    if (series) IWSSetChartStrokeType(series, TSCHChartSeriesTrendLineStroke, value);
}

#pragma mark Error bars

// Error bars along the value axis, and for a scatter or bubble chart along
// the x axis as well, each with properties of their own.
- (BOOL)iws_hasErrorBars:(BOOL)x
{
    id chartType = [[self iws_chartInfo] chartType];
    return x ? [chartType supportsErrorBarsScatterX] : [chartType supportsErrorBars];
}

- (id)iws_seriesForErrorBars:(BOOL)x
{
    id series = [self iws_seriesToChange];
    if (series && ![self iws_hasErrorBars:x]) return IWSFail(errAEEventFailed, x ? @"Only the series of a scatter chart or a bubble chart have error bars for their x values." : @"This type of chart has no error bars.");
    return series;
}

// Which bars are drawn (TSCHErrorBarSetting: 0 none, 1 positive and
// negative, 2 positive, 3 negative), when the flag for them is on.
- (id)iws_errorBars:(BOOL)x
{
    if (![self iws_hasErrorBars:x]) return nil;
    const IWSErrorBarProperties *properties = x ? &IWSXErrorBars : &IWSValueErrorBars;
    id series = [self iws_series];
    int setting = IWSChartFlag(series, properties->show) ? [series intValueForProperty:properties->setting defaultValue:0] : 0;
    return @(IWSErrorBarSettingCodes[setting >= 0 && setting < 4 ? setting : 0]);
}

- (void)iws_setErrorBars:(id)value x:(BOOL)x
{
    int setting = IWSChartIndexOfCode(value, IWSErrorBarSettingCodes, 4);
    if (setting < 0) { IWSFail(errAECoercionFail, @"Not a setting of error bars."); return; }
    id series = [self iws_seriesForErrorBars:x];
    if (!series) return;
    const IWSErrorBarProperties *properties = x ? &IWSXErrorBars : &IWSValueErrorBars;
    if (setting == 0) IWSChartSetValue(series, @NO, properties->show);
    else IWSChartSetValues(series, @{ @(properties->show): @YES, @(properties->setting): @(setting) });
}

// TSCHErrorBarType: 1 fixed value, 2 percentage, 3 standard deviation,
// 4 standard error, 5 custom values.
- (id)iws_errorBarKind:(BOOL)x
{
    if (![self iws_hasErrorBars:x]) return nil;
    int type = [[self iws_series] intValueForProperty:(x ? IWSXErrorBars : IWSValueErrorBars).type defaultValue:1];
    return @(IWSErrorBarKindCodes[type >= 1 && type <= 5 ? type - 1 : 0]);
}

- (void)iws_setErrorBarKind:(id)value x:(BOOL)x
{
    int index = IWSChartIndexOfCode(value, IWSErrorBarKindCodes, 5);
    if (index < 0) { IWSFail(errAECoercionFail, @"Not a kind of error bars."); return; }
    id series = [self iws_seriesForErrorBars:x];
    if (series) IWSChartSetValue(series, @(index + 1), (x ? IWSXErrorBars : IWSValueErrorBars).type);
}

- (double)iws_errorBarAmount:(int)which x:(BOOL)x
{
    IWSErrorBarProperties properties = x ? IWSXErrorBars : IWSValueErrorBars;
    int property = which == 0 ? properties.fixedValue : which == 1 ? properties.percentage : properties.deviations;
    return [[self iws_series] floatValueForProperty:property defaultValue:0];
}

- (void)iws_setErrorBarAmount:(id)value which:(int)which x:(BOOL)x
{
    if (!IWSChartIsNumber(value, which == 2 ? 0.01 : 0, which == 1 ? 1000 : 1e15)) {
        IWSFail(errAEEventFailed, which == 0 ? @"The fixed value of error bars is a number, 0 or more." : which == 1 ? @"The percentage of error bars is a number from 0 to 1000." : @"The number of standard deviations of error bars is a number greater than 0.");
        return;
    }
    id series = [self iws_seriesForErrorBars:x];
    if (!series) return;
    IWSErrorBarProperties properties = x ? IWSXErrorBars : IWSValueErrorBars;
    int property = which == 0 ? properties.fixedValue : which == 1 ? properties.percentage : properties.deviations;
    IWSChartSetValue(series, @([value floatValue]), property);
}

// In Numbers, custom error bars take their lengths from cells, through the
// formulas of four more lists of the chart's (positive and negative values,
// along y and along x), one for each series.
- (id)iws_errorFormulaInList:(int)list
{
    id mediator = IWSChartLinkedMediator([self iws_chartInfo]);
    NSArray *formulas = mediator && [self iws_series] ? [[mediator formulaStorage] formulaListForType:list] : nil;
    return _index < [formulas count] ? formulas[_index] : nil;
}

- (id)iws_errorCellsInList:(int)list
{
    id formula = [self iws_errorFormulaInList:list];
    return formula ? [self iws_cellsOfFormula:formula] : nil;
}

- (void)iws_setErrorCells:(id)value inList:(int)list x:(BOOL)x
{
    if (![self iws_seriesForErrorBars:x]) return;
    id mediator = IWSChartLinkedMediator([self iws_chartInfo]);
    if (!mediator) { [self iws_failForNoCells:@"Only in Numbers do error bars take their values from cells."]; return; }
    Class wrapper = NSClassFromString(@"TNChartFormulaWrapper");
    id formula = IWSChartNilForNull(value) ? IWSChartFormulaForScriptValue(value, NO) : [wrapper emptyChartFormula];
    if (!formula) return;
    id storage = [[mediator formulaStorage] mutableCopy];
    NSMutableArray *formulas = [[storage formulaListForType:list] mutableCopy] ?: [NSMutableArray array];
    while ([formulas count] <= _index) [formulas addObject:[wrapper emptyChartFormula]];
    [formulas replaceObjectAtIndex:_index withObject:formula];
    [storage setFormulaList:formulas forKey:list];
    IWSChartSetFormulas([_chart info], storage);
}

- (id)scriptErrorBars { return [self iws_errorBars:NO]; }
- (id)scriptXErrorBars { return [self iws_errorBars:YES]; }
- (void)setScriptErrorBars:(id)value { [self iws_setErrorBars:value x:NO]; }
- (void)setScriptXErrorBars:(id)value { [self iws_setErrorBars:value x:YES]; }
- (id)scriptErrorBarKind { return [self iws_errorBarKind:NO]; }
- (id)scriptXErrorBarKind { return [self iws_errorBarKind:YES]; }
- (void)setScriptErrorBarKind:(id)value { [self iws_setErrorBarKind:value x:NO]; }
- (void)setScriptXErrorBarKind:(id)value { [self iws_setErrorBarKind:value x:YES]; }
- (double)scriptErrorBarFixedValue { return [self iws_errorBarAmount:0 x:NO]; }
- (double)scriptXErrorBarFixedValue { return [self iws_errorBarAmount:0 x:YES]; }
- (double)scriptErrorBarPercentage { return [self iws_errorBarAmount:1 x:NO]; }
- (double)scriptXErrorBarPercentage { return [self iws_errorBarAmount:1 x:YES]; }
- (double)scriptErrorBarDeviations { return [self iws_errorBarAmount:2 x:NO]; }
- (double)scriptXErrorBarDeviations { return [self iws_errorBarAmount:2 x:YES]; }
- (void)setScriptErrorBarFixedValue:(id)value { [self iws_setErrorBarAmount:value which:0 x:NO]; }
- (void)setScriptXErrorBarFixedValue:(id)value { [self iws_setErrorBarAmount:value which:0 x:YES]; }
- (void)setScriptErrorBarPercentage:(id)value { [self iws_setErrorBarAmount:value which:1 x:NO]; }
- (void)setScriptXErrorBarPercentage:(id)value { [self iws_setErrorBarAmount:value which:1 x:YES]; }
- (void)setScriptErrorBarDeviations:(id)value { [self iws_setErrorBarAmount:value which:2 x:NO]; }
- (void)setScriptXErrorBarDeviations:(id)value { [self iws_setErrorBarAmount:value which:2 x:YES]; }
- (id)scriptPositiveErrorsReference { return [self iws_errorCellsInList:IWSFormulasPositiveErrors]; }
- (id)scriptNegativeErrorsReference { return [self iws_errorCellsInList:IWSFormulasNegativeErrors]; }
- (id)scriptXPositiveErrorsReference { return [self iws_errorCellsInList:IWSFormulasXPositiveErrors]; }
- (id)scriptXNegativeErrorsReference { return [self iws_errorCellsInList:IWSFormulasXNegativeErrors]; }
- (void)setScriptPositiveErrorsReference:(id)value { [self iws_setErrorCells:value inList:IWSFormulasPositiveErrors x:NO]; }
- (void)setScriptNegativeErrorsReference:(id)value { [self iws_setErrorCells:value inList:IWSFormulasNegativeErrors x:NO]; }
- (void)setScriptXPositiveErrorsReference:(id)value { [self iws_setErrorCells:value inList:IWSFormulasXPositiveErrors x:YES]; }
- (void)setScriptXNegativeErrorsReference:(id)value { [self iws_setErrorCells:value inList:IWSFormulasXNegativeErrors x:YES]; }

- (id)scriptErrorBarColor { return IWSChartStrokeColor([self iws_series], TSCHChartSeriesErrorBarStroke); }
- (id)scriptXErrorBarColor { return IWSChartStrokeColor([self iws_series], TSCHChartSeriesErrorBarStrokeScatterX); }
- (double)scriptErrorBarWidth { return IWSChartStrokeWidth([self iws_series], TSCHChartSeriesErrorBarStroke); }
- (double)scriptXErrorBarWidth { return IWSChartStrokeWidth([self iws_series], TSCHChartSeriesErrorBarStrokeScatterX); }
- (id)scriptErrorBarStrokeType { return IWSChartStrokeType([self iws_series], TSCHChartSeriesErrorBarStroke); }
- (id)scriptXErrorBarStrokeType { return IWSChartStrokeType([self iws_series], TSCHChartSeriesErrorBarStrokeScatterX); }

- (void)setScriptErrorBarColor:(id)color
{
    id series = [self iws_seriesForErrorBars:NO];
    if (series) IWSSetChartStrokeColor(series, TSCHChartSeriesErrorBarStroke, color);
}

- (void)setScriptXErrorBarColor:(id)color
{
    id series = [self iws_seriesForErrorBars:YES];
    if (series) IWSSetChartStrokeColor(series, TSCHChartSeriesErrorBarStrokeScatterX, color);
}

- (void)setScriptErrorBarWidth:(id)width
{
    id series = [self iws_seriesForErrorBars:NO];
    if (series) IWSSetChartStrokeWidth(series, TSCHChartSeriesErrorBarStroke, width);
}

- (void)setScriptXErrorBarWidth:(id)width
{
    id series = [self iws_seriesForErrorBars:YES];
    if (series) IWSSetChartStrokeWidth(series, TSCHChartSeriesErrorBarStrokeScatterX, width);
}

- (void)setScriptErrorBarStrokeType:(id)value
{
    id series = [self iws_seriesForErrorBars:NO];
    if (series) IWSSetChartStrokeType(series, TSCHChartSeriesErrorBarStroke, value);
}

- (void)setScriptXErrorBarStrokeType:(id)value
{
    id series = [self iws_seriesForErrorBars:YES];
    if (series) IWSSetChartStrokeType(series, TSCHChartSeriesErrorBarStrokeScatterX, value);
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

// Whether the series has a property: one it doesn't have is nil, and one
// that is none (a shadow not cast) is null.
- (BOOL)iws_has:(int)property
{
    return [(id <TSSStyle>)[self iws_series] valueForProperty:property] != nil;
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

// The fill of the data symbols: a fill of their own, or the fill color or
// the stroke color of the series, as the Fill menu of the Data Symbols pane
// has them (Use Series Fill Color for a series with a fill, Use Series
// Stroke Color for one with a stroke).
static const FourCharCode IWSSymbolFillSourceCodes[] = { 'ISf0', 'ISf1', 'ISf2' };

- (id)scriptSymbolFill
{
    return [self iws_has:TSCHChartSeriesSymbolType] ? [IWSChartFill fillOfPart:IWSSymbolFill container:self] : nil;
}

- (id)scriptSymbolFillSource
{
    if (![self iws_has:TSCHChartSeriesSymbolType]) return nil;
    id series = [self iws_series];
    int source = IWSChartFlag(series, TSCHChartSeriesSymbolFillUseSeriesFill) ? 1 : IWSChartFlag(series, TSCHChartSeriesSymbolFillUseSeriesStroke) ? 2 : 0;
    return @(IWSSymbolFillSourceCodes[source]);
}

- (void)setScriptSymbolFillSource:(id)value
{
    int source = -1;
    for (int index = 0; index < 3; index++) if (IWSSymbolFillSourceCodes[index] == [value unsignedIntValue]) source = index;
    if (source < 0) { IWSFail(errAECoercionFail, @"Symbol fill source must be own fill, series fill color or series stroke color."); return; }
    id series = [self iws_seriesToChange];
    if (!series) return;
    if (![self iws_has:TSCHChartSeriesSymbolType]) { IWSFail(errAEEventFailed, @"This series has no data symbols."); return; }
    id type = [series seriesType];
    if (source == 1 && ![type supportsSeriesFill]) { IWSFail(errAEEventFailed, @"A series of this type has no fill color for its data symbols to use."); return; }
    if (source == 2 && ![type supportsSeriesStroke]) { IWSFail(errAEEventFailed, @"A series of this type has no stroke color for its data symbols to use."); return; }
    IWSChartSetValues(series, @{ @(TSCHChartSeriesSymbolFillUseSeriesFill): @(source == 1), @(TSCHChartSeriesSymbolFillUseSeriesStroke): @(source == 2) });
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

// How far from the center of a pie the labels of a wedge are, as a
// percentage of the radius (Distance from Center).
- (id)scriptLabelDistance
{
    if (![[[self iws_chartInfo] chartType] isPie] || ![self iws_has:TSCHChartSeriesLabelExplosion]) return nil;
    return @([[self iws_series] floatValueForProperty:TSCHChartSeriesLabelExplosion defaultValue:67]);
}

- (void)setScriptLabelDistance:(id)value
{
    if (!IWSChartIsNumber(value, 30, 200)) { IWSFail(errAEEventFailed, @"The label distance is a percentage of the radius from 30 to 200."); return; }
    if (![[[self iws_chartInfo] chartType] isPie]) { IWSFail(errAEEventFailed, @"Only the wedges of a pie chart have a label distance."); return; }
    id series = [self iws_seriesToChange];
    if (series) IWSChartSetValue(series, @([value floatValue]), TSCHChartSeriesLabelExplosion);
}

// The series name beside each wedge of a pie, and beside each point or
// bubble of a scatter or bubble chart (Show Series Name).
- (id)scriptNameShowing
{
    return [self iws_has:TSCHChartSeriesShowSeriesLabels] ? @(IWSChartFlag([self iws_series], TSCHChartSeriesShowSeriesLabels)) : nil;
}

- (void)setScriptNameShowing:(id)value
{
    if (![value isKindOfClass:[NSNumber class]]) { IWSFail(errAECoercionFail, @"Not true or false."); return; }
    if (![self iws_has:TSCHChartSeriesShowSeriesLabels]) { IWSFail(errAEEventFailed, @"Only the series of a pie, scatter or bubble chart show their names beside their values."); return; }
    id series = [self iws_seriesToChange];
    if (series) IWSChartSetValue(series, @([value boolValue]), TSCHChartSeriesShowSeriesLabels);
}

#pragma mark Value labels' place

// The Location menu of the value labels: TSCHChartLabelPosition flags,
// which the series type names after its kind of series. A column has Top
// (4), Middle (0), Bottom (8) and Outside (6); a bar has the same as Right,
// Middle, Left and Outside; a pie wedge Inside (1) and Outside (2); a point
// of a line, area, scatter or bubble chart the nine places around it, from
// Above Left (20) to Below Right (40), which are top left and so on here
// ("above" and "below" are words of AppleScript).
static const FourCharCode IWSLabelPositionCodes[] = { 'actr', 'IVin', 'IVou', 'avtp', 'avbt', 'alft', 'arit', 'IVtl', 'IVtr', 'IVbl', 'IVbr' };
static const unsigned IWSPointLabelPositions[] = { 0, ~0u, ~0u, 4, 8, 16, 32, 20, 36, 24, 40 };
static const unsigned IWSColumnLabelPositions[] = { 0, ~0u, 6, 4, 8, ~0u, ~0u, ~0u, ~0u, ~0u, ~0u };
static const unsigned IWSBarLabelPositions[] = { 0, ~0u, 6, ~0u, ~0u, 8, 4, ~0u, ~0u, ~0u, ~0u };
static const unsigned IWSWedgeLabelPositions[] = { ~0u, 1, 2, ~0u, ~0u, ~0u, ~0u, ~0u, ~0u, ~0u, ~0u };
enum { IWSLabelPositionCount = 11 };

- (const unsigned *)iws_labelPositions
{
    id type = [[self iws_series] seriesType];
    NSArray *legal = [type legalChartLabelPositions];
    if ([legal containsObject:@1]) return IWSWedgeLabelPositions;
    if ([legal containsObject:@16]) return IWSPointLabelPositions;
    return [[type axisTypesForValueLabels] containsObject:@(IWSAxisTypeX)] ? IWSBarLabelPositions : IWSColumnLabelPositions;
}

- (id)scriptValueLabelPosition
{
    id series = [self iws_series];
    id type = [series seriesType];
    NSArray *legal = [type legalChartLabelPositions];
    if (![legal count]) return nil;
    // As the inspector shows it: the legal place that comes to the same.
    unsigned value = [series intValueForProperty:TSCHChartSeriesValueLabelPosition defaultValue:0];
    unsigned filtered = [type filterChartLabelPosition:value forSeries:series];
    unsigned position = [legal[0] unsignedIntValue];
    for (NSNumber *legalPosition in legal) {
        if ([type filterChartLabelPosition:[legalPosition unsignedIntValue] forSeries:series] == filtered) { position = [legalPosition unsignedIntValue]; break; }
        if ([legalPosition unsignedIntValue] == 2 && (value & 2)) position = 2;
    }
    const unsigned *positions = [self iws_labelPositions];
    for (int index = 0; index < IWSLabelPositionCount; index++) if (positions[index] == position) return @(IWSLabelPositionCodes[index]);
    return nil;
}

- (void)setScriptValueLabelPosition:(id)value
{
    int index = IWSChartIndexOfCode(value, IWSLabelPositionCodes, IWSLabelPositionCount);
    if (index < 0) { IWSFail(errAECoercionFail, @"Not a place for value labels."); return; }
    id series = [self iws_seriesToChange];
    if (!series) return;
    unsigned position = [self iws_labelPositions][index];
    if (position == ~0u || ![[[series seriesType] legalChartLabelPositions] containsObject:@(position)]) { IWSFail(errAEEventFailed, @"The value labels of this series can't be there."); return; }
    IWSChartSetValue(series, @(position), TSCHChartSeriesValueLabelPosition);
}

// Which values the labels of a scatter or bubble series show: a
// TSCHChartAxisType, or 3 for x and y.
static const FourCharCode IWSValueLabelsAxisCodes[] = { 'IVax', 'IVay', 'IVxy', 'IVsz' };
static const int IWSValueLabelsAxes[] = { 1, 2, 3, 4 };

- (NSArray *)iws_valueLabelsAxes
{
    // Other series show the values along their value axis only.
    NSArray *axes = [[[self iws_series] seriesType] supportedValueLabelsAxisCombinations];
    return [axes count] > 1 ? axes : nil;
}

- (id)scriptValueLabelsAxis
{
    if (![[self iws_valueLabelsAxes] count]) return nil;
    int axes = [[self iws_series] intValueForProperty:TSCHChartSeriesValueLabelsAxis defaultValue:2];
    for (int index = 0; index < 4; index++) if (IWSValueLabelsAxes[index] == axes) return @(IWSValueLabelsAxisCodes[index]);
    return nil;
}

- (void)setScriptValueLabelsAxis:(id)value
{
    int index = IWSChartIndexOfCode(value, IWSValueLabelsAxisCodes, 4);
    if (index < 0) { IWSFail(errAECoercionFail, @"The value labels show x values, y values, x and y values, or bubble sizes."); return; }
    NSArray *axes = [self iws_valueLabelsAxes];
    if (![axes count]) { IWSFail(errAEEventFailed, @"Only the series of a scatter or bubble chart choose which values their labels show."); return; }
    if (![axes containsObject:@(IWSValueLabelsAxes[index])]) { IWSFail(errAEEventFailed, @"The value labels of this series can't show those values."); return; }
    id series = [self iws_seriesToChange];
    if (series) IWSChartSetValue(series, @(IWSValueLabelsAxes[index]), TSCHChartSeriesValueLabelsAxis);
}

// Whether the value labels of a bubble chart are drawn in front of all the
// bubbles (Show Labels In Front).
- (id)scriptValueLabelsInFront
{
    if (![[[self iws_chartInfo] chartType] supportsShowLabelsInFrontOption]) return nil;
    return @(IWSChartFlag([self iws_series], TSCHChartSeriesShowLabelsInFront));
}

- (void)setScriptValueLabelsInFront:(id)value
{
    if (![value isKindOfClass:[NSNumber class]]) { IWSFail(errAECoercionFail, @"Not true or false."); return; }
    if (![[[self iws_chartInfo] chartType] supportsShowLabelsInFrontOption]) { IWSFail(errAEEventFailed, @"Only the value labels of a bubble chart can be put in front."); return; }
    id series = [self iws_seriesToChange];
    if (series) IWSChartSetValue(series, @([value boolValue]), TSCHChartSeriesShowLabelsInFront);
}

#pragma mark Bubbles

// TSCHChartSeriesSizeDimension: whether the size values give the area (0)
// or the diameter (1) of the bubbles.
static const FourCharCode IWSBubbleSizeCodes[] = { 'IBza', 'IBzd' };

- (id)scriptBubbleSize
{
    if (![self iws_has:TSCHChartSeriesSizeDimension]) return nil;
    return @(IWSBubbleSizeCodes[[[self iws_series] intValueForProperty:TSCHChartSeriesSizeDimension defaultValue:0] == 1]);
}

- (void)setScriptBubbleSize:(id)value
{
    int index = IWSChartIndexOfCode(value, IWSBubbleSizeCodes, 2);
    if (index < 0) { IWSFail(errAECoercionFail, @"The size values give the bubble area or the bubble diameter."); return; }
    if (![self iws_has:TSCHChartSeriesSizeDimension]) { IWSFail(errAEEventFailed, @"Only the series of a bubble chart have sizes."); return; }
    id series = [self iws_seriesToChange];
    if (series) IWSChartSetValue(series, @(index), TSCHChartSeriesSizeDimension);
}

- (id)scriptNegativeBubblesShowing
{
    return [self iws_has:TSCHChartSeriesShowNegativeData] ? @(IWSChartFlag([self iws_series], TSCHChartSeriesShowNegativeData)) : nil;
}

- (void)setScriptNegativeBubblesShowing:(id)value
{
    if (![value isKindOfClass:[NSNumber class]]) { IWSFail(errAECoercionFail, @"Not true or false."); return; }
    if (![self iws_has:TSCHChartSeriesShowNegativeData]) { IWSFail(errAEEventFailed, @"Only the series of a bubble chart have negative bubbles."); return; }
    id series = [self iws_seriesToChange];
    if (series) IWSChartSetValue(series, @([value boolValue]), TSCHChartSeriesShowNegativeData);
}

#pragma mark Symbols' line and shadow

// The line around the data symbols of a line or scatter series.
- (id)scriptSymbolStrokeColor { return IWSChartStrokeColor([self iws_series], TSCHChartSeriesSymbolStroke); }
- (double)scriptSymbolStrokeWidth { return IWSChartStrokeWidth([self iws_series], TSCHChartSeriesSymbolStroke); }
- (id)scriptSymbolStrokeType { return [self iws_has:TSCHChartSeriesSymbolStroke] ? IWSChartStrokeType([self iws_series], TSCHChartSeriesSymbolStroke) : nil; }

- (id)iws_seriesForSymbolStroke
{
    if (![self iws_has:TSCHChartSeriesSymbolStroke]) return IWSFail(errAEEventFailed, @"This series has no data symbols.");
    return [self iws_seriesToChange];
}

- (void)setScriptSymbolStrokeColor:(id)color { id series = [self iws_seriesForSymbolStroke]; if (series) IWSSetChartStrokeColor(series, TSCHChartSeriesSymbolStroke, color); }
- (void)setScriptSymbolStrokeWidth:(id)width { id series = [self iws_seriesForSymbolStroke]; if (series) IWSSetChartStrokeWidth(series, TSCHChartSeriesSymbolStroke, width); }
- (void)setScriptSymbolStrokeType:(id)value { id series = [self iws_seriesForSymbolStroke]; if (series) IWSSetChartStrokeType(series, TSCHChartSeriesSymbolStroke, value); }

// The shadow of the series, as the shadow properties of an item give it.
// Setting one of them gives a series without a shadow one.
- (BOOL)scriptShadow { return IWSChartShadow([self iws_series], TSCHChartSeriesShadow) != nil; }

- (id)iws_shadow { return IWSChartShadow([self iws_series], TSCHChartSeriesShadow) ?: IWSDefaultChartShadow(); }

- (double)scriptShadowAngle { return [[self iws_shadow] angle]; }
- (double)scriptShadowBlur { return [[self iws_shadow] radius]; }
- (double)scriptShadowOffset { return [[self iws_shadow] offset]; }
- (double)scriptShadowOpacity { return round([(id <TSDShadow>)[self iws_shadow] opacity] * 100); }
- (NSColor *)scriptShadowColor { return [IWSColorFromModel([[self iws_shadow] TSUColor]) colorWithAlphaComponent:1.0]; }

- (void)setScriptShadow:(BOOL)flag
{
    id series = [self iws_seriesToChange];
    if (!series) return;
    if (![self iws_has:TSCHChartSeriesShadow]) { IWSFail(errAEEventFailed, @"This series casts no shadow."); return; }
    if (flag == [self scriptShadow]) return;
    IWSChartSetValue(series, flag ? IWSDefaultChartShadow() : [NSNull null], TSCHChartSeriesShadow);
}

- (void)iws_setShadowValue:(id)value forKey:(NSString *)key
{
    id series = [self iws_seriesToChange];
    if (!series) return;
    if (![self iws_has:TSCHChartSeriesShadow]) { IWSFail(errAEEventFailed, @"This series casts no shadow."); return; }
    id shadow = IWSChartShadowFromRecord(@{ key: value ?: [NSNull null] }, IWSChartShadow(series, TSCHChartSeriesShadow));
    if (shadow) IWSChartSetValue(series, shadow, TSCHChartSeriesShadow);
}

- (void)setScriptShadowAngle:(id)value { [self iws_setShadowValue:value forKey:IWSChartShadowAngleKey]; }
- (void)setScriptShadowBlur:(id)value { [self iws_setShadowValue:value forKey:IWSChartShadowBlurKey]; }
- (void)setScriptShadowOffset:(id)value
{
    // The shadows of a 3D chart fall straight back.
    if (![[[self iws_chartInfo] chartType] supportsShadowOffset]) { IWSFail(errAEEventFailed, @"The shadows of a 3D chart have no offset."); return; }
    [self iws_setShadowValue:value forKey:IWSChartShadowOffsetKey];
}
- (void)setScriptShadowOpacity:(id)value { [self iws_setShadowValue:value forKey:IWSChartShadowOpacityKey]; }
- (void)setScriptShadowColor:(id)value { [self iws_setShadowValue:value forKey:IWSChartShadowColorKey]; }

// The shadows of the trendline and of the error bars.
- (id)scriptTrendlineShadow { return [self iws_hasTrendline] ? IWSChartShadowRecord(IWSChartShadow([self iws_series], TSCHChartSeriesTrendLineShadow)) : nil; }
- (id)scriptErrorBarShadow { return [self iws_hasErrorBars:NO] ? IWSChartShadowRecord(IWSChartShadow([self iws_series], TSCHChartSeriesErrorBarShadow)) : nil; }

- (void)setScriptTrendlineShadow:(id)value
{
    id series = [self iws_seriesForTrendline];
    if (series) IWSSetChartShadow(series, TSCHChartSeriesTrendLineShadow, value);
}

- (void)setScriptErrorBarShadow:(id)value
{
    id series = [self iws_seriesForErrorBars:NO];
    if (series) IWSSetChartShadow(series, TSCHChartSeriesErrorBarShadow, value);
}

#pragma mark Values of a chart's own

// A chart that has data of its own (in Pages and Keynote) keeps each kind of
// values of a series in a row or column of its grid, as the Chart Data
// editor shows it. A script sets them there; in Numbers it sets the cells.
- (NSUInteger)iws_gridIndexForAxisType:(int)type
{
    id chart = [self iws_chartInfo];
    if (!type || ![[self iws_series] axisIDForAxisType:type]) return NSNotFound;
    return [[chart model] gridIndexForSeriesDimension:[NSClassFromString(@"TSCHSeriesDimension") seriesDimensionWithSeriesIndex:_index axisType:type]];
}

- (void)iws_setValues:(id)value forAxisType:(int)type
{
    id info = [_chart info], chart = [self iws_chartInfo];
    if (![self iws_seriesToChange]) return;
    if (IWSChartFormulaMediator(chart)) { IWSFail(errAEEventFailed, @"In Numbers a series shows the values of cells: set its values reference instead."); return; }
    id grid = [[chart model] grid];
    NSUInteger index = [self iws_gridIndexForAxisType:type];
    BOOL inRows = [grid direction] == IWSGridSeriesInRows;
    if (index >= (inRows ? [grid numberOfRows] : [grid numberOfColumns])) { IWSFail(errAEEventFailed, @"This series has no such values."); return; }
    NSArray *values = IWSChartObject(value);
    if (![values isKindOfClass:[NSArray class]]) values = values ? @[values] : nil;
    NSUInteger count = inRows ? [grid numberOfColumns] : [grid numberOfRows];
    if (!values || [values count] > count) { IWSFail(errAEEventFailed, @"The values of a series are a list of no more than %lu numbers, dates or missing value.", (unsigned long)count); return; }
    NSMutableArray *gridValues = [NSMutableArray array];
    for (NSUInteger position = 0; position < count; position++) {
        id gridValue = position < [values count] ? IWSGridValueForScriptValue(values[position]) : [NSNull null];
        if (!gridValue) { IWSFail(errAECoercionFail, @"The values of a chart are numbers, dates or missing value."); return; }
        [gridValues addObject:inRows ? gridValue : @[gridValue]];
    }
    NSArray *rows = inRows ? @[gridValues] : gridValues;
    NSArray *rowNames = inRows ? @[[grid nameForRow:index] ?: @""] : IWSGridNames(grid, YES);
    NSArray *columnNames = inRows ? IWSGridNames(grid, NO) : @[[grid nameForColumn:index] ?: @""];
    IWSEnqueue([self iwsDocumentRoot], [[NSClassFromString(@"TSCHCommandReplaceGridValues") alloc] initWithChartInfo:info row:inRows ? index : 0 column:inRows ? 0 : index dataRows:rows rowNames:rowNames columnNames:columnNames]);
}

- (void)setScriptValues:(id)value { [self iws_setValues:value forAxisType:[self iws_valueAxisType]]; }
- (void)setScriptXValues:(id)value { [self iws_setValues:value forAxisType:[self iws_xAxisType]]; }
- (void)setScriptSizeValues:(id)value { [self iws_setValues:value forAxisType:IWSAxisTypeSize]; }

@end

#pragma mark Adding and removing series

// The kinds of values (axis types) that a series of a chart has of its own,
// in the order the chart keeps them: the x values that the series of a
// scatter or bubble chart share are the chart's, not theirs.
static NSArray *IWSChartSeriesOwnAxisTypes(id chart, NSUInteger seriesIndex, BOOL inFormulas)
{
    id model = [chart model], mediator = IWSChartLinkedMediator(chart);
    if (seriesIndex >= [model numberOfSeries]) return @[];
    id series = [model seriesAtIndex:seriesIndex];
    BOOL sharedX = [[chart chartType] supportsSharedAndSeparateX] && [model scatterFormat] == 2;
    NSMutableDictionary *types = [NSMutableDictionary dictionary];
    for (int type = IWSAxisTypeX; type <= IWSAxisTypeSize; type++) {
        if (![series axisIDForAxisType:type] || (type == IWSAxisTypeX && sharedX)) continue;
        id dimension = [NSClassFromString(@"TSCHSeriesDimension") seriesDimensionWithSeriesIndex:seriesIndex axisType:type];
        NSUInteger index = inFormulas ? [mediator formulaIndexForSeriesDimension:dimension] : [model gridIndexForSeriesDimension:dimension];
        if (index != NSNotFound) types[@(index)] = @(type);
    }
    NSMutableArray *ordered = [NSMutableArray array];
    for (NSNumber *index in [[types allKeys] sortedArrayUsingSelector:@selector(compare:)]) [ordered addObject:types[index]];
    return ordered;
}

// The same, with where each kind of values is kept.
static NSIndexSet *IWSChartSeriesOwnIndexes(id chart, NSUInteger seriesIndex, BOOL inFormulas)
{
    id model = [chart model], mediator = IWSChartLinkedMediator(chart);
    NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
    for (NSNumber *type in IWSChartSeriesOwnAxisTypes(chart, seriesIndex, inFormulas)) {
        id dimension = [NSClassFromString(@"TSCHSeriesDimension") seriesDimensionWithSeriesIndex:seriesIndex axisType:[type intValue]];
        [indexes addIndex:inFormulas ? [mediator formulaIndexForSeriesDimension:dimension] : [model gridIndexForSeriesDimension:dimension]];
    }
    return indexes;
}

// The cell that names a new series in Numbers, as Edit Data References
// takes it: in the row (series in columns) or column (in rows) where the
// chart's other series have their names, beside the first of its cells.
// nil to leave it to the chart.
static id IWSChartNameFormulaForNewSeries(id mediator, id storage, id formula)
{
    BOOL columns = IWSChartSeriesAreColumns(mediator);
    id label = [[storage formulaListForType:columns ? IWSFormulasColumnLabels : IWSFormulasRowLabels] firstObject];
    NSArray *names = label ? IWSChartReferencesOfFormula(mediator, label) : nil, *references = IWSChartReferencesOfFormula(mediator, formula);
    if ([names count] != 1 || ![references count]) return nil;
    IWSRangeReference cells = IWSChartReference(references[0]), nameCells = IWSChartReference(names[0]);
    IWSCellReference name = { nameCells.topLeft, nameCells.tableID };
    if (!name.tableID || !cells.tableID || !CFEqual(name.tableID, cells.tableID)) return nil;
    if (columns) {
        if (cells.topLeft.column == IWSEveryColumn) return nil;
        name.coordinate.column = cells.topLeft.column;
    } else {
        if (cells.topLeft.row == IWSEveryRow) return nil;
        name.coordinate.row = cells.topLeft.row;
    }
    return [NSClassFromString(@"TNChartFormulaWrapper") chartFormulaForCellReference:name];
}

static NSString *IWSChartReferenceKeyForAxisType(int type)
{
    return type == IWSAxisTypeX ? @"scriptXValuesReference" : type == IWSAxisTypeSize ? @"scriptSizeValuesReference" : @"scriptValuesReference";
}

// `make new series at end of series of chart 1 with properties {…}`. In
// Numbers the new series shows cells, which its values reference (and for a
// scatter or bubble chart its x values reference and size values reference)
// name, as when a range is added in Edit Data References; its name is the
// cell above or beside them, as there. A chart with data of its own gets a
// row or column for it in its data, as in the Chart Data editor. Either way
// the other properties are set after.
static id IWSMakeChartSeries(NSCreateCommand *command, id container)
{
    if (![container isKindOfClass:NSClassFromString(@"TMAScriptChartInfoProxy")]) return nil;
    id info = [container info], chart = IWSChartOfInfo(info), root = IWSDocumentRoot(info);
    if ([container isLocked]) return IWSFail(errAEEventFailed, @"You can't change a locked iWork item.");
    id model = [chart model];
    NSUInteger last = [model numberOfSeries];
    if (!last) return IWSFail(errAEEventFailed, @"This chart can't have more series.");
    NSMutableDictionary *properties = [[command resolvedKeyDictionary] mutableCopy];
    // What can't be set on the new series is refused before it is made.
    NSArray *ownKeys = @[@"scriptValues", @"scriptXValues", @"scriptSizeValues"];
    NSArray *cellKeys = @[@"scriptValuesReference", @"scriptXValuesReference", @"scriptSizeValuesReference", @"scriptNameReference"];
    for (NSString *key in IWSChartFormulaMediator(chart) ? ownKeys : cellKeys) {
        if (!properties[key]) continue;
        return IWSFail(errAEEventFailed, IWSChartFormulaMediator(chart) ? @"In Numbers a series shows the values of cells: give its values reference instead." : @"Only in Numbers do the series of a chart show the cells of a table.");
    }
    if (IWSChartFormulaMediator(chart)) {
        id mediator = IWSChartLinkedMediator(chart);
        if (!mediator) return IWSFail(errAEEventFailed, @"This chart has no cells to show yet; set its data to a range of a table first.");
        id storage = [[mediator formulaStorage] mutableCopy];
        NSMutableArray *formulas = [[storage formulaListForType:IWSFormulasData] mutableCopy];
        // The names of the series are kept beside their formulas.
        int labelList = IWSChartSeriesAreColumns(mediator) ? IWSFormulasColumnLabels : IWSFormulasRowLabels;
        NSMutableArray *labels = [[storage formulaListForType:labelList] mutableCopy];
        BOOL nameEach = [labels count] == [formulas count];
        for (NSNumber *type in IWSChartSeriesOwnAxisTypes(chart, last - 1, YES)) {
            NSString *key = IWSChartReferenceKeyForAxisType([type intValue]);
            id value = IWSChartNilForNull(properties[key]);
            if (!value) {
                NSString *name = [type intValue] == IWSAxisTypeX ? @"x values reference" : [type intValue] == IWSAxisTypeSize ? @"size values reference" : @"values reference";
                return IWSFail(errAEEventFailed, @"A new series of a chart of table cells needs a %@: the cells it is to show.", name);
            }
            id formula = IWSChartFormulaForScriptValue(value, YES);
            if (!formula) return nil;
            [formulas addObject:formula];
            id name = nameEach ? IWSChartNameFormulaForNewSeries(mediator, storage, formula) : nil;
            if (name) [labels addObject:name];
            else nameEach = NO;
            [properties removeObjectForKey:key];
        }
        [storage setFormulaList:formulas forKey:IWSFormulasData];
        if (nameEach) [storage setFormulaList:labels forKey:labelList];
        [mediator repairMissingSeriesLabelsInMap:storage];
        IWSChartSetFormulas(info, storage);
    } else {
        id grid = [model grid];
        BOOL inRows = [grid direction] == IWSGridSeriesInRows;
        NSUInteger count = [IWSChartSeriesOwnAxisTypes(chart, last - 1, NO) count];
        id name = properties[@"scriptName"];
        if (name && ![name isKindOfClass:[NSString class]]) return IWSFail(errAECoercionFail, @"The name of a series is text.");
        for (NSUInteger added = 0; added < MAX(count, (NSUInteger)1); added++) {
            NSUInteger at = inRows ? [grid numberOfRows] : [grid numberOfColumns];
            NSString *gridName = [name length] && added == 0 ? name : inRows ? [grid getNewRowName] : [grid getNewColumnName];
            id addCommand = inRows ? [[NSClassFromString(@"TSCHCommandAddRows") alloc] initWithChartInfo:info rowRange:NSMakeRange(at, 1) rowName:gridName]
                                   : [[NSClassFromString(@"TSCHCommandAddColumns") alloc] initWithChartInfo:info columnRange:NSMakeRange(at, 1) columnName:gridName];
            IWSEnqueue(root, addCommand);
        }
        [properties removeObjectForKey:@"scriptName"];
    }
    if ([[chart model] numberOfSeries] <= last) return IWSFail(errAEEventFailed, @"The chart didn't take the new series.");
    IWSChartSeries *series = [[IWSChartSeries alloc] initWithChart:container index:last];
    for (NSString *key in properties) {
        if ([command scriptErrorNumber] != noErr) return nil;
        [series setValue:[series coerceValue:properties[key] forKey:key] forKey:key];
    }
    return [command scriptErrorNumber] == noErr ? [series objectSpecifier] : nil;
}

// `delete series 2 of chart 1`: in Numbers the series' cells leave the
// chart, as when it is deleted in Edit Data References (and its custom
// error bars with it); a chart with data of its own loses the series' rows
// or columns, as in the Chart Data editor. A chart keeps one series at least.
static void IWSDeleteSeriesOfChart(id container, id doomed);

static BOOL IWSDeleteChartSeries(NSDeleteCommand *command)
{
    if (![[[command keySpecifier] key] isEqualToString:@"scriptSeries"]) return NO;
    id containers = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
    if (![containers isKindOfClass:[NSArray class]]) containers = containers ? @[containers] : @[];
    if (![containers count]) return NO;
    // series 2 of every chart of sheet 1: of each of them, all there first.
    NSMutableArray *doomedOfEach = [NSMutableArray array];
    for (id container in containers) {
        if (![container isKindOfClass:NSClassFromString(@"TMAScriptChartInfoProxy")]) return NO;
        id doomed = [[command keySpecifier] objectsByEvaluatingWithContainers:container];
        // No such series: the error is the one getting it gives.
        if (!doomed) return NO;
        [doomedOfEach addObject:[doomed isKindOfClass:[NSArray class]] ? doomed : @[doomed]];
    }
    [containers enumerateObjectsUsingBlock:^(id container, NSUInteger index, BOOL *stop) {
        IWSDeleteSeriesOfChart(container, doomedOfEach[index]);
        if ([command scriptErrorNumber] != noErr) *stop = YES;
    }];
    return YES;
}

static void IWSDeleteSeriesOfChart(id container, id doomed)
{
    id info = [container info], chart = IWSChartOfInfo(info), root = IWSDocumentRoot(info);
    if ([container isLocked]) { IWSFail(errAEEventFailed, @"You can't change a locked iWork item."); return; }
    NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
    for (IWSChartSeries *series in doomed) [indexes addIndex:series.index];
    if ([indexes count] >= [[chart model] numberOfSeries]) { IWSFail(errAEEventFailed, @"A chart must keep at least one series."); return; }
    BOOL usesCells = IWSChartFormulaMediator(chart) != nil;
    if (usesCells && !IWSChartLinkedMediator(chart)) { IWSFail(errAEEventFailed, @"This chart has no cells to show yet; set its data to a range of a table first."); return; }
    for (NSUInteger index = [indexes lastIndex]; index != NSNotFound; index = [indexes indexLessThanIndex:index]) {
        if (usesCells) {
            id mediator = IWSChartLinkedMediator(chart);
            id storage = [[mediator formulaStorage] mutableCopy];
            NSMutableArray *formulas = [[storage formulaListForType:IWSFormulasData] mutableCopy];
            NSUInteger count = [formulas count];
            NSIndexSet *own = [IWSChartSeriesOwnIndexes(chart, index, YES) indexesPassingTest:^BOOL(NSUInteger formula, BOOL *stop) { return formula < count; }];
            // The names of the series are kept beside their formulas, or
            // one for each series.
            int labelList = IWSChartSeriesAreColumns(mediator) ? IWSFormulasColumnLabels : IWSFormulasRowLabels;
            NSMutableArray *labels = [[storage formulaListForType:labelList] mutableCopy];
            if ([labels count] == count) {
                [labels removeObjectsAtIndexes:own];
            } else {
                NSUInteger label = [mediator p_labelIndexForSeriesNameSeriesIndex:index];
                if (label < [labels count]) [labels removeObjectAtIndex:label];
            }
            [formulas removeObjectsAtIndexes:own];
            [storage setFormulaList:formulas forKey:IWSFormulasData];
            [storage setFormulaList:labels forKey:labelList];
            for (int list = IWSFormulasPositiveErrors; list <= IWSFormulasXNegativeErrors; list++) {
                NSMutableArray *errors = [[storage formulaListForType:list] mutableCopy];
                if (index >= [errors count]) continue;
                [errors removeObjectAtIndex:index];
                [storage setFormulaList:errors forKey:list];
            }
            [mediator repairMissingSeriesLabelsInMap:storage];
            [mediator repairMissingCategoryLabelsInMap:storage];
            IWSChartSetFormulas(info, storage);
        } else {
            BOOL inRows = [[[chart model] grid] direction] == IWSGridSeriesInRows;
            NSIndexSet *own = IWSChartSeriesOwnIndexes(chart, index, NO);
            for (NSUInteger gridIndex = [own lastIndex]; gridIndex != NSNotFound; gridIndex = [own indexLessThanIndex:gridIndex]) {
                id deleteCommand = inRows ? [[NSClassFromString(@"TSCHCommandDeleteRows") alloc] initWithChartInfo:info rowRange:NSMakeRange(gridIndex, 1)]
                                          : [[NSClassFromString(@"TSCHCommandDeleteColumns") alloc] initWithChartInfo:info columnRange:NSMakeRange(gridIndex, 1)];
                IWSEnqueue(root, deleteCommand);
            }
        }
    }
}

#pragma mark - Fills of parts

@implementation IWSChartFill

+ (id)fillOfPart:(int)part container:(id)container
{
    IWSChartFill *fill = [[self alloc] init];
    fill.container = container;
    fill.part = part;
    return fill;
}

- (id)iws_chartProxy
{
    return _part == IWSSymbolFill ? [(IWSChartSeries *)_container chart] : _container;
}

// The style owner of the fill (the chart, its legend or the series) and the
// property that is the fill.
- (id)iws_owner
{
    if (_part == IWSSymbolFill) return [(IWSChartSeries *)_container iws_series];
    id chart = IWSChartOfInfo([_container info]);
    return _part == IWSLegendFill ? [chart legend] : chart;
}

- (int)iws_property
{
    return _part == IWSSymbolFill ? TSCHChartSeriesSymbolFill : _part == IWSLegendFill ? TSCHLegendModelFill : TSCHChartInfoGridBackgroundFill;
}

- (id)iwsDocumentRoot
{
    return IWSDocumentRoot([[self iws_chartProxy] info]);
}

- (NSScriptObjectSpecifier *)objectSpecifier
{
    NSString *key = _part == IWSSymbolFill ? @"scriptSymbolFill" : _part == IWSLegendFill ? @"scriptLegendFill" : @"scriptPlotAreaFill";
    NSScriptClassDescription *description = [NSScriptClassDescription classDescriptionForClass:[_container class]];
    return [[NSPropertySpecifier alloc] initWithContainerClassDescription:description containerSpecifier:[_container objectSpecifier] key:key];
}

- (id)iwsFill
{
    id owner = [self iws_owner];
    return owner ? IWSChartValue(owner, [self iws_property]) : nil;
}

- (BOOL)iwsCanChangeFill
{
    if (_part == IWSSymbolFill) {
        IWSChartSeries *series = _container;
        if (![series iws_seriesToChange]) return NO;
        if (![series iws_has:TSCHChartSeriesSymbolType]) { IWSFail(errAEEventFailed, @"This series has no data symbols."); return NO; }
        return YES;
    }
    if ([_container isLocked]) { IWSFail(errAEEventFailed, @"You can't change the properties of a locked iWork item."); return NO; }
    if (_part == IWSPlotAreaFill && ![[IWSChartOfInfo([_container info]) chartType] supportsBackgroundFill]) { IWSFail(errAEEventFailed, @"A 3D chart has no plot area fill."); return NO; }
    return YES;
}

- (id)iwsDefaultFillOfKind:(long long)kind
{
    return IWSChartMenuFill(kind, [[self iwsDocumentRoot] theme], 0, _part == IWSPlotAreaFill);
}

// Giving data symbols a fill, as the Fill menu does, stops them using the
// colors of the series.
- (void)iwsSetFill:(id)fill
{
    id owner = [self iws_owner];
    if (_part != IWSSymbolFill) { IWSChartSetValue(owner, fill, [self iws_property]); return; }
    IWSChartSetValues(owner, @{ @(TSCHChartSeriesSymbolFill): fill ?: [NSNull null], @(TSCHChartSeriesSymbolFillUseSeriesFill): @NO, @(TSCHChartSeriesSymbolFillUseSeriesStroke): @NO });
}

- (id)scriptFillColor
{
    id fill = [self iwsFill];
    if (![fill isKindOfClass:NSClassFromString(@"TSDColorFill")]) return nil;
    NSColor *color = IWSColorFromModel([fill color]);
    return [color alphaComponent] > 0 ? [color colorWithAlphaComponent:1.0] : nil;
}

- (void)setScriptFillColor:(id)color
{
    color = IWSChartNilForNull(color);
    if (color && ![color isKindOfClass:[NSColor class]]) { IWSFail(errAECoercionFail, @"Fill color must be a color or missing value."); return; }
    if (![self iwsCanChangeFill]) return;
    [self iwsSetFill:color ? [NSClassFromString(@"TSDColorFill") colorWithColor:IWSModelColor([color colorWithAlphaComponent:1.0])] : nil];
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

// Where a chart laid out with a body of that size has its area (the body
// with its axes and their labels) and its body.
static BOOL IWSGetChartArea(id chart, CGSize bodySize, CGRect *area, CGRect *body)
{
    id layout = [NSClassFromString(@"TSCHChartLayout") chartLayoutWithChartInfo:chart];
    if (!layout) return NO;
    [layout layoutForChartBodySize:bodySize];
    *area = [layout chartAreaFrame];
    *body = [layout chartBodyFrame];
    return !CGRectIsEmpty(*area) && !CGRectIsEmpty(*body);
}

// The legend's frame for a chart whose body is given another size, as when
// the chart is resized with its handles or the Arrange inspector: the
// legend keeps its place and size in proportion to the chart's area. Its
// offset is from the middle of the body, which isn't the middle of the area
// when the axes have labels on one side.
static CGRect IWSLegendFrameForChartSize(id info, CGSize newSize)
{
    id chart = IWSChartOfInfo(info);
    id legend = [chart legend];
    CGRect old = { [legend legendOffset], [legend legendSize] };
    CGSize oldSize = [[info geometry] size];
    CGRect oldArea, oldBody, newArea, newBody;
    if (!IWSGetChartArea(chart, oldSize, &oldArea, &oldBody) || !IWSGetChartArea(chart, newSize, &newArea, &newBody)) {
        return [chart resizedLegendFrame:old oldChartSize:oldSize newChartSize:newSize];
    }
    CGRect inArea = old;
    inArea.origin.x += CGRectGetMidX(oldBody) - CGRectGetMidX(oldArea);
    inArea.origin.y += CGRectGetMidY(oldBody) - CGRectGetMidY(oldArea);
    CGRect frame = [chart resizedLegendFrame:inArea oldChartSize:oldArea.size newChartSize:newArea.size];
    frame.origin.x += CGRectGetMidX(newArea) - CGRectGetMidX(newBody);
    frame.origin.y += CGRectGetMidY(newArea) - CGRectGetMidY(newBody);
    return frame;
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

// The Arrange inspector's Width and Height of a chart, without selecting
// it: the size of its frame, title, labels and legend and all, with its top
// left corner where it was. The legend goes along as when the chart is
// dragged to another size. A negative width or height stays as it is.
//
// A chart whose proportions are constrained (always so for a pie chart,
// whose pie fits the smaller side of its frame) keeps them: the other side
// changes in step, as it does in the inspector. Given only one side, a pie
// would otherwise never grow.
void IWSResizeChart(id info, CGFloat width, CGFloat height)
{
    CGRect frame = [info visibleBoundsForPositioning];
    if ([info aspectRatioLocked] && frame.size.width > 0 && frame.size.height > 0) {
        if (width >= 0 && height < 0) height = frame.size.height * width / frame.size.width;
        else if (height >= 0 && width < 0) width = frame.size.width * height / frame.size.height;
    }
    if (width >= 0) frame.size.width = width;
    if (height >= 0) frame.size.height = height;
    IWSPerformGrouped(IWSDocumentRoot(info), ^{
        IWSSetChartFrame(info, frame);
    });
}

static void IWSSetChartProperties(NSScriptCommand *command, id chart, NSMutableDictionary *properties, NSArray *keys)
{
    for (NSString *key in keys) {
        id value = properties[key];
        if (value && [command scriptErrorNumber] == noErr) [chart setValue:[chart coerceValue:value forKey:key] forKey:key];
    }
    [properties removeObjectsForKeys:keys];
}

// Puts a new chart or table into a slide, sheet or page where iWork's own
// "make" would, without selecting it (Drawables.m).
static void IWSInsertNewInfo(id container, id info)
{
    IWSPlaceNewItems(container, @[info]);
    IWSInsertItems(container, @[info]);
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
// it is given some, and so does this; cells that give the chart no values
// are an error here, not a chart of sample data.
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
    if ([ranges count] && !IWSChartLinkedMediator(IWSChartOfInfo(info))) return IWSChartFailNoValues();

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
    // In Pages the chart is put in the text, or anchored to it, once it has
    // its frame on the page: the frame of one that moves with the text is
    // where its anchor puts it, and a new frame in the model is lost.
    id placement = properties[@"scriptPlacement"];
    [properties removeObjectForKey:@"scriptPlacement"];
    if ([properties count] && [command scriptErrorNumber] == noErr) [chart setScriptingProperties:properties];
    if (hasFrame && [command scriptErrorNumber] == noErr && IWSGetChartFrame(&frame, info, layout)) IWSSetChartFrame(info, frame);
    IWSSetChartProperties(command, chart, layout, IWSChartLegendKeys());
    if (placement && [command scriptErrorNumber] == noErr) [chart setScriptingProperties:@{@"scriptPlacement": placement}];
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
    if (!storage) { IWSFail(errAEEventFailed, @"The chart can't show those cells."); return; }
    if (![[storage formulaListForType:IWSFormulasData] count]) { IWSChartFailNoValues(); return; }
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

// The background of the whole chart has the other fills as well
// (IWSFillScripting); a clear color is none, as for background color. The
// Background pane of the inspector fills the plot area, inside the axes.
- (id)iwsFill
{
    id fill = IWSChartValue([self iws_chart], TSCHChartInfoBackgroundFill);
    BOOL clear = [fill isKindOfClass:NSClassFromString(@"TSDColorFill")] && [IWSColorFromModel([fill color]) alphaComponent] == 0;
    return clear ? nil : fill;
}

- (BOOL)iwsCanChangeFill
{
    if (![self isLocked]) return YES;
    IWSFail(errAEEventFailed, @"You can't change the properties of a locked iWork item.");
    return NO;
}

- (void)iwsSetFill:(id)fill
{
    IWSChartSetValue([self iws_chart], fill, TSCHChartInfoBackgroundFill);
}

- (id)scriptPlotAreaFill
{
    return [[[self iws_chart] chartType] supportsBackgroundFill] ? [IWSChartFill fillOfPart:IWSPlotAreaFill container:self] : nil;
}

// Chart Colors: a set of fills for all the series at once, in one step, as
// choosing one in the menu's popover does. Reading gives the set whose
// fills the series have, by its name.
- (id)iws_fillSetOfKind:(int)kind
{
    return [IWSChartFillSet([self iws_chart], kind) identifier];
}

- (void)iws_applyFillSetOfKind:(int)kind value:(id)value
{
    id set = IWSFillSetNamed(kind, value);
    if (!set) { IWSFailFillSetName(kind); return; }
    if (![self iwsCanChangeFill]) return;
    id chart = [self iws_chart];
    id root = IWSDocumentRoot(chart);
    id command = [set commandToApplyToChart:chart context:[root context]];
    if (!command) { IWSFail(errAEEventFailed, @"These chart colors can't be given to this chart."); return; }
    IWSEnqueue(root, command);
}

- (id)scriptChartColors { return [self iws_fillSetOfKind:IWSColorSets]; }
- (id)scriptChartImages { return [self iws_fillSetOfKind:IWSImageSets]; }
- (id)scriptChartTextures { return [self iws_fillSetOfKind:IWSTextureSets]; }
- (void)setScriptChartColors:(id)value { [self iws_applyFillSetOfKind:IWSColorSets value:value]; }
- (void)setScriptChartImages:(id)value { [self iws_applyFillSetOfKind:IWSImageSets value:value]; }
- (void)setScriptChartTextures:(id)value { [self iws_applyFillSetOfKind:IWSTextureSets value:value]; }

// The opacity of the plot area's fill, in percent: a chart style can give
// it one, though the Format inspector has no control for it.
- (id)scriptPlotAreaOpacity
{
    id chart = [self iws_chart];
    if (![[chart chartType] supportsBackgroundFill]) return nil;
    return @(lround([chart floatValueForProperty:TSCHChartInfoGridBackgroundOpacity defaultValue:1] * 100));
}

- (void)setScriptPlotAreaOpacity:(id)value
{
    if (!IWSChartIsNumber(value, 0, 100)) { IWSFail(errAEEventFailed, @"An opacity is a percentage from 0 to 100."); return; }
    id chart = [self iws_chart];
    if (![[chart chartType] supportsBackgroundFill]) { IWSFail(errAEEventFailed, @"A 3D chart has no plot area fill."); return; }
    IWSChartSetValue(chart, @([value floatValue] / 100), TSCHChartInfoGridBackgroundOpacity);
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

// The border of the chart: its line, as the stroke of an item. A chart
// without a border has no stroke; setting the color, the width or the kind
// of line shows the border, and setting no stroke or a width of 0 hides it.
- (id)scriptStrokeColor { return [self scriptBorderShowing] ? IWSChartStrokeColor([self iws_chart], TSCHChartInfoBorderStroke) : nil; }
- (double)scriptStrokeWidth { return [self scriptBorderShowing] ? IWSChartStrokeWidth([self iws_chart], TSCHChartInfoBorderStroke) : 0; }
- (id)scriptStrokeType { return [self scriptBorderShowing] ? IWSChartStrokeType([self iws_chart], TSCHChartInfoBorderStroke) : @((FourCharCode)'noST'); }

// Changes the border's line and shows it (or hides it, for no line) in one
// step.
- (void)iws_changeBorder:(void (^)(id chart))change
{
    id chart = [self iws_chart];
    IWSPerformGrouped(IWSDocumentRoot(chart), ^{
        change(chart);
        if ([[NSScriptCommand currentCommand] scriptErrorNumber]) return;
        BOOL showing = IWSChartStroke(chart, TSCHChartInfoBorderStroke) != nil;
        if (showing != [self scriptBorderShowing]) IWSChartSetValue(chart, @(showing), TSCHChartInfoShowBorder);
    });
}

- (void)setScriptStrokeColor:(id)color { [self iws_changeBorder:^(id chart) { IWSSetChartStrokeColor(chart, TSCHChartInfoBorderStroke, color); }]; }
- (void)setScriptStrokeWidth:(id)width { [self iws_changeBorder:^(id chart) { IWSSetChartStrokeWidth(chart, TSCHChartInfoBorderStroke, width); }]; }
- (void)setScriptStrokeType:(id)value { [self iws_changeBorder:^(id chart) { IWSSetChartStrokeType(chart, TSCHChartInfoBorderStroke, value); }]; }

// Whether the shadows of the series are cast as one (Grouped in the Shadow
// menu) or each by its series (Individual Series).
- (id)scriptGroupedShadows
{
    id chart = [self iws_chart];
    return [[chart chartType] supportsGroupedShadows] ? @(IWSChartFlag(chart, TSCHChartInfoCombineLayers)) : nil;
}

- (void)setScriptGroupedShadows:(id)value
{
    if (![value isKindOfClass:[NSNumber class]]) { IWSFail(errAECoercionFail, @"Not true or false."); return; }
    if (![[[self iws_chart] chartType] supportsGroupedShadows]) { IWSFail(errAEEventFailed, @"The shadows of this chart can't be grouped."); return; }
    IWSChartSetValue([self iws_chart], @([value boolValue]), TSCHChartInfoCombineLayers);
}

#pragma mark Pie charts and interactive charts

// The angle a pie is turned by, in degrees (Rotation Angle).
- (id)scriptPieRotation
{
    id chart = [self iws_chart];
    return [[chart chartType] isPie] ? @([chart floatValueForProperty:TSCHChartInfoPieStartAngle defaultValue:0]) : nil;
}

- (void)setScriptPieRotation:(id)value
{
    if (!IWSChartIsNumber(value, 0, 360)) { IWSFail(errAEEventFailed, @"The rotation of a pie is a number of degrees from 0 to 360."); return; }
    if (![[[self iws_chart] chartType] isPie]) { IWSFail(errAEEventFailed, @"Only a pie chart has a pie rotation."); return; }
    IWSChartSetValue([self iws_chart], @((float)fmod([value doubleValue], 360)), TSCHChartInfoPieStartAngle);
}

// Where an interactive chart shows the name of the set of data it shows
// (TSCHChartInfoDataSetNameLocation: 0 below the chart, 1 above it), and
// with which control a reader changes the set (0 a slider and buttons, 1
// buttons only).
static const FourCharCode IWSDataSetNameLocationCodes[] = { 'avbt', 'avtp' };
static const FourCharCode IWSControlTypeCodes[] = { 'IIsb', 'IIbo' };

- (BOOL)iws_isInteractive
{
    return [[[self iws_chart] chartType] isMultiData];
}

- (id)scriptDataSetNameLocation
{
    if (![self iws_isInteractive]) return nil;
    return @(IWSDataSetNameLocationCodes[[[self iws_chart] intValueForProperty:TSCHChartInfoDataSetNameLocation defaultValue:0] == 1]);
}

- (id)scriptControlType
{
    if (![self iws_isInteractive]) return nil;
    return @(IWSControlTypeCodes[[[self iws_chart] intValueForProperty:TSCHChartInfoMultiDataControlType defaultValue:0] == 1]);
}

- (void)iws_setInteractiveValue:(id)value codes:(const FourCharCode *)codes property:(int)property message:(NSString *)message
{
    int index = IWSChartIndexOfCode(value, codes, 2);
    if (index < 0) { IWSFail(errAECoercionFail, @"%@", message); return; }
    if (![self iws_isInteractive]) { IWSFail(errAEEventFailed, @"Only an interactive chart shows one set of data at a time."); return; }
    IWSChartSetValue([self iws_chart], @(index), property);
}

- (void)setScriptDataSetNameLocation:(id)value { [self iws_setInteractiveValue:value codes:IWSDataSetNameLocationCodes property:TSCHChartInfoDataSetNameLocation message:@"The name of the data set is at the top or at the bottom."]; }
- (void)setScriptControlType:(id)value { [self iws_setInteractiveValue:value codes:IWSControlTypeCodes property:TSCHChartInfoMultiDataControlType message:@"The control is a slider and buttons, or buttons only."]; }

- (id)scriptDataSetNameFont { return [self iws_isInteractive] ? IWSChartFont([self iws_chart], [self iws_chart], TSCHChartInfoDataSetNameParagraphStyleIndex) : nil; }

- (void)setScriptDataSetNameFont:(id)value
{
    if (![self iws_isInteractive]) { IWSFail(errAEEventFailed, @"Only an interactive chart shows the name of its data set."); return; }
    IWSSetChartFont([self iws_chart], [self iws_chart], TSCHChartInfoDataSetNameParagraphStyleIndex, value);
}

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
// is then. The chart is around its legend and begins where its line does,
// so the legend can't go above it or to its left: the chart would only
// grow, and its body move away, as far as the legend was asked to.
- (void)iws_setLegendFrame:(CGRect)frame
{
    id info = [self info], root = IWSDocumentRoot(info);
    CGPoint first = CGPointZero;
    BOOL inText = [info owningAttachmentNoRecurse] && [self iws_getPlace:&first body:NULL];
    if (inText && (frame.origin.x < first.x - 0.5 || frame.origin.y < first.y - 0.5)) {
        IWSFail(errAEEventFailed, @"A chart in the text begins where its line does and is around its legend: the legend can't go above the chart or to its left.");
        return;
    }
    IWSPerformGrouped(root, ^{
        double distance = HUGE_VAL;
        for (int round = 0; round < 4; round++) {
            if (round > 0 && !inText) break;
            CGRect now = [self iws_legendFrame];
            CGPoint place = first;
            if (inText) [self iws_getPlace:&place body:NULL];
            CGPoint target = CGPointMake(frame.origin.x + place.x - first.x, frame.origin.y + place.y - first.y);
            // Each round brings the legend nearer, or it is as near as it gets.
            double away = MAX(fabs(now.origin.x - target.x), fabs(now.origin.y - target.y));
            if (round > 0 && (away < 0.5 || away >= distance)) break;
            distance = away;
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

// In Numbers a chart can leave out the cells of hidden rows and columns of
// its tables, as it does at first (the Chart inspector's Hidden Data).
- (BOOL)scriptHiddenDataIncluded
{
    return IWSChartFormulaMediator([self iws_chart]) && !IWSChartFlag([self iws_chart], TSCHChartInfoSkipHiddenData);
}

- (void)setScriptHiddenDataIncluded:(BOOL)flag
{
    if (!IWSChartFormulaMediator([self iws_chart])) { IWSFail(errAEEventFailed, @"Only in Numbers does a chart show the cells of tables, which can be hidden."); return; }
    IWSChartSetValue([self iws_chart], @(!flag), TSCHChartInfoSkipHiddenData);
}

#pragma mark Text

- (id)scriptTitleFont { return IWSChartFont([self iws_chart], [self iws_chart], TSCHChartInfoTitleParagraphStyleIndex); }
- (id)scriptLegendFont { return IWSChartFont([self iws_chart], [[self iws_chart] legend], TSCHLegendModelLabelParagraphStyleIndex); }
- (void)setScriptTitleFont:(id)value { IWSSetChartFont([self iws_chart], [self iws_chart], TSCHChartInfoTitleParagraphStyleIndex, value); }
- (void)setScriptLegendFont:(id)value { IWSSetChartFont([self iws_chart], [[self iws_chart] legend], TSCHLegendModelLabelParagraphStyleIndex, value); }

#pragma mark The legend's looks

// The line around the legend, its fill (a color here) and its shadow.
- (id)scriptLegendStrokeColor { return IWSChartStrokeColor([[self iws_chart] legend], TSCHLegendModelStroke); }
- (double)scriptLegendStrokeWidth { return IWSChartStrokeWidth([[self iws_chart] legend], TSCHLegendModelStroke); }
- (id)scriptLegendStrokeType { return IWSChartStrokeType([[self iws_chart] legend], TSCHLegendModelStroke); }
- (void)setScriptLegendStrokeColor:(id)color { IWSSetChartStrokeColor([[self iws_chart] legend], TSCHLegendModelStroke, color); }
- (void)setScriptLegendStrokeWidth:(id)width { IWSSetChartStrokeWidth([[self iws_chart] legend], TSCHLegendModelStroke, width); }
- (void)setScriptLegendStrokeType:(id)value { IWSSetChartStrokeType([[self iws_chart] legend], TSCHLegendModelStroke, value); }

- (id)scriptLegendBackgroundColor
{
    id fill = IWSChartValue([[self iws_chart] legend], TSCHLegendModelFill);
    if (![fill isKindOfClass:NSClassFromString(@"TSDColorFill")]) return nil;
    NSColor *color = IWSColorFromModel([fill color]);
    return [color alphaComponent] > 0 ? [color colorWithAlphaComponent:1.0] : nil;
}

- (void)setScriptLegendBackgroundColor:(id)color
{
    color = IWSChartNilForNull(color);
    if (color && ![color isKindOfClass:[NSColor class]]) { IWSFail(errAECoercionFail, @"The background color of the legend must be a color or missing value."); return; }
    id fill = color ? [NSClassFromString(@"TSDColorFill") colorWithColor:IWSModelColor([color colorWithAlphaComponent:1.0])] : nil;
    IWSChartSetValue([[self iws_chart] legend], fill, TSCHLegendModelFill);
}

- (id)scriptLegendFill { return [IWSChartFill fillOfPart:IWSLegendFill container:self]; }

// The opacity of the whole legend (its fill, line and text), in percent.
// The Legend pane has no control for it; Paste Style gives the legend the
// opacity of a shape.
- (NSInteger)scriptLegendOpacity
{
    return lround([[[self iws_chart] legend] floatValueForProperty:TSCHLegendModelOpacity defaultValue:1] * 100);
}

- (void)setScriptLegendOpacity:(id)value
{
    if (!IWSChartIsNumber(value, 0, 100)) { IWSFail(errAEEventFailed, @"An opacity is a percentage from 0 to 100."); return; }
    IWSChartSetValue([[self iws_chart] legend], @([value floatValue] / 100), TSCHLegendModelOpacity);
}

- (id)scriptLegendShadow { return IWSChartShadowRecord(IWSChartShadow([[self iws_chart] legend], TSCHLegendModelShadow)); }
- (void)setScriptLegendShadow:(id)value { IWSSetChartShadow([[self iws_chart] legend], TSCHLegendModelShadow, value); }

// The Chart inspector has no one size for the chart's text, but buttons
// that make all of it larger or smaller in proportion. To a script the size
// is that of the legend's text, and setting it scales all the rest alike.
- (id)scriptFontSize
{
    id chart = [self iws_chart];
    id style = IWSChartParagraphStyle(chart, [chart legend], TSCHLegendModelLabelParagraphStyleIndex);
    return style ? @(round([style floatValueForProperty:TSWPFontSize] * 100) / 100) : nil;
}

- (void)setScriptFontSize:(id)size
{
    if (!IWSChartIsNumber(size, 1, 2000)) { IWSFail(errAEEventFailed, @"The font size must be a number of points, 1 or more."); return; }
    double current = [[self scriptFontSize] doubleValue];
    if (current <= 0) { IWSFail(errAEEventFailed, @"The text of this chart can't be scaled."); return; }
    if (fabs([size doubleValue] - current) < 0.005) return;
    id command = [[self iws_chart] commandToScaleAllChartFontsBy:[size doubleValue] / current];
    if (!command) { IWSFail(errAEEventFailed, @"The text of this chart can't be scaled."); return; }
    IWSEnqueue(IWSDocumentRoot([self info]), command);
}

#pragma mark 3D

// A 3D chart is a scene, with a depth, a rotation and a lighting of its own,
// and for bars and columns a shape and beveled edges: the controls of the
// Chart inspector's 3D Scene, which change the chart's properties.
- (id)iws_3DChartType
{
    id chartType = [[self iws_chart] chartType];
    return [chartType isKindOfClass:NSClassFromString(@"TSCH3DChartType")] ? chartType : nil;
}

- (id)iws_3DChartToChange
{
    if (![self iws_3DChartType]) return IWSFail(errAEEventFailed, @"Only a 3D chart has that.");
    return [self iws_chart];
}

// The depth is the slider's, from 0 to 100% of the range of depths the
// chart type allows. The chart's 3D scale has it as the ratio of the depth
// of the scene (z) to its width or height.
- (id)scriptDepth
{
    id chartType = [self iws_3DChartType];
    id scale = IWSChartValue([self iws_chart], TSCHChartInfo3DScale);
    if (!chartType || ![scale isKindOfClass:NSClassFromString(@"TSCH3DVector")]) return nil;
    double minimum = [chartType minDepthRatio], maximum = [chartType maxDepthRatio];
    double base = [(id <TSCH3DVector>)scale valueForDimension:[chartType depthRatioDimension]];
    if (maximum <= minimum || base <= 0) return nil;
    double ratio = MIN(MAX([scale z] / base, minimum), maximum);
    return @(round((ratio - minimum) / (maximum - minimum) * 10000) / 100);
}

// The chart's frame stays as it is, and the scene is fitted to it. The
// depth of cylinders follows their width.
- (void)setScriptDepth:(id)value
{
    if (!IWSChartIsNumber(value, 0, 100)) { IWSFail(errAEEventFailed, @"The depth of a 3D chart is a percentage from 0 to 100."); return; }
    id chart = [self iws_3DChartToChange];
    if (!chart) return;
    if ([[self scriptBarShape] isEqual:@((FourCharCode)'IBcy')]) { IWSFail(errAEEventFailed, @"The depth of cylinders follows their width."); return; }
    id chartType = [self iws_3DChartType];
    id scale = IWSChartValue(chart, TSCHChartInfo3DScale);
    double minimum = [chartType minDepthRatio], maximum = [chartType maxDepthRatio];
    double base = [scale isKindOfClass:NSClassFromString(@"TSCH3DVector")] ? [(id <TSCH3DVector>)scale valueForDimension:[chartType depthRatioDimension]] : 0;
    if (maximum <= minimum || base <= 0) { IWSFail(errAEEventFailed, @"The depth of this chart can't be changed."); return; }
    float depth = base * (minimum + [value doubleValue] / 100 * (maximum - minimum));
    id newScale = [[NSClassFromString(@"TSCH3DVector") alloc] initWithX:[scale x] y:[scale y] z:depth w:depth];
    IWSChartSetValue(chart, newScale, TSCHChartInfo3DScale);
}

// The rotation is in degrees: about the horizontal axis (x, how far the
// chart is tipped toward the viewer) and about the vertical one (y, how far
// it is turned to the side), each within the limits of the chart type.
- (id)iws_rotation:(BOOL)y
{
    if (![self iws_3DChartType]) return nil;
    id rotation = [[self iws_chart] clamped3DRotationPropertyObject];
    if (![rotation isKindOfClass:NSClassFromString(@"TSCH3DVector")]) return nil;
    return @(round((y ? [rotation y] : [rotation x]) * 100) / 100);
}

- (void)iws_setRotation:(id)value y:(BOOL)y
{
    id chart = [self iws_3DChartToChange];
    if (!chart) return;
    id chartType = [self iws_3DChartType];
    double minimum = y ? [chartType rotation3DMinY] : [chartType rotation3DMinX], maximum = y ? [chartType rotation3DMaxY] : [chartType rotation3DMaxX];
    if (!IWSChartIsNumber(value, minimum, maximum)) { IWSFail(errAEEventFailed, @"The %@ rotation of this chart is a number of degrees from %g to %g.", y ? @"y" : @"x", minimum, maximum); return; }
    id rotation = [chart clamped3DRotationPropertyObject];
    float x = y ? [rotation x] : [value floatValue], newY = y ? [value floatValue] : [rotation y];
    id newRotation = [[NSClassFromString(@"TSCH3DVector") alloc] initWithX:x y:newY z:[rotation z] w:[rotation w]];
    IWSChartSetValue(chart, newRotation, TSCHChartInfo3DRotation);
}

- (id)scriptXRotation { return [self iws_rotation:NO]; }
- (id)scriptYRotation { return [self iws_rotation:YES]; }
- (void)setScriptXRotation:(id)value { [self iws_setRotation:value y:NO]; }
- (void)setScriptYRotation:(id)value { [self iws_setRotation:value y:YES]; }

// The lighting styles, by the names of the model's lighting packages.
static NSDictionary *IWSLightingNames(void)
{
    return @{@((FourCharCode)'ILdf'): @"Default", @((FourCharCode)'ILgl'): @"Glossy", @((FourCharCode)'ILmc'): @"Medium Center", @((FourCharCode)'ILml'): @"Medium Left",
             @((FourCharCode)'ILmr'): @"Medium Right", @((FourCharCode)'ILsf'): @"Soft Fill", @((FourCharCode)'ILsl'): @"Soft Light"};
}

- (id)scriptLighting
{
    if (![self iws_3DChartType]) return nil;
    id package = IWSChartValue([self iws_chart], TSCHChartInfo3DLightingPackage);
    NSString *name = [package respondsToSelector:@selector(name)] ? [package name] : nil;
    return name ? [[IWSLightingNames() allKeysForObject:name] firstObject] : nil;
}

- (void)setScriptLighting:(id)value
{
    NSString *name = [value isKindOfClass:[NSNumber class]] ? IWSLightingNames()[value] : nil;
    id package = name ? [NSClassFromString(@"TSCH3DLightingPackage") packageFromName:name] : nil;
    if (!package) { IWSFail(errAECoercionFail, @"Not a lighting style."); return; }
    id chart = [self iws_3DChartToChange];
    if (chart) IWSChartSetValue(chart, package, TSCHChartInfo3DLightingPackage);
}

// The bars of a 3D bar or column chart are boxes (0) or cylinders (1).
- (BOOL)iws_hasBarShape
{
    FourCharCode code = IWSCodeForChartType([[self iws_chart] chartType]);
    return code == 'I3cl' || code == 'I3sc' || code == 'I3br' || code == 'I3sb';
}

- (id)scriptBarShape
{
    if (![self iws_hasBarShape]) return nil;
    return @([[self iws_chart] intValueForProperty:TSCHChartInfo3DBarShape defaultValue:0] == 1 ? (FourCharCode)'IBcy' : (FourCharCode)'IBrc');
}

- (void)setScriptBarShape:(id)value
{
    FourCharCode code = [value isKindOfClass:[NSNumber class]] ? [value unsignedIntValue] : 0;
    if (code != 'IBrc' && code != 'IBcy') { IWSFail(errAECoercionFail, @"The bars of a 3D chart have the rectangle shape or the cylinder shape."); return; }
    if (![self iws_hasBarShape]) { IWSFail(errAEEventFailed, @"Only a 3D bar or column chart has a bar shape."); return; }
    IWSChartSetValue([self iws_chart], @(code == 'IBcy' ? 1 : 0), TSCHChartInfo3DBarShape);
}

- (BOOL)scriptBeveledEdges { return [self iws_3DChartType] && IWSChartFlag([self iws_chart], TSCHChartInfo3DBevelEdges); }

- (void)setScriptBeveledEdges:(BOOL)flag
{
    id chart = [self iws_3DChartToChange];
    if (!chart) return;
    if (![[self iws_3DChartType] supportsBevels]) { IWSFail(errAEEventFailed, @"Only 3D stacked bar, stacked column and pie charts have beveled edges."); return; }
    IWSChartSetValue(chart, @(flag), TSCHChartInfo3DBevelEdges);
}

// The gap between the series of a 3D chart, front to back, as a percentage
// of their depth.
- (id)scriptDepthGap
{
    if (![self iws_3DChartType]) return nil;
    return @(round([[self iws_chart] floatValueForProperty:TSCHChartInfo3DInterSetDepthGap defaultValue:0] * 10000) / 100);
}

- (void)setScriptDepthGap:(id)value
{
    if (!IWSChartIsNumber(value, 0, 1000)) { IWSFail(errAEEventFailed, @"The depth gap of a 3D chart is a percentage from 0 to 1000."); return; }
    id chart = [self iws_3DChartToChange];
    if (chart) IWSChartSetValue(chart, @([value floatValue] / 100), TSCHChartInfo3DInterSetDepthGap);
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
    IWSAddFillProperties("TMAScriptChartInfoProxy");
    IWSAddFillProperties("IWSChartSeries");
    IWSAddFillProperties("IWSChartFill");
    IWSRegisterCreator('ICsr', ^id(NSCreateCommand *command, id container) { return IWSMakeChartSeries(command, container); });
    IWSRegisterCommandHandler([NSDeleteCommand class], ^BOOL(id command) { return IWSDeleteChartSeries(command); });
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
