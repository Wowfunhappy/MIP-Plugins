//
//  Numbers.m
//  What is particular to Numbers: sheets.
//
//  Numbers' own dictionary can make, rename and delete sheets. This adds
//  duplicating and moving them, making one at a given place, and the page
//  settings of a sheet.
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

+ (void)load
{
    IWSAddMethods("IWSNumbersDocument", "TNMacDocument");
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
