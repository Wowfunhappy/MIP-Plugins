//
//  Numbers.m
//  What is particular to Numbers: sheets.
//
//  Numbers' own dictionary can make, rename and delete sheets. This adds
//  duplicating and moving them, making one at a given place, and the page
//  settings of a sheet.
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
