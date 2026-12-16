//
//  Annotations.m
//  Comments on text, and in Pages footnotes and tracked changes.
//
//  A comment on text is a TSWPHighlight: a stretch of the storage marked
//  with an author, a date and the words of the comment (the yellow highlight
//  of Insert > Highlight is the same thing without words). A tracked change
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

// The author of new comments: the name in the app's preferences, which iWork
// asks for the first time a comment is made by hand. A script can't answer
// that, so the name is taken from the user's account if there is none yet.
static NSString *IWSAuthorName(void)
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *name = [defaults stringForKey:@"TSDAnnotationAuthorName"];
    if (![name length]) {
        name = [NSFullUserName() length] ? NSFullUserName() : NSUserName();
        [defaults setObject:name forKey:@"TSDAnnotationAuthorName"];
    }
    return name;
}

// The document's author of that name, added to the document if need be.
static id IWSAuthor(id root, NSString *name)
{
    id authors = [root annotationAuthorStorage];
    id author = [authors authorWithName:name];
    if (!author) {
        author = [[NSClassFromString(@"TSKAnnotationAuthor") alloc] initWithContext:[root context] name:name color:[authors nextAuthorColor]];
        IWSEnqueue(root, [[NSClassFromString(@"TSKAddAnnotationAuthorCommand") alloc] initWithDocumentRoot:root annotationAuthor:author]);
    }
    return author;
}

#pragma mark - Comments

@interface IWSComment : NSObject
@property (strong) id highlight;    // TSWPHighlight
@property (strong) id text;         // the text object it was reached through
@property NSUInteger index;
@end

@implementation IWSComment

- (id)iwsDocumentRoot
{
    return IWSDocumentRoot([_text storage]);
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
    IWSEnqueue(root, [[NSClassFromString(@"TSDCommentStorageApplyCommand") alloc] initWithContext:[root context] commentStorage:[_highlight storage] commentString:text]);
}

- (id)scriptHighlightedText
{
    return IWSTextRange(_text, [[_text storage] rangeForHighlight:_highlight]);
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

// make new comment at <some text> with properties {text:…, author:…}
static id IWSMakeComment(NSCreateCommand *command, id container)
{
    // (Keynote has comments on slides, which are made there.)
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
    id author = IWSAuthor(root, [name isKindOfClass:[NSString class]] && [name length] ? name : IWSAuthorName());
    id selection = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:range];
    IWSEnqueue(root, [[NSClassFromString(@"TSWPApplyHighlightTextCommand") alloc] initWithStorage:storage addTextCommentSelection:selection showComment:NO author:author]);

    for (IWSComment *comment in [text scriptComments]) {
        if (NSLocationInRange(range.location, [storage rangeForHighlight:comment.highlight])) {
            NSString *string = [properties objectForKey:@"scriptText"];
            if ([string isKindOfClass:[NSString class]]) [comment setScriptText:string];
            return [comment objectSpecifier];
        }
    }
    return IWSFail(errAEEventFailed, @"The comment couldn’t be made.");
}

static BOOL IWSDeleteComments(NSDeleteCommand *command)
{
    if (![[[command keySpecifier] key] isEqualToString:IWSCommentsKey]) return NO;
    id text = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
    id comments = [[command keySpecifier] objectsByEvaluatingWithContainers:text];
    // No such comment: the error is the one getting it gives (Commands.m).
    if (!comments) return NO;
    if (![comments isKindOfClass:[NSArray class]]) comments = @[comments];
    id storage = [text storage];
    for (IWSComment *comment in [comments reverseObjectEnumerator]) {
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
    IWSEnqueue(root, [[NSClassFromString(@"TPInsertFootnoteCommand") alloc] initWithStorage:storage selection:selection]);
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

// Deleting a footnote is deleting its mark.
static BOOL IWSDeleteFootnotes(NSDeleteCommand *command)
{
    if (![[[command keySpecifier] key] isEqualToString:IWSFootnotesKey]) return NO;
    id text = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
    id footnotes = [[command keySpecifier] objectsByEvaluatingWithContainers:text];
    if (!footnotes) return NO;
    if (![footnotes isKindOfClass:[NSArray class]]) footnotes = @[footnotes];
    for (id footnote in [footnotes reverseObjectEnumerator]) {
        IWSReplaceText([text storage], NSMakeRange(IWSElementOfText(footnote).anchor, 1), @"");
    }
    return YES;
}

@interface IWSAnnotations : NSObject
@end

@implementation IWSAnnotations

+ (void)load
{
    IWSCopyMethods("IWSTextComments", "TMAScriptTextStorage");
    IWSRegisterCreator('comt', ^id(NSCreateCommand *command, id container) { return IWSMakeComment(command, container); });
    IWSRegisterCommandHandler([NSDeleteCommand class], ^BOOL(id command) { return IWSDeleteComments(command); });
    if (!IWSIsPages()) return;
    IWSCopyMethods("IWSTextChanges", "TMAScriptTextStorage");
    IWSCopyMethods("IWSTextFootnotes", "TMAScriptTextStorage");
    IWSCopyMethods("IWSPagesChangeTracking", "TPMacDocument");
    IWSRegisterCreator('cFtn', ^id(NSCreateCommand *command, id container) { return IWSMakeFootnote(command, container); });
    IWSRegisterCommandHandler([NSDeleteCommand class], ^BOOL(id command) { return IWSDeleteFootnotes(command); });
}

@end
