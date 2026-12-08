// Notes 2.0 (284), OS X 10.9.5. Keep a note-list search while focusing
// an existing note. The predicate binding also keeps the search field text.
// A blank draft is still in use when another open single-note editor has
// it open; do not auto-trash it as the main editor finalizes its session.
#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>
#include <string.h>

@protocol WFHNotesPrivate <NSObject>
- (id)representedObject;
- (id)parentController;
- (id)displayedNote;
- (id)padViewController;
@end

static IMP gBeginEditing, gSetFilter;
static IMP gFinalize, gMoveToTrash;
// These callbacks run synchronously on the main thread. Save/restore the
// previous controller so nested callbacks and exceptions cannot leak scope.
static id gPreservedSearchController;
static id gProtectedDraft;

static void WFHNotesBeginEditing(id<WFHNotesPrivate> self, SEL cmd, id notification)
{
    id previous = gPreservedSearchController;
    BOOL mainThread = [NSThread isMainThread];
    if (mainThread)
        gPreservedSearchController = [self representedObject] ? [self parentController] : nil;
    @try {
        ((void (*)(id, SEL, id))gBeginEditing)(self, cmd, notification);
    } @finally {
        if (mainThread) gPreservedSearchController = previous;
    }
}

static void WFHNotesSetFilter(id self, SEL cmd, id predicate)
{
    if (!predicate && [NSThread isMainThread] && self == gPreservedSearchController)
        return;
    ((void (*)(id, SEL, id))gSetFilter)(self, cmd, predicate);
}

static BOOL WFHNotesHasOtherEditor(id note, id pad)
{
    if (!note) return NO;
    Class single = NSClassFromString(@"SingleNoteWindowController");
    for (NSWindow *window in [NSApp windows]) {
        id<WFHNotesPrivate> controller = [window windowController];
        if (([window isVisible] || [window isMiniaturized]) && [controller isKindOfClass:single] &&
            [controller displayedNote] == note && [controller padViewController] != pad)
            return YES;
    }
    return NO;
}

static void WFHNotesFinalize(id<WFHNotesPrivate> self, SEL cmd)
{
    BOOL mainThread = [NSThread isMainThread];
    id note = mainThread ? [[self representedObject] retain] : nil;
    id previous = gProtectedDraft;
    if (mainThread) gProtectedDraft = WFHNotesHasOtherEditor(note, self) ? note : nil;
    @try {
        ((void (*)(id, SEL))gFinalize)(self, cmd);
    } @finally {
        if (mainThread) gProtectedDraft = previous;
        [note release];
    }
}

static void WFHNotesMoveToTrash(id self, SEL cmd)
{
    // Only the synchronous auto-delete in _finalizeCurrentEditingSession
    // is suppressed. Explicit Delete and closing the last editor still work.
    if ([NSThread isMainThread] && self == gProtectedDraft) return;
    ((void (*)(id, SEL))gMoveToTrash)(self, cmd);
}

static BOOL WFHNotesHasSignature(Class cls, SEL selector, const char *types)
{
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) return NO;
    NSMethodSignature *actual = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    NSMethodSignature *expected = [NSMethodSignature signatureWithObjCTypes:types];
    if ([actual numberOfArguments] != [expected numberOfArguments] ||
        strcmp([actual methodReturnType], [expected methodReturnType])) return NO;
    for (NSUInteger i = 0; i < [actual numberOfArguments]; ++i)
        if (strcmp([actual getArgumentTypeAtIndex:i], [expected getArgumentTypeAtIndex:i])) return NO;
    return YES;
}

// Use a local override for inherited methods; NSArrayController itself must
// keep its normal behavior. Preflight each complete feature before replacing.
static void WFHNotesReplace(Class cls, SEL selector, IMP replacement, IMP *original)
{
    Method method = class_getInstanceMethod(cls, selector);
    *original = method_getImplementation(method);
    if (!class_addMethod(cls, selector, replacement, method_getTypeEncoding(method)))
        method_setImplementation(method, replacement);
}

static BOOL WFHNotesInstallSearch(void)
{
    Class pad = NSClassFromString(@"PadViewController");
    Class list = NSClassFromString(@"NoteListArrayController");
    if (!WFHNotesHasSignature(pad, @selector(webViewDidBeginEditing:), "v@:@") ||
        !WFHNotesHasSignature(pad, @selector(representedObject), "@@:") ||
        !WFHNotesHasSignature(pad, @selector(parentController), "@@:") ||
        !WFHNotesHasSignature(list, @selector(setFilterPredicate:), "v@:@")) {
        NSLog(@"[WFHNotes] Search hooks unavailable; search behavior left unchanged");
        return NO;
    }
    WFHNotesReplace(list, @selector(setFilterPredicate:), (IMP)WFHNotesSetFilter, &gSetFilter);
    WFHNotesReplace(pad, @selector(webViewDidBeginEditing:), (IMP)WFHNotesBeginEditing, &gBeginEditing);
    return YES;
}

static BOOL WFHNotesInstallDrafts(void)
{
    Class pad = NSClassFromString(@"PadViewController");
    Class note = NSClassFromString(@"NFNote");
    Class single = NSClassFromString(@"SingleNoteWindowController");
    if (!WFHNotesHasSignature(pad, @selector(_finalizeCurrentEditingSession), "v@:") ||
        !WFHNotesHasSignature(pad, @selector(representedObject), "@@:") ||
        !WFHNotesHasSignature(note, @selector(undoablyMoveToTrash), "v@:") ||
        !WFHNotesHasSignature(single, @selector(displayedNote), "@@:") ||
        !WFHNotesHasSignature(single, @selector(padViewController), "@@:")) {
        NSLog(@"[WFHNotes] Draft hooks unavailable; draft cleanup left unchanged");
        return NO;
    }
    WFHNotesReplace(note, @selector(undoablyMoveToTrash), (IMP)WFHNotesMoveToTrash, &gMoveToTrash);
    WFHNotesReplace(pad, @selector(_finalizeCurrentEditingSession), (IMP)WFHNotesFinalize, &gFinalize);
    return YES;
}

#ifndef WFHNOTES_TESTING
@interface WFHNotes : NSObject @end
@implementation WFHNotes
+ (void)load
{
    @autoreleasepool {
        if (![[[NSBundle mainBundle] bundleIdentifier] isEqualToString:@"com.apple.Notes"])
            return;
        WFHNotesInstallSearch();
        WFHNotesInstallDrafts();
    }
}
@end
#endif
