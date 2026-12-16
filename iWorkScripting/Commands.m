//
//  Commands.m
//  iWork's set, delete and make, opened up to the rest of the plugin.
//
//  iWork handles the three with small subclasses of Cocoa's commands
//  (TMAScriptSetCommand and so on). They are wrapped here so that
//
//  - everything one command changes is one step for Undo, however many
//    objects it was sent to, and
//  - the other files can take over the cases iWork has no answer for: they
//    register a handler for set or delete, or a way to make a class.
//

#import "iWorkScripting.h"
#import "Text.h"

static NSMutableArray *IWSHandlers(Class commandClass)
{
    static NSMutableDictionary *handlers;
    if (!handlers) handlers = [[NSMutableDictionary alloc] init];
    NSString *key = NSStringFromClass(commandClass);
    if (![handlers objectForKey:key]) [handlers setObject:[NSMutableArray array] forKey:key];
    return [handlers objectForKey:key];
}

void IWSRegisterCommandHandler(Class commandClass, BOOL (^handler)(id command))
{
    [IWSHandlers(commandClass) addObject:[handler copy]];
}

static NSMutableDictionary *IWSCreators(void)
{
    static NSMutableDictionary *creators;
    if (!creators) creators = [[NSMutableDictionary alloc] init];
    return creators;
}

void IWSRegisterCreator(FourCharCode classCode, id (^creator)(NSCreateCommand *command, id container))
{
    NSMutableArray *creators = [IWSCreators() objectForKey:@(classCode)];
    if (!creators) [IWSCreators() setObject:(creators = [NSMutableArray array]) forKey:@(classCode)];
    [creators addObject:[creator copy]];
}

static BOOL IWSHandle(Class commandClass, id command)
{
    for (BOOL (^handler)(id) in IWSHandlers(commandClass)) {
        if (handler(command)) return YES;
    }
    return NO;
}

BOOL IWSOfferCommand(Class commandClass, id command)
{
    return IWSHandle(commandClass, command);
}

static char IWSCommandResultKey;

void IWSSetCommandResult(NSScriptCommand *command, id result)
{
    objc_setAssociatedObject(command, &IWSCommandResultKey, result, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

id IWSCommandResult(NSScriptCommand *command)
{
    return objc_getAssociatedObject(command, &IWSCommandResultKey);
}

// The object a command was sent to from inside a tell block, when it isn't
// the direct parameter: `tell document 1 to make new …`.
id IWSCommandSubject(NSScriptCommand *command)
{
    NSAppleEventDescriptor *subject = [[command appleEvent] attributeDescriptorForKeyword:'subj'];
    if (!subject || [subject descriptorType] == typeNull) return nil;
    return [[NSScriptObjectSpecifier objectSpecifierWithDescriptor:subject] objectsByEvaluatingSpecifier];
}

// With the comments pane or the Find field in use, iWork counts matches in
// the background, a piece of the document at a time. A document that changes
// between two pieces (as it does under a script, which doesn't wait for the
// count) makes the enumeration throw, and the app quit. Start the count again
// instead.
@interface IWSFindReplaceController : NSObject
@end

@implementation IWSFindReplaceController

- (void)p_continueCountingHits
{
    @try {
        ZKOrig(void);
    }
    @catch (NSException *exception) {
        [self invalidateSearchResults];
    }
}

@end

// A document's window goes with the document, and with it the canvas that
// its editors (of the text, items and cells selected), the inspector's views
// of them and a comment's popover refer to without keeping it. By hand a
// window is closed when the user has done with it; a script closes it right
// after selecting or changing something, and what still refers to the canvas
// then reaches for it when it is gone. So before the document closes, as when
// the user clicks away from what they were doing: the comment popover closes,
// editing ends and nothing is selected, and what that lets go of goes while
// the canvas is there.
@interface IWSClosingDocument : NSObject
@end

@implementation IWSClosingDocument

- (void)close
{
    for (id controller in [(NSDocument *)self windowControllers]) {
        if (![controller respondsToSelector:@selector(interactiveCanvasControllerForModel:)]) continue;
        @autoreleasepool {
            // In Keynote, the canvas shown may be that of a master slide.
            NSMutableArray *canvases = [NSMutableArray array];
            for (id canvas in @[[controller interactiveCanvasControllerForModel:nil] ?: [NSNull null], [controller interactiveCanvasController] ?: [NSNull null]]) {
                if (canvas != [NSNull null] && ![canvases containsObject:canvas]) [canvases addObject:canvas];
            }
            for (id canvas in canvases) {
                if ([canvas displayedAnnotation]) [canvas hideDisplayedAnnotation];
                [canvas endEditing];
                id editor = [canvas canvasEditor];
                if ([[[editor selection] infos] count]) [editor setSelection:[editor canvasSelectionWithInfos:[NSSet set]] withFlags:0];
            }
        }
    }
    ZKOrig(void);
}

@end

// After a change to the document, iWork scrolls what is selected into view
// once the canvas is laid out again (TSAInteractiveCanvasController
// asyncProcessChanges:forChangeSource:), as is right when the change was
// made to the selection by hand. A script changes what it names, selected or
// not, and leaves the view where the user put it: a change it makes doesn't
// ask for the scroll.
@interface IWSScriptQuietCanvas : NSObject
@end

@implementation IWSScriptQuietCanvas

- (void)setShouldAutoscrollToSelectionAfterLayout:(BOOL)autoscroll
{
    if (autoscroll && [NSScriptCommand currentCommand]) return;
    ZKOrig(void, autoscroll);
}

@end

// The commands that the app's editors make go with a "selection behavior"
// (TSKCommandSelectionBehavior): what the window is to select and show once
// the command is done, and again when it is undone, such as the copies of
// slides that Duplicate has made. Where iWork's own scripting goes through
// those editors, a script's command would select and show what it changed.
// It is enqueued without one: the window stays as the user left it, and so
// it does after Undo. A command that takes away what the window shows keeps
// its behavior, for the window to move on as it does under the user; the
// groups it is in carry that behavior out when they close, and keep theirs
// too.
static BOOL IWSWindowFollows;

void IWSWithWindowFollowing(id documentRoot, void (^block)(void))
{
    IWSWindowFollows = YES;
    @try {
        block();
    }
    @finally {
        if ([[documentRoot commandController] groupingLevel] == 0) IWSWindowFollows = NO;
    }
}

static BOOL IWSScriptKeepsWindow(void)
{
    return [NSScriptCommand currentCommand] && !IWSWindowFollows;
}

@interface IWSScriptQuietCommands : NSObject
@end

@implementation IWSScriptQuietCommands

- (void)enqueueCommand:(id)command withSelectionBehavior:(id)behavior
{
    ZKOrig(void, command, IWSScriptKeepsWindow() ? nil : behavior);
}

- (void)openGroupWithSelectionBehavior:(id)behavior
{
    ZKOrig(void, IWSScriptKeepsWindow() ? nil : behavior);
}

- (void)closeGroupWithSelectionBehavior:(id)behavior
{
    ZKOrig(void, IWSScriptKeepsWindow() ? nil : behavior);
    if ([(id)self groupingLevel] == 0) IWSWindowFollows = NO;
}

@end

// What the inspector shows of a selected item, a chart, a table or a shape, it
// reads from a proxy of the item's editor (TSDDrawableEditorProxy), which
// asks the editor for its canvas when it goes. The editor doesn't keep its
// canvas, and the proxy can outlast both the window and the canvas: a chart's
// proxy, for one, lives as long as the proxies of its series, which go when
// the chart has changed and the change is being made known, and a script
// changes a chart and closes its window at once. The proxy then asks a canvas
// that is gone, and the app crashes. Each proxy keeps the canvas of its
// editor, as long as it is there.
@interface IWSDrawableEditorProxy : NSObject
@end

@implementation IWSDrawableEditorProxy

static char IWSEditorProxyCanvasKey;

- (id)initWithTarget:(id)editor documentRoot:(id)root
{
    id proxy = ZKOrig(id, editor, root);
    if (proxy && [editor respondsToSelector:@selector(interactiveCanvasController)]) {
        objc_setAssociatedObject(proxy, &IWSEditorProxyCanvasKey, [editor interactiveCanvasController], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return proxy;
}

@end

// Text that belongs to a locked item (or to an item of a locked group).
// iWork refuses changes to a locked item, as the app does, but not to its text.
static BOOL IWSIsLockedText(id object)
{
    if (!IWSIsText(object)) return NO;
    for (id info = [[object storage] parentInfo]; [info isKindOfClass:NSClassFromString(@"TSDDrawableInfo")]; info = [info parentInfo]) {
        if ([info isLocked]) return YES;
    }
    return NO;
}

static NSArray *IWSObjectList(id objects)
{
    if ([objects isKindOfClass:[NSArray class]]) return objects;
    return objects ? @[objects] : @[];
}

// iWork sets the position, size, rotation and lock of an item by way of the
// Arrange inspector, as if by hand, with undo groups of its own that close
// when the event is over. Inside another group they go wrong (a new x comes
// out as something else and the y is ignored). The plugin sets them in the
// model instead, in the group, but for the few that it leaves to iWork
// (IWSSetsWithInspector): those are left alone. So is "set properties" of
// such an item that gives one of them: it sets the others in a group itself,
// and these after it (Drawables.m).
static BOOL IWSIsLayoutKey(NSString *key)
{
    return [@[@"scriptPosition", @"scriptWidth", @"scriptHeight", @"scriptRotation", @"scriptLocked", @"scriptStartPoint", @"scriptEndPoint"] containsObject:key];
}

// set horizontal guides of slide 2 to horizontal guides of slide 1: a value
// that is a property of another object comes as a reference to it, which
// AppleScript leaves for the app to read. Cocoa reads one that is a single
// value or object, but takes a list or a record to be made of the reference
// itself, and fails. The value of such a property is read here, to be set as
// it was read; nil for any other value.
id IWSValueOfPropertySet(NSScriptCommand *command)
{
    id value = [[command arguments] objectForKey:@"Value"];
    if ([value isKindOfClass:[NSAppleEventDescriptor class]] && [value descriptorType] == typeObjectSpecifier) {
        value = [NSScriptObjectSpecifier objectSpecifierWithDescriptor:value];
    }
    if (![value isKindOfClass:[NSPropertySpecifier class]]) return nil;
    id read = [value objectsByEvaluatingSpecifier];
    return [read isKindOfClass:[NSArray class]] || [read isKindOfClass:[NSDictionary class]] ? read : nil;
}

BOOL IWSSetsItemLayout(NSSetCommand *command)
{
    NSArray *receivers = IWSObjectList([command evaluatedReceivers]);
    id first = [receivers firstObject];
    if (![first isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")]) return NO;
    NSString *key = [[command keySpecifier] key];
    NSMutableArray *keys = [NSMutableArray array];
    if (IWSIsLayoutKey(key)) [keys addObject:key];
    id read = [key isEqualToString:@"scriptingProperties"] ? IWSValueOfPropertySet(command) : nil;
    if ([read isKindOfClass:[NSDictionary class]]) {
        // set properties of shape 2 to properties of shape 1
        for (NSString *each in read) {
            if (IWSIsLayoutKey(each)) [keys addObject:each];
        }
    } else if ([key isEqualToString:@"scriptingProperties"]) {
        id value = [[command arguments] objectForKey:@"Value"];
        NSAppleEventDescriptor *record = [value isKindOfClass:[NSAppleEventDescriptor class]] ? [value coerceToDescriptorType:typeAERecord] : nil;
        NSScriptClassDescription *description = [NSScriptClassDescription classDescriptionForClass:[first class]];
        for (NSInteger index = 1; index <= [record numberOfItems]; index++) {
            NSString *each = [description keyWithAppleEventCode:[record keywordForDescriptorAtIndex:index]];
            if (IWSIsLayoutKey(each)) [keys addObject:each];
        }
    }
    for (id receiver in receivers) {
        for (NSString *each in keys) {
            if (IWSSetsWithInspector(receiver, each)) return YES;
        }
    }
    return NO;
}

// set properties of shape 2 to properties of shape 1: the record that
// "properties" gives has every property of the object, those that can't be
// set (its class and parent, the file of an image) and, as missing value,
// those that don't apply to it (the corner radius of a plain rectangle, the
// colors of a gradient it doesn't have). Properties that depend on another
// (the scale of an image fill, on there being one) come with it in no
// order. Each property of such a record is set on its own, a style first:
// one that can't be set, or that the object doesn't have (the record of an
// image given to a shape), is passed over by set (make takes some that
// can't be set, the file of a new image among them, as how to make the
// object); one that is to be
// missing value and is already is left alone; and those that fail are tried
// again once the others are set, for as long as that sets more. Only then is
// the script told why one couldn't be set.
@interface IWSScriptingProperties : NSObject
@end

@implementation IWSScriptingProperties

static BOOL IWSIsMissingValue(id value)
{
    if (!value || value == [NSNull null]) return YES;
    return [value isKindOfClass:[NSAppleEventDescriptor class]] && [value descriptorType] == typeType && [value typeCodeValue] == 'msng';
}

// Missing value, for a property that is missing value now.
static BOOL IWSIsMissingAlready(id object, id value, NSString *key)
{
    if (!IWSIsMissingValue(value)) return NO;
    @try {
        return IWSIsMissingValue([object valueForKey:key]);
    }
    @catch (NSException *exception) {
        return YES;
    }
}

- (void)setScriptingProperties:(NSDictionary *)properties
{
    NSScriptCommand *command = [NSScriptCommand currentCommand];
    if (!command || [properties count] == 0) {
        ZKOrig(void, properties);
        return;
    }
    NSScriptClassDescription *description = (NSScriptClassDescription *)[self classDescription];
    BOOL setting = [command isKindOfClass:[NSSetCommand class]];
    NSMutableArray *keys = [NSMutableArray array];
    for (NSString *key in properties) {
        // Properties another kind of object has are passed over too; keys of
        // the plugin's own that aren't in the dictionary have setters.
        if (setting && [description respondsToSelector:@selector(isReadOnlyKey:)]) {
            if ([description appleEventCodeForKey:key] && [description isReadOnlyKey:key]) continue;
            NSString *setter = [NSString stringWithFormat:@"set%@%@:", [[key substringToIndex:1] uppercaseString], [key substringFromIndex:1]];
            if (![description appleEventCodeForKey:key] && ![self respondsToSelector:NSSelectorFromString(setter)]) continue;
        }
        // A style is set before the rest, which it would otherwise undo.
        if ([key hasSuffix:@"Style"]) [keys insertObject:key atIndex:0];
        else [keys addObject:key];
    }
    NSInteger errorNumber = noErr;
    NSString *errorString = nil;
    NSException *raised = nil;
    while ([keys count]) {
        NSMutableArray *failed = [NSMutableArray array];
        errorNumber = noErr;
        errorString = nil;
        raised = nil;
        for (NSString *key in keys) {
            // (As the others are set, more of these come to be missing.)
            if (IWSIsMissingAlready(self, [properties objectForKey:key], key)) continue;
            @try {
                // The text of another object is set as its characters.
                id value = [properties objectForKey:key];
                if (IWSIsText(value)) value = [[value storage] substringWithRange:[value storageRange]];
                ZKOrig(void, @{key: value});
            }
            @catch (NSException *exception) {
                if (errorNumber == noErr && !raised) raised = exception;
                [failed addObject:key];
                continue;
            }
            if ([command scriptErrorNumber] == noErr) continue;
            if (errorNumber == noErr && !raised) {
                errorNumber = [command scriptErrorNumber];
                errorString = [command scriptErrorString];
            }
            [command setScriptErrorNumber:noErr];
            [command setScriptErrorString:nil];
            [failed addObject:key];
        }
        if ([failed count] == [keys count]) break;
        keys = failed;
    }
    if (raised) @throw raised;
    if (errorNumber != noErr) {
        [command setScriptErrorNumber:(int)errorNumber];
        [command setScriptErrorString:errorString];
    }
}

@end

@interface IWSSetCommand : NSSetCommand
@end

@implementation IWSSetCommand

// A value that names an object that isn't there ("master slide "Nope" of
// document 1") reached the setter as nothing, and the script was told that the
// property couldn't be set to it. It is told that the object isn't there, as
// it would be if it asked for it. (AppleScript turns errAENoSuchObject, in
// answer to set, into a failure to set; the message stays.)
- (BOOL)iws_valueIsMissing
{
    id value = [[self arguments] objectForKey:@"Value"];
    if ([value isKindOfClass:[NSAppleEventDescriptor class]] && [value descriptorType] == typeObjectSpecifier) {
        value = [NSScriptObjectSpecifier objectSpecifierWithDescriptor:value];
    }
    // A property can be missing value; an element can't.
    if (![value isKindOfClass:[NSScriptObjectSpecifier class]] || [value isKindOfClass:[NSPropertySpecifier class]] || [value objectsByEvaluatingSpecifier]) return NO;
    [self setScriptErrorOffendingObjectDescriptor:[value descriptor]];
    NSString *className = [[value keyClassDescription] className];
    if ([value isKindOfClass:[NSIndexSpecifier class]]) {
        [self setScriptErrorNumber:errAEIllegalIndex];
    } else if ([value isKindOfClass:[NSNameSpecifier class]]) {
        IWSFail(errAENoSuchObject, @"There is no %@ named “%@”.", className, [value name]);
    } else {
        IWSFail(errAENoSuchObject, @"There is no such %@.", className);
    }
    return YES;
}

// The record of set properties of … to {…}; nil for anything else. (A
// record with a class comes as a descriptor of that class; a reference, a
// place and the like are records too, and aren't these.)
static NSAppleEventDescriptor *IWSPropertiesRecord(NSScriptCommand *command)
{
    if (![[[(NSSetCommand *)command keySpecifier] key] isEqualToString:@"scriptingProperties"]) return nil;
    NSAppleEventDescriptor *value = [[command arguments] objectForKey:@"Value"];
    if (![value isKindOfClass:[NSAppleEventDescriptor class]] || !AECheckIsRecord([value aeDesc])) return nil;
    const DescType references[] = { typeObjectSpecifier, typeInsertionLoc, typeRangeDescriptor, typeCompDescriptor, typeLogicalDescriptor, typeWhoseDescriptor, typeWhoseRange };
    for (size_t i = 0; i < sizeof(references) / sizeof(*references); i++) {
        if ([value descriptorType] == references[i]) return nil;
    }
    return value;
}

// The record without the properties that can't be set (the class and
// parent that the properties of another object give) and those that this
// kind of object doesn't have (an image's, given to a shape).
static NSAppleEventDescriptor *IWSSettablePartOfRecord(NSAppleEventDescriptor *value, NSScriptClassDescription *description, BOOL *dropped)
{
    NSAppleEventDescriptor *record = [NSAppleEventDescriptor recordDescriptor];
    for (NSInteger index = 1; index <= [value numberOfItems]; index++) {
        AEKeyword keyword = [value keywordForDescriptorAtIndex:index];
        NSString *key = [description keyWithAppleEventCode:keyword];
        if (keyword != pClass && keyword != 'usrf' && (!key || [description isReadOnlyKey:key])) {
            *dropped = YES;
            continue;
        }
        [record setDescriptor:[value descriptorAtIndex:index] forKeyword:keyword];
    }
    return record;
}

static NSArray *IWSDescriptionsOfReceivers(NSScriptCommand *command)
{
    NSMutableArray *descriptions = [NSMutableArray array];
    for (id receiver in IWSObjectList([command evaluatedReceivers])) {
        NSScriptClassDescription *description = (NSScriptClassDescription *)[receiver classDescription];
        if (![description respondsToSelector:@selector(isReadOnlyKey:)]) return nil;
        if (![descriptions containsObject:description]) [descriptions addObject:description];
    }
    return descriptions;
}

// set properties of … to a record, for objects of one kind: what they
// can't be given is taken out before Cocoa reads it, as it can't read some
// of it at all.
- (void)iws_dropPropertiesNotToSet
{
    NSAppleEventDescriptor *value = IWSPropertiesRecord(self);
    NSArray *descriptions = value ? IWSDescriptionsOfReceivers(self) : nil;
    if ([descriptions count] != 1) return;
    BOOL dropped = NO;
    NSAppleEventDescriptor *record = IWSSettablePartOfRecord(value, [descriptions firstObject], &dropped);
    if (!dropped) return;
    NSMutableDictionary *arguments = [[self arguments] mutableCopy];
    [arguments setObject:record forKey:@"Value"];
    [self setArguments:arguments];
}

// For objects of several kinds (every iWork item of a slide), each is given
// what it has of the record: Cocoa reads the whole record for each, and
// fails for one that lacks any of it.
- (BOOL)iws_setPropertiesOfEachKind
{
    NSAppleEventDescriptor *value = IWSPropertiesRecord(self);
    if (!value || [IWSDescriptionsOfReceivers(self) count] < 2) return NO;
    for (id receiver in IWSObjectList([self evaluatedReceivers])) {
        BOOL dropped = NO;
        NSAppleEventDescriptor *record = IWSSettablePartOfRecord(value, (NSScriptClassDescription *)[receiver classDescription], &dropped);
        if ([record numberOfItems] == 0) continue;
        // Set as Cocoa sets the record for one object, with the handlers.
        NSPropertySpecifier *specifier = [[NSPropertySpecifier alloc] initWithContainerClassDescription:(NSScriptClassDescription *)[receiver classDescription] containerSpecifier:[receiver objectSpecifier] key:@"scriptingProperties"];
        NSSetCommand *each = [[[self class] alloc] initWithCommandDescription:[self commandDescription]];
        [each setReceiversSpecifier:specifier];
        [each setArguments:@{@"Value": record}];
        [each executeCommand];
        if ([each scriptErrorNumber] != noErr && [self scriptErrorNumber] == noErr) {
            [self setScriptErrorNumber:[each scriptErrorNumber]];
            [self setScriptErrorString:[each scriptErrorString]];
            [self setScriptErrorOffendingObjectDescriptor:[[receiver objectSpecifier] descriptor]];
        }
        if ([self scriptErrorNumber] != noErr) return YES;
    }
    return YES;
}

// The value of another object's property, read (IWSValueOfPropertySet).
- (void)iws_setValue:(id)value
{
    NSString *key = [[self keySpecifier] key];
    for (id receiver in IWSObjectList([self evaluatedReceivers])) {
        // The properties of another object, as read: each is set as it is
        // in a record (IWSScriptingProperties).
        if ([key isEqualToString:@"scriptingProperties"] && [value isKindOfClass:[NSDictionary class]]) {
            [receiver setScriptingProperties:value];
            if ([self scriptErrorNumber] != noErr) return;
            continue;
        }
        if ([[NSScriptClassDescription classDescriptionForClass:[receiver class]] isReadOnlyKey:key]) {
            [self setScriptErrorNumber:errAEWriteDenied];
            return;
        }
        id coerced = [receiver coerceValue:value forKey:key];
        if (!coerced) {
            [self setScriptErrorNumber:errAECoercionFail];
            return;
        }
        [receiver setValue:coerced forKey:key];
        if ([self scriptErrorNumber] != noErr) return;
    }
}

- (id)performDefaultImplementation
{
    id receivers = [self evaluatedReceivers];
    if ([self iws_valueIsMissing]) return nil;
    [self iws_dropPropertiesNotToSet];
    id value = IWSValueOfPropertySet(self);
    for (id receiver in IWSObjectList(receivers)) {
        if (IWSIsLockedText(receiver)) return IWSFail(errAEEventFailed, @"You can’t change the text of a locked iWork item.");
    }
    // A value read from another object goes to the handlers too, and is
    // set as it was read where they leave it.
    if (IWSSetsItemLayout(self)) {
        if ([self iws_setPropertiesOfEachKind]) return nil;
        if (IWSHandle([NSSetCommand class], self)) return nil;
        if (!value) return ZKOrig(id);
        [self iws_setValue:value];
        return nil;
    }
    __block id result = nil;
    IWSPerformGrouped(IWSDocumentRootForScriptObject(receivers), ^{
        if ([self iws_setPropertiesOfEachKind]) return;
        if (IWSHandle([NSSetCommand class], self)) return;
        if (value) [self iws_setValue:value];
        else result = ZKOrig(id);
    });
    return result;
}

@end

@interface IWSDeleteCommand : NSDeleteCommand
@end

@implementation IWSDeleteCommand

// iWork deletes an item as the Delete key does, which passes over a locked
// item without a word. The script is told, as it is when it sets a property
// of one, and nothing is deleted.
- (BOOL)iws_refusesLockedObjects
{
    NSScriptObjectSpecifier *key = [self keySpecifier];
    id containers = [self evaluatedReceivers];
    if (!key || !containers) return NO;
    for (id object in IWSObjectList([key objectsByEvaluatingWithContainers:containers])) {
        if ([object isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")] && ![object canExecuteCommand:self]) return YES;
        if (IWSIsLockedText(object)) {
            IWSFail(errAEEventFailed, @"You can’t change the text of a locked iWork item.");
            return YES;
        }
    }
    return NO;
}

// delete paragraph 99 of a text with fewer paragraphs, row 99 of a table
// with fewer rows: Cocoa finds nothing to delete, and reports that it can't
// get the document. The error is made the one that getting the element
// gives, and names it. (Nothing that a whose clause picks out is nothing to
// delete, and no error.)
- (BOOL)iws_findsNothing
{
    NSScriptObjectSpecifier *key = [self keySpecifier];
    if (!key || [key isKindOfClass:[NSWhoseSpecifier class]] || [key isKindOfClass:[NSPropertySpecifier class]]) return NO;
    id receivers = [self evaluatedReceivers];
    if (!receivers || [key objectsByEvaluatingWithContainers:receivers]) return NO;
    BOOL named = [key isKindOfClass:[NSNameSpecifier class]] || [key isKindOfClass:[NSUniqueIDSpecifier class]];
    [self setScriptErrorNumber:named ? errAENoSuchObject : errAEIllegalIndex];
    [self setScriptErrorOffendingObjectDescriptor:[[self appleEvent] paramDescriptorForKeyword:keyDirectObject]];
    return YES;
}

// "a slide", "an iWork item"; and the text of rich text.
static NSString *IWSClassPhrase(NSScriptClassDescription *description)
{
    NSString *name = [description className];
    if (![name length] || [name isEqualToString:@"rich text"]) return @"text";
    BOOL vowel = [@"aeiouAEIOU" rangeOfString:[name substringToIndex:1]].location != NSNotFound;
    return [NSString stringWithFormat:@"%@ %@", vowel ? @"an" : @"a", name];
}

static NSString *IWSPropertyName(NSScriptClassDescription *description, NSString *key)
{
    id property = [description _propertyDescriptionForAppleEventCode:[description appleEventCodeForKey:key] checkSubclasses:NO];
    return [property respondsToSelector:@selector(firstPresentableName)] ? [property firstPresentableName] : nil;
}

// delete <a property>: a property that names an element has been made the
// element's own reference (Selection.m), and one that is text is emptied
// (TextEditing.m). Of the rest, one that can be missing value is left to
// what follows, as before: the item that the connected from of a line
// names is deleted, a character style or the name reference of a series is
// emptied. Cocoa would refuse the others only by saying that it can't set
// the property to "any"; they are refused with what to do: a base slide or
// a paragraph style is set to another, a document (the parent of an inline
// image, the document of a window) is closed.
- (BOOL)iws_refusesProperty
{
    NSPropertySpecifier *key = (NSPropertySpecifier *)[self keySpecifier];
    if (![key isKindOfClass:[NSPropertySpecifier class]]) return NO;
    NSScriptClassDescription *description = [key containerClassDescription];
    // (Cocoa gives "every shape of slide 1" as a property specifier too.)
    if ([[description toManyRelationshipKeys] containsObject:[key key]]) return NO;
    NSString *property = IWSPropertyName(description, [key key]);
    if (!property) return NO;
    BOOL readOnly = [description isReadOnlyKey:[key key]];
    if (!readOnly && [[[description typeForKey:[key key]] componentsSeparatedByString:@" | "] containsObject:@"missing value"]) return NO;
    id containers = [self evaluatedReceivers];
    id value = containers ? [key objectsByEvaluatingWithContainers:containers] : nil;
    BOOL list = [value isKindOfClass:[NSArray class]];
    id object = list ? [value firstObject] : value;
    NSScriptClassDescription *objectDescription = [object respondsToSelector:@selector(objectSpecifier)] ? [[object objectSpecifier] keyClassDescription] : nil;
    if ([objectDescription appleEventCode] == cDocument) {
        IWSFail(errAENotModifiable, @"The %@ of %@ can’t be deleted; close the document instead.", property, IWSClassPhrase(description));
        return YES;
    }
    if (readOnly) {
        IWSFail(errAENotModifiable, @"The %@ of %@ can’t be deleted.", property, IWSClassPhrase(description));
        return YES;
    }
    if (!objectDescription || IWSIsText(object)) return NO;
    if (list) IWSFail(errAEEventFailed, @"The %@ of %@ can’t be deleted; set it instead.", property, IWSClassPhrase(description));
    else IWSFail(errAEEventFailed, @"The %@ of %@ can’t be deleted; set it to another %@.", property, IWSClassPhrase(description), [objectDescription className]);
    return YES;
}

// delete master slide 1, delete theme 1: elements that the dictionary gives
// as ones that can't be deleted, and that no handler has deleted. Cocoa
// would try, and raise an exception.
- (BOOL)iws_refusesElements
{
    NSScriptObjectSpecifier *key = [self keySpecifier];
    NSString *name = [key key];
    if (!key || [key isKindOfClass:[NSPropertySpecifier class]] || ![name length] || ![[key containerClassDescription] isReadOnlyKey:name]) return NO;
    id container = [IWSObjectList([self evaluatedReceivers]) firstObject];
    NSString *capitalized = [[[name substringToIndex:1] uppercaseString] stringByAppendingString:[name substringFromIndex:1]];
    if ([container respondsToSelector:NSSelectorFromString([NSString stringWithFormat:@"removeObjectFrom%@AtIndex:", capitalized])]) return NO;
    if ([container respondsToSelector:NSSelectorFromString([NSString stringWithFormat:@"remove%@AtIndexes:", capitalized])]) return NO;
    SEL remove = @selector(removeValueAtIndex:fromPropertyWithKey:);
    // (The application's own way removes only documents and windows.)
    if ([container isKindOfClass:[NSApplication class]] ? [@[@"orderedDocuments", @"orderedWindows"] containsObject:name] : [[container class] instanceMethodForSelector:remove] != [NSObject instanceMethodForSelector:remove]) return NO;
    NSString *phrase = IWSClassPhrase([key keyClassDescription]);
    IWSFail(errAENotModifiable, @"%@%@ can’t be deleted.", [[phrase substringToIndex:1] uppercaseString], [phrase substringFromIndex:1]);
    return YES;
}

// delete shape 1 of slide 2: iWork selects each item and deletes it as the
// Delete key does, on the slide or sheet that the window then shows. The
// items a delete names (none of them a slide, sheet or page) are deleted in
// the model instead (Drawables.m), once no handler has taken the command.
- (NSArray *)iws_items
{
    NSScriptObjectSpecifier *key = [self keySpecifier];
    id containers = [self evaluatedReceivers];
    if (!key || !containers) return nil;
    NSArray *objects = IWSObjectList([key objectsByEvaluatingWithContainers:containers]);
    for (id object in objects) {
        if (![object isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")]) return nil;
        if ([object isKindOfClass:NSClassFromString(@"TMAScriptDrawableContainerInfoProxy")] && ![object isKindOfClass:NSClassFromString(@"TMAScriptGroupInfoProxy")]) return nil;
    }
    return [objects count] ? objects : nil;
}

- (id)performDefaultImplementation
{
    if ([self iws_refusesLockedObjects]) return nil;
    __block id result = nil;
    IWSPerformGrouped(IWSDocumentRootForScriptObject([self evaluatedReceivers]), ^{
        if (IWSHandle([NSDeleteCommand class], self) || [self iws_findsNothing] || [self iws_refusesProperty]) return;
        NSArray *items = [self iws_items];
        if (items) {
            IWSDeleteItems(items);
        } else if (![self iws_refusesElements]) {
            result = ZKOrig(id);
        }
    });
    return result;
}

@end

@interface IWSCreateCommand : NSCreateCommand
@end

@implementation IWSCreateCommand

- (id)performDefaultImplementation
{
    NSArray *creators = [IWSCreators() objectForKey:@([[self createClassDescription] appleEventCode])];
    id container = nil;
    if (creators) {
        // What the new object is to be made in: the container that `at`
        // points into, or failing that the object it names (text, for
        // one, isn't a container of the things made in it), or the object
        // of the tell block.
        id location = [[self arguments] objectForKey:@"Location"];
        if ([location isKindOfClass:[NSPositionalSpecifier class]]) {
            [location setInsertionClassDescription:[self createClassDescription]];
            [location evaluate];
            container = [location insertionContainer];
            // Not a container of such things, or a place that Cocoa can't
            // make out (after a range of text): no error yet, that is for
            // the creator to say.
            [self setScriptErrorNumber:noErr];
            [self setScriptErrorString:nil];
            if (!container) container = [[location objectSpecifier] objectsByEvaluatingSpecifier];
        } else if ([location isKindOfClass:[NSScriptObjectSpecifier class]]) {
            container = [location objectsByEvaluatingSpecifier];
        } else {
            container = IWSCommandSubject(self);
        }
        if ([container isKindOfClass:[NSArray class]]) container = [container firstObject];
        if (IWSIsLockedText(container)) return IWSFail(errAEEventFailed, @"You can’t change the text of a locked iWork item.");
    }
    __block id result = nil;
    IWSPerformGrouped(IWSDocumentRootForScriptObject(container), ^{
        // A creator that neither makes the object nor says why leaves it
        // to the next, and the last to iWork.
        for (id (^creator)(NSCreateCommand *, id) in creators) {
            result = creator(self, container);
            if (result || [self scriptErrorNumber] != noErr) break;
        }
        if (!result && [self scriptErrorNumber] == noErr) result = ZKOrig(id);
    });
    return result;
}

// iWork's make hands the work to the object of the tell block it is in
// ("tell slide 1 to make new shape"), if that object makes things, and so
// "make new row at end of rows of table 1" fails anywhere but in "tell table
// 1". The object that "at" names is as good.
- (id)p_subjectsSpecifier
{
    id subject = ZKOrig(id);
    NSPositionalSpecifier *location = [[self evaluatedArguments] objectForKey:@"Location"];
    if (![location isKindOfClass:[NSPositionalSpecifier class]]) return subject;
    [location setInsertionClassDescription:[self createClassDescription]];
    [location evaluate];
    id container = [location insertionContainer];
    return [container respondsToSelector:@selector(scriptHandleCreateCommand:)] ? container : subject;
}

+ (void)load
{
    IWSAddMethods("IWSFindReplaceController", "TSKFindReplaceController");
    IWSAddMethods("IWSClosingDocument", "TMADocument");
    IWSAddMethods("IWSScriptQuietCanvas", "TSAInteractiveCanvasController");
    IWSAddMethods("IWSScriptQuietCommands", "TSKCommandController");
    IWSAddMethods("IWSDrawableEditorProxy", "TSDDrawableEditorProxy");
    IWSAddMethods("IWSScriptingProperties", "NSObject");
    IWSAddMethods("IWSSetCommand", "TMAScriptSetCommand");
    IWSAddMethods("IWSDeleteCommand", "TMAScriptDeleteCommand");
    IWSAddMethods("IWSCreateCommand", "TMAScriptCreateCommand");
}

@end
