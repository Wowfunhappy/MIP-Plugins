// Real Objective-C replacements and NSArrayController filtering, with stand-in
// Notes editors/windows. No Notes process, account, database or desktop changes.
#define WFHNOTES_TESTING 1
#import "../WFHNotes.m"
#include <assert.h>

@interface NoteListArrayController : NSArrayController @end
@implementation NoteListArrayController @end

@interface NFNote : NSObject
@property BOOL blank;
@property NSUInteger trashCount;
- (void)undoablyMoveToTrash;
@end
@implementation NFNote
@synthesize blank, trashCount;
- (void)undoablyMoveToTrash { ++trashCount; }
@end

@interface PadViewController : NSObject
@property(retain) id representedObject;
@property(retain) id parentController;
@property NSUInteger commits;
@property NSUInteger cleanups;
@property BOOL throwException;
@property(retain) PadViewController *nested;
@property(retain) NFNote *unrelatedNote;
- (void)webViewDidBeginEditing:(id)notification;
- (void)_finalizeCurrentEditingSession;
@end
@implementation PadViewController
@synthesize representedObject, parentController, commits, cleanups, throwException, nested, unrelatedNote;
- (void)webViewDidBeginEditing:(id)notification
{
    // Notes 284 does this even when an existing note gains focus.
    if ([parentController isKindOfClass:[NSArrayController class]])
        [parentController setFilterPredicate:nil];
    if (nested) [nested webViewDidBeginEditing:nil];
    if (throwException) [NSException raise:@"TestException" format:@"editing"];
}
- (void)_finalizeCurrentEditingSession
{
    ++commits;
    if (nested) [nested _finalizeCurrentEditingSession];
    if (throwException) [NSException raise:@"TestException" format:@"finalizing"];
    if ([representedObject blank]) [representedObject undoablyMoveToTrash];
    [unrelatedNote undoablyMoveToTrash];
    ++cleanups;
}
- (void)dealloc
{
    [representedObject release]; [parentController release];
    [nested release]; [unrelatedNote release]; [super dealloc];
}
@end

@interface SingleNoteWindowController : NSObject
@property(retain) id displayedNote;
@property(retain) id padViewController;
@end
@implementation SingleNoteWindowController
@synthesize displayedNote, padViewController;
- (void)dealloc { [displayedNote release]; [padViewController release]; [super dealloc]; }
@end

@interface TestWindow : NSObject
@property BOOL visible;
@property BOOL miniaturized;
@property(retain) id windowController;
- (BOOL)isVisible;
@end
@implementation TestWindow
@synthesize visible, miniaturized, windowController;
- (BOOL)isVisible { return visible; }
- (BOOL)isMiniaturized { return miniaturized; }
- (void)dealloc { [windowController release]; [super dealloc]; }
@end

@interface TestApplication : NSObject
@property(retain) NSArray *windows;
@end
@implementation TestApplication
@synthesize windows;
- (void)dealloc { [windows release]; [super dealloc]; }
@end

int main(void)
{
    @autoreleasepool {
        IMP superclassFilter = class_getMethodImplementation([NSArrayController class], @selector(setFilterPredicate:));
        assert(!WFHNotesHasSignature([NFNote class], @selector(undoablyMoveToTrash), "@@:"));
        assert(!WFHNotesHasSignature(Nil, @selector(undoablyMoveToTrash), "v@:"));
        assert(WFHNotesInstallSearch());
        assert(WFHNotesInstallDrafts());
        assert(class_getMethodImplementation([NSArrayController class], @selector(setFilterPredicate:)) == superclassFilter);

        NoteListArrayController *list = [[[NoteListArrayController alloc] initWithContent:
            @[@"apple one", @"pear", @"apple two"]] autorelease];
        NSPredicate *search = [NSPredicate predicateWithFormat:@"SELF CONTAINS %@", @"apple"];
        [list setFilterPredicate:search];
        [list setSelectionIndex:1];
        PadViewController *main = [[[PadViewController alloc] init] autorelease];
        NFNote *note = [[[NFNote alloc] init] autorelease];
        main.representedObject = note;
        main.parentController = list;
        [main webViewDidBeginEditing:nil];
        assert([list filterPredicate] == search && [[list arrangedObjects] count] == 2);
        assert([list selectionIndex] == 1);
        [main webViewDidBeginEditing:nil]; // Repeated focus keeps the filter.
        assert([list filterPredicate] == search);
        [list setFilterPredicate:nil]; // Search cancel / new-note reset still works.
        assert([[list arrangedObjects] count] == 3);
        [list setFilterPredicate:search];
        main.representedObject = nil; // Empty editor can create a new note.
        [main webViewDidBeginEditing:nil];
        assert(![list filterPredicate]);
        main.representedObject = note;

        // A different controller's reset is not captured by this editor.
        NoteListArrayController *other = [[[NoteListArrayController alloc] init] autorelease];
        PadViewController *inner = [[[PadViewController alloc] init] autorelease];
        inner.parentController = other;
        main.nested = inner;
        [list setFilterPredicate:search];
        [other setFilterPredicate:search];
        [main webViewDidBeginEditing:nil];
        assert([list filterPredicate] == search && ![other filterPredicate]);
        main.nested = nil;
        main.throwException = YES;
        @try { [main webViewDidBeginEditing:nil]; assert(0); } @catch (NSException *e) {}
        assert(!gPreservedSearchController);
        [list setFilterPredicate:nil];
        assert(![list filterPredicate]);
        main.throwException = NO;

        TestApplication *app = [[[TestApplication alloc] init] autorelease];
        NSApplication *savedApplication = NSApp;
        NSApp = (NSApplication *)app;
        PadViewController *minimal = [[[PadViewController alloc] init] autorelease];
        minimal.representedObject = note;
        SingleNoteWindowController *single = [[[SingleNoteWindowController alloc] init] autorelease];
        single.displayedNote = note;
        single.padViewController = minimal;
        TestWindow *window = [[[TestWindow alloc] init] autorelease];
        window.visible = YES;
        window.windowController = single;
        app.windows = @[window];
        note.blank = YES;
        [main _finalizeCurrentEditingSession]; // Main closes, blank minimal survives.
        assert(note.trashCount == 0 && main.commits == 1 && main.cleanups == 1);
        [main _finalizeCurrentEditingSession]; // Also survive switching list selection.
        assert(note.trashCount == 0 && !gProtectedDraft);
        NFNote *unrelated = [[[NFNote alloc] init] autorelease];
        main.unrelatedNote = unrelated;
        [main _finalizeCurrentEditingSession];
        assert(note.trashCount == 0 && unrelated.trashCount == 1);
        main.unrelatedNote = nil;

        note.blank = NO;
        [main _finalizeCurrentEditingSession]; // Nonempty notes retain native behavior.
        assert(note.trashCount == 0);
        note.blank = YES;
        main.throwException = YES;
        @try { [main _finalizeCurrentEditingSession]; assert(0); } @catch (NSException *e) {}
        assert(!gProtectedDraft);
        main.throwException = NO;
        [note undoablyMoveToTrash]; // Explicit Delete remains effective.
        assert(note.trashCount == 1);
        window.visible = NO;
        window.miniaturized = YES;
        [main _finalizeCurrentEditingSession]; // Minimized editors remain open.
        assert(note.trashCount == 1);
        window.miniaturized = NO;
        [main _finalizeCurrentEditingSession]; // Hidden/closed minimal is not an editor.
        assert(note.trashCount == 2);
        window.visible = YES;
        [minimal _finalizeCurrentEditingSession]; // Last editor cannot protect itself.
        assert(note.trashCount == 3 && minimal.cleanups == 1);
        single.displayedNote = unrelated;
        [main _finalizeCurrentEditingSession]; // A window for another note cannot protect it.
        assert(note.trashCount == 4);
        single.displayedNote = note;
        inner.representedObject = unrelated;
        unrelated.blank = YES;
        main.nested = inner;
        [main _finalizeCurrentEditingSession]; // Nested sessions restore the outer note.
        assert(note.trashCount == 4 && unrelated.trashCount == 2 && !gProtectedDraft);
        main.nested = nil;
        app.windows = @[];
        [main _finalizeCurrentEditingSession];
        assert(note.trashCount == 5);
        NSApp = savedApplication;
        NSLog(@"WFHNotes runtime tests passed");
    }
    return 0;
}
