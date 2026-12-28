// Exercise real Objective-C method replacement and CFMessagePort transport
// with stand-in Dock objects. No hooks are installed in the running desktop.
#define WFHDOCK_TESTING 1
#import "../WFHDock.mm"
#import "../WFHDockMenu.mm"
#import <objc/message.h>
#include <assert.h>
#include "MenuTests.inc"

static NSUInteger gOpened, gDragged, gReceived;
static BOOL gHidden, gCollapsed;
static NSString *gReceivedPath, *gReceivedID;
static BOOL gRejectRequest;
static id gCurrentExpandedStack;
static void (^gDuringRemove)(void);
static NSString *const kTestPath = @"/tmp/stack folder/a #b 'c' \u2603.txt";
static NSString *const kAlternatePath = @"/tmp/stack folder/another document.txt";
static NSUInteger gTestButtons;
static NSUInteger TestPressedButtons(void) { return gTestButtons; }

@interface DOCKStackExpandedItemLayer : CALayer @end
@implementation DOCKStackExpandedItemLayer @end

@interface TestEvent : NSObject
@property BOOL controlKeyDown;
@end
@implementation TestEvent
@synthesize controlKeyDown;
@end

@interface DOCKStack : NSObject
@property BOOL expanded;
@property NSUInteger collapseCount;
+ (id)currentExpandedStack;
- (void)lostKeyFocus:(id)event;
@end
@implementation DOCKStack
@synthesize expanded, collapseCount;
- (id)init { if ((self = [super init])) expanded = YES; return self; }
+ (id)currentExpandedStack { return gCurrentExpandedStack; }
- (void)collapse
{
    if (!expanded) return;
    expanded = NO; ++collapseCount; gCollapsed = YES;
    id<WFHDockPrivate> modal = [(Class<WFHDockPrivate>)objc_getClass("ECModalEventController") sharedController];
    [modal removeHandler:self]; // Remove only this stack's handler, never a newer one.
    if (gCurrentExpandedStack == self) gCurrentExpandedStack = nil;
}
- (void)expandUsingHandler:(id)handler fromKeyboard:(BOOL)keyboard ignoringMouseDraggedEvents:(BOOL)ignore
{
    assert(!gDockRequestID && !gHeldStack); // Reconcile before native ownership changes.
    expanded = YES;
    gCurrentExpandedStack = self;
    id<WFHDockPrivate> modal = [(Class<WFHDockPrivate>)objc_getClass("ECModalEventController") sharedController];
    [modal addHandler:self externalEventSource:NO usingMouseHysteresis:NO];
}
- (void)lostKeyFocus:(id)event { [self collapse]; }
@end

@interface ECModalEventController : NSObject
@property(retain) id currentHandler;
@end
@implementation ECModalEventController
@synthesize currentHandler;
+ (id)sharedController
{
    static id events;
    if (!events) events = [[self alloc] init];
    return events;
}
- (void)removeHandler:(id)handler
{
    if (currentHandler == handler) {
        self.currentHandler = nil;
        // Detaching sends the stack a mouse-exited event, which clears its selection.
        if ([handler respondsToSelector:@selector(setSelectedIndex:)]) [handler setSelectedIndex:NSNotFound];
    }
    if (gDuringRemove) {
        void (^callback)(void) = gDuringRemove;
        gDuringRemove = nil;
        callback(); [callback release];
    }
}
- (void)addHandler:(id)handler externalEventSource:(BOOL)external usingMouseHysteresis:(BOOL)hysteresis
{
    id previous = [currentHandler retain];
    self.currentHandler = handler;
    if (previous != handler && [previous respondsToSelector:@selector(lostKeyFocus:)])
        [previous lostKeyFocus:nil];
    [previous release];
}
@end

@interface TestStack : DOCKStack
@property(retain) id fileLayer;
@property(retain) id alternateFileLayer;
@property NSUInteger index;
@property NSUInteger selectedIndex;
@property BOOL previewIsShown;
@property(retain) NSArray *paths; // Contents after the folder has changed.
@property(retain) NSString *previewedPath;
@end
@implementation TestStack
@synthesize fileLayer, alternateFileLayer, index, selectedIndex, previewIsShown, paths, previewedPath;
- (NSUInteger)numberOfItemsForLayer:(id)layer { assert(layer == self); return paths ? [paths count] : 25; }
// Dock's own sequence: space toggles a preview of the selected item, and only
// the stack that owns the input receives it.
- (BOOL)keyDown:(id)event
{
    id<WFHDockPrivate> modal = [(Class<WFHDockPrivate>)objc_getClass("ECModalEventController") sharedController];
    assert([modal currentHandler] == self && self.expanded && !gDockRequestID);
    assert([event keyData] == ' ' && ![event keyRepeat] && ![event commandKeyDown]);
    NSTimeInterval pressed = [(WFHDockSpaceKey *)event time] / (NSTimeInterval)NSEC_PER_SEC;
    assert(fabs([[NSProcessInfo processInfo] systemUptime] - pressed) < 1);
    previewIsShown = !previewIsShown;
    self.previewedPath = previewIsShown ? [[self expandedStackValueForKey:@"previewURL" atIndex:selectedIndex
        withItemInfo:[self itemInfo] maximumViewableItems:25] path] : nil;
    return YES;
}
- (id)expandedLayer { return self; }
- (id)stackHandler { return self; }
- (id)itemInfo { return @{@"nested": @YES}; }
- (id)stack { return self; }
- (id)imageForItemAtIndex:(NSUInteger)i globalBounds:(CGRect *)bounds
{
    assert(i == index || i == index + 1);
    *bounds = CGRectMake(i == index ? 400 : 500, 200, 64, 64);
    return nil;
}
- (NSUInteger)maximumViewableItems { return 25; }
- (NSUInteger)itemIndexForExpandedItemLayer:(id)layer
{
    return layer == fileLayer ? index : layer && layer == alternateFileLayer ? index + 1 : NSNotFound;
}
// The stack's superlayer sits away from the window's origin, so a point in the
// window's coordinates is not one that hitTest: understands.
- (CGPoint)convertPointFromGlobal:(CGPoint)point { return CGPointMake(point.x + 1000, point.y + 700); }
- (id)superlayer
{
    static CALayer *root, *container;
    if (!container) {
        root = [[CALayer alloc] init]; container = [[CALayer alloc] init];
        container.anchorPoint = CGPointZero; container.position = CGPointMake(1000, 700);
        [root addSublayer:container];
    }
    return container;
}
- (id)hitTest:(CGPoint)point
{
    if (CGRectContainsPoint(CGRectMake(400, 200, 64, 64), point)) return fileLayer;
    if (alternateFileLayer && CGRectContainsPoint(CGRectMake(500, 200, 64, 64), point))
        return [[alternateFileLayer sublayers] firstObject] ?: alternateFileLayer;
    return nil;
}
- (id)expandedStackValueForKey:(id)key atIndex:(NSUInteger)i
                  withItemInfo:(id)info maximumViewableItems:(NSUInteger)maximum
{
    assert([key isEqual:@"previewURL"] && maximum == 25 && [info[@"nested"] boolValue]);
    if (paths) return [NSURL fileURLWithPath:paths[i]];
    assert(i == index || i == index + 1);
    return i == 24 ? nil : [NSURL fileURLWithPath:i == index ? kTestPath : kAlternatePath];
}
- (bool)hideImmediately { gHidden = YES; return true; }
- (int)setVisible:(BOOL)value { return 42; } // Deliberately incompatible return type.
- (BOOL)leftMouseDown:(id)event inLayer:(id)layer { return YES; }
- (BOOL)leftMouseUp:(id)event inLayer:(id)layer { ++gOpened; return YES; }
- (BOOL)leftMouseDragged:(id)event inLayer:(id)layer { ++gDragged; return YES; }
- (void)dealloc
{
    [fileLayer release]; [alternateFileLayer release]; [paths release]; [previewedPath release];
    [super dealloc];
}
@end

@interface TestSpringboard : NSObject
@property BOOL visible;
@property bool showLaunchpadGestureEnabled;
- (void)setVisible:(BOOL)value slow:(BOOL)slow;
- (bool)fluidGestureStart:(id)gesture;
- (void)fluidGestureProgress:(id)gesture;
- (void)fluidGestureEnd:(id)gesture;
@end
@implementation TestSpringboard
@synthesize visible, showLaunchpadGestureEnabled;
- (void)setVisible:(BOOL)value slow:(BOOL)slow { visible = value; }
- (bool)fluidGestureStart:(id)gesture { visible = YES; return true; }
- (void)fluidGestureProgress:(id)gesture { visible = YES; }
- (void)fluidGestureEnd:(id)gesture { visible = YES; }
@end
@interface TestLaunchpad : TestSpringboard @end
@implementation TestLaunchpad @end
@interface TestDashboard : TestSpringboard @end
@implementation TestDashboard @end

static CFDataRef ReceiveTestMenu(CFMessagePortRef port, SInt32 message, CFDataRef data, void *info)
{
    @autoreleasepool {
        if (message == kCancelMenu) return NULL;
        assert(message == kShowMenu && !gHidden && !gCollapsed); // Keep the native stack visible.
        assert(![(ECModalEventController *)[ECModalEventController sharedController] currentHandler]);
        NSDictionary *request = [NSPropertyListSerialization propertyListWithData:(NSData *)data
                                      options:0 format:NULL error:NULL];
        [gReceivedPath release];
        gReceivedPath = [request[@"path"] copy];
        [gReceivedID release];
        gReceivedID = [request[@"requestID"] copy];
        assert([request[@"x"] isKindOfClass:[NSNumber class]] && [request[@"y"] isKindOfClass:[NSNumber class]]);
        ++gReceived;
    }
    const UInt8 accepted = gRejectRequest ? 0 : 1;
    return CFDataCreate(NULL, &accepted, 1);
}

static void DrainMenuCompletion(void)
{
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2];
    while (gDockRequestID && [deadline timeIntervalSinceNow] > 0)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, true);
    assert(!gDockRequestID);
}

static NSString *BeginOwnershipTestMenu(TestStack *stack)
{
    [stack expandUsingHandler:nil fromKeyboard:NO ignoringMouseDraggedEvents:NO];
    gCollapsed = NO;
    assert(WFHDockBeginClick(stack, nil, stack.fileLayer));
    assert(WFHDockEndClick(stack));
    assert(gHeldStack == stack && [gDockRequestID length] && stack.expanded);
    assert(stack.selectedIndex == stack.index); // Still highlighted without the input.
    return [[gDockRequestID copy] autorelease];
}

static void TestSessionOwnership(TestStack *a)
{
    TestStack *b = [[[TestStack alloc] init] autorelease];
    b.fileLayer = [[[NSObject alloc] init] autorelease]; b.index = 7;
    ECModalEventController *modal = [ECModalEventController sharedController];
    NSObject *otherUI = [[[NSObject alloc] init] autorelease];
    NSString *old = BeginOwnershipTestMenu(a);
    WFHDockFinderDisconnected(gFinderRemote, NULL); // A queued obsolete signal must not end a valid session.
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, true);
    assert([gDockRequestID isEqual:old] && a.expanded);
    [b expandUsingHandler:nil fromKeyboard:NO ignoringMouseDraggedEvents:NO];
    assert(!a.expanded && b.expanded && modal.currentHandler == b && !gDockRequestID);
    WFHDockFinishDockMenu(old, YES);
    assert(b.expanded && modal.currentHandler == b);

    // Completion cleanup owns A even if a current-stack change bypassed the
    // lifecycle hooks. It must neither abandon A nor close or unregister B.
    for (NSUInteger recovery = 0; recovery < 2; ++recovery) {
        old = BeginOwnershipTestMenu(a);
        b.expanded = YES; gCurrentExpandedStack = b; modal.currentHandler = b;
        NSUInteger closedB = b.collapseCount;
        WFHDockFinishDockMenu(old, recovery == 0);
        assert(!a.expanded && b.expanded && b.collapseCount == closedB);
        assert(gCurrentExpandedStack == b && modal.currentHandler == b && !gHeldStack);
    }

    old = BeginOwnershipTestMenu(a);
    NSUInteger closedA = a.collapseCount;
    [a collapse]; // Native dismissal must revoke the remote menu and session.
    assert(!a.expanded && !gDockRequestID && a.collapseCount == closedA + 1);
    WFHDockFinishDockMenu(old, YES); [a collapse];
    assert(a.collapseCount == closedA + 1);

    old = BeginOwnershipTestMenu(a);
    [modal addHandler:otherUI externalEventSource:YES usingMouseHysteresis:YES];
    assert(!a.expanded && !gHeldStack && modal.currentHandler == otherUI);
    WFHDockFinishDockMenu(old, YES);
    assert(modal.currentHandler == otherUI);

    // Removing the input handler itself can run native completion blocks.
    // A takeover inside one of those blocks must abort the unfinished handoff.
    [a expandUsingHandler:nil fromKeyboard:NO ignoringMouseDraggedEvents:NO];
    gCollapsed = NO;
    assert(WFHDockBeginClick(a, nil, a.fileLayer));
    gDuringRemove = [^{ [modal addHandler:otherUI externalEventSource:YES usingMouseHysteresis:NO]; } copy];
    assert(WFHDockEndClick(a));
    assert(!a.expanded && modal.currentHandler == otherUI && !gDockRequestID && !gPreviousHandler && !gHeldStack);

    // A stale completion cannot end a newer session, even on the same stack.
    old = BeginOwnershipTestMenu(a);
    NSString *current = BeginOwnershipTestMenu(b);
    WFHDockFinishDockMenu(old, YES);
    assert([gDockRequestID isEqual:current] && gHeldStack == b && b.expanded && !a.expanded);
    WFHDockFinishDockMenu(current, YES);

    // Exercise both orderings of menu completion, stack switching and native
    // dismissal repeatedly. At every event boundary, an expanded stack must
    // still have its native input handler or be owned by the active session.
    TestStack *stacks[] = { a, b };
    for (NSUInteger round = 0; round < 24; ++round) {
        TestStack *first = stacks[round % 2], *next = stacks[(round + 1) % 2];
        old = BeginOwnershipTestMenu(first);
        if (round % 3 == 0) {
            WFHDockFinishDockMenu(old, YES);
            [next expandUsingHandler:nil fromKeyboard:YES ignoringMouseDraggedEvents:NO];
        }
        else if (round % 3 == 1) {
            [next expandUsingHandler:nil fromKeyboard:NO ignoringMouseDraggedEvents:NO];
            WFHDockFinishDockMenu(old, YES);
        }
        else {
            [first collapse];
            [next expandUsingHandler:nil fromKeyboard:NO ignoringMouseDraggedEvents:NO];
            WFHDockFinishDockMenu(old, NO);
        }
        assert(!first.expanded && next.expanded && gCurrentExpandedStack == next);
        assert(modal.currentHandler == next && !gHeldStack && !gDockRequestID);
    }
    [a expandUsingHandler:nil fromKeyboard:NO ignoringMouseDraggedEvents:NO];
    gCollapsed = NO;
    puts("WFHDock: stack ownership, modal takeover and callback-ordering checks passed.");
}

static void TestSameStackReplacement(TestStack *stack)
{
    stack.fileLayer = [DOCKStackExpandedItemLayer layer];
    stack.alternateFileLayer = [DOCKStackExpandedItemLayer layer];
    // Clicking a filename/image sublayer must resolve to its owning file item.
    [(CALayer *)stack.alternateFileLayer addSublayer:[CALayer layer]];
    NSString *oldID = BeginOwnershipTestMenu(stack);
    CGFloat primaryTop = NSMaxY([[[NSScreen screens] firstObject] frame]);
    NSDictionary *click = @{@"requestID": oldID, @"x": @520, @"y": @(primaryTop - 220), @"button": @2};
    NSUInteger closed = stack.collapseCount, received = gReceived;
    gReadPressedButtons = TestPressedButtons; gTestButtons = 2;
    assert(WFHDockTryReplaceMenu(click));
    NSString *replacementID = [[gDockRequestID copy] autorelease];
    assert(![replacementID isEqual:oldID] && stack.selectedIndex == stack.index + 1);
    assert(stack.expanded && stack.collapseCount == closed && gHeldStack == stack && gReplacementTimer);
    WFHDockSendPendingMenu(gReplacementTimer);
    assert(gReceived == received); // Never show the new menu until button release.
    WFHDockFinishDockMenu(oldID, YES);
    assert([gDockRequestID isEqual:replacementID] && stack.expanded);
    gTestButtons = 0; WFHDockSendPendingMenu(gReplacementTimer);
    assert(gReceived == received + 1 && [gReceivedPath isEqual:kAlternatePath]);
    assert(!gReplacementTimer && stack.expanded && stack.collapseCount == closed);

    // Use the real completion port to switch back, including Ctrl-click.
    NSDictionary *back = @{@"x": @420, @"y": @(primaryTop - 220), @"button": @1};
    received = gReceived; gTestButtons = 1;
    WFHDockNotifyMenuFinished(@{@"requestID": replacementID}, back);
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2];
    while ([gDockRequestID isEqual:replacementID] && [deadline timeIntervalSinceNow] > 0)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, true);
    assert(stack.expanded && stack.selectedIndex == stack.index && ![gDockRequestID isEqual:replacementID]);
    assert(gReplacementTimer && gReceived == received);
    gTestButtons = 0; WFHDockSendPendingMenu(gReplacementTimer);
    assert([gReceivedPath isEqual:kTestPath] && stack.collapseCount == closed);
    WFHDockFinishDockMenu(gDockRequestID, YES);
    assert(!stack.expanded && stack.collapseCount == closed + 1);

    // A rejected replacement restores the original stack's input, leaving no
    // pending timer or detached session for a subsequent ordinary click.
    oldID = BeginOwnershipTestMenu(stack);
    assert(WFHDockTryReplaceMenu(@{@"requestID": oldID, @"x": @520, @"y": @(primaryTop - 220), @"button": @2}));
    gRejectRequest = YES;
    WFHDockSendPendingMenu(gReplacementTimer);
    gRejectRequest = NO;
    assert(stack.expanded && !gHeldStack && !gReplacementTimer && !gDockRequestID);
    assert([(ECModalEventController *)[ECModalEventController sharedController] currentHandler] == stack);

    // A switch that is waiting for mouse-up is revoked by a different stack.
    oldID = BeginOwnershipTestMenu(stack);
    gTestButtons = 2;
    assert(WFHDockTryReplaceMenu(@{@"requestID": oldID, @"x": @520, @"y": @(primaryTop - 220), @"button": @2}));
    NSTimer *stale = [gReplacementTimer retain];
    TestStack *other = [[[TestStack alloc] init] autorelease];
    [other expandUsingHandler:nil fromKeyboard:NO ignoringMouseDraggedEvents:NO];
    assert(!stack.expanded && other.expanded && !gReplacementTimer && !gReplacementRequest);
    WFHDockSendPendingMenu(stale); [stale release];
    assert(gCurrentExpandedStack == other && other.expanded);

    // Background clicks retain normal dismissal behavior, never replacement.
    oldID = BeginOwnershipTestMenu(stack);
    assert(!WFHDockTryReplaceMenu(@{@"requestID": oldID, @"x": @20, @"y": @20, @"button": @2}));
    WFHDockFinishDockMenu(oldID, YES);
    assert(!stack.expanded && !gHeldStack);
    oldID = BeginOwnershipTestMenu(stack);
    stack.index = 24; // Synthetic Finder item has no file URL.
    assert(!WFHDockTryReplaceMenu(@{@"requestID": oldID, @"x": @420, @"y": @(primaryTop - 220), @"button": @2}));
    WFHDockFinishDockMenu(oldID, YES); stack.index = 7;
    gReadPressedButtons = WFHDockPressedButtons;
    gTestButtons = 0;
    [stack expandUsingHandler:nil fromKeyboard:NO ignoringMouseDraggedEvents:NO]; gCollapsed = NO;
    puts("WFHDock: same-stack replacement, button-release gating and takeover checks passed.");
}

static void TestQuickLook(TestStack *stack)
{
    ECModalEventController *modal = [ECModalEventController sharedController];
    NSUInteger closed = stack.collapseCount;

    // Through the real completion port, as Finder sends it.
    NSString *request = BeginOwnershipTestMenu(stack);
    assert([gDockRequestPath isEqual:kTestPath] && !modal.currentHandler);
    WFHDockNotifyMenuFinished(@{@"requestID": request}, nil, YES);
    DrainMenuCompletion();
    assert(stack.previewIsShown && [stack.previewedPath isEqual:kTestPath] && stack.selectedIndex == stack.index);
    assert(stack.expanded && modal.currentHandler == stack && stack.collapseCount == closed);
    assert(!gHeldStack && !gDockRequestPath);

    // With a preview already open, choosing Quick Look must not close it.
    request = BeginOwnershipTestMenu(stack);
    WFHDockQuickLookItem(request);
    assert(stack.previewIsShown && stack.expanded && modal.currentHandler == stack);

    // Files added, removed and reordered while the menu was open.
    stack.previewIsShown = NO;
    request = BeginOwnershipTestMenu(stack);
    stack.paths = @[@"/tmp/new 1", @"/tmp/new 2", @"/tmp/new 3", kTestPath, kAlternatePath];
    stack.selectedIndex = 1;
    WFHDockQuickLookItem(request);
    assert(stack.selectedIndex == 3 && [stack.previewedPath isEqual:kTestPath]);

    // A file that has gone must not be replaced by its neighbour.
    stack.previewIsShown = NO; stack.previewedPath = nil; stack.paths = nil;
    request = BeginOwnershipTestMenu(stack);
    stack.paths = @[@"/tmp/new 1", @"/tmp/new 2"];
    stack.selectedIndex = 1;
    WFHDockQuickLookItem(request);
    assert(!stack.previewIsShown && !stack.previewedPath && stack.expanded && modal.currentHandler == stack);
    stack.paths = nil;

    // A stale choice, or one whose stack has lost the input, previews nothing.
    request = BeginOwnershipTestMenu(stack);
    WFHDockQuickLookItem(@"stale choice");
    assert([gDockRequestID isEqual:request] && !stack.previewIsShown);
    TestStack *other = [[[TestStack alloc] init] autorelease];
    other.index = 7;
    [other expandUsingHandler:nil fromKeyboard:NO ignoringMouseDraggedEvents:NO];
    WFHDockQuickLookItem(request);
    assert(!stack.previewIsShown && !other.previewIsShown && other.expanded && modal.currentHandler == other);

    [stack expandUsingHandler:nil fromKeyboard:NO ignoringMouseDraggedEvents:NO];
    gCollapsed = NO;
    puts("WFHDock: in-stack Quick Look, changed folder and stale choice checks passed.");
}

@interface TestCancelableMenu : NSMenu
@property NSUInteger cancellationCount;
@end
@implementation TestCancelableMenu
@synthesize cancellationCount;
- (void)cancelTracking { ++cancellationCount; }
@end

static void TestFinderCancellation(void)
{
    TestCancelableMenu *visible = [[[TestCancelableMenu alloc] initWithTitle:@"not displayed"] autorelease];
    gStyledMenu = visible;
    gFinderRequestID = [@"active-request" copy]; gMenuPending = YES;
    assert(!WFHDockCancelFinderRequest(@"previous-request") && visible.cancellationCount == 0);
    assert(WFHDockCancelFinderRequest(@"active-request") && visible.cancellationCount == 1);
    WFHDockCompleteFinderRequest(@{@"requestID": @"previous-request"});
    assert([gFinderRequestID isEqual:@"active-request"] && gMenuPending);
    WFHDockCompleteFinderRequest(@{@"requestID": @"active-request"});
    gStyledMenu = nil;
    assert(!gFinderRequestID && !gMenuPending);
    NSDictionary *request = @{@"path": @"/tmp/not-opened-by-this-test", @"x": @10, @"y": @10, @"requestID": @"cancel-before-presentation"};
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:request format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    CFDataRef reply = WFHDockReceive(NULL, kShowMenu, (CFDataRef)data, NULL);
    assert(CFDataGetBytePtr(reply)[0] == 1 && gMenuPending); CFRelease(reply);
    assert(!WFHDockCancelFinderRequest(@"stale request") && !gFinderRequestCancelled);
    NSData *cancel = [request[@"requestID"] dataUsingEncoding:NSUTF8StringEncoding];
    reply = WFHDockReceive(NULL, kCancelMenu, (CFDataRef)cancel, NULL);
    assert(CFDataGetBytePtr(reply)[0] == 1 && gFinderRequestCancelled); CFRelease(reply);
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2];
    while (gMenuPending && [deadline timeIntervalSinceNow] > 0)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, true);
    // Node-copy functions are unset here: attempting to present the abandoned
    // menu would fail this test instead of ever creating a Finder menu/window.
    assert(!gMenuPending && !gFinderRequestID && !gFinderRequestCancelled);
}

int main(void)
{
    @autoreleasepool {
        TestMenuPresentation();
        // Signature mismatches must be rejected without modifying the target.
        IMP before = class_getMethodImplementation([TestStack class], @selector(setVisible:));
        assert(!WFHDockInstall([TestStack class], [WFHDockLaunchpadHooks class], @selector(setVisible:), NULL, NO));
        assert(class_getMethodImplementation([TestStack class], @selector(setVisible:)) == before);
        SEL events[] = { @selector(leftMouseDown:inLayer:), @selector(leftMouseUp:inLayer:),
            @selector(leftMouseDragged:inLayer:), @selector(rightMouseDown:inLayer:),
            @selector(rightMouseUp:inLayer:), @selector(rightMouseDragged:inLayer:) };
        IMP *originals[] = { &gLeftDown, &gLeftUp, &gLeftDragged, &gRightDown, &gRightUp, &gRightDragged };
        for (NSUInteger i = 0; i < 6; ++i)
            assert(WFHDockInstall([TestStack class], [WFHDockStackHooks class], events[i], originals[i], i >= 3));

        assert(WFHDockInstall([DOCKStack class], [WFHDockFocusHooks class], @selector(lostKeyFocus:), &gLostKeyFocus, NO));
        assert(WFHDockInstall([DOCKStack class], [WFHDockLifecycleHooks class],
            @selector(expandUsingHandler:fromKeyboard:ignoringMouseDraggedEvents:), &gStackExpand, NO));
        assert(WFHDockInstall([DOCKStack class], [WFHDockLifecycleHooks class], @selector(collapse), &gStackCollapse, NO));
        assert(WFHDockInstall([ECModalEventController class], [WFHDockLifecycleHooks class],
            @selector(addHandler:externalEventSource:usingMouseHysteresis:), &gAddModalHandler, NO));
        TestStack *stack = [[[TestStack alloc] init] autorelease];
        gCurrentExpandedStack = stack;
        ECModalEventController *modal = [ECModalEventController sharedController];
        modal.currentHandler = stack;
        stack.fileLayer = [[[NSObject alloc] init] autorelease];
        stack.index = 7; // Not the hovered item or a top-level folder index.
        TestEvent *event = [[[TestEvent alloc] init] autorelease];
        [stack leftMouseDown:event inLayer:stack.fileLayer];
        [stack leftMouseDragged:event inLayer:stack.fileLayer];
        [stack leftMouseUp:event inLayer:stack.fileLayer];
        assert(gOpened == 1 && gDragged == 1);

        CFMessagePortContext context = {0, NULL, NULL, NULL, NULL};
        CFMessagePortRef server = CFMessagePortCreateLocal(NULL, (CFStringRef)WFHDockPortName(), ReceiveTestMenu, &context, NULL);
        assert(server);
        dispatch_queue_t queue = dispatch_queue_create("WFHDock.RuntimeTests", DISPATCH_QUEUE_SERIAL);
        CFMessagePortSetDispatchQueue(server, queue);
        gMenuPort = CFMessagePortCreateLocal(NULL, (CFStringRef)WFHDockCompletionPortName(), WFHDockMenuFinished, &context, NULL);
        assert(gMenuPort);
        CFRunLoopSourceRef source = CFMessagePortCreateRunLoopSource(NULL, gMenuPort, 0);
        CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
        CFRelease(source);
        id<WFHDockPrivate> hooked = (id)stack;
        for (NSUInteger secondary = 0; secondary < 2; ++secondary) {
            gHidden = NO;
            gCollapsed = NO;
            stack.expanded = YES; gCurrentExpandedStack = stack;
            modal.currentHandler = stack; // Reopen the stack for the next context click.
            event.controlKeyDown = secondary == 0;
            SEL down = secondary == 0 ? events[0] : events[3];
            SEL drag = secondary == 0 ? events[2] : events[5];
            SEL up = secondary == 0 ? events[1] : events[4];
            assert(((BOOL (*)(id, SEL, id, id))objc_msgSend)(hooked, down, event, stack.fileLayer));
            assert(((BOOL (*)(id, SEL, id, id))objc_msgSend)(hooked, drag, event, stack.fileLayer));
            assert(gReceived == secondary); // Nothing sent while the button is down.
            event.controlKeyDown = NO; // Releasing Control first must not open the file.
            assert(((BOOL (*)(id, SEL, id, id))objc_msgSend)(hooked, up, event, stack.fileLayer));
            assert(gReceived == secondary + 1 && [gReceivedPath isEqual:kTestPath]);
            assert(stack.selectedIndex == stack.index && !gHidden && !gCollapsed);
            [stack lostKeyFocus:nil]; // Finder's focus handoff must leave this stack visible.
            assert(stack.expanded && !gCollapsed);
            assert([gDockRequestID isEqual:gReceivedID]);
            WFHDockFinishDockMenu(@"stale completion", YES);
            assert(gDockRequestID); // A previous menu cannot restore a new session.
            WFHDockNotifyMenuFinished(@{@"requestID": gReceivedID});
            DrainMenuCompletion();
            assert(!modal.currentHandler && !gDockRequestID && gCollapsed);
            assert(gOpened == 1 && gDragged == 1);
        }
        gCollapsed = NO;
        stack.expanded = YES; gCurrentExpandedStack = stack;
        modal.currentHandler = stack;
        stack.index = 24;
        assert(!WFHDockBeginClick(stack, event, stack.fileLayer));
        assert(!WFHDockBeginClick(stack, event, nil));
        stack.index = 7;
        assert(WFHDockBeginClick(stack, event, stack.fileLayer));
        [stack leftMouseDown:event inLayer:stack.fileLayer]; // A fresh normal click cancels stale capture.
        [stack leftMouseUp:event inLayer:stack.fileLayer];
        assert(gOpened == 2 && gReceived == 2);
        TestSessionOwnership(stack);
        TestSameStackReplacement(stack);
        TestQuickLook(stack);
        TestFinderCancellation();
        gRejectRequest = YES;
        assert(WFHDockBeginClick(stack, event, stack.fileLayer));
        assert(WFHDockEndClick(stack));
        assert(!gDockRequestID && modal.currentHandler == stack && !gCollapsed);
        gRejectRequest = NO;
        assert(WFHDockBeginClick(stack, event, stack.fileLayer));
        assert(WFHDockEndClick(stack));
        assert(gDockRequestID && !modal.currentHandler);
        CFMessagePortInvalidate(server);
        CFMessagePortInvalidate(gFinderRemote); // Simulate Finder's port-death notification.
        DrainMenuCompletion();
        assert(!gDockRequestID && modal.currentHandler == stack && !gCollapsed);
        CFRelease(server);
        dispatch_release(queue);
        assert(WFHDockBeginClick(stack, event, stack.fileLayer));
        assert(WFHDockEndClick(stack)); // Missing Finder must consume the click without Open.
        assert(gOpened == 2);

        SEL lp[] = { @selector(setVisible:slow:), @selector(setVisible:),
            @selector(setShowLaunchpadGestureEnabled:), @selector(showLaunchpadGestureEnabled),
            @selector(fluidGestureStart:), @selector(fluidGestureProgress:), @selector(fluidGestureEnd:) };
        IMP *lpOriginals[] = { &gVisibleSlow, &gVisible, &gGestureEnabled, NULL, NULL, NULL, NULL };
        for (NSUInteger i = 0; i < 7; ++i)
            assert(WFHDockInstall([TestLaunchpad class], [WFHDockLaunchpadHooks class], lp[i], lpOriginals[i], NO));
        TestLaunchpad *launchpad = [[[TestLaunchpad alloc] init] autorelease];
        [launchpad setVisible:YES slow:NO];
        assert(!launchpad.visible);
        launchpad.visible = YES;
        assert(!launchpad.visible);
        launchpad.showLaunchpadGestureEnabled = true;
        assert(!launchpad.showLaunchpadGestureEnabled);
        assert(![launchpad fluidGestureStart:nil]);
        [launchpad fluidGestureProgress:nil];
        [launchpad fluidGestureEnd:nil];
        assert(!launchpad.visible);
        [launchpad setVisible:NO slow:NO];
        launchpad.visible = NO;
        TestDashboard *dashboard = [[[TestDashboard alloc] init] autorelease];
        [dashboard setVisible:YES slow:NO];
        assert(dashboard.visible); // Inherited hooks must not alter Dashboard/Springboard.
        assert([dashboard fluidGestureStart:nil]);

        UInt8 bytes[] = {0, 1, 2};
        CFDataRef bad = CFDataCreate(NULL, bytes, sizeof bytes);
        CFDataRef reply = WFHDockReceive(NULL, kShowMenu, bad, NULL);
        assert(CFDataGetBytePtr(reply)[0] == 0 && !gMenuPending);
        CFRelease(reply);
        CFRelease(bad);
        [gReceivedPath release];
        [gReceivedID release];
        CFMessagePortInvalidate(gMenuPort);
        CFRelease(gMenuPort);
        gMenuPort = NULL;
        [stack lostKeyFocus:nil];
        assert(gCollapsed); // Ordinary focus loss is not suppressed.
        puts("WFHDock: runtime hook, input, IPC, failure and Launchpad isolation checks passed.");
    }
    return 0;
}
