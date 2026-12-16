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
//  - the words of a comment, being typed: the comment;
//  - items: a list of them;
//  - nothing: an empty list.
//
//  Setting it to any of those but a comment selects that in the window,
//  which may scroll to show it. Neither brings the app forward.
//
//  The selection belongs to the editors of the window's canvas: a stack of
//  them (TSDEditorController), the most particular last. One that edits
//  text is a TSWPEditingController, with a storage and a range in it; the
//  canvas editor at the bottom has the selected items.
//
//  The first part is what the three apps share; Keynote and Numbers read
//  and set their selection in Keynote.m and Numbers.m, with it.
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
NSAppleEventDescriptor *IWSTextSelectionDescriptor(id text, NSRange range)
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

// A place in text, given as the selection: where it is, in the text object
// it is in.
BOOL IWSSelectionPlace(id value, id *text, NSUInteger *location)
{
    // Anything else is left to be evaluated as the caller does, so that what
    // isn't there is named by it.
    BOOL given = [value isKindOfClass:[NSPositionalSpecifier class]] || ([value isKindOfClass:[NSAppleEventDescriptor class]] && [value descriptorType] == typeInsertionLoc);
    if (!given) return NO;
    NSInsertionPosition position = NSPositionReplace;
    BOOL isPlace = NO;
    NSArray *objects = IWSObjectsOfSelectionValue(value, &position, &isPlace);
    id first = [objects firstObject], last = [objects lastObject];
    if (!isPlace || !IWSIsText(first) || !IWSIsText(last) || [first storage] != [last storage]) return NO;
    BOOL atStart = position == NSPositionBefore || position == NSPositionBeginning;
    *location = atStart ? [first storageRange].location : NSMaxRange([last storageRange]);
    *text = first;
    return YES;
}

// A comment's words are typed in a popover, whose text view is the first
// responder of the document's window while it has the keyboard; the
// popover's controller, its delegate, has the comment.
static id IWSEditedAnnotation(NSWindow *window)
{
    id responder = [window firstResponder];
    if (![responder isKindOfClass:NSClassFromString(@"TSDMacAnnotationPopoverTextView")]) return nil;
    id popover = [responder delegate];
    return [popover respondsToSelector:@selector(annotation)] ? [popover annotation] : nil;
}

// A comment is on text (TSWPHighlight, whose model is the storage), on an
// item (TSDDrawableComment, whose parent is the item's info), or on a cell
// (TSTCommentHosting), which a script sees as the comment property of the
// cell.
NSAppleEventDescriptor *IWSEditedComment(NSWindow *window, id (^scriptObject)(id model))
{
    id annotation = IWSEditedAnnotation(window), comment = nil;
    if ([annotation isKindOfClass:NSClassFromString(@"TSWPHighlight")]) {
        comment = IWSCommentOn(scriptObject([annotation model]), annotation);
    } else if ([annotation isKindOfClass:NSClassFromString(@"TSDDrawableComment")]) {
        comment = IWSCommentOn(scriptObject([annotation parent]), annotation);
    } else if ([annotation isKindOfClass:NSClassFromString(@"TSTCommentHosting")]) {
        id table = scriptObject([annotation tableInfo]);
        id cell = table ? [[NSClassFromString(@"TMAScriptCellWrapper") alloc] initWithTableInfoProxy:table cellID:[annotation cellID]] : nil;
        NSScriptObjectSpecifier *specifier = [cell objectSpecifier];
        if (specifier) return [[[NSPropertySpecifier alloc] initWithContainerSpecifier:specifier key:@"scriptComment"] descriptor];
    }
    return [[comment objectSpecifier] descriptor];
}

#pragma mark Properties of the selection

// "bold of selection of document 1", "word 1 of selection of document 1",
// "set font of selection of document 1 to …", "count cells of selection of
// document 1".
//
// The selection is a property whose value is a reference (or a list of
// them), which is what "get selection" answers. It is given as the
// reference's descriptor, for Cocoa has no other way to answer a property
// of type any with a reference, or with a place in text. A script that asks
// for a property or element of it then fails in Cocoa, twice over:
// - Cocoa turns the codes of "bold of …" into keys with the class
//   description of what "…" is, and a property of type any has none: the
//   event is refused ("Can't make … into type specifier");
// - the descriptor would be the container of what is asked for, and a
//   descriptor has no bold.
// AppleScript's rule is that a reference that is the container of another
// is evaluated: "bold of sel" works once "set sel to selection of document
// 1" has evaluated it, and sends "bold of characters 7 thru 11 of body text
// of document 1". So it is here, in the app:
// - a property of type any whose value is a reference has the class of
//   what it refers to (for a list, the nearest class of them all);
// - before a command is run, such a property, where it is the container of
//   another in what the command is sent to or given, is replaced with the
//   reference it gives: the command is the one the two steps send; and so
//   is a command other than get and set that is sent to the property;
// - a list of references, which isn't one reference, gives the objects it
//   refers to as the containers, as "every shape of page 1" does.

// The value of a property of type any, as it is, if the specifier is of
// one; nil otherwise.
static id IWSValueOfAnyProperty(NSScriptObjectSpecifier *specifier)
{
    if (![specifier isKindOfClass:[NSPropertySpecifier class]]) return nil;
    NSString *key = [specifier key];
    if (![[[specifier containerClassDescription] typeForKey:key] isEqualToString:@"any"]) return nil;
    id container = [[specifier containerSpecifier] objectsByEvaluatingSpecifier];
    if (!container || [container isKindOfClass:[NSArray class]] || ![container respondsToSelector:NSSelectorFromString(key)]) return nil;
    return [container valueForKey:key];
}

// The references a value is: a reference, or a list of one or more; nil
// for any other value.
static NSArray *IWSReferencesInValue(id value)
{
    if (![value isKindOfClass:[NSAppleEventDescriptor class]]) return nil;
    NSAppleEventDescriptor *descriptor = value;
    if ([descriptor descriptorType] == typeObjectSpecifier) {
        id reference = [NSScriptObjectSpecifier objectSpecifierWithDescriptor:descriptor];
        return reference ? @[reference] : nil;
    }
    if ([descriptor descriptorType] != typeAEList || [descriptor numberOfItems] == 0) return nil;
    NSMutableArray *references = [NSMutableArray array];
    for (NSInteger index = 1; index <= [descriptor numberOfItems]; index++) {
        NSAppleEventDescriptor *item = [descriptor descriptorAtIndex:index];
        id reference = [item descriptorType] == typeObjectSpecifier ? [NSScriptObjectSpecifier objectSpecifierWithDescriptor:item] : nil;
        if (!reference) return nil;
        [references addObject:reference];
    }
    return references;
}

static BOOL IWSIsOfClassDescription(NSScriptClassDescription *description, NSScriptClassDescription *ancestor)
{
    for (; description; description = [description superclassDescription]) {
        if ([description appleEventCode] == [ancestor appleEventCode]) return YES;
    }
    return NO;
}

// What the command is sent to or given: where a property of type any that
// is a reference is the container of another, the reference takes its
// place. YES if one did.
static BOOL IWSReplaceReferenceContainers(id specifier)
{
    if (![specifier isKindOfClass:[NSScriptObjectSpecifier class]]) return NO;
    BOOL replaced = NO;
    for (NSScriptObjectSpecifier *child = specifier; [child containerSpecifier]; child = [child containerSpecifier]) {
        NSArray *references = IWSReferencesInValue(IWSValueOfAnyProperty([child containerSpecifier]));
        if ([references count] != 1) continue;
        [child setContainerSpecifier:references[0]];
        replaced = YES;
    }
    return replaced;
}

#pragma mark Properties that name an element

// "delete current slide of document 1", "duplicate active sheet of document
// 1", "delete row of cell "B2" of table 1 of …": the property names an
// element (of a document, a slide, a table), which delete, duplicate and
// move act on as on the element itself ("delete slide 3 of document 1").
// Cocoa would take the property for a value of its object: delete would
// empty it, or refuse to for a property that can't be set, and duplicate
// and move would refuse.
//
// A property names an element if its value is an object that has a
// reference of its own, and either the property can't be set (parent,
// containing page, row of a cell) or it says which of its object's own
// elements is meant (current slide, active sheet, selection range). One
// that can be set to something else that the object uses (base slide,
// connected from, name reference) is about the object, and left to delete
// (Commands.m); so is one whose value is a style, a master, a theme or a
// template, which the object uses whatever the property.

static BOOL IWSIsUsedClass(NSScriptClassDescription *description)
{
    static const FourCharCode used[] = { 'cPSt', 'cCSt', 'cLSt', 'KnMs', 'cSMs', 'Knth', 'tmpl' };
    for (NSUInteger index = 0; index < sizeof(used) / sizeof(used[0]); index++) {
        if ([description appleEventCode] == used[index]) return YES;
    }
    return NO;
}

static BOOL IWSHasElementsOfClass(NSScriptClassDescription *description, NSScriptClassDescription *elementDescription)
{
    for (NSString *key in [description toManyRelationshipKeys]) {
        NSScriptClassDescription *each = (NSScriptClassDescription *)[description classDescriptionForKey:key];
        if (each && IWSIsOfClassDescription(elementDescription, each)) return YES;
    }
    return NO;
}

// The references of the elements a property names (each once, for "parent
// of every shape of slide 1"); nil if it names none. (Cocoa gives "every
// shape of slide 1" as a property specifier too, of the elements' key.)
static NSArray *IWSElementsOfProperty(NSScriptObjectSpecifier *specifier)
{
    if (![specifier isKindOfClass:[NSPropertySpecifier class]]) return nil;
    NSScriptClassDescription *description = [specifier containerClassDescription];
    NSString *key = [specifier key];
    if (!description || !key || [[description toManyRelationshipKeys] containsObject:key] || [[description typeForKey:key] isEqualToString:@"any"]) return nil;
    BOOL readOnly = [description isReadOnlyKey:key];
    id value = [specifier objectsByEvaluatingSpecifier];
    [specifier setEvaluationErrorNumber:NSNoSpecifierError];
    NSMutableArray *objects = [NSMutableArray array], *references = [NSMutableArray array];
    for (id object in [value isKindOfClass:[NSArray class]] ? value : value ? @[value] : @[]) {
        if ([objects indexOfObjectIdenticalTo:object] != NSNotFound) continue;
        NSScriptObjectSpecifier *reference = [object respondsToSelector:@selector(objectSpecifier)] ? [object objectSpecifier] : nil;
        if (!reference || [reference isKindOfClass:[NSPropertySpecifier class]]) return nil;
        NSScriptClassDescription *objectDescription = [reference keyClassDescription];
        // A document is closed, not deleted (Commands.m).
        if (!objectDescription || IWSIsUsedClass(objectDescription) || [objectDescription appleEventCode] == cDocument) return nil;
        if (!readOnly && !IWSHasElementsOfClass(description, objectDescription)) return nil;
        [objects addObject:object];
        [references addObject:reference];
    }
    return [references count] ? references : nil;
}

@interface IWSReferenceCommand : NSObject
@end

@implementation IWSReferenceCommand

- (id)executeCommand
{
    NSScriptCommand *command = (NSScriptCommand *)self;
    // Delete, duplicate, move and set keep what they are sent to apart: the
    // last part as a key specifier, the rest as the receivers. Put together,
    // it is what the script gave, and it is given back as that.
    NSScriptObjectSpecifier *receivers = [command receiversSpecifier];
    NSScriptObjectSpecifier *key = [command respondsToSelector:@selector(keySpecifier)] ? [(NSSetCommand *)command keySpecifier] : nil;
    BOOL apart = key && receivers && ![key containerSpecifier];
    if (apart) [key setContainerSpecifier:receivers];
    NSScriptObjectSpecifier *target = key ?: receivers;
    BOOL replaced = NO;
    // "count characters of selection of document 1", "delete selection of
    // document 1": a command other than get and set, which are about the
    // property itself, is sent to what it refers to.
    BOOL eachOnItsOwn = [command isKindOfClass:[NSDeleteCommand class]] || [command isKindOfClass:[NSCloneCommand class]] || [command isKindOfClass:[NSMoveCommand class]];
    NSArray *references = nil;
    if (![command isKindOfClass:[NSGetCommand class]] && ![command isKindOfClass:[NSSetCommand class]]) {
        references = IWSReferencesInValue(IWSValueOfAnyProperty(target));
        // "delete current slide of document 1": what such a property names.
        if (!references && eachOnItsOwn) references = IWSElementsOfProperty(target);
        if ([references count] == 1) {
            target = references[0];
            replaced = YES;
        }
    }
    if (IWSReplaceReferenceContainers(target)) replaced = YES;
    if (replaced) [command setReceiversSpecifier:target];
    else if (apart) [key setContainerSpecifier:nil];
    for (id argument in [[command arguments] allValues]) IWSReplaceReferenceContainers(argument);
    if ([references count] > 1 && eachOnItsOwn) return [self iws_performForEachReference:references];
    return ZKOrig(id);
}

// "delete selection of document 1" with several items selected: the
// command is performed for each of them, in one step for Undo; a delete
// from the last, so that deleting one doesn't change the references to
// those before it. The answer is a list of the answers (references to the
// copies, for duplicate).
- (id)iws_performForEachReference:(NSArray *)references
{
    NSScriptCommand *command = (NSScriptCommand *)self;
    id first = [[references firstObject] objectsByEvaluatingSpecifier];
    if ([first isKindOfClass:[NSArray class]]) first = [first firstObject];
    id root = first ? IWSDocumentRootForScriptObject(first) : nil;
    if (!root) return IWSFail(errAENoSuchObject, @"What is selected can't be found.");
    BOOL fromLast = [command isKindOfClass:[NSDeleteCommand class]];
    NSMutableArray *results = [NSMutableArray array];
    // The plugin's duplicate and move answer with the reply itself.
    NSAppleEventDescriptor *reply = [[NSAppleEventManager sharedAppleEventManager] currentReplyAppleEvent];
    NSAppleEventDescriptor *replies = [NSAppleEventDescriptor listDescriptor];
    IWSPerformGrouped(root, ^{
        for (NSScriptObjectSpecifier *reference in fromLast ? [references reverseObjectEnumerator] : [references objectEnumerator]) {
            [command setReceiversSpecifier:reference];
            id result = [command performDefaultImplementation];
            if ([command scriptErrorNumber] != noErr) break;
            if (result) [results insertObject:result atIndex:fromLast ? 0 : [results count]];
            NSAppleEventDescriptor *answer = [reply paramDescriptorForKeyword:keyDirectObject];
            if (!answer) continue;
            if ([answer descriptorType] != typeAEList) [replies insertDescriptor:answer atIndex:0];
            for (NSInteger index = 1; [answer descriptorType] == typeAEList && index <= [answer numberOfItems]; index++) [replies insertDescriptor:[answer descriptorAtIndex:index] atIndex:0];
            [reply removeParamDescriptorWithKeyword:keyDirectObject];
        }
    });
    if ([replies numberOfItems] && ![results count]) [reply setParamDescriptor:replies forKeyword:keyDirectObject];
    return [results count] ? results : nil;
}

@end

@interface IWSReferenceContainer : NSObject
@end

@implementation IWSReferenceContainer

- (id)objectsByEvaluatingWithContainers:(id)containers
{
    id result = ZKOrig(id, containers);
    if (![(NSScriptObjectSpecifier *)self childSpecifier]) return result;
    NSArray *references = IWSReferencesInValue(result);
    if (!references) return result;
    NSMutableArray *objects = [NSMutableArray array];
    for (NSScriptObjectSpecifier *reference in references) {
        id object = [reference objectsByEvaluatingSpecifier];
        if (!object) return result;
        [objects addObject:object];
    }
    return [objects count] == 1 ? objects[0] : objects;
}

// A list of references as the container of a property: the property has a
// value for each, a list, as for the items of an element specifier. (Cocoa
// asks each container of what a command gets, with this method of its own,
// whether the answer is one value or a list.)
- (BOOL)_specifiesMultipleObjectsPerContainer
{
    if ([(NSScriptObjectSpecifier *)self childSpecifier] && [IWSReferencesInValue(IWSValueOfAnyProperty((NSScriptObjectSpecifier *)self)) count] > 1) return YES;
    return ZKOrig(BOOL);
}

- (NSScriptClassDescription *)keyClassDescription
{
    static BOOL finding;
    NSScriptClassDescription *description = ZKOrig(NSScriptClassDescription *);
    if (description || finding) return description;
    finding = YES;
    for (NSScriptObjectSpecifier *reference in IWSReferencesInValue(IWSValueOfAnyProperty((NSScriptObjectSpecifier *)self))) {
        NSScriptClassDescription *each = [reference keyClassDescription];
        if (!description) description = each;
        while (description && !IWSIsOfClassDescription(each, description)) description = [description superclassDescription];
    }
    finding = NO;
    return description;
}

+ (void)load
{
    IWSAddMethods("IWSReferenceContainer", "NSPropertySpecifier");
    IWSAddMethods("IWSReferenceCommand", "NSScriptCommand");
    // A place in text, given as the value of a property, is something Cocoa
    // tries to find a container to insert into for, and fails. The command
    // is taken as it comes: in Pages always, elsewhere for a place.
    IWSRegisterCommandHandler([NSSetCommand class], ^BOOL(id command) {
        if (![[[command keySpecifier] key] isEqualToString:@"scriptSelection"]) return NO;
        id value = [[(NSScriptCommand *)command arguments] objectForKey:@"Value"];
        BOOL isPlace = [value isKindOfClass:[NSPositionalSpecifier class]] || ([value isKindOfClass:[NSAppleEventDescriptor class]] && [value descriptorType] == typeInsertionLoc);
        // (The selection of another document is set as it is read.)
        if (!isPlace && (!IWSIsPages() || IWSValueOfPropertySet(command))) return NO;
        id document = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
        if (![document isKindOfClass:[NSDocument class]] || ![document respondsToSelector:@selector(setScriptSelection:)]) return NO;
        [document setScriptSelection:value];
        return YES;
    });
}

@end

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
    NSWindow *window = [[[(NSDocument *)self windowControllers] firstObject] window];
    NSAppleEventDescriptor *comment = IWSEditedComment(window, ^id(id model) {
        if ([model isKindOfClass:NSClassFromString(@"TSWPStorage")]) return IWSPagesTextForStorage(self, model);
        return IWSItemForInfo([[self scriptAllPages] arrayByAddingObject:self], model);
    });
    if (comment) return comment;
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
            id selected = text ? IWSTextSelectionDescriptor(text, range) : nil;
            if (selected) return selected;
        }
    }
    // The items, in the order they have on their pages; then those inline
    // in the text, which are items of the document and of no page.
    NSMutableSet *infos = [[[[controller canvasEditor] selection] infos] mutableCopy];
    NSAppleEventDescriptor *items = [NSAppleEventDescriptor listDescriptor];
    for (id page in [[self scriptAllPages] arrayByAddingObject:self]) {
        for (id proxy in [page scriptAllItems]) {
            if (![infos containsObject:[proxy info]]) continue;
            [infos removeObject:[proxy info]];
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
    for (id object in objects) {
        id root = IWSDocumentRootForScriptObject([object isKindOfClass:NSClassFromString(@"TMAScriptCellRangeWrapper")] ? [object tableInfoProxy] : object);
        if (root != [self documentRoot]) {
            IWSFail(errAEEventFailed, @"What is to be selected must be in this document.");
            return;
        }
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
        // An item inline in the text is selected as a click selects it: as
        // an item, with the handles it has there.
        NSMutableSet *infos = [NSMutableSet set];
        for (id object in objects) {
            BOOL isItem = [object isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")] && ![object isKindOfClass:NSClassFromString(@"TPPageScriptInfoProxy")];
            if (!isItem) {
                IWSFail(errAEEventFailed, @"The selection is set to text, a place in text, a range of a table, items, or an empty list.");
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
}

@end
