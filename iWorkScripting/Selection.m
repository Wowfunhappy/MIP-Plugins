//
//  Selection.m
//  The selection of a document's window, as a property of the document.
//
//  Reading it says what the user has selected, in the dictionary's own terms:
//
//  - text: a reference to it, such as "characters 7 thru 11 of body text of
//    document 1", wherever the text is (the body, a shape or text box, a
//    header or footer, a footnote);
//  - just the insertion point: the place it is at, "after character 6 of
//    body text of document 1" or "beginning of …", which is what "make … at"
//    takes;
//  - cells of a table: the range (the table's "selection range");
//  - items: a list of them;
//  - nothing: an empty list.
//
//  Setting it to any of those selects that in the window, which may scroll
//  to show it. Neither brings the app forward.
//
//  The selection belongs to the editors of the window's canvas: a stack of
//  them (TSDEditorController), the most particular last. One that edits
//  text is a TSWPEditingController, with a storage and a range in it; the
//  canvas editor at the bottom has the selected items.
//
//  So far for Pages; the first part is what the other apps would share.
//

#import "iWorkScripting.h"
#import "Text.h"

#pragma mark What a selection is, to a script

// Where an insertion point is: before the first character of a text object,
// or after one of the others. Cocoa has no way to give a script a place, so
// the descriptor is put together here.
static id IWSInsertionPoint(id text, NSUInteger location)
{
    NSRange range = [text storageRange];
    BOOL atStart = location <= range.location;
    id object = atStart ? text : IWSTextRange(text, NSMakeRange(location - 1, 1));
    NSAppleEventDescriptor *specifier = [[object objectSpecifier] descriptor];
    if (!specifier) return nil;
    NSAppleEventDescriptor *record = [NSAppleEventDescriptor recordDescriptor];
    [record setDescriptor:specifier forKeyword:keyAEObject];
    [record setDescriptor:[NSAppleEventDescriptor descriptorWithEnumCode:(atStart ? kAEBeginning : kAEAfter)] forKeyword:keyAEPosition];
    return [record coerceToDescriptorType:typeInsertionLoc];
}

// A range of a text object, or the place in it if the range is empty. (The
// property is of any type, and for that Cocoa wants the reference as it
// goes into the reply.)
static id IWSSelectedText(id text, NSRange range)
{
    NSRange whole = [text storageRange];
    range.location = MIN(MAX(range.location, whole.location), NSMaxRange(whole));
    range.length = MIN(range.length, NSMaxRange(whole) - range.location);
    if (range.length == 0) return IWSInsertionPoint(text, range.location);
    return [[IWSTextRange(text, range) objectSpecifier] descriptor];
}

// The scripting object for a model object, in the first of some containers
// (pages, slides, sheets) that has it.
static id IWSItemForInfo(NSArray *containers, id info)
{
    for (id container in containers) {
        for (NSString *key in @[@"scriptAllShapes", @"scriptAllTextItems", @"scriptAllLines", @"scriptAllImages", @"scriptAllGroups", @"scriptAllMovies", @"scriptAllAudioClips", @"scriptAllCharts", @"scriptAllTables", @"scriptAllItems"]) {
            for (id proxy in [container valueForKey:key]) {
                if ([proxy info] == info) return proxy;
            }
        }
    }
    return nil;
}

// What a script gave as a selection, evaluated: objects, and for a place
// in text the side of the object it is on.
static NSArray *IWSObjectsOfSelectionValue(id value, NSInsertionPosition *position, BOOL *isPlace)
{
    if ([value isKindOfClass:[NSAppleEventDescriptor class]]) {
        NSAppleEventDescriptor *descriptor = value;
        if ([descriptor descriptorType] == typeAEList) {
            NSMutableArray *objects = [NSMutableArray array];
            for (NSInteger index = 1; index <= [descriptor numberOfItems]; index++) {
                NSArray *more = IWSObjectsOfSelectionValue([descriptor descriptorAtIndex:index], position, isPlace);
                if (!more) return nil;
                [objects addObjectsFromArray:more];
            }
            return objects;
        }
        if ([descriptor descriptorType] == typeInsertionLoc) {
            NSAppleEventDescriptor *record = [descriptor coerceToDescriptorType:typeAERecord];
            OSType side = [[record descriptorForKeyword:keyAEPosition] enumCodeValue];
            *isPlace = YES;
            *position = side == kAEBefore ? NSPositionBefore : side == kAEBeginning ? NSPositionBeginning : side == kAEEnd ? NSPositionEnd : NSPositionAfter;
            value = [record descriptorForKeyword:keyAEObject];
            if (!value) return nil;
        }
        if ([value descriptorType] == typeObjectSpecifier) {
            value = [NSScriptObjectSpecifier objectSpecifierWithDescriptor:value];
        } else {
            return nil;
        }
    }
    if ([value isKindOfClass:[NSArray class]]) {
        NSMutableArray *objects = [NSMutableArray array];
        for (id element in value) {
            NSArray *more = [element isKindOfClass:[NSScriptObjectSpecifier class]] || [element isKindOfClass:[NSAppleEventDescriptor class]] ? IWSObjectsOfSelectionValue(element, position, isPlace) : @[element];
            if (!more) return nil;
            [objects addObjectsFromArray:more];
        }
        return objects;
    }
    if ([value isKindOfClass:[NSPositionalSpecifier class]]) {
        *isPlace = YES;
        *position = [(NSPositionalSpecifier *)value position];
        value = [value objectSpecifier];
    }
    if ([value isKindOfClass:[NSScriptObjectSpecifier class]]) value = [value objectsByEvaluatingSpecifier];
    if (!value || value == [NSNull null]) return nil;
    return [value isKindOfClass:[NSArray class]] ? value : @[value];
}

#pragma mark - Pages

@interface IWSPagesSelection : NSObject
@end

@implementation IWSPagesSelection

static id IWSPagesCanvasController(id document)
{
    id page = [[document scriptAllPages] firstObject];
    return page ? [document interactiveCanvasControllerForInfoProxy:page] : nil;
}

// The text object of the dictionary that has a storage: the body text, the
// text of a shape, a header or footer of a section, a footnote.
static id IWSPagesTextForStorage(id document, id storage)
{
    id root = [document documentRoot];
    if (storage == [root bodyStorage]) return [document scriptBodyText];
    for (id section in [root sections]) {
        NSArray *keys = @[@"scriptLeftHeader", @"scriptCenterHeader", @"scriptRightHeader", @"scriptLeftFooter", @"scriptCenterFooter", @"scriptRightFooter"];
        for (int master = 0; master < 3; master++) {
            for (int part = 0; part < 6; part++) {
                if ([[section pageMasterForType:master] headerFooter:part / 3 fragmentAtIndex:part % 3] == storage) return [section valueForKey:[keys objectAtIndex:part]];
            }
        }
    }
    id body = [document scriptBodyText];
    for (id footnote in [body scriptFootnotes]) {
        if ([footnote storage] == storage) return footnote;
    }
    for (id item in [document scriptAllItems]) {
        if ([[item info] respondsToSelector:@selector(containedStorage)] && [[item info] containedStorage] == storage && [item respondsToSelector:@selector(scriptObjectText)]) {
            id proxy = IWSItemForInfo([document scriptAllPages], [item info]) ?: item;
            return [proxy scriptObjectText];
        }
    }
    return nil;
}

- (id)scriptSelection
{
    id controller = IWSPagesCanvasController(self);
    NSArray *editors = [[controller editorController] currentEditors];
    for (id editor in [editors reverseObjectEnumerator]) {
        if ([editor isKindOfClass:NSClassFromString(@"TSTTableEditor")]) {
            id table = IWSItemForInfo([[self scriptAllPages] arrayByAddingObject:self], [editor tableInfo]);
            NSAppleEventDescriptor *range = [[[table scriptSelection] objectSpecifier] descriptor];
            if (range) return range;
        }
        if ([editor isKindOfClass:NSClassFromString(@"TSWPEditingController")]) {
            id selection = [editor selection], storage = [editor storage];
            NSRange range = [selection respondsToSelector:@selector(range)] ? [selection range] : NSMakeRange(NSNotFound, 0);
            id text = range.location != NSNotFound && storage ? IWSPagesTextForStorage(self, storage) : nil;
            id selected = text ? IWSSelectedText(text, range) : nil;
            if (selected) return selected;
        }
    }
    // The items, in the order they have on their pages.
    NSSet *infos = [[[controller canvasEditor] selection] infos];
    NSAppleEventDescriptor *items = [NSAppleEventDescriptor listDescriptor];
    for (id page in [self scriptAllPages]) {
        for (id proxy in [page scriptAllItems]) {
            if (![infos containsObject:[proxy info]]) continue;
            id item = IWSItemForInfo(@[page], [proxy info]) ?: proxy;
            NSAppleEventDescriptor *specifier = [[item objectSpecifier] descriptor];
            if (specifier) [items insertDescriptor:specifier atIndex:0];
        }
    }
    return items;
}

- (void)setScriptSelection:(id)value
{
    id controller = IWSPagesCanvasController(self), editor = [controller canvasEditor];
    if (!editor) {
        IWSFail(errAEEventFailed, @"The document has no window to select in.");
        return;
    }
    NSInsertionPosition position = NSPositionReplace;
    BOOL isPlace = NO;
    NSArray *objects = IWSObjectsOfSelectionValue(value, &position, &isPlace);
    if (!objects) {
        IWSFail(errAECoercionFail, @"The selection is set to text, a place in text, a range of a table, items, or an empty list.");
        return;
    }
    if ([objects count] == 0) {
        [editor setSelection:[NSClassFromString(@"TSDCanvasSelection") emptySelection]];
        return;
    }
    id first = [objects objectAtIndex:0];
    if (IWSIsText(first)) {
        // characters 3 thru 9 of some text are seven objects: one stretch.
        id storage = [first storage];
        NSRange range = [first storageRange];
        for (id object in objects) {
            if (!IWSIsText(object) || [object storage] != storage) {
                IWSFail(errAEEventFailed, @"The selection is one stretch of one text.");
                return;
            }
            range = NSUnionRange(range, [object storageRange]);
        }
        if (isPlace) range = NSMakeRange(position == NSPositionBefore || position == NSPositionBeginning ? range.location : NSMaxRange(range), 0);
        id selection = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:range];
        [controller setSelection:selection onModel:storage withFlags:0];
    } else if ([first isKindOfClass:NSClassFromString(@"TMAScriptCellRangeWrapper")] && [objects count] == 1) {
        [[first tableInfoProxy] setScriptSelection:first];
    } else {
        NSMutableSet *infos = [NSMutableSet set];
        for (id object in objects) {
            BOOL isItem = [object isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")] && ![object isKindOfClass:NSClassFromString(@"TPPageScriptInfoProxy")];
            if (!isItem || [[object info] isInlineWithText]) {
                IWSFail(errAEEventFailed, @"The selection is set to text, a place in text, a range of a table, items that aren’t inline, or an empty list.");
                return;
            }
            [infos addObject:[object info]];
        }
        [[objects objectAtIndex:0] becomeSelected];
        [editor setSelectionToInfos:infos];
    }
}

+ (void)load
{
    if (!IWSIsPages()) return;
    IWSCopyMethods("IWSPagesSelection", "TPMacDocument");
    // A place in text, given as the value of a property, is something Cocoa
    // tries to find a container to insert into for, and fails. The command
    // is taken as it comes.
    IWSRegisterCommandHandler([NSSetCommand class], ^BOOL(id command) {
        if (![[[command keySpecifier] key] isEqualToString:@"scriptSelection"]) return NO;
        id document = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
        if (![document isKindOfClass:[NSDocument class]]) return NO;
        [document setScriptSelection:[[(NSScriptCommand *)command arguments] objectForKey:@"Value"]];
        return YES;
    });
}

@end
