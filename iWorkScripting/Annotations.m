//
//  Annotations.m
//  Comments on text, and in Pages comments on items, footnotes and tracked
//  changes.
//
//  A comment on text is a TSWPHighlight: a stretch of the storage marked
//  with an author, a date and the words of the comment (the yellow highlight
//  of Insert > Highlight is the same thing without words). A comment on an
//  item in Pages is a TSDDrawableComment, the item's one comment, with an
//  author, a date and its words in a TSDCommentStorage. A tracked change
//  is a TSWPChange over the text that was inserted, or that was deleted and
//  is still in the storage until the change is accepted. A footnote is an
//  attachment, a single character where its mark is, holding a text storage
//  of its own for the note.
//

#import "iWorkScripting.h"
#import "Text.h"

#define IWSCommentsKey  @"scriptComments"
#define IWSChangesKey   @"scriptChanges"
#define IWSFootnotesKey @"scriptFootnotes"

#pragma mark - Authors

// The author of new comments and changes: the Author of the app's General
// preferences, which iWork asks for the first time a comment is made by
// hand. A script can't answer that, so the name is taken from the user's
// account if there is none yet.
static NSString *const IWSAuthorNameKey = @"TSDAnnotationAuthorName";

static NSString *IWSAccountName(void)
{
    return [NSFullUserName() length] ? NSFullUserName() : NSUserName();
}

static NSString *IWSAuthorName(void)
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *name = [defaults stringForKey:IWSAuthorNameKey];
    if (![name length]) {
        name = IWSAccountName();
        [defaults setObject:name forKey:IWSAuthorNameKey];
    }
    return name;
}

// scripting author, a property of the application: while it is set, what
// scripts add (comments, cell comments, tracked changes) is by an author of
// that name, as if a second person had added it, and the author name, and
// the comments and changes under it, stay as they are. What is done by hand
// meanwhile is by the author name. It is kept until the app quits, and not
// saved in the preferences.
static NSString *IWSScriptingAuthor;

// The name that what a script adds now is by.
static NSString *IWSCurrentAuthorName(void)
{
    return [IWSScriptingAuthor length] ? IWSScriptingAuthor : IWSAuthorName();
}

// author name, a property of the application. Changing it does what typing
// a new name in the preferences does: the open documents' comments and
// changes by the old name are by the new one from then on (each document's
// canvas renames its author when it hears of the change).
@interface IWSApplicationAuthor : NSObject
@end

@implementation IWSApplicationAuthor

- (NSString *)scriptAuthorName
{
    NSString *name = [[NSUserDefaults standardUserDefaults] stringForKey:IWSAuthorNameKey];
    return [name length] ? name : IWSAccountName();
}

- (void)setScriptAuthorName:(id)name
{
    NSCharacterSet *space = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    if (![name isKindOfClass:[NSString class]] || ![[name stringByTrimmingCharactersInSet:space] length]) {
        IWSFail(errAECoercionFail, @"The author name must be some text.");
        return;
    }
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *old = [defaults stringForKey:IWSAuthorNameKey];
    if ([old isEqualToString:name]) return;
    [defaults setObject:name forKey:IWSAuthorNameKey];
    if (![old length]) return;
    NSDictionary *names = @{@"TSDAnnotationAuthorOldNameKey": old, @"TSDAnnotationAuthorNewNameKey": name};
    [[NSNotificationCenter defaultCenter] postNotificationName:@"TSDAnnotationCurrentAuthorNameDidChangeNotification" object:nil userInfo:names];
}

- (id)scriptScriptingAuthor
{
    return IWSScriptingAuthor;
}

// Missing value, or an empty name, goes back to the author name.
- (void)setScriptScriptingAuthor:(id)name
{
    NSCharacterSet *space = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    if (!name || [name isKindOfClass:[NSNull class]] || ([name isKindOfClass:[NSString class]] && ![[name stringByTrimmingCharactersInSet:space] length])) {
        IWSScriptingAuthor = nil;
    } else if ([name isKindOfClass:[NSString class]]) {
        IWSScriptingAuthor = [name copy];
    } else {
        IWSFail(errAECoercionFail, @"The scripting author must be some text, or missing value.");
    }
}

@end

// The document's author of that name, added to the document if need be;
// with no name, the author of what a script adds now.
id IWSCurrentAuthor(id root, NSString *name)
{
    if (![name isKindOfClass:[NSString class]] || ![name length]) name = IWSCurrentAuthorName();
    id authors = [root annotationAuthorStorage];
    id author = [authors authorWithName:name];
    if (!author) {
        author = [[NSClassFromString(@"TSKAnnotationAuthor") alloc] initWithContext:[root context] name:name color:[authors nextAuthorColor]];
        IWSEnqueue(root, [[NSClassFromString(@"TSKAddAnnotationAuthorCommand") alloc] initWithDocumentRoot:root annotationAuthor:author]);
    }
    return author;
}

// The canvas tells iWork's commands whom a new comment or change is by: the
// author of the name in the preferences. While a script command is carried
// out with a scripting author set, it is that author, made as the canvas
// makes the other: with the next of the author colors, by a command that
// the caller performs.
@interface IWSScriptingAuthorCanvas : NSObject
@end

@implementation IWSScriptingAuthorCanvas

- (void)getCurrentAnnotationAuthor:(__autoreleasing id *)author commandToCreateIfNecessary:(__autoreleasing id *)command
{
    if (![IWSScriptingAuthor length] || ![NSScriptCommand currentCommand]) {
        ZKOrig(void, author, command);
        return;
    }
    id root = [(id)self documentRoot], authors = [root annotationAuthorStorage];
    id found = [authors authorWithName:IWSScriptingAuthor], made = nil;
    if (!found) {
        found = [[NSClassFromString(@"TSKAnnotationAuthor") alloc] initWithContext:[root context] name:IWSScriptingAuthor color:[authors nextAuthorColor]];
        made = [[NSClassFromString(@"TSKAddAnnotationAuthorCommand") alloc] initWithDocumentRoot:root annotationAuthor:found];
    }
    if (author) *author = found;
    if (command) *command = made;
}

// The same, for what asks for the name first if the preferences have none.
- (void)getCurrentAnnotationAuthorCreatingIfNecessaryWithCompletionHandler:(void (^)(id command, id author))handler
{
    if (![IWSScriptingAuthor length] || ![NSScriptCommand currentCommand]) {
        ZKOrig(void, handler);
        return;
    }
    id author = nil, command = nil;
    [self getCurrentAnnotationAuthor:&author commandToCreateIfNecessary:&command];
    if (handler) handler(command, author);
}

@end

// author color, a property of documents: the colour of the comments and
// changes made under the author name (or the scripting author, while it is
// set) in the document, as View > Comments and Changes > Author Color sets
// it. Each document gives its authors their colours, one of the eight of
// that menu; the author's flags and highlights are shades of it.
static const FourCharCode IWSAuthorColors[] = { 'IWA0', 'IWA1', 'IWA2', 'IWA3', 'IWA4', 'IWA5', 'IWA6', 'IWA7' };

@interface IWSDocumentAuthorColor : NSObject
@end

@implementation IWSDocumentAuthorColor

// Missing value until the document has an author of that name: until a
// comment or change is made in it, or the color is set.
- (id)scriptAuthorColor
{
    NSString *name = [IWSScriptingAuthor length] ? IWSScriptingAuthor : [[NSUserDefaults standardUserDefaults] stringForKey:IWSAuthorNameKey];
    id author = [[[self documentRoot] annotationAuthorStorage] authorWithName:[name length] ? name : IWSAccountName()];
    if (!author) return nil;
    NSUInteger index = [author p_authorColorIndex];
    return index < sizeof(IWSAuthorColors) / sizeof(IWSAuthorColors[0]) ? @(IWSAuthorColors[index]) : nil;
}

- (void)setScriptAuthorColor:(id)value
{
    NSUInteger index = NSNotFound, count = MIN([NSClassFromString(@"TSKAnnotationAuthor") presetColorCount], sizeof(IWSAuthorColors) / sizeof(IWSAuthorColors[0]));
    for (NSUInteger i = 0; i < count; i++) {
        if ([value isKindOfClass:[NSNumber class]] && [value unsignedIntValue] == IWSAuthorColors[i]) index = i;
    }
    if (index == NSNotFound) { IWSFail(errAECoercionFail, @"The author color must be one of those of the Author Color menu, like yellow color."); return; }
    id root = [self documentRoot];
    IWSPerformGrouped(root, ^{
        id author = IWSCurrentAuthor(root, nil);
        id color = [NSClassFromString(@"TSKAnnotationAuthor") authorStorageColorForIndex:index];
        IWSEnqueue(root, [[NSClassFromString(@"TSKSetAnnotationAuthorColorCommand") alloc] initWithContext:[root context] annotationAuthor:author color:color]);
    });
}

@end

#pragma mark - Popovers

// A comment added by hand opens in a popover on the window, for typing. One
// that a script makes must not: the popover would take the keyboard, and
// stays open over a window that the script may close next, after which
// AppKit messages the popover's controller when it is gone, and the app
// crashes. The annotation controller shows a new or changed annotation with
// -[TSDInteractiveCanvasController annotationChanged:model:selection:
// beginEditing:], after the command that made it; the annotations a script
// made are told apart there by their dates, noted when they are made. A
// date is good for a few seconds, which covers every notice of one change
// and leaves the user's own later changes to the comment alone.
static NSMutableDictionary *IWSScriptAnnotationDates(void)
{
    static NSMutableDictionary *dates;
    if (!dates) dates = [NSMutableDictionary dictionary];
    return dates;
}

static NSDate *IWSAnnotationDate(id annotation)
{
    if ([annotation isKindOfClass:[NSDate class]]) return annotation;
    if ([annotation respondsToSelector:@selector(creationDate)]) return [annotation creationDate];
    if ([annotation respondsToSelector:@selector(date)]) return [(id <TSWPHighlight>)annotation date];
    return nil;
}

void IWSNoteScriptAnnotation(id annotation)
{
    NSDate *date = IWSAnnotationDate(annotation);
    if (!date) return;
    NSMutableDictionary *dates = IWSScriptAnnotationDates();
    for (NSDate *old in [dates allKeys]) {
        if ([dates[old] timeIntervalSinceNow] < -10) [dates removeObjectForKey:old];
    }
    dates[date] = [NSDate date];
}

@interface IWSAnnotationCanvasController : NSObject
@end

@implementation IWSAnnotationCanvasController

- (void)annotationChanged:(id)annotation model:(id)model selection:(id)selection beginEditing:(BOOL)beginEditing
{
    NSDate *date = IWSAnnotationDate(annotation), *noted = date ? IWSScriptAnnotationDates()[date] : nil;
    if (noted && [noted timeIntervalSinceNow] > -10) {
        // What iWork does, short of showing it: the comment's marker is drawn.
        [(id)self invalidateComments];
        return;
    }
    ZKOrig(void, annotation, model, selection, beginEditing);
}

@end

#pragma mark - Comments

@interface IWSComment : NSObject
@property (strong) id highlight;    // TSWPHighlight, or TSDDrawableComment
@property (strong) id text;         // the text object or item it was reached through
@property NSUInteger index;
@end

@implementation IWSComment

- (id)iwsDocumentRoot
{
    return IWSIsText(_text) ? IWSDocumentRoot([_text storage]) : IWSDocumentRoot([_text info]);
}

- (NSScriptObjectSpecifier *)objectSpecifier
{
    NSScriptClassDescription *description = (NSScriptClassDescription *)[_text classDescription];
    return [[NSIndexSpecifier alloc] initWithContainerClassDescription:description containerSpecifier:[_text objectSpecifier] key:IWSCommentsKey index:_index];
}

- (NSString *)scriptAuthor { return [[_highlight author] name]; }
- (void)setScriptAuthor:(NSString *)name { IWSFail(errAEEventFailed, @"The author of a comment can’t be changed."); }
- (NSDate *)scriptDate { return [(id <TSWPHighlight>)_highlight date]; }

- (NSString *)scriptText
{
    return [(id <TSDCommentStorage>)[_highlight storage] text] ?: @"";
}

// A comment drops a carriage return, and keeps a line feed.
- (void)setScriptText:(NSString *)string
{
    id root = [self iwsDocumentRoot];
    NSString *text = [string isKindOfClass:[NSString class]] ? IWSNormalizedText(string) : @"";
    IWSNoteScriptAnnotation(_highlight);
    IWSEnqueue(root, [[NSClassFromString(@"TSDCommentStorageApplyCommand") alloc] initWithContext:[root context] commentStorage:[_highlight storage] commentString:text]);
}

// Missing value for a comment on an item.
- (id)scriptHighlightedText
{
    return IWSIsText(_text) ? IWSTextRange(_text, [[_text storage] rangeForHighlight:_highlight]) : nil;
}

@end

@interface IWSTextComments : NSObject
@end

@implementation IWSTextComments

- (NSArray *)scriptComments
{
    id storage = [self storage];
    NSRange whole = [self storageRange];
    NSMutableArray *comments = [NSMutableArray array];
    NSUInteger location = whole.location, end = NSMaxRange(whole);
    while (location < end) {
        id highlight = [storage firstHighlightForSelectionRange:NSMakeRange(location, end - location) outRange:NULL];
        if (!highlight) break;
        NSRange range = [storage rangeForHighlight:highlight];
        if (![[comments valueForKey:@"highlight"] containsObject:highlight]) {
            IWSComment *comment = [[IWSComment alloc] init];
            comment.highlight = highlight;
            comment.text = self;
            comment.index = [comments count];
            [comments addObject:comment];
        }
        location = MAX(NSMaxRange(range), location + 1);
    }
    return comments;
}

@end

id IWSCommentOn(id owner, id annotation)
{
    if (!annotation || ![owner respondsToSelector:@selector(scriptComments)]) return nil;
    for (IWSComment *comment in [owner scriptComments]) {
        if ([comment isKindOfClass:[IWSComment class]] && comment.highlight == annotation) return comment;
    }
    return nil;
}

// The comment of an item, as an element.
@interface IWSItemComments : NSObject
@end

@implementation IWSItemComments

- (NSArray *)scriptComments
{
    id info = [(id)self info];
    id comment = [info respondsToSelector:@selector(comment)] ? [info comment] : nil;
    if (!comment) return @[];
    IWSComment *object = [[IWSComment alloc] init];
    object.highlight = comment;
    object.text = self;
    return @[object];
}

@end

// TSDDrawableInfoCommentCommand, done the first time, has the window select
// the item and open its comment for typing, as the Comment button wants;
// done again, for Redo, it only shows the comment. A script's comment is
// done as Redo does it, and leaves the selection and the keyboard alone.
@interface IWSItemCommentCommand : NSObject
@end

@implementation IWSItemCommentCommand

- (void)commit
{
    [(id)self p_doWithBeginEditing:NO];
}

@end

static Class IWSItemCommentCommandClass(void)
{
    static Class class;
    if (!class) {
        class = objc_allocateClassPair(NSClassFromString(@"TSDDrawableInfoCommentCommand"), "IWSQuietDrawableInfoCommentCommand", 0);
        if (class) {
            objc_registerClassPair(class);
            IWSCopyMethods("IWSItemCommentCommand", "IWSQuietDrawableInfoCommentCommand");
        }
    }
    return class;
}

// make new comment at shape 1 of document 1 with properties {text:…}
// What the Comment button does with an item selected: an item has one
// comment at most, and a table (whose cells have comments), a movie that is
// only sound, an item of a section master in Pages and an object
// placeholder in Keynote have none.
static id IWSMakeItemComment(NSCreateCommand *command, id item)
{
    id info = [item info], root = IWSDocumentRoot(info);
    BOOL refused = IWSIsPages() ? [root pageMasterOwningModel:info] != nil : [info isKindOfClass:NSClassFromString(@"KNObjectPlaceholderInfo")];
    if ([info isKindOfClass:NSClassFromString(@"TSTTableInfo")]) {
        return IWSFail(errAEEventFailed, @"A table’s comments are on its cells: set the comment of a cell instead.");
    }
    if (![info supportsAttachedComments] || refused) return IWSFail(errAEEventFailed, @"That item can’t have a comment.");
    if ([info comment]) return IWSFail(errAEEventFailed, @"The item has a comment already; an item has one at most.");
    NSDictionary *properties = [command resolvedKeyDictionary];
    NSString *name = [properties objectForKey:@"scriptAuthor"], *string = [properties objectForKey:@"scriptText"];
    id author = IWSCurrentAuthor(root, name);
    NSString *text = [string isKindOfClass:[NSString class]] ? IWSNormalizedText(string) : @"";
    id storage = [[NSClassFromString(@"TSDCommentStorage") alloc] initWithContext:[root context] text:text creationDate:[NSDate date] author:author];
    id comment = [[NSClassFromString(@"TSDDrawableComment") alloc] initWithParent:info storage:storage];
    IWSNoteScriptAnnotation(storage);
    IWSEnqueue(root, [[IWSItemCommentCommandClass() alloc] initWithContext:[root context] info:info comment:comment]);
    if (![info comment]) return IWSFail(errAEEventFailed, @"The comment couldn’t be made.");
    return [[[item scriptComments] firstObject] objectSpecifier];
}

// make new comment at <some text> with properties {text:…, author:…}
static id IWSMakeComment(NSCreateCommand *command, id container)
{
    // Keynote's slides and Numbers' sheets are info proxies too; their
    // comments are made there.
    if ([container isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")] && [[container info] isKindOfClass:NSClassFromString(@"TSDDrawableInfo")]) return IWSMakeItemComment(command, container);
    // A cell's comment is text it has, not an object to make.
    if ([container isKindOfClass:NSClassFromString(@"TMAScriptCellRangeWrapper")]) {
        return IWSFail(errAEEventFailed, @"A cell’s comment is a property of the cell: set the comment of the cell instead.");
    }
    if (container && !IWSIsText(container)) return nil;
    // The text commented on is all of what `at` names.
    id location = [[command arguments] objectForKey:@"Location"];
    if ([location isKindOfClass:[NSPositionalSpecifier class]]) {
        // The beginning or end of some text, or before or after it, is a place and not text.
        if ([(NSPositionalSpecifier *)location position] != NSPositionReplace) return IWSFail(errAEEventFailed, @"A comment needs some text to be about.");
        location = [location objectSpecifier];
    }
    id objects = [location isKindOfClass:[NSScriptObjectSpecifier class]] ? [location objectsByEvaluatingSpecifier] : container;
    if (objects && ![objects isKindOfClass:[NSArray class]]) objects = @[objects];
    if (![objects count] || !IWSIsText([objects firstObject])) return nil;
    NSRange range = [[objects firstObject] storageRange];
    for (id object in objects) range = NSUnionRange(range, [object storageRange]);
    id text = [objects firstObject];
    while (IWSIsText([text container])) text = [text container];
    id storage = [text storage], root = IWSDocumentRoot(storage);
    if (range.length == 0) return IWSFail(errAEEventFailed, @"A comment needs some text to be about.");
    if (![storage highlightsAllowed]) return IWSFail(errAEEventFailed, @"That text can’t have comments.");

    // iWork joins a new highlight to the ones it touches, into one comment.
    for (IWSComment *comment in [text scriptComments]) {
        if (NSIntersectionRange(range, [storage rangeForHighlight:comment.highlight]).length && [[comment scriptText] length]) {
            return IWSFail(errAEEventFailed, @"Some of that text has a comment already.");
        }
    }

    NSDictionary *properties = [command resolvedKeyDictionary];
    NSString *name = [properties objectForKey:@"scriptAuthor"];
    id author = IWSCurrentAuthor(root, name);
    id selection = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:range];
    IWSEnqueue(root, [[NSClassFromString(@"TSWPApplyHighlightTextCommand") alloc] initWithStorage:storage addTextCommentSelection:selection showComment:NO author:author]);

    for (IWSComment *comment in [text scriptComments]) {
        if (NSLocationInRange(range.location, [storage rangeForHighlight:comment.highlight])) {
            IWSNoteScriptAnnotation(comment.highlight);
            NSString *string = [properties objectForKey:@"scriptText"];
            if ([string isKindOfClass:[NSString class]]) [comment setScriptText:string];
            return [comment objectSpecifier];
        }
    }
    return IWSFail(errAEEventFailed, @"The comment couldn’t be made.");
}

// The comments that a delete names, each once: "every comment of every
// paragraph of …" gives a list for each paragraph, and a comment on two
// paragraphs is in both.
static void IWSAddComments(id value, NSMutableArray *comments)
{
    if ([value isKindOfClass:[NSArray class]]) {
        for (id each in value) IWSAddComments(each, comments);
        return;
    }
    if (![value isKindOfClass:[IWSComment class]]) return;
    for (IWSComment *other in comments) {
        if (other.highlight == [(IWSComment *)value highlight]) return;
    }
    [comments addObject:value];
}

static BOOL IWSDeleteComments(NSDeleteCommand *command)
{
    if (![[[command keySpecifier] key] isEqualToString:IWSCommentsKey]) return NO;
    id text = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
    id found = [[command keySpecifier] objectsByEvaluatingWithContainers:text];
    // No such comment: the error is the one getting it gives (Commands.m).
    if (!found) return NO;
    NSMutableArray *comments = [NSMutableArray array];
    IWSAddComments(found, comments);
    for (IWSComment *comment in [comments reverseObjectEnumerator]) {
        if (!IWSIsText(comment.text)) {
            // The comment of an item.
            IWSEnqueue([comment iwsDocumentRoot], [comment.highlight commandForDeletingComment]);
            continue;
        }
        id storage = [comment.text storage];
        id selection = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:[storage rangeForHighlight:comment.highlight]];
        IWSEnqueue(IWSDocumentRoot(storage), [[NSClassFromString(@"TSWPApplyHighlightTextCommand") alloc] initWithStorage:storage removeHighlightSelection:selection]);
    }
    return YES;
}

#pragma mark - Tracked changes

@interface IWSChange : NSObject
@property (strong) id change;       // TSWPChange
@property (strong) id text;
@property NSUInteger index;
@end

@implementation IWSChange

- (id)iwsDocumentRoot
{
    return IWSDocumentRoot([_text storage]);
}

- (NSScriptObjectSpecifier *)objectSpecifier
{
    NSScriptClassDescription *description = (NSScriptClassDescription *)[_text classDescription];
    return [[NSIndexSpecifier alloc] initWithContainerClassDescription:description containerSpecifier:[_text objectSpecifier] key:IWSChangesKey index:_index];
}

- (FourCharCode)scriptKind { return [_change isDeletion] ? 'cDel' : 'cIns'; }
- (NSString *)scriptAuthor { return [[[(id <TSWPChange>)_change session] author] name]; }
- (NSDate *)scriptDate { return [(id <TSWPChange>)_change date]; }

- (id)scriptChangedText
{
    return IWSTextRange(_text, [[_text storage] rangeForChange:_change]);
}

- (void)iwsApply:(BOOL)accept
{
    id storage = [_text storage];
    NSRange range = [storage rangeForChange:_change];
    // Accepted or rejected already, by an earlier command or by hand: the
    // storage has no range for it then. (The change can't be asked what
    // storage it is in: one that was read from a file doesn't know.)
    if (range.location == NSNotFound) return;
    id command = [[NSClassFromString(@"TSWPApplyChangesInRangeCommand") alloc] initWithStorage:storage range:range selectionRange:range accept:accept forceAll:YES];
    IWSEnqueue(IWSDocumentRoot(storage), command);
}

// Cocoa sends a command for several changes (accept every change of …) to
// each in turn. The first to get it sees to them all, so that they are one
// step for Undo.
- (void)iwsApply:(BOOL)accept forCommand:(NSScriptCommand *)command
{
    static char IWSHandledKey;
    if (objc_getAssociatedObject(command, &IWSHandledKey)) return;
    objc_setAssociatedObject(command, &IWSHandledKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    id changes = [command evaluatedReceivers];
    if (![changes isKindOfClass:[NSArray class]]) changes = @[self];
    IWSPerformGrouped([self iwsDocumentRoot], ^{
        for (id change in changes) {
            if ([change isKindOfClass:[IWSChange class]]) [change iwsApply:accept];
        }
    });
}

- (id)handleAcceptScriptCommand:(NSScriptCommand *)command
{
    [self iwsApply:YES forCommand:command];
    return nil;
}

- (id)handleRejectScriptCommand:(NSScriptCommand *)command
{
    [self iwsApply:NO forCommand:command];
    return nil;
}

@end

@interface IWSTextChanges : NSObject
@end

@implementation IWSTextChanges

// Text added and text removed are kept apart in the storage, and a stretch
// can be both: added by one author, removed by another.
- (NSArray *)scriptChanges
{
    id storage = [self storage];
    NSRange whole = [self storageRange];
    NSMutableArray *changes = [NSMutableArray array];
    if (![storage hasTrackedChanges]) return changes;
    for (int kind = TSWPInsertionAttribute; kind <= TSWPDeletionAttribute; kind++) {
        NSUInteger location = whole.location;
        while (location < NSMaxRange(whole)) {
            NSRange range = NSMakeRange(location, 1);
            id change = [storage changeAtCharIndex:location attributeKind:kind effectiveRange:&range];
            if (change && ![changes containsObject:change]) [changes addObject:change];
            location = change ? MAX(NSMaxRange(range), location + 1) : location + 1;
        }
    }
    [changes sortUsingComparator:^NSComparisonResult(id a, id b) {
        NSUInteger first = [storage rangeForChange:a].location, second = [storage rangeForChange:b].location;
        return first < second ? NSOrderedAscending : (first > second ? NSOrderedDescending : NSOrderedSame);
    }];
    NSMutableArray *objects = [NSMutableArray array];
    for (id change in changes) {
        IWSChange *object = [[IWSChange alloc] init];
        object.change = change;
        object.text = self;
        object.index = [objects count];
        [objects addObject:object];
    }
    return objects;
}

// Text that was removed stays in the storage, marked, until the change is
// accepted; this is how a script reading runs tells it from the rest.
- (BOOL)scriptDeleted
{
    id storage = [self storage];
    NSUInteger location = [self storageRange].location;
    if (location >= [storage length] || ![storage hasTrackedChanges]) return NO;
    return [storage changeAtCharIndex:location attributeKind:TSWPDeletionAttribute effectiveRange:NULL] != nil;
}

@end

@interface IWSPagesChangeTracking : NSObject
@end

@implementation IWSPagesChangeTracking

- (BOOL)scriptChangeTracking
{
    return [[self documentRoot] isChangeTrackingEnabled];
}

- (void)setScriptChangeTracking:(BOOL)flag
{
    id root = [self documentRoot];
    if ([root isChangeTrackingEnabled] == flag) return;
    // Turning tracking off with changes still pending makes iWork ask what
    // to do with them; a script accepts or rejects them first.
    if (!flag && [root hasTrackedChanges]) {
        IWSFail(errAEEventFailed, @"Accept or reject the changes of the document before turning change tracking off.");
        return;
    }
    if (flag) IWSAuthorName();
    IWSEnqueue(root, [[NSClassFromString(@"TPTrackChangesCommand") alloc] initWithDocumentRoot:root trackChanges:flag]);
}

// Markup, Markup Without Deletions or Final, of the menu of the bar that
// shows while changes are tracked: whether the window shows the changes
// marked, and the text that was deleted. It is a setting of the document,
// saved with it, and printing and a PDF show the text as the window does.
// Text that was deleted is still in what a script reads, in any view.
- (FourCharCode)scriptMarkupView
{
    id settings = [[self documentRoot] settings];
    if (![settings showCTMarkup]) return 'PMvF';
    return [settings showCTDeletions] ? 'PMvM' : 'PMvD';
}

- (void)setScriptMarkupView:(FourCharCode)code
{
    if (code != 'PMvM' && code != 'PMvD' && code != 'PMvF') {
        IWSFail(errAECoercionFail, @"The markup view is markup, markup without deletions or final.");
        return;
    }
    id root = [self documentRoot];
    BOOL markup = code != 'PMvF', deletions = code == 'PMvM';
    if ([[root settings] showCTMarkup] == markup && [[root settings] showCTDeletions] == deletions) return;
    // The menu hands the command the text selected in the window, if any,
    // for Undo to select again; a script's change leaves the selection be.
    IWSEnqueue(root, [[NSClassFromString(@"TPChangeCTVisibilityCommand") alloc] initWithDocumentRoot:root selection:nil markupVisible:markup deletionsVisible:deletions]);
}

@end

#pragma mark - Footnotes

@interface IWSTextFootnotes : NSObject
@end

@implementation IWSTextFootnotes

// The note's own text follows its mark (an attachment character again) and
// a space.
static NSRange IWSFootnoteTextRange(id storage)
{
    NSString *string = [storage string];
    NSUInteger start = 0;
    if ([string length] > start && [string characterAtIndex:start] == NSAttachmentCharacter) start++;
    if ([string length] > start && [string characterAtIndex:start] == ' ') start++;
    return NSMakeRange(start, [string length] - start);
}

- (NSArray *)scriptFootnotes
{
    id storage = [self storage];
    NSRange whole = [self storageRange];
    NSMutableArray *footnotes = [NSMutableArray array];
    if (![storage respondsToSelector:@selector(footnoteCount)]) return footnotes;
    for (NSUInteger index = 0; index < [storage footnoteCount]; index++) {
        NSUInteger anchor = NSNotFound;
        id footnote = [storage footnoteAtFootnoteIndex:index outCharIndex:&anchor];
        if (!footnote || !NSLocationInRange(anchor, whole)) continue;
        id note = [footnote containedStorage];
        id object = IWSTextElementObject(self, note, IWSFootnotesKey, IWSFootnoteTextRange(note), [footnotes count], 'cFtn');
        IWSElementOfText(object).anchor = anchor;
        [footnotes addObject:object];
    }
    return footnotes;
}

@end

// make new footnote at <a place in the body text> with data "…"
static id IWSMakeFootnote(NSCreateCommand *command, id subject)
{
    id text = nil;
    NSUInteger location = 0;
    if (!IWSTextInsertion(command, subject, &text, &location)) return nil;
    id storage = [text storage], root = IWSDocumentRoot(storage);
    if (![root respondsToSelector:@selector(bodyStorage)] || storage != [root bodyStorage]) {
        return IWSFail(errAEEventFailed, @"Footnotes go in the body text of a document.");
    }
    id data = [[command arguments] objectForKey:@"ObjectData"];
    NSString *string = data ? IWSStringFromScriptValue(data) : @"";
    if (!string) return IWSFail(errAECoercionFail, @"A footnote can only be made from text.");

    id selection = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:NSMakeRange(location, 0)];
    IWSEnqueue(root, [[IWSQuietTextCommandClass(@"TPInsertFootnoteCommand") alloc] initWithStorage:storage selection:selection]);
    for (id footnote in [text scriptFootnotes]) {
        if (IWSElementOfText(footnote).anchor != location) continue;
        if ([string length]) IWSReplaceText([footnote storage], [footnote storageRange], string);
        // The same footnote again, with the range of its new text.
        id made = [[text scriptFootnotes] objectAtIndex:IWSElementOfText(footnote).index];
        IWSApplyProperties(command, made);
        return [made objectSpecifier];
    }
    return IWSFail(errAEEventFailed, @"A footnote can’t be put there.");
}

// The Document inspector's footnote settings, which are the document's
// (TPDocumentSettings): whether the notes are footnotes or endnotes, how
// their marks are numbered, and the space between them.
@interface IWSPagesFootnoteSettings : NSObject
@end

@implementation IWSPagesFootnoteSettings

static const unsigned int IWSFootnoteKinds[] = { 0, 'FnPg', 1, 'FnDE', 2, 'FnSE' };
static const unsigned int IWSFootnoteFormats[] = { 0, 'FnAr', 1, 'FnRo', 2, 'FnSy' };
static const unsigned int IWSFootnoteNumberings[] = { 0, 'pnkC', 1, 'FnRP', 2, 'FnRS' };

// A code that isn't one of the enumeration's is refused, not taken for the first.
static BOOL IWSFootnoteSetting(const unsigned int *pairs, FourCharCode code, int *value)
{
    for (size_t i = 0; i < 6; i += 2) {
        if (pairs[i + 1] == code) {
            *value = pairs[i];
            return YES;
        }
    }
    IWSFail(errAECoercionFail, @"That is not a value of this setting.");
    return NO;
}

- (FourCharCode)scriptFootnoteType { return IWSCodeForValue(IWSFootnoteKinds, 6, [[[self documentRoot] settings] footnoteKind]); }
- (FourCharCode)scriptFootnoteFormat { return IWSCodeForValue(IWSFootnoteFormats, 6, [[[self documentRoot] settings] footnoteFormat]); }
- (FourCharCode)scriptFootnoteNumbering { return IWSCodeForValue(IWSFootnoteNumberings, 6, [[[self documentRoot] settings] footnoteNumbering]); }
- (double)scriptFootnoteSpacing { return [[[self documentRoot] settings] footnoteGap]; }

- (void)setScriptFootnoteType:(FourCharCode)code
{
    id root = [self documentRoot];
    int kind = 0;
    if (!IWSFootnoteSetting(IWSFootnoteKinds, code, &kind) || kind == [[root settings] footnoteKind]) return;
    IWSEnqueue(root, [[NSClassFromString(@"TPChangeFootnoteKindCommand") alloc] initWithDocumentRoot:root kind:kind]);
}

- (void)setScriptFootnoteFormat:(FourCharCode)code
{
    id root = [self documentRoot];
    int format = 0;
    if (!IWSFootnoteSetting(IWSFootnoteFormats, code, &format) || format == [[root settings] footnoteFormat]) return;
    IWSEnqueue(root, [[NSClassFromString(@"TPChangeFootnoteFormatCommand") alloc] initWithDocumentRoot:root format:format]);
}

- (void)setScriptFootnoteNumbering:(FourCharCode)code
{
    id root = [self documentRoot];
    int numbering = 0;
    if (!IWSFootnoteSetting(IWSFootnoteNumberings, code, &numbering) || numbering == [[root settings] footnoteNumbering]) return;
    IWSEnqueue(root, [[NSClassFromString(@"TPChangeFootnoteNumberingCommand") alloc] initWithDocumentRoot:root numbering:numbering]);
}

// Whole points, from 0 to 999, as in the inspector.
- (void)setScriptFootnoteSpacing:(id)value
{
    id root = [self documentRoot];
    if (![value isKindOfClass:[NSNumber class]] || [value doubleValue] < 0 || [value doubleValue] > 999) {
        IWSFail(errAECoercionFail, @"The space between notes must be a number of points from 0 to 999.");
        return;
    }
    long long spacing = llround([value doubleValue]);
    if (spacing == [[root settings] footnoteGap]) return;
    IWSEnqueue(root, [[NSClassFromString(@"TPChangeFootnoteSpacingCommand") alloc] initWithDocumentRoot:root footnoteSpacing:spacing]);
}

@end

// Deleting a footnote is deleting its mark.
static BOOL IWSDeleteFootnotes(NSDeleteCommand *command)
{
    if (![[[command keySpecifier] key] isEqualToString:IWSFootnotesKey]) return NO;
    id text = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
    id footnotes = [[command keySpecifier] objectsByEvaluatingWithContainers:text];
    if (!footnotes) return NO;
    // (Of every paragraph of …: a list for each paragraph.)
    NSArray *marks = IWSTextObjectsFromLast(footnotes, ^NSUInteger(id footnote) { return IWSElementOfText(footnote).anchor; });
    for (id footnote in marks) {
        IWSReplaceText([[footnote container] storage], NSMakeRange(IWSElementOfText(footnote).anchor, 1), @"");
    }
    return YES;
}

@interface IWSAnnotations : NSObject
@end

@implementation IWSAnnotations

+ (void)load
{
    IWSCopyMethods("IWSTextComments", "TMAScriptTextStorage");
    IWSCopyMethods("IWSApplicationAuthor", "TMADesktopApplication");
    IWSCopyMethods("IWSDocumentAuthorColor", "TMADocument");
    IWSAddMethods("IWSAnnotationCanvasController", "TSDInteractiveCanvasController");
    IWSAddMethods("IWSScriptingAuthorCanvas", "TSDInteractiveCanvasController");
    IWSRegisterCreator('comt', ^id(NSCreateCommand *command, id container) { return IWSMakeComment(command, container); });
    IWSRegisterCommandHandler([NSDeleteCommand class], ^BOOL(id command) { return IWSDeleteComments(command); });
    IWSCopyMethods("IWSItemComments", "TMAScriptInfoProxy");
    if (!IWSIsPages()) return;
    IWSCopyMethods("IWSTextChanges", "TMAScriptTextStorage");
    IWSCopyMethods("IWSTextFootnotes", "TMAScriptTextStorage");
    IWSCopyMethods("IWSPagesChangeTracking", "TPMacDocument");
    IWSCopyMethods("IWSPagesFootnoteSettings", "TPMacDocument");
    IWSRegisterCreator('cFtn', ^id(NSCreateCommand *command, id container) { return IWSMakeFootnote(command, container); });
    IWSRegisterCommandHandler([NSDeleteCommand class], ^BOOL(id command) { return IWSDeleteFootnotes(command); });
}

@end
