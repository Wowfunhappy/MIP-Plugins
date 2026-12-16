//
//  Numbers.m
//  What is particular to Numbers: sheets.
//
//  Numbers' own dictionary can make, rename and delete sheets. This adds
//  duplicating and moving them, making one at a given place, and the page
//  settings of a sheet.
//
//  It adds the selection of a document: the cells, the items or the text
//  that are selected in its window, to read and to set. And it keeps the
//  window on its sheet, with its selection, when a script sets the size of
//  an item of another sheet.
//
//  It also adds the rules of a table's filter, which only Numbers has: they
//  can be read, switched on and off and deleted, a rule of the Quick Filter's
//  kind can be made, and a row tells whether the filter hides it. (Rules of
//  the other kinds are made in the Sort & Filter pane.)
//
//  Sheets come and go through the tab bar's controller
//  (TNMacTabNavigatorViewController), as they do for Numbers' own scripting;
//  the order of the sheets is changed with the command that dragging a tab
//  uses.
//

#import "iWorkScripting.h"

static NSArray *IWSSheets(id document)
{
    return [[document documentRoot] sheets];
}

static NSScriptObjectSpecifier *IWSSheetSpecifier(id document, id sheet)
{
    NSUInteger index = [IWSSheets(document) indexOfObject:sheet];
    if (index == NSNotFound) return nil;
    return [[[document scriptAllSheets] objectAtIndex:index] objectSpecifier];
}

static id IWSNewSheet(id document, NSArray *sheetsBefore)
{
    for (id sheet in IWSSheets(document)) if (![sheetsBefore containsObject:sheet]) return sheet;
    return nil;
}

// index is where the sheet would be inserted if it weren't there already.
static void IWSMoveSheet(id document, id sheet, NSUInteger index)
{
    id documentRoot = [document documentRoot];
    NSUInteger source = [IWSSheets(document) indexOfObject:sheet];
    if (source == NSNotFound) return;
    if (index > source) index--;
    if (index == source) return;
    IWSEnqueue(documentRoot, [[NSClassFromString(@"TNCommandDocumentReorderSheet") alloc] initWithDocumentRoot:documentRoot sheet:sheet sourceIndex:source destIndex:index context:[documentRoot context]]);
}

#pragma mark - Sheets

@interface IWSNumbersSheet : NSObject
@end

@implementation IWSNumbersSheet

#pragma mark Page settings

// With auto fit the model has no scale of its own (-1).
- (id)scriptContentScale
{
    double scale = [[self sheet] contentScale];
    return scale > 0 ? @(round(scale * 10000) / 100) : nil;
}

- (void)setScriptContentScale:(id)value
{
    double percent = [value isKindOfClass:[NSNumber class]] ? [value doubleValue] : 0;
    if (!(percent >= 1 && percent <= 1000)) {
        IWSFail(errAECoercionFail, @"The content scale must be a percentage between 1 and 1000.");
        return;
    }
    id sheet = [self sheet];
    IWSEnqueue(IWSDocumentRoot(sheet), [[NSClassFromString(@"TNCommandSetContentScale") alloc] initWithSheet:sheet newContentScale:percent / 100 coalescable:NO context:[sheet context]]);
}

- (id)scriptPageOrientation
{
    return @([[self sheet] inPortraitPageOrientation] ? 'NsPo' : 'NsLa');
}

- (void)setScriptPageOrientation:(id)code
{
    FourCharCode orientation = [code unsignedIntValue];
    if (orientation != 'NsPo' && orientation != 'NsLa') {
        IWSFail(errAECoercionFail, @"Not a page orientation.");
        return;
    }
    id sheet = [self sheet];
    if ((orientation == 'NsPo') == [sheet inPortraitPageOrientation]) return;
    IWSEnqueue(IWSDocumentRoot(sheet), [[NSClassFromString(@"TNCommandSetPageOrientation") alloc] initWithSheet:sheet portraitOrientationBool:orientation == 'NsPo' context:[sheet context]]);
}

- (BOOL)scriptAutoFit
{
    return [[self sheet] isAutofitOn];
}

// The command switches it on or off.
- (void)setScriptAutoFit:(BOOL)flag
{
    id sheet = [self sheet];
    if (flag == [sheet isAutofitOn]) return;
    IWSEnqueue(IWSDocumentRoot(sheet), [[NSClassFromString(@"TNCommandSetAutofitValue") alloc] initWithSheet:sheet context:[sheet context]]);
}

+ (void)load
{
    IWSAddMethods("IWSNumbersSheet", "TNSheetScriptInfoProxy");
}

@end

#pragma mark - Documents

@interface IWSNumbersDocument : NSObject
@end

@implementation IWSNumbersDocument

// Without this the specifiers Cocoa makes for sheets it has moved or
// duplicated have no container class, and the commands answer nothing.
- (NSClassDescription *)classDescription
{
    return [NSScriptClassDescription classDescriptionForClass:[self class]];
}

// make new sheet [at …]
// Numbers puts a new sheet after the active one, and makes it the active
// one. So to make it at a place, the sheet before that place is made active
// first. A new first sheet is made second, and the first moved behind it:
// moving the new sheet itself would be simpler, but the tab bar can't follow
// when the two are undone together.
- (id)scriptHandleCreateCommand:(NSScriptCommand *)command
{
    NSArray *before = [IWSSheets(self) copy];
    NSPositionalSpecifier *location = [[command evaluatedArguments] objectForKey:@"Location"];
    NSUInteger index = NSNotFound;
    if ([location isKindOfClass:[NSPositionalSpecifier class]] && [before count]) {
        [location setInsertionClassDescription:[(NSCreateCommand *)command createClassDescription]];
        [location evaluate];
        if ([location insertionContainer] == self && [location insertionIndex] >= 0) {
            index = MIN((NSUInteger)[location insertionIndex], [before count]);
            [self setScriptActiveSheet:[[self scriptAllSheets] objectAtIndex:index ? index - 1 : 0]];
        }
    }
    id documentRoot = [self documentRoot];
    IWSOpenGroup(documentRoot);
    id result = ZKOrig(id, command);
    id created = IWSNewSheet(self, before);
    if (created && index == 0 && [IWSSheets(self) indexOfObject:created] == 1) IWSMoveSheet(self, [before objectAtIndex:0], 2);
    IWSCloseGroup(documentRoot);
    return created && index != NSNotFound ? IWSSheetSpecifier(self, created) : result;
}

// duplicate sheet 1 [to end of sheets] [with properties {name:"Copy"}]
// Cocoa asks the document for the copy and then to insert it at an index.
// A sheet is copied as Duplicate in the tab's menu does it, through a
// pasteboard of its own and the command that pastes a sheet at an index, so
// the copy is among the sheets when Cocoa comes to insert it.
- (id)copyScriptingValue:(id)value forKey:(NSString *)key withProperties:(NSDictionary *)properties
{
    if (![key isEqualToString:@"scriptAllSheets"]) return ZKSuper(id, value, key, properties);
    id original = [([value isKindOfClass:[NSArray class]] ? [value lastObject] : value) sheet];
    id documentRoot = [self documentRoot];
    NSString *name = [properties objectForKey:@"scriptName"];
    if (name && (![name isKindOfClass:[NSString class]] || ![documentRoot validNameForNewSheet:name])) {
        return IWSFail(errAEEventFailed, @"The name “%@” can't be used for the sheet.", name);
    }
    NSUInteger index = [IWSSheets(self) indexOfObject:original] + 1;
    NSPositionalSpecifier *location = [[[NSScriptCommand currentCommand] evaluatedArguments] objectForKey:@"ToLocation"];
    if ([location isKindOfClass:[NSPositionalSpecifier class]] && [location insertionContainer] == self && [location insertionIndex] >= 0) {
        index = MIN((NSUInteger)[location insertionIndex], [IWSSheets(self) count]);
    }

    id pasteboards = [documentRoot pasteboardController];
    id pasteboard = [NSClassFromString(@"TSPPasteboard") pasteboardWithUniqueName];
    [pasteboards copySheet:original toPasteboard:pasteboard];
    id copy = [pasteboards hasSheetOnPasteboard:pasteboard] ? [pasteboards sheetFromPasteboard:pasteboard] : nil;
    if (!copy) return IWSFail(errAEEventFailed, @"The sheet can't be duplicated.");
    if (name) [(id <TNSheet>)copy setName:name];
    id state = [[[self p_scriptingDocumentWindowController] uiState] uiStateForSheet:original];
    IWSEnqueue(documentRoot, [[NSClassFromString(@"TNCommandPasteSheet") alloc] initWithDocumentRoot:documentRoot sheet:copy sheetUIState:[state copy] styleMapper:[pasteboards makeStyleMapper] atIndex:index]);
    NSUInteger position = [IWSSheets(self) indexOfObject:copy];
    if (position == NSNotFound) return IWSFail(errAEEventFailed, @"The sheet can't be duplicated.");
    id proxy = [[self scriptAllSheets] objectAtIndex:position];
    return [value isKindOfClass:[NSArray class]] ? @[proxy] : proxy;
}

// move sheet 3 to before sheet 1
// Cocoa removes the sheet and inserts it again. Removing it would delete it;
// it stays, and the insertion puts it in its place.
- (void)removeObjectFromScriptAllSheetsAtIndex:(NSUInteger)index
{
    if ([[NSScriptCommand currentCommand] isKindOfClass:[NSMoveCommand class]]) return;
    ZKOrig(void, index);
}

// The sheet is one of the document's, being moved or just duplicated; index
// counts the other sheets.
- (void)insertObject:(id)sheetProxy inScriptAllSheetsAtIndex:(NSUInteger)index
{
    id sheet = [sheetProxy respondsToSelector:@selector(sheet)] ? [sheetProxy sheet] : nil;
    NSUInteger source = sheet ? [IWSSheets(self) indexOfObject:sheet] : NSNotFound;
    if (source == NSNotFound) {
        IWSFail(errAEEventFailed, @"Only a sheet of the document can be put among its sheets.");
        return;
    }
    IWSMoveSheet(self, sheet, index >= source ? index + 1 : index);
}

#pragma mark Selection

// The window of a document has a stack of editors, each with a selection of
// its own kind: the canvas editor has the selected items of the sheet; with
// a table selected a table editor has its selected cells; with the text of
// a shape being edited a text editor has the selected characters. The
// selection of the document is that of the most specific of them.

// TSTTableSelectionType
enum { IWSSelectionCells = 0, IWSSelectionRows = 1, IWSSelectionColumns = 2, IWSSelectionEditingCell = 3 };

// The scripting object for a model object, with the most specific specifier
// ("shape 2 of sheet 1" rather than "iWork item 5 of sheet 1"); an item of a
// group is found in the group.
static id IWSSelectionProxy(id container, id info)
{
    for (NSString *key in @[@"scriptAllShapes", @"scriptAllTextItems", @"scriptAllLines", @"scriptAllImages", @"scriptAllGroups", @"scriptAllMovies", @"scriptAllAudioClips", @"scriptAllCharts", @"scriptAllTables", @"scriptAllItems"]) {
        for (id proxy in [container valueForKey:key]) {
            if ([proxy info] == info) return proxy;
        }
    }
    for (id group in [container scriptAllGroups]) {
        id proxy = IWSSelectionProxy(group, info);
        if (proxy) return proxy;
    }
    return nil;
}

// The rectangles that make up the selected cells of a table: one, unless
// cells that are apart are selected.
static NSArray *IWSSelectedRanges(id tableProxy, id region)
{
    Class wrapper = NSClassFromString(@"TMAScriptCellRangeWrapper");
    IWSCellRange bounds = [region boundingCellRange];
    if ([region equalsCellRange:bounds]) return @[[wrapper rangeWrapperWithTableInfoProxy:tableProxy cellRange:bounds]];
    // Runs of selected cells in each row, joined to the same run of the row above.
    NSMutableArray *ranges = [NSMutableArray array];
    for (unsigned row = bounds.origin.row; row < (unsigned)bounds.origin.row + bounds.size.rows; row++) {
        for (unsigned column = bounds.origin.column, end = bounds.origin.column + bounds.size.columns; column < end; column++) {
            if (![region containsCellID:(IWSCellID){ row, column, 0 }]) continue;
            unsigned first = column;
            while (column + 1 < end && [region containsCellID:(IWSCellID){ row, column + 1, 0 }]) column++;
            IWSCellRange run = { { row, first, 0 }, { column - first + 1, 1 } };
            NSUInteger above = [ranges indexOfObjectPassingTest:^BOOL(NSValue *value, NSUInteger index, BOOL *stop) {
                IWSCellRange other;
                [value getValue:&other];
                return other.origin.column == run.origin.column && other.size.columns == run.size.columns && (unsigned)other.origin.row + other.size.rows == row;
            }];
            if (above != NSNotFound) {
                [ranges[above] getValue:&run];
                run.size.rows++;
                [ranges replaceObjectAtIndex:above withObject:[NSValue valueWithBytes:&run objCType:@encode(IWSCellRange)]];
            } else {
                [ranges addObject:[NSValue valueWithBytes:&run objCType:@encode(IWSCellRange)]];
            }
        }
    }
    NSMutableArray *wrappers = [NSMutableArray array];
    for (NSValue *value in ranges) {
        IWSCellRange range;
        [value getValue:&range];
        [wrappers addObject:[wrapper rangeWrapperWithTableInfoProxy:tableProxy cellRange:range]];
    }
    return wrappers;
}

// "characters 7 thru 11 of object text of text item 1 of sheet 1": the
// selected text of a shape or text item. The model counts in UTF-16 units,
// scripts in characters.
static NSScriptObjectSpecifier *IWSSelectedTextSpecifier(id itemProxy, NSString *string, NSRange range)
{
    if (![itemProxy respondsToSelector:@selector(scriptObjectText)] || NSMaxRange(range) > [string length] || range.length == 0) return nil;
    __block NSInteger first = 0, count = 0;
    NSStringEnumerationOptions options = NSStringEnumerationByComposedCharacterSequences | NSStringEnumerationSubstringNotRequired;
    [string enumerateSubstringsInRange:NSMakeRange(0, NSMaxRange(range)) options:options usingBlock:^(NSString *substring, NSRange character, NSRange enclosing, BOOL *stop) {
        if (character.location < range.location) first++;
        else count++;
    }];
    if (count == 0) return nil;
    NSScriptClassDescription *itemClass = [NSScriptClassDescription classDescriptionForClass:[itemProxy class]];
    NSScriptClassDescription *textClass = [NSScriptClassDescription classDescriptionForClass:NSClassFromString(@"TMAScriptTextStorage")];
    NSScriptObjectSpecifier *text = [[NSPropertySpecifier alloc] initWithContainerClassDescription:itemClass containerSpecifier:[itemProxy objectSpecifier] key:@"scriptObjectText"];
    if (count == 1) return [[NSIndexSpecifier alloc] initWithContainerClassDescription:textClass containerSpecifier:text key:@"characters" index:first];
    // The ends are given in full ("character 7 of object text of shape 1"),
    // not relative to the text: AppleScript can't send back a range that it
    // was given with relative ends.
    NSIndexSpecifier *start = [[NSIndexSpecifier alloc] initWithContainerClassDescription:textClass containerSpecifier:text key:@"characters" index:first];
    NSIndexSpecifier *end = [[NSIndexSpecifier alloc] initWithContainerClassDescription:textClass containerSpecifier:text key:@"characters" index:first + count - 1];
    return [[NSRangeSpecifier alloc] initWithContainerClassDescription:textClass containerSpecifier:text key:@"characters" startSpecifier:start endSpecifier:end];
}

static NSAppleEventDescriptor *IWSSelectionDescriptor(NSArray *objects, BOOL asList)
{
    NSAppleEventDescriptor *list = [NSAppleEventDescriptor listDescriptor];
    for (id object in objects) {
        NSAppleEventDescriptor *descriptor = [[object isKindOfClass:[NSScriptObjectSpecifier class]] ? object : [object objectSpecifier] descriptor];
        if (descriptor) [list insertDescriptor:descriptor atIndex:0];
    }
    return !asList && [list numberOfItems] == 1 ? [list descriptorAtIndex:1] : list;
}

- (id)iws_activeSheetProxy
{
    id sheet = [[self p_scriptingDocumentWindowController] activeSheet];
    NSUInteger index = sheet ? [IWSSheets(self) indexOfObject:sheet] : NSNotFound;
    return index == NSNotFound ? nil : [[self scriptAllSheets] objectAtIndex:index];
}

// What is selected in the document's window: the selected cells of a table,
// as a range (a list of ranges, if they are apart); or the selected text of
// a shape or text item; or a list of the selected items, which is empty if
// nothing is selected. Text that is being edited without any of it selected
// gives the item it is in, and a cell that is being edited the cell.
- (id)scriptSelection
{
    id editors = [[self p_scriptingDocumentWindowController] editorController];
    id sheet = [self iws_activeSheetProxy];
    NSSet *infos = [[[editors mostSpecificCurrentEditorOfClass:NSClassFromString(@"TSDCanvasEditor")] selection] infos];
    NSMutableArray *items = [NSMutableArray array];
    // In the order of the sheet's items, from the back.
    for (id info in [[sheet sheet] childInfos]) {
        if ([infos containsObject:info]) [items addObject:IWSSelectionProxy(sheet, info) ?: [NSNull null]];
    }
    for (id info in infos) {
        id proxy = [[[sheet sheet] childInfos] containsObject:info] ? nil : IWSSelectionProxy(sheet, info);
        if (proxy) [items addObject:proxy];
    }
    [items removeObject:[NSNull null]];
    if ([items count] != 1) return IWSSelectionDescriptor(items, YES);

    id item = items[0];
    id textEditor = [editors mostSpecificCurrentEditorOfClass:NSClassFromString(@"TSWPEditingController")];
    id storage = [textEditor storage];
    if (storage && [storage parentInfo] == [item info]) {
        NSScriptObjectSpecifier *text = IWSSelectedTextSpecifier(item, [storage string], [[textEditor selection] range]);
        if (text) return [text descriptor];
    }
    id tableSelection = [item isKindOfClass:NSClassFromString(@"TMAScriptTableInfoProxy")] ? [[editors mostSpecificCurrentEditorOfClass:NSClassFromString(@"TSTTableEditor")] selection] : nil;
    id region = [tableSelection cellRegion];
    if (region && [tableSelection selectionType] <= IWSSelectionEditingCell && ![region isEmpty]) {
        return IWSSelectionDescriptor(IWSSelectedRanges(item, region), NO);
    }
    return IWSSelectionDescriptor(items, YES);
}

// What a script gave as the selection, sorted into ranges of tables, text
// and items. NO if there is anything else in it.
static BOOL IWSCollectSelection(id value, NSMutableArray *ranges, NSMutableArray *texts, NSMutableArray *items)
{
    if ([value isKindOfClass:[NSAppleEventDescriptor class]]) {
        NSAppleEventDescriptor *descriptor = value;
        if ([descriptor descriptorType] == typeAEList) {
            for (NSInteger index = 1; index <= [descriptor numberOfItems]; index++) {
                if (!IWSCollectSelection([descriptor descriptorAtIndex:index], ranges, texts, items)) return NO;
            }
            return YES;
        }
        if ([descriptor descriptorType] != typeObjectSpecifier) return NO;
        value = [NSScriptObjectSpecifier objectSpecifierWithDescriptor:descriptor];
    }
    if ([value isKindOfClass:[NSScriptObjectSpecifier class]]) {
        value = [value objectsByEvaluatingSpecifier];
        if (!value) return NO;
    }
    if ([value isKindOfClass:[NSArray class]]) {
        for (id element in value) {
            if (!IWSCollectSelection(element, ranges, texts, items)) return NO;
        }
        return YES;
    }
    BOOL isSheet = [value isKindOfClass:NSClassFromString(@"TMAScriptDrawableContainerInfoProxy")] && ![value isKindOfClass:NSClassFromString(@"TMAScriptGroupInfoProxy")];
    if ([value isKindOfClass:NSClassFromString(@"TMAScriptCellRangeWrapper")]) [ranges addObject:value];
    else if ([value isKindOfClass:NSClassFromString(@"TMAScriptTextStorage")]) [texts addObject:value];
    else if ([value isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")] && !isSheet) [items addObject:value];
    else return NO;
    return YES;
}

- (BOOL)iws_selectItems:(NSArray *)items
{
    id controller = [self p_scriptingDocumentWindowController];
    if ([items count] == 0) {
        [controller setSelection:[NSClassFromString(@"TSDCanvasSelection") emptySelection] onModel:[controller activeSheet] withFlags:0];
        return YES;
    }
    id container = [items[0] container];
    for (id item in items) {
        if ([[item container] info] != [container info]) return NO;
    }
    // iWork's own way to select an item, which shows its sheet; then the others with it.
    [items[0] becomeSelected];
    if ([items count] == 1) return YES;
    id editor = [[container interactiveCanvasControllerForInfoProxy:items[0]] canvasEditor];
    id selection = [editor canvasSelectionWithInfos:[NSSet setWithArray:[items valueForKey:@"info"]]];
    [controller setSelection:selection onModel:[[items[0] drawableContainer] modelForSelection:items[0]] withFlags:0];
    return YES;
}

- (BOOL)iws_selectRanges:(NSArray *)ranges
{
    id table = [ranges[0] tableInfoProxy];
    for (id range in ranges) {
        if ([[range tableInfoProxy] tableInfo] != [table tableInfo]) return NO;
    }
    // iWork's own way to select a range, which shows its sheet.
    [ranges[0] select];
    if ([ranges count] == 1) return YES;
    id region = nil;
    for (id range in ranges) {
        region = region ? [NSClassFromString(@"TSTCellRegion") region:region addingRange:[range cellRange]] : [NSClassFromString(@"TSTCellRegion") regionFromRange:[range cellRange]];
    }
    id tableInfo = [table tableInfo];
    id selection = [[NSClassFromString(@"TSTTableSelection") alloc] initWithTableModel:[tableInfo tableModel] cellRegion:region];
    // The flags are those of iWork's own.
    [[self p_scriptingDocumentWindowController] setSelection:selection onModel:tableInfo withFlags:0x40];
    return YES;
}

// Text of a shape or text item is selected by editing the item's text.
// "characters 7 thru 11" arrives as its characters: the selection goes from
// the first to the last of them.
- (BOOL)iws_selectText:(NSArray *)texts
{
    id storage = [texts[0] storage];
    NSRange range = [texts[0] storageRange];
    for (id text in texts) {
        if ([text storage] != storage) return NO;
        range = NSUnionRange(range, [text storageRange]);
    }
    id info = [storage parentInfo];
    id controller = [self p_scriptingDocumentWindowController];
    id item = nil;
    for (id sheet in [self scriptAllSheets]) {
        if (!item && [info isKindOfClass:NSClassFromString(@"TSDShapeInfo")]) item = IWSSelectionProxy(sheet, info);
    }
    if (!item || [item isLocked]) return NO;
    [item becomeSelected];
    id canvas = [controller interactiveCanvasController];
    [canvas layoutIfNeeded];
    [canvas beginEditingRepForInfo:info];
    id editor = [[controller editorController] mostSpecificCurrentEditorOfClass:NSClassFromString(@"TSWPEditingController")];
    if ([editor storage] != storage) return NO;
    [(id)editor setSelection:[editor selectionWithRange:range]];
    return YES;
}

// set selection of document 1 to range "B2:C5" of table 1 of sheet 2 of document 1
// Selecting shows the sheet that the cells, items or text are on.
- (void)setScriptSelection:(id)value
{
    NSMutableArray *ranges = [NSMutableArray array], *texts = [NSMutableArray array], *items = [NSMutableArray array];
    if (!IWSCollectSelection(value, ranges, texts, items)) {
        IWSFail(errAECoercionFail, @"The selection is a range of a table, text of a shape or text item, or a list of the items of a sheet.");
        return;
    }
    NSArray *all = [[ranges arrayByAddingObjectsFromArray:texts] arrayByAddingObjectsFromArray:items];
    for (id object in all) {
        if (IWSDocumentRootForScriptObject([object isKindOfClass:NSClassFromString(@"TMAScriptCellRangeWrapper")] ? [object tableInfoProxy] : object) != [self documentRoot]) {
            IWSFail(errAEEventFailed, @"What is to be selected must be in this document.");
            return;
        }
    }
    BOOL selected = NO;
    if ([ranges count] && [ranges count] == [all count]) selected = [self iws_selectRanges:ranges];
    else if ([texts count] && [texts count] == [all count]) selected = [self iws_selectText:texts];
    else if ([items count] == [all count]) selected = [self iws_selectItems:items];
    if (selected) return;
    if ([ranges count] > 1 && [ranges count] == [all count]) IWSFail(errAEEventFailed, @"The ranges to select must be in one table.");
    else if ([items count] > 1 && [items count] == [all count]) IWSFail(errAEEventFailed, @"The items to select must be on one sheet, or in one group.");
    else if ([texts count] && [texts count] == [all count]) IWSFail(errAEEventFailed, @"Only text of one shape or text item, which isn't locked, can be selected.");
    else IWSFail(errAEEventFailed, @"Cells, text and items can't be selected together.");
}

// set width of chart 1 of sheet 3 of document 1 to 300
// iWork sets the size of an item, and its rotation and lock, on the item as
// the window lays it out: it shows the item's sheet and selects the item
// first. When that was another sheet than the one the window was showing,
// the sheet and the selection that the window had are put back once the
// item is changed. (That is outside any group of commands, or the change is
// lost: "set properties of" sets these after the others, outside its group.)
static id IWSSheetOfItem(id proxy)
{
    id info = [proxy respondsToSelector:@selector(info)] ? [proxy info] : nil;
    while (info && ![info isKindOfClass:NSClassFromString(@"TNSheet")]) {
        info = [info respondsToSelector:@selector(parentInfo)] ? [info parentInfo] : nil;
    }
    return info;
}

static BOOL IWSSetOffTheActiveSheet(NSSetCommand *command)
{
    static BOOL setting;
    if (setting) return NO;
    if (!IWSSetsItemLayout(command)) return NO;
    id receivers = [command evaluatedReceivers];
    id item = [receivers isKindOfClass:[NSArray class]] ? [receivers firstObject] : receivers;
    id sheet = IWSSheetOfItem(item);
    id document = nil, documentRoot = sheet ? IWSDocumentRoot(sheet) : nil;
    for (NSDocument *each in [NSApp orderedDocuments]) {
        if ([each respondsToSelector:@selector(documentRoot)] && [(id)each documentRoot] == documentRoot) document = each;
    }
    id controller = [document p_scriptingDocumentWindowController];
    id shown = [controller activeSheet];
    if (!sheet || !shown || shown == sheet) return NO;
    id selection = [document scriptSelection];
    setting = YES;
    @try {
        [command performDefaultImplementation];
    }
    @finally {
        setting = NO;
    }
    if ([controller activeSheet] != shown) {
        NSUInteger index = [IWSSheets(document) indexOfObject:shown];
        if (index != NSNotFound) {
            [document setScriptActiveSheet:[[document scriptAllSheets] objectAtIndex:index]];
            [document setScriptSelection:selection];
        }
    }
    return YES;
}

+ (void)load
{
    IWSAddMethods("IWSNumbersDocument", "TNMacDocument");
    IWSRegisterCommandHandler([NSSetCommand class], ^BOOL (id command) {
        return IWSSetOffTheActiveSheet(command);
    });
}

@end

#pragma mark - Filters

// A table's filter is a set of rules, each a test of the values of one
// column. The model keeps the rules of a column together (as one "filter"
// of the set) and numbers them within it; scripts see them in one list, in
// that order.

enum { IWSFilterAllRules = 'NFal', IWSFilterAnyRule = 'NFan' };

static id IWSFilterSet(id tableProxy)
{
    return [[[tableProxy tableInfo] tableModel] filterSet];
}

static BOOL IWSCanChangeFilter(id tableProxy)
{
    if (![tableProxy isLocked]) return YES;
    IWSFail(errAEEventFailed, @"The table is locked.");
    return NO;
}

@interface IWSFilterRule : NSObject
{
    id _table;
    NSUInteger _index;
}
- (id)initWithTable:(id)tableProxy index:(NSUInteger)index;
- (void)iwsDelete;
@end

@implementation IWSFilterRule

- (id)initWithTable:(id)tableProxy index:(NSUInteger)index
{
    if ((self = [super init])) {
        _table = tableProxy;
        _index = index;
    }
    return self;
}

- (NSScriptObjectSpecifier *)objectSpecifier
{
    NSScriptObjectSpecifier *table = [_table objectSpecifier];
    return [[NSIndexSpecifier alloc] initWithContainerClassDescription:[table keyClassDescription] containerSpecifier:table key:@"scriptFilterRules" index:_index];
}

- (id)iwsDocumentRoot
{
    return IWSDocumentRoot([_table tableInfo]);
}

- (id)iwsRule
{
    id filterSet = IWSFilterSet(_table);
    return _index < [filterSet ruleCount] ? [filterSet ruleAtAbsoluteIndex:_index] : nil;
}

// Where the rule is in the model: which filter of the set, and which rule of it.
- (BOOL)iwsGetFilter:(NSUInteger *)filter rule:(NSUInteger *)rule
{
    id filterSet = IWSFilterSet(_table);
    NSUInteger first = 0, count = [filterSet filterCount];
    for (NSUInteger index = 0; index < count; index++) {
        NSUInteger rules = [filterSet numberOfRulesInFilter:index];
        if (_index < first + rules) {
            *filter = index;
            *rule = _index - first;
            return YES;
        }
        first += rules;
    }
    IWSFail(errAENoSuchObject, @"The table has no such filter rule.");
    return NO;
}

- (NSString *)scriptName
{
    return [[self iwsRule] localizedTextRepresentation];
}

- (id)scriptColumn
{
    id rule = [self iwsRule];
    NSUInteger column = rule ? [rule columnIndexForFilterRuleInTableModel:[[_table tableInfo] tableModel]] : NSNotFound;
    return column < [_table countOfScriptColumns] ? [_table objectInScriptColumnsAtIndex:column] : nil;
}

- (BOOL)scriptEnabled
{
    return [[self iwsRule] isEnabled];
}

- (void)setScriptEnabled:(BOOL)flag
{
    NSUInteger filter, rule;
    if (!IWSCanChangeFilter(_table) || ![self iwsGetFilter:&filter rule:&rule]) return;
    id tableInfo = [_table tableInfo];
    IWSEnqueue(IWSDocumentRoot(tableInfo), [[NSClassFromString(@"TSTCommandSetFilterRuleEnabled") alloc] initWithTableInfo:tableInfo filterIndex:filter ruleIndex:rule enable:flag]);
}

- (NSUInteger)iwsIndex
{
    return _index;
}

- (void)iwsDelete
{
    NSUInteger filter, rule;
    if (!IWSCanChangeFilter(_table) || ![self iwsGetFilter:&filter rule:&rule]) return;
    id tableInfo = [_table tableInfo];
    IWSEnqueue(IWSDocumentRoot(tableInfo), [[NSClassFromString(@"TSTCommandDeleteFilterRules") alloc] initWithTableInfo:tableInfo ruleIndices:[NSIndexSet indexSetWithIndex:rule] inFilterIndex:filter]);
}

@end

@interface IWSNumbersTable : NSObject
@end

@implementation IWSNumbersTable

- (NSArray *)scriptFilterRules
{
    NSMutableArray *rules = [NSMutableArray array];
    NSUInteger count = [IWSFilterSet(self) ruleCount];
    for (NSUInteger index = 0; index < count; index++) [rules addObject:[[IWSFilterRule alloc] initWithTable:self index:index]];
    return rules;
}

// make new filter rule at end of filter rules of table 1 with data cell "C2" of table 1
// The rule that the Quick Filter makes: it shows the rows that have, in the
// column of that cell, the value of that cell.
- (id)iwsMakeFilterRule:(NSCreateCommand *)command
{
    id data = [[command evaluatedArguments] objectForKey:@"ObjectData"];
    if ([data isKindOfClass:[NSAppleEventDescriptor class]]) data = [NSScriptObjectSpecifier objectSpecifierWithDescriptor:data];
    if ([data isKindOfClass:[NSScriptObjectSpecifier class]]) data = [data objectsByEvaluatingSpecifier];
    if (![data isKindOfClass:NSClassFromString(@"TMAScriptCellWrapper")] || [[data tableInfoProxy] tableInfo] != [self tableInfo]) {
        return IWSFail(errAEParamMissed, @"A filter rule is made with data a cell of the table: the rule shows the rows that have that cell's value in its column.");
    }
    if (!IWSCanChangeFilter(self)) return nil;
    id tableInfo = [self tableInfo], model = [tableInfo tableModel], cell = nil;
    unsigned char column = [data cellRange].origin.column;
    [data p_getCell:&cell];
    id rule = cell ? [NSClassFromString(@"TSTTableFilterRule") ruleWhereValuesInTable:model inColumn:column matchCell:cell] : nil;
    if (!rule) return IWSFail(errAEEventFailed, @"The filter rule couldn't be made.");
    id filterSet = [model filterSet];
    NSUInteger filter = [filterSet firstFilterIndexForColumn:column inTable:model];
    if (filter == NSNotFound || filter >= [filterSet filterCount]) filter = [filterSet newFilterIndex];
    IWSEnqueue(IWSDocumentRoot(tableInfo), [[NSClassFromString(@"TSTCommandAddQuickFilterRules") alloc] initWithTableInfo:tableInfo newRules:@[rule] filter:filter]);
    // The new rule is the last of its column's.
    filterSet = [model filterSet];
    NSUInteger index = 0;
    for (NSUInteger each = 0; each <= filter && each < [filterSet filterCount]; each++) index += [filterSet numberOfRulesInFilter:each];
    return index ? [[[IWSFilterRule alloc] initWithTable:self index:index - 1] objectSpecifier] : nil;
}

// The rules of one column are alternatives. A row is shown if it passes for
// every column that has rules (0 in the model), or for any of them (1).
- (id)scriptFilterMode
{
    return @([IWSFilterSet(self) filterSetType] == 1 ? IWSFilterAnyRule : IWSFilterAllRules);
}

- (void)setScriptFilterMode:(id)mode
{
    FourCharCode code = [mode unsignedIntValue];
    if (code != IWSFilterAllRules && code != IWSFilterAnyRule) {
        IWSFail(errAECoercionFail, @"Not a filter mode.");
        return;
    }
    if (!IWSCanChangeFilter(self) || [[self scriptFilterMode] unsignedIntValue] == code) return;
    id tableInfo = [self tableInfo];
    IWSEnqueue(IWSDocumentRoot(tableInfo), [[NSClassFromString(@"TSTCommandSetFilterSetType") alloc] initWithTableInfo:tableInfo filterSetType:code == IWSFilterAnyRule]);
}

// iWork's setters of these select the table, which shows its sheet, and then
// have the window's table editor make the change, to the table it has.
- (void)setScriptFiltered:(BOOL)flag
{
    id tableInfo = [self tableInfo];
    if (!IWSCanChangeFilter(self) || flag == [[tableInfo tableModel] hasActiveFilters]) return;
    IWSEnqueue(IWSDocumentRoot(tableInfo), [[NSClassFromString(@"TSTCommandSetFiltersEnabled") alloc] initWithTableInfo:tableInfo enableFilters:flag]);
}

enum { IWSFrozenRows = 0, IWSFrozenColumns = 1 };

- (void)iwsFreeze:(int)rowsOrColumns frozen:(BOOL)flag
{
    id tableInfo = [self tableInfo], model = [tableInfo tableModel];
    if (!IWSCanChangeFilter(self) || flag == (rowsOrColumns == IWSFrozenRows ? [model headerRowsFrozen] : [model headerColumnsFrozen])) return;
    IWSEnqueue(IWSDocumentRoot(tableInfo), [[NSClassFromString(@"TSTCommandChangeFreezeHeaderState") alloc] initWithTableInfo:tableInfo rowOrColumn:rowsOrColumns newFreezeState:flag]);
}

- (void)setScriptHeaderRowsFrozen:(BOOL)flag { [self iwsFreeze:IWSFrozenRows frozen:flag]; }
- (void)setScriptHeaderColumnsFrozen:(BOOL)flag { [self iwsFreeze:IWSFrozenColumns frozen:flag]; }

+ (void)load
{
    IWSAddMethods("IWSNumbersTable", "TMAScriptTableInfoProxy");
    // delete filter rule 2 of table 1, delete every filter rule of table 1
    IWSRegisterCommandHandler([NSDeleteCommand class], ^BOOL (id command) {
        // The command's receivers are the table, and its key specifier names the rules there.
        id tables = [command evaluatedReceivers];
        id objects = tables ? [[command keySpecifier] objectsByEvaluatingWithContainers:tables] : nil;
        NSArray *rules = [objects isKindOfClass:[NSArray class]] ? objects : objects ? @[objects] : @[];
        for (id rule in rules) if (![rule isKindOfClass:[IWSFilterRule class]]) return NO;
        // From the last, so that the others keep their places meanwhile.
        NSSortDescriptor *byIndex = [NSSortDescriptor sortDescriptorWithKey:@"iwsIndex" ascending:NO];
        for (IWSFilterRule *rule in [rules sortedArrayUsingDescriptors:@[byIndex]]) [rule iwsDelete];
        return [rules count] > 0;
    });
    IWSRegisterCreator('NFRu', ^id (NSCreateCommand *command, id container) {
        if (![container isKindOfClass:NSClassFromString(@"TMAScriptTableInfoProxy")]) return nil;
        return [container iwsMakeFilterRule:command];
    });
}

@end

@interface IWSNumbersRow : NSObject
@end

@implementation IWSNumbersRow

// A row can be hidden by hand (1 in its hiding state), by the filter (2), or
// both. The filter is worked out with the formulas, in the background, so
// this waits for that to be done with whatever the script has just changed.
- (BOOL)scriptFilteredOut
{
    id model = [[[self tableInfoProxy] tableInfo] tableModel];
    [[model calcEngine] blockUntilRecalcIsCompleteWithTimeout:5];
    return ([model hidingStateForRow:[self cellRange].origin.row] & 2) != 0;
}

+ (void)load
{
    IWSAddMethods("IWSNumbersRow", "TMAScriptRowWrapper");
}

@end
