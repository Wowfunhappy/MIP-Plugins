// Mavericks 10.9.5. Dock uses ECEvent/CALayer, not NSView/NSEvent, for
// stacks. Resolve the item through the current expanded handler (including
// drilled-into folders), then ask Finder to run its own context-menu code,
// limited to the commands in WFHDockMenu.mm. Finder owns the menu, validation,
// Services, Open With and command execution, except for Quick Look, which the
// stack performs itself. No Finder selection or folder window is changed.
//
// A per-user CFMessagePort bridges the two MIP hosts. Requests contain a file
// path and Cocoa screen coordinates; Finder acknowledges before tracking the
// menu. Only a secondary click is intercepted. Dock temporarily releases its
// modal input handler while Finder tracks the menu, keeping the stack visible.
// A completion message closes the stack. Quick Look and Finder failure restore
// stack input.

#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import "WFHDockMenu.h"
#include <math.h>
#include <unistd.h>

static char kClickRequest;
static CFMessagePortRef gMenuPort;
static BOOL gMenuPending;
static NSString *gFinderRequestID;
static BOOL gFinderRequestCancelled;
static id gHeldStack;
static id gHeldHandler;
static id gSuspendedEvents;
static id gPreviousHandler;
static NSString *gDockRequestID;
static NSString *gDockRequestPath;
static CFMessagePortRef gFinderRemote;
static pid_t gFinderPID;
static const SInt32 kCancelMenu = 3;
static const SInt32 kReplaceMenu = 4;
static const SInt32 kQuickLookItem = 5;
// Identifies the protocol as a whole: a host with a different set of messages
// refuses the request, which leaves the stack open and working.
static const SInt32 kShowMenu = 6;
static NSTimer *gReplacementTimer;
static NSDictionary *gReplacementRequest;
static NSUInteger WFHDockPressedButtons(void) { return [NSEvent pressedMouseButtons]; }
static NSUInteger (*gReadPressedButtons)(void) = WFHDockPressedButtons;
static BOOL WFHDockTryReplaceMenu(NSDictionary *click);
static void WFHDockSendPendingMenu(NSTimer *timer);
static void WFHDockQuickLookItem(NSString *requestID);

static void WFHDockStopPendingMenu(void)
{
    [gReplacementTimer invalidate]; [gReplacementTimer release]; gReplacementTimer = nil;
    [gReplacementRequest release]; gReplacementRequest = nil;
}

// Deliberately separate names from WFHFinder's C++ types. These are borrowed
// ABI views, never C++ objects whose destructor can release Finder's storage.
struct WFHDockNode { void *ref; };
struct WFHDockNodeVector {
    WFHDockNode *begin;
    WFHDockNode *end;
    WFHDockNode *capacity;
};
static void *(*gNodeCopyFromURL)(CFURLRef, void *, UInt32);
static void (*gDisposeNode)(void *);

@protocol WFHDockPrivate <NSObject>
- (BOOL)controlKeyDown;
- (id)expandedLayer;
- (id)stackHandler;
- (id)itemInfo;
- (NSUInteger)itemIndexForExpandedItemLayer:(id)layer;
- (NSUInteger)maximumViewableItems;
- (id)expandedStackValueForKey:(id)key atIndex:(NSUInteger)index
                  withItemInfo:(id)info maximumViewableItems:(NSUInteger)maximum;
- (id)stack;
- (id)imageForItemAtIndex:(NSUInteger)index globalBounds:(CGRect *)bounds;
- (void)setSelectedIndex:(NSUInteger)index;
- (CGPoint)convertPointFromGlobal:(CGPoint)point;
- (BOOL)expanded;
- (void)collapse;
- (void)expandUsingHandler:(id)handler fromKeyboard:(BOOL)keyboard ignoringMouseDraggedEvents:(BOOL)ignore;
- (BOOL)keyDown:(id)event;
- (BOOL)previewIsShown;
- (NSUInteger)selectedIndex;
- (NSUInteger)numberOfItemsForLayer:(id)layer;
+ (id)currentExpandedStack;
+ (id)sharedController;
- (id)currentHandler;
- (void)removeHandler:(id)handler;
- (void)addHandler:(id)handler externalEventSource:(BOOL)external usingMouseHysteresis:(BOOL)hysteresis;
+ (id)frontmostBrowserWindowControllerIncludingDesktop;
+ (id)firstDesktopWindowController;
- (id)activeBaseBrowserViewController;
- (id)desktopViewController;
- (NSView *)view;
+ (void)contextMenuClickedOnNodes:(const WFHDockNodeVector *)nodes
                          event:(NSEvent *)event clickedView:(NSView *)view
          browserViewController:(id)controller;
+ (void)clearContextMenuState;
@end

static NSString *WFHDockPortName(void)
{
#ifdef WFHDOCK_TESTING
    // Keep the runtime tests separate from an installed Finder service.
    return [NSString stringWithFormat:@"Wowfunhappy.WFHDock.Tests.%d", getpid()];
#else
    return [NSString stringWithFormat:@"Wowfunhappy.WFHDock.FinderMenu.%u", getuid()];
#endif
}

static NSString *WFHDockCompletionPortName(void)
{
    return [WFHDockPortName() stringByAppendingString:@".Dock"];
}

// All session state is confined to Dock's main thread. Hold the native stack
// itself, not a screenshot: directory updates and its real selection continue
// to draw while Finder owns the mouse and keyboard.
static void WFHDockFinishDockMenu(NSString *requestID, BOOL closeStack)
{
    if (!gDockRequestID || ![gDockRequestID isEqual:requestID]) return;
    NSString *finishedID = [gDockRequestID retain];
    [gDockRequestPath release]; gDockRequestPath = nil;
    id<WFHDockPrivate> stack = gHeldStack;
    id handler = gHeldHandler;
    id<WFHDockPrivate> events = gSuspendedEvents;
    id previous = gPreviousHandler;
    gHeldStack = nil;
    gHeldHandler = nil;
    gSuspendedEvents = nil;
    gPreviousHandler = nil;
    gFinderPID = 0;
    WFHDockStopPendingMenu();
    [gDockRequestID release];
    gDockRequestID = nil;
    if (gFinderRemote) {
        CFMessagePortSetInvalidationCallBack(gFinderRemote, NULL);
        // Revoke the remote menu too. A cancellation arriving before Finder's
        // queued presentation prevents that abandoned menu from appearing.
        NSData *cancel = [finishedID dataUsingEncoding:NSUTF8StringEncoding];
        CFMessagePortSendRequest(gFinderRemote, kCancelMenu, (CFDataRef)cancel, 0.25, 0, NULL, NULL);
        CFRelease(gFinderRemote);
        gFinderRemote = NULL;
    }
    @try {
        if ([stack expanded]) {
            BOOL stillOwnsInput = [(Class<WFHDockPrivate>)objc_getClass("DOCKStack") currentExpandedStack] == stack &&
                [events currentHandler] == previous;
            if (!closeStack && stillOwnsInput)
                [events addHandler:stack externalEventSource:NO usingMouseHysteresis:NO];
            else
                [stack collapse];
            // Always finish the stack this session detached, even when Dock's
            // current stack has changed. Native collapse removes that stack's
            // handler by identity and only clears the global stack if it owns it.
        }
    }
    @finally {
        [previous release];
        [events release];
        [stack release];
        [handler release];
        [finishedID release];
    }
}

static void WFHDockFinderDisconnected(CFMessagePortRef port, void *info)
{
    // Port death can arrive off the main thread. A stale invalidation must not
    // restore input for a later menu session.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (gFinderRemote == port && !CFMessagePortIsValid(gFinderRemote))
            WFHDockFinishDockMenu(gDockRequestID, NO);
    });
}

static CFDataRef WFHDockMenuFinished(CFMessagePortRef port, SInt32 message, CFDataRef data, void *info)
{
    if (message == kReplaceMenu && data) {
        id click = [NSPropertyListSerialization propertyListWithData:(NSData *)data options:0 format:NULL error:NULL];
        if ([click isKindOfClass:[NSDictionary class]])
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!WFHDockTryReplaceMenu(click)) WFHDockFinishDockMenu([click objectForKey:@"requestID"], YES);
            });
        return NULL;
    }
    if ((message == kShowMenu || message == kQuickLookItem) && data) {
        NSString *requestID = [[[NSString alloc] initWithData:(NSData *)data encoding:NSUTF8StringEncoding] autorelease];
        if (requestID)
            dispatch_async(dispatch_get_main_queue(), ^{
                if (message == kQuickLookItem) WFHDockQuickLookItem(requestID);
                else WFHDockFinishDockMenu(requestID, YES);
            });
    }
    return NULL;
}

static void WFHDockNotifyMenuFinished(NSDictionary *request, NSDictionary *replacement = nil, BOOL quickLook = NO)
{
    NSString *requestID = [request objectForKey:@"requestID"];
    if (![requestID isKindOfClass:[NSString class]]) return;
    CFMessagePortRef dock = CFMessagePortCreateRemote(NULL, (CFStringRef)WFHDockCompletionPortName());
    if (!dock) return;
    NSData *data;
    if (replacement) {
        NSMutableDictionary *click = [[replacement mutableCopy] autorelease];
        [click setObject:requestID forKey:@"requestID"];
        data = [NSPropertyListSerialization dataWithPropertyList:click format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    }
    else data = [requestID dataUsingEncoding:NSUTF8StringEncoding];
    SInt32 message = replacement ? kReplaceMenu : quickLook ? kQuickLookItem : kShowMenu;
    CFMessagePortSendRequest(dock, message, (CFDataRef)data, 0.25, 0, NULL, NULL);
    CFRelease(dock);
}

// Check the calling convention before replacing a private method. Adding a
// local override avoids modifying the superclass (notably Springboard, which
// Dashboard also uses). Missing optional event methods can be added explicitly.
static BOOL WFHDockSameSignature(Method a, Method b)
{
    if (!a || !b) return NO;
    NSMethodSignature *sa = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(a)];
    NSMethodSignature *sb = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(b)];
    if ([sa numberOfArguments] != [sb numberOfArguments] ||
        strcmp([sa methodReturnType], [sb methodReturnType])) return NO;
    for (NSUInteger i = 0; i < [sa numberOfArguments]; ++i)
        if (strcmp([sa getArgumentTypeAtIndex:i], [sb getArgumentTypeAtIndex:i])) return NO;
    return YES;
}

static BOOL WFHDockHasSignature(Class target, SEL selector, const char *types)
{
    Method method = class_getInstanceMethod(target, selector);
    if (!method) return NO;
    NSMethodSignature *actual = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    NSMethodSignature *expected = [NSMethodSignature signatureWithObjCTypes:types];
    if ([actual numberOfArguments] != [expected numberOfArguments] ||
        strcmp([actual methodReturnType], [expected methodReturnType])) return NO;
    for (NSUInteger i = 0; i < [actual numberOfArguments]; ++i)
        if (strcmp([actual getArgumentTypeAtIndex:i], [expected getArgumentTypeAtIndex:i])) return NO;
    return YES;
}

static BOOL WFHDockInstall(Class target, Class donor, SEL selector,
                           IMP *original, BOOL allowMissing)
{
    Method old = class_getInstanceMethod(target, selector);
    Method replacement = class_getInstanceMethod(donor, selector);
    if (!replacement || (!old && !allowMissing) ||
        (old && !WFHDockSameSignature(old, replacement))) {
        NSLog(@"[WFHDock] Incompatible -[%@ %@]; left unchanged",
              NSStringFromClass(target), NSStringFromSelector(selector));
        return NO;
    }
    if (original) *original = old ? method_getImplementation(old) : NULL;
    if (!class_addMethod(target, selector, method_getImplementation(replacement),
                         method_getTypeEncoding(replacement)))
        method_setImplementation(old, method_getImplementation(replacement));
    return YES;
}

static NSString *WFHDockPathAtIndex(id<WFHDockPrivate> handler, NSUInteger index)
{
    id<WFHDockPrivate> source = [handler stackHandler];
    NSURL *url = [source expandedStackValueForKey:@"previewURL" atIndex:index
                    withItemInfo:[handler itemInfo]
                    maximumViewableItems:[(id<WFHDockPrivate>)[handler expandedLayer] maximumViewableItems]];
    // Finder/More in Finder/Back and non-file recents return no file URL.
    if (![url isKindOfClass:[NSURL class]] || ![url isFileURL]) return nil;
    NSString *path = [url path];
    return [path isAbsolutePath] ? path : nil;
}

static NSDictionary *WFHDockRequestForItem(id<WFHDockPrivate> handler, id layer)
{
    // The event delegate receives the expanded item layer even when the hit
    // itself was its text or image sublayer. Do not use the hovered/selected
    // index, which may belong to a different item after keyboard navigation.
    id<WFHDockPrivate> expanded = [handler expandedLayer];
    NSUInteger index = [expanded itemIndexForExpandedItemLayer:layer];
    if (index == NSNotFound) return nil;
    NSString *path = WFHDockPathAtIndex(handler, index);
    if (!path) return nil;
    NSPoint point = [NSEvent mouseLocation];
    CGRect iconBounds = CGRectZero;
    [expanded imageForItemAtIndex:index globalBounds:&iconBounds];
    CGFloat primaryTop = NSMaxY([[[NSScreen screens] firstObject] frame]);
    NSRect itemRect = NSMakeRect(iconBounds.origin.x, primaryTop - CGRectGetMaxY(iconBounds),
                                 iconBounds.size.width, iconBounds.size.height);
    return @{@"path": path, @"index": @(index), @"x": @(point.x), @"y": @(point.y),
             @"itemRect": NSStringFromRect(itemRect)};
}

// Select a file, looking first at the index it is expected to have. The path
// decides, because the folder's contents can change at any time.
static BOOL WFHDockSelectFile(id<WFHDockPrivate> handler, NSString *path, NSUInteger index)
{
    id<WFHDockPrivate> expanded = [handler expandedLayer];
    NSUInteger count = [handler numberOfItemsForLayer:expanded];
    if (index >= count || ![path isEqual:WFHDockPathAtIndex(handler, index)])
        for (index = 0; index < count; ++index)
            if ([path isEqual:WFHDockPathAtIndex(handler, index)]) break;
    if (index == count) return NO;
    [expanded setSelectedIndex:index];
    return YES;
}

static BOOL WFHDockBeginClick(id self, id event, id layer)
{
    @try {
        NSDictionary *request = WFHDockRequestForItem(self, layer);
        objc_setAssociatedObject(self, &kClickRequest, request, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (request) {
            id<WFHDockPrivate> expanded = [(id<WFHDockPrivate>)self expandedLayer];
            [expanded setSelectedIndex:[expanded itemIndexForExpandedItemLayer:layer]];
            [CATransaction flush];
        }
        return request != nil;
    }
    @catch (NSException *exception) {
        NSLog(@"[WFHDock] Cannot resolve stack item: %@", exception);
        return NO;
    }
}

static void WFHDockSendCurrentMenu(NSDictionary *request, NSString *requestID)
{
    if (![gDockRequestID isEqual:requestID] || !gFinderRemote) return;
    CFMessagePortRef remote = (CFMessagePortRef)CFRetain(gFinderRemote);
    [gDockRequestPath release];
    gDockRequestPath = [[request objectForKey:@"path"] copy];
    @try {
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:request format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
        CFDataRef reply = NULL;
        SInt32 status = CFMessagePortSendRequest(remote, kShowMenu, (CFDataRef)data, 0.25, 0.5, kCFRunLoopDefaultMode, &reply);
        BOOL accepted = reply && CFDataGetLength(reply) == 1 && CFDataGetBytePtr(reply)[0] == 1;
        if (reply) CFRelease(reply);
        if (status != kCFMessagePortSuccess || !accepted) {
            NSLog(@"[WFHDock] Finder did not accept the menu request (%d).", (int)status);
            WFHDockFinishDockMenu(requestID, NO);
            NSBeep();
        }
    }
    @catch (NSException *exception) {
        NSLog(@"[WFHDock] Cannot request Finder menu: %@", exception);
        WFHDockFinishDockMenu(requestID, NO);
    }
    @finally { CFRelease(remote); }
}

static BOOL WFHDockEndClick(id self)
{
    NSDictionary *request = [objc_getAssociatedObject(self, &kClickRequest) retain];
    if (!request) return NO;
    objc_setAssociatedObject(self, &kClickRequest, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CFMessagePortRef remote = CFMessagePortCreateRemote(NULL, (CFStringRef)WFHDockPortName());
    if (!remote) {
        NSLog(@"[WFHDock] Finder menu service unavailable; load WFHDock in Finder too.");
        NSBeep();
        [request release];
        return YES;  // Never turn a failed context click into Open.
    }
    if (gDockRequestID) {
        CFRelease(remote);
        [request release];
        return YES;
    }
    NSString *requestID = [[[NSUUID UUID] UUIDString] retain];
    [self retain];
    @try {
        id<WFHDockPrivate> expanded = [(id<WFHDockPrivate>)self expandedLayer];
        id<WFHDockPrivate> stack = [expanded stack];
        id<WFHDockPrivate> events = [(Class<WFHDockPrivate>)objc_getClass("ECModalEventController") sharedController];
        if ([events currentHandler] != stack) {
            NSLog(@"[WFHDock] Cannot hand off stack input while %@ owns it.", NSStringFromClass([[events currentHandler] class]));
            return YES;
        }
        NSMutableDictionary *message = [[request mutableCopy] autorelease];
        [message setObject:requestID forKey:@"requestID"];
        gDockRequestID = [requestID copy];
        gHeldStack = [stack retain];
        gHeldHandler = [self retain];
        gSuspendedEvents = [events retain];
        gFinderRemote = (CFMessagePortRef)CFRetain(remote);
        NSRunningApplication *finder = [[NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.finder"] firstObject];
        gFinderPID = [finder processIdentifier];
        CFMessagePortSetInvalidationCallBack(remote, WFHDockFinderDisconnected);
        [events removeHandler:stack]; // Release modal input without changing the visible stack.
        if (![gDockRequestID isEqual:requestID]) return YES; // Native callbacks may have ended the handoff.
        gPreviousHandler = [[events currentHandler] retain];
        // Losing the input tells the stack that the pointer has left it, which
        // clears the selection. Keep the clicked file highlighted.
        WFHDockSelectFile(self, [request objectForKey:@"path"], [[request objectForKey:@"index"] unsignedIntegerValue]);
        [CATransaction flush];
        WFHDockSendCurrentMenu(message, requestID);
    }
    @catch (NSException *exception) {
        NSLog(@"[WFHDock] Cannot request Finder menu: %@", exception);
        WFHDockFinishDockMenu(requestID, NO);
    }
    @finally {
        CFRelease(remote);
        [request release];
        [requestID release];
        [self release];
    }
    return YES;
}

static BOOL WFHDockStillOwnsMenuStack(void)
{
    return gHeldStack && [(id<WFHDockPrivate>)gHeldStack expanded] &&
        [(Class<WFHDockPrivate>)objc_getClass("DOCKStack") currentExpandedStack] == gHeldStack &&
        [(id<WFHDockPrivate>)gSuspendedEvents currentHandler] == gPreviousHandler;
}

// The space bar, as far as a stack's keyDown: is concerned.
@interface WFHDockSpaceKey : NSObject
@end
@implementation WFHDockSpaceKey
- (unsigned short)keyData { return ' '; }
- (NSString *)characters { return @" "; }
- (BOOL)keyRepeat { return NO; }
- (BOOL)commandKeyDown { return NO; }
- (BOOL)controlKeyDown { return NO; }
- (BOOL)alternateKeyDown { return NO; }
- (BOOL)shiftKeyDown { return NO; }
- (unsigned long long)time // Dock compares this with the time of the next key-up.
{
    return (unsigned long long)([[NSProcessInfo processInfo] systemUptime] * NSEC_PER_SEC);
}
@end

// Return the keyboard to the stack, select the file the menu was opened for
// and press space: the stack then shows, updates and closes its own preview.
static void WFHDockQuickLookItem(NSString *requestID)
{
    if (!gDockRequestID || ![gDockRequestID isEqual:requestID]) return;
    if (!WFHDockStillOwnsMenuStack()) {
        WFHDockFinishDockMenu(requestID, YES);
        return;
    }
    id<WFHDockPrivate> stack = [gHeldStack retain];
    id<WFHDockPrivate> handler = [gHeldHandler retain];
    id<WFHDockPrivate> events = [gSuspendedEvents retain];
    NSString *path = [gDockRequestPath retain];
    WFHDockFinishDockMenu(requestID, NO);
    @try {
        if ([stack expanded] && [events currentHandler] == stack) {
            if (!WFHDockSelectFile(handler, path, [(id<WFHDockPrivate>)[handler expandedLayer] selectedIndex])) NSBeep();
            // A preview that is already open follows the selection.
            else if (![stack previewIsShown])
                [stack keyDown:[[[WFHDockSpaceKey alloc] init] autorelease]];
        }
    }
    @catch (NSException *exception) {
        NSLog(@"[WFHDock] Cannot preview stack item: %@", exception);
    }
    @finally {
        [path release];
        [events release];
        [handler release];
        [stack release];
    }
}

static BOOL WFHDockTryReplaceMenu(NSDictionary *click)
{
    NSString *oldID = [click objectForKey:@"requestID"];
    id x = [click objectForKey:@"x"], y = [click objectForKey:@"y"], button = [click objectForKey:@"button"];
    if (![gDockRequestID isEqual:oldID] || !WFHDockStillOwnsMenuStack() ||
        ![x isKindOfClass:[NSNumber class]] || ![y isKindOfClass:[NSNumber class]] ||
        ![button isKindOfClass:[NSNumber class]] || ([button unsignedIntegerValue] != 1 && [button unsignedIntegerValue] != 2) ||
        !isfinite([x doubleValue]) || !isfinite([y doubleValue])) return NO;
    NSString *replacementID = nil;
    id heldHandler = [gHeldHandler retain];
    @try {
        id<WFHDockPrivate> handler = heldHandler;
        id<WFHDockPrivate> expanded = [handler expandedLayer];
        CGFloat primaryTop = NSMaxY([[[NSScreen screens] firstObject] frame]);
        CGPoint global = CGPointMake([x doubleValue], primaryTop - [y doubleValue]);
        // As Dock does: from the window's coordinates to those of the stack's
        // superlayer, which is what hitTest: expects.
        CALayer *superlayer = [(CALayer *)expanded superlayer];
        if (!superlayer) return NO;
        CGPoint point = [superlayer convertPoint:[handler convertPointFromGlobal:global] fromLayer:nil];
        CALayer *hit = [(CALayer *)expanded hitTest:point];
        Class itemClass = objc_getClass("DOCKStackExpandedItemLayer");
        while (hit && hit != (CALayer *)expanded && ![hit isKindOfClass:itemClass]) hit = [hit superlayer];
        if (!hit || hit == (CALayer *)expanded || ![hit isKindOfClass:itemClass]) return NO;
        NSDictionary *request = WFHDockRequestForItem(handler, hit);
        if (!request) return NO; // Background, Back, More in Finder, etc. dismiss normally.
        if (![gDockRequestID isEqual:oldID] || !WFHDockStillOwnsMenuStack()) return NO;
        [expanded setSelectedIndex:[expanded itemIndexForExpandedItemLayer:hit]];
        [CATransaction flush];
        if (![gDockRequestID isEqual:oldID] || !WFHDockStillOwnsMenuStack()) return NO;
        NSMutableDictionary *next = [[request mutableCopy] autorelease];
        [next setObject:x forKey:@"x"]; [next setObject:y forKey:@"y"];
        [next setObject:button forKey:@"button"];
        replacementID = [[[NSUUID UUID] UUIDString] copy];
        NSString *newID = replacementID;
        [next setObject:newID forKey:@"requestID"];
        // Transfer the existing stack handoff to a new token. Closing the old
        // menu must never close the stack or unregister a newer menu session.
        [gDockRequestID release]; gDockRequestID = [newID copy];
        WFHDockStopPendingMenu();
        gReplacementRequest = [next copy];
        gReplacementTimer = [[NSTimer timerWithTimeInterval:0.01 target:objc_getClass("WFHDock")
            selector:@selector(sendPendingMenu:) userInfo:newID repeats:YES] retain];
        [[NSRunLoop mainRunLoop] addTimer:gReplacementTimer forMode:NSRunLoopCommonModes];
        return YES;
    }
    @catch (NSException *exception) {
        NSLog(@"[WFHDock] Cannot switch context-menu item: %@", exception);
        if (replacementID) WFHDockFinishDockMenu(replacementID, YES);
        return NO;
    }
    @finally { [replacementID release]; [heldHandler release]; }
}

static void WFHDockSendPendingMenu(NSTimer *timer)
{
    if (timer != gReplacementTimer) return;
    NSString *requestID = [[timer userInfo] copy];
    if (![gDockRequestID isEqual:requestID] || !WFHDockStillOwnsMenuStack()) {
        WFHDockStopPendingMenu();
        WFHDockFinishDockMenu(requestID, YES);
        [requestID release];
        return;
    }
    NSUInteger mask = 1UL << ([[gReplacementRequest objectForKey:@"button"] unsignedIntegerValue] - 1);
    if (!(gReadPressedButtons() & mask)) {
        NSDictionary *request = [gReplacementRequest retain];
        WFHDockStopPendingMenu(); // Clear pending state before IPC can run native callbacks.
        WFHDockSendCurrentMenu(request, requestID);
        [request release];
    }
    [requestID release];
}

static IMP gLeftDown, gLeftUp, gLeftDragged, gRightDown, gRightUp, gRightDragged;

@interface WFHDockStackHooks : NSObject
@end
@implementation WFHDockStackHooks
- (BOOL)leftMouseDown:(id)event inLayer:(id)layer
{
    if ([(id<WFHDockPrivate>)event controlKeyDown] && WFHDockBeginClick(self, event, layer)) return YES;
    objc_setAssociatedObject(self, &kClickRequest, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return ((BOOL (*)(id, SEL, id, id))gLeftDown)(self, _cmd, event, layer);
}
- (BOOL)leftMouseUp:(id)event inLayer:(id)layer
{
    if (WFHDockEndClick(self)) return YES;
    return ((BOOL (*)(id, SEL, id, id))gLeftUp)(self, _cmd, event, layer);
}
- (BOOL)leftMouseDragged:(id)event inLayer:(id)layer
{
    if (objc_getAssociatedObject(self, &kClickRequest)) return YES;
    return ((BOOL (*)(id, SEL, id, id))gLeftDragged)(self, _cmd, event, layer);
}
- (BOOL)rightMouseDown:(id)event inLayer:(id)layer
{
    if (WFHDockBeginClick(self, event, layer)) return YES;
    return gRightDown ? ((BOOL (*)(id, SEL, id, id))gRightDown)(self, _cmd, event, layer) : NO;
}
- (BOOL)rightMouseUp:(id)event inLayer:(id)layer
{
    if (WFHDockEndClick(self)) return YES;
    return gRightUp ? ((BOOL (*)(id, SEL, id, id))gRightUp)(self, _cmd, event, layer) : NO;
}
- (BOOL)rightMouseDragged:(id)event inLayer:(id)layer
{
    if (objc_getAssociatedObject(self, &kClickRequest)) return YES;
    return gRightDragged ? ((BOOL (*)(id, SEL, id, id))gRightDragged)(self, _cmd, event, layer) : NO;
}
@end

// Ignore the focus transfer to Finder only for the stack whose input has
// been handed off. Ordinary focus loss still dismisses every other stack.
static IMP gLostKeyFocus;
static IMP gStackExpand, gStackCollapse, gAddModalHandler;
@interface WFHDockFocusHooks : NSObject
@end
@implementation WFHDockFocusHooks
- (void)lostKeyFocus:(id)event
{
    if (self != gHeldStack)
        ((void (*)(id, SEL, id))gLostKeyFocus)(self, _cmd, event);
}
@end

// A suspended menu session owns its original stack until it has restored or
// closed it. Native lifecycle boundaries revoke that ownership before another
// stack or modal handler can take over. Completion is therefore idempotent,
// independent of callback ordering, and cannot leave a detached stack behind.
@interface WFHDockLifecycleHooks : NSObject
@end
@implementation WFHDockLifecycleHooks
- (void)expandUsingHandler:(id)handler fromKeyboard:(BOOL)keyboard ignoringMouseDraggedEvents:(BOOL)ignore
{
    WFHDockFinishDockMenu(gDockRequestID, YES);
    ((void (*)(id, SEL, id, BOOL, BOOL))gStackExpand)(self, _cmd, handler, keyboard, ignore);
}
- (void)collapse
{
    if (self == gHeldStack) {
        // Finish clears the session first, then re-enters this hook exactly
        // once to run the native collapse with focus suppression removed.
        WFHDockFinishDockMenu(gDockRequestID, YES);
        return;
    }
    ((void (*)(id, SEL))gStackCollapse)(self, _cmd);
}
- (void)addHandler:(id)handler externalEventSource:(BOOL)external usingMouseHysteresis:(BOOL)hysteresis
{
    if (gHeldStack && handler != gHeldStack) WFHDockFinishDockMenu(gDockRequestID, YES);
    ((void (*)(id, SEL, id, BOOL, BOOL))gAddModalHandler)(self, _cmd, handler, external, hysteresis);
}
@end

// Install only on LPSpringboard. DBSpringboard (Dashboard) and WVExpose
// (Mission Control) must keep their original Springboard behavior.
static IMP gVisibleSlow, gVisible, gGestureEnabled;
@interface WFHDockLaunchpadHooks : NSObject
@end
@implementation WFHDockLaunchpadHooks
- (void)setVisible:(BOOL)visible slow:(BOOL)slow
{
    if (!visible) ((void (*)(id, SEL, BOOL, BOOL))gVisibleSlow)(self, _cmd, NO, slow);
}
- (void)setVisible:(BOOL)visible
{
    if (!visible) ((void (*)(id, SEL, BOOL))gVisible)(self, _cmd, NO);
}
- (void)setShowLaunchpadGestureEnabled:(bool)enabled
{
    ((void (*)(id, SEL, bool))gGestureEnabled)(self, _cmd, false);
}
- (bool)showLaunchpadGestureEnabled { return false; }
- (bool)fluidGestureStart:(id)gesture { return false; }
- (void)fluidGestureProgress:(id)gesture {}
- (void)fluidGestureEnd:(id)gesture {}
@end

static void WFHDockCompleteFinderRequest(NSDictionary *request)
{
    NSDictionary *replacement = nil;
    BOOL quickLook = NO;
    if ([gFinderRequestID isEqual:[request objectForKey:@"requestID"]]) {
        NSDictionary *click = WFHDockTakeReplacementClick();
        BOOL chosen = WFHDockTakeQuickLookChoice();
        if (!gFinderRequestCancelled) { replacement = click; quickLook = chosen; }
        [gFinderRequestID release];
        gFinderRequestID = nil;
        gFinderRequestCancelled = NO;
        gMenuPending = NO;
    }
    WFHDockNotifyMenuFinished(request, replacement, quickLook);
}

static BOOL WFHDockCancelFinderRequest(NSString *requestID)
{
    if (![gFinderRequestID isEqual:requestID]) return NO;
    gFinderRequestCancelled = YES;
    WFHDockCancelStyledMenu();
    return YES;
}

static void WFHDockShowFinderMenu(NSDictionary *request)
{
    void *ref = NULL;
    @try {
        NSURL *url = [NSURL fileURLWithPath:[request objectForKey:@"path"]];
        ref = gNodeCopyFromURL((CFURLRef)url, NULL, 0);
        if (!ref) {
            NSLog(@"[WFHDock] Finder cannot resolve %@", url);
            NSBeep();
            return;
        }
        // Host the menu in the desktop, as if the file had been clicked there.
        // Commands then do not depend on the open windows: Open, for example,
        // gives a folder its own window instead of navigating the front one.
        id<WFHDockPrivate> desktop = [(Class<WFHDockPrivate>)objc_getClass("TDesktopMultiWindowController")
                                     firstDesktopWindowController];
        id<WFHDockPrivate> controller = [desktop desktopViewController];
        if (![[controller view] window]) {
            id<WFHDockPrivate> windowController =
                [(Class<WFHDockPrivate>)objc_getClass("TGlobalWindowController")
                    frontmostBrowserWindowControllerIncludingDesktop];
            controller = [windowController activeBaseBrowserViewController];
        }
        NSView *view = [controller view];
        NSWindow *window = [view window];
        if (!view || !window) {
            NSLog(@"[WFHDock] Finder has no browser view for the context menu.");
            NSBeep();
            return;
        }
        NSPoint screenPoint = NSMakePoint([[request objectForKey:@"x"] doubleValue],
                                         [[request objectForKey:@"y"] doubleValue]);
        NSEvent *event = [NSEvent mouseEventWithType:NSRightMouseDown
                        location:[window convertScreenToBase:screenPoint]
                        modifierFlags:0 timestamp:[NSProcessInfo processInfo].systemUptime
                        windowNumber:[window windowNumber] context:nil
                        eventNumber:0 clickCount:1 pressure:1.0];
        WFHDockNode node = { ref };
        WFHDockNodeVector nodes = { &node, &node + 1, &node + 1 };
        WFHDockBeginMenuStyling(request);
        [(Class<WFHDockPrivate>)objc_getClass("TContextMenu")
            contextMenuClickedOnNodes:&nodes event:event clickedView:view browserViewController:controller];
    }
    @catch (NSException *exception) {
        NSLog(@"[WFHDock] Finder menu failed: %@", exception);
    }
    @finally {
        WFHDockEndMenuStyling();
        [(Class<WFHDockPrivate>)objc_getClass("TContextMenu") clearContextMenuState];
        if (ref) gDisposeNode(ref);
        WFHDockCompleteFinderRequest(request);
    }
}

static CFDataRef WFHDockReceive(CFMessagePortRef port, SInt32 message, CFDataRef data, void *info)
{
    UInt8 accepted = 0;
    @autoreleasepool {
        @try {
            if (message == kCancelMenu) {
                NSString *requestID = data ? [[[NSString alloc] initWithData:(NSData *)data encoding:NSUTF8StringEncoding] autorelease] : nil;
                accepted = WFHDockCancelFinderRequest(requestID);
                return CFDataCreate(NULL, &accepted, 1);
            }
            id request = data ? [NSPropertyListSerialization propertyListWithData:(NSData *)data
                          options:NSPropertyListImmutable format:NULL error:NULL] : nil;
            if (message == kShowMenu && !gMenuPending && [request isKindOfClass:[NSDictionary class]]) {
                id path = [request objectForKey:@"path"];
                id x = [request objectForKey:@"x"], y = [request objectForKey:@"y"];
                id requestID = [request objectForKey:@"requestID"];
                if ([path isKindOfClass:[NSString class]] && [path isAbsolutePath] &&
                    [x isKindOfClass:[NSNumber class]] && [y isKindOfClass:[NSNumber class]] &&
                    [requestID isKindOfClass:[NSString class]] && [requestID length] > 0 && [requestID length] <= 128 &&
                    isfinite([x doubleValue]) && isfinite([y doubleValue])) {
                    gMenuPending = YES;
                    gFinderRequestID = [requestID copy];
                    gFinderRequestCancelled = NO;
                    accepted = 1;
                    // Return the acknowledgement before entering AppKit's
                    // blocking menu loop. The block retains the request.
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (gFinderRequestCancelled) WFHDockCompleteFinderRequest(request);
                        else WFHDockShowFinderMenu(request);
                    });
                }
            }
        }
        @catch (NSException *exception) {
            NSLog(@"[WFHDock] Invalid menu request: %@", exception);
        }
    }
    return CFDataCreate(NULL, &accepted, 1);
}

// Finder's method takes a const pointer to a libc++ three-pointer node vector.
// Verify that private layout before handing it a borrowed single-node vector.
static BOOL WFHDockFinderCompatible(void)
{
    Class menu = objc_getClass("TContextMenu");
    Method method = class_getClassMethod(menu,
        @selector(contextMenuClickedOnNodes:event:clickedView:browserViewController:));
    if (!method) return NO;
    NSMethodSignature *sig = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if ([sig numberOfArguments] != 6 || strcmp([sig methodReturnType], @encode(void))) return NO;
    const char *vectorType = [sig getArgumentTypeAtIndex:2];
    const char *expected = "r^{TFENodeVector=^{TFENode}^{TFENode}{__compressed_pair<TFENode *, std::__1::allocator<TFENode> >=^{TFENode}}}";
    if (strcmp(vectorType, expected)) return NO;
    for (NSUInteger i = 3; i < 6; ++i)
        if (strcmp([sig getArgumentTypeAtIndex:i], @encode(id))) return NO;
    return [menu respondsToSelector:@selector(clearContextMenuState)] &&
        [objc_getClass("TDesktopMultiWindowController") respondsToSelector:@selector(firstDesktopWindowController)] &&
        [objc_getClass("TDesktopWindowController") instancesRespondToSelector:@selector(desktopViewController)] &&
        [objc_getClass("TGlobalWindowController") respondsToSelector:@selector(frontmostBrowserWindowControllerIncludingDesktop)];
}

@interface WFHDock : NSObject
@end
@implementation WFHDock
+ (void)sendPendingMenu:(NSTimer *)timer { WFHDockSendPendingMenu(timer); }
+ (void)finderTerminated:(NSNotification *)notification
{
    NSRunningApplication *application = [[notification userInfo] objectForKey:NSWorkspaceApplicationKey];
    if (gFinderPID && [application processIdentifier] == gFinderPID)
        WFHDockFinishDockMenu(gDockRequestID, NO);
}
+ (void)install:(NSNotification *)notification
{
    if (![NSThread isMainThread]) {
        [self performSelectorOnMainThread:@selector(install:) withObject:nil waitUntilDone:NO];
        return;
    }
    static BOOL installed;
    if (installed) return;
    NSString *bundle = [[NSBundle mainBundle] bundleIdentifier];
    if ([bundle isEqualToString:@"com.apple.dock"]) {
        Class stack = objc_getClass("DOCKStackExpandedHandler");
        Class stackClass = objc_getClass("DOCKStack");
        Class modal = objc_getClass("ECModalEventController");
        Class launchpad = objc_getClass("LPSpringboard");
        if (!stack || !stackClass || !modal || !launchpad) return;
        installed = YES;
        Class donor = [WFHDockStackHooks class];
        SEL events[] = { @selector(leftMouseDown:inLayer:), @selector(leftMouseUp:inLayer:),
                         @selector(leftMouseDragged:inLayer:), @selector(rightMouseDown:inLayer:),
                         @selector(rightMouseUp:inLayer:), @selector(rightMouseDragged:inLayer:) };
        BOOL compatible = WFHDockSameSignature(class_getInstanceMethod(stackClass, @selector(lostKeyFocus:)),
                                               class_getInstanceMethod([WFHDockFocusHooks class], @selector(lostKeyFocus:))) &&
            WFHDockSameSignature(class_getInstanceMethod(stackClass, @selector(expandUsingHandler:fromKeyboard:ignoringMouseDraggedEvents:)),
                class_getInstanceMethod([WFHDockLifecycleHooks class], @selector(expandUsingHandler:fromKeyboard:ignoringMouseDraggedEvents:))) &&
            WFHDockSameSignature(class_getInstanceMethod(stackClass, @selector(collapse)),
                class_getInstanceMethod([WFHDockLifecycleHooks class], @selector(collapse))) &&
            WFHDockHasSignature(modal, @selector(removeHandler:), "v@:@") &&
            WFHDockHasSignature(modal, @selector(addHandler:externalEventSource:usingMouseHysteresis:), "v@:@cc") &&
            WFHDockHasSignature(modal, @selector(currentHandler), "@@:") &&
            WFHDockHasSignature(stack, @selector(convertPointFromGlobal:), "{CGPoint=dd}@:{CGPoint=dd}") &&
            WFHDockHasSignature(stack, @selector(numberOfItemsForLayer:), "Q@:@") &&
            WFHDockHasSignature(objc_getClass("DOCKStackExpandedLayer"), @selector(selectedIndex), "Q@:") &&
            WFHDockHasSignature(objc_getClass("DOCKStackExpandedLayer"), @selector(setSelectedIndex:), "v@:Q") &&
            WFHDockHasSignature(stackClass, @selector(keyDown:), "c@:@") &&
            WFHDockHasSignature(stackClass, @selector(previewIsShown), "c@:") &&
            WFHDockHasSignature(stackClass, @selector(expanded), "c@:");
        for (NSUInteger i = 0; i < 6; ++i) {
            Method old = class_getInstanceMethod(stack, events[i]);
            compatible &= old ? WFHDockSameSignature(old, class_getInstanceMethod(donor, events[i])) : i >= 3;
        }
        if (compatible) {
            CFMessagePortContext context = {0, NULL, NULL, NULL, NULL};
            gMenuPort = CFMessagePortCreateLocal(NULL, (CFStringRef)WFHDockCompletionPortName(),
                                                WFHDockMenuFinished, &context, NULL);
            if (gMenuPort) {
                CFRunLoopSourceRef source = CFMessagePortCreateRunLoopSource(NULL, gMenuPort, 0);
                CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
                CFRelease(source);
            }
            else compatible = NO;
        }
        if (compatible) {
            [[[NSWorkspace sharedWorkspace] notificationCenter] addObserver:self selector:@selector(finderTerminated:)
                name:NSWorkspaceDidTerminateApplicationNotification object:nil];
            WFHDockInstall(stackClass, [WFHDockFocusHooks class], @selector(lostKeyFocus:), &gLostKeyFocus, NO);
            WFHDockInstall(stackClass, [WFHDockLifecycleHooks class], @selector(expandUsingHandler:fromKeyboard:ignoringMouseDraggedEvents:), &gStackExpand, NO);
            WFHDockInstall(stackClass, [WFHDockLifecycleHooks class], @selector(collapse), &gStackCollapse, NO);
            WFHDockInstall(modal, [WFHDockLifecycleHooks class], @selector(addHandler:externalEventSource:usingMouseHysteresis:), &gAddModalHandler, NO);
            WFHDockInstall(stack, donor, events[0], &gLeftDown, NO);
            WFHDockInstall(stack, donor, events[1], &gLeftUp, NO);
            WFHDockInstall(stack, donor, events[2], &gLeftDragged, NO);
            IMP *rightOriginals[] = { &gRightDown, &gRightUp, &gRightDragged };
            for (NSUInteger i = 3; i < 6; ++i)
                WFHDockInstall(stack, donor, events[i], rightOriginals[i - 3], YES);
            NSLog(@"[WFHDock] Stack context clicks, selection and menu handoff installed.");
        }
        else NSLog(@"[WFHDock] Unsupported stack event methods; context clicks left unchanged.");
        donor = [WFHDockLaunchpadHooks class];
        SEL launchpadMethods[] = { @selector(setVisible:slow:), @selector(setVisible:),
            @selector(setShowLaunchpadGestureEnabled:), @selector(showLaunchpadGestureEnabled),
            @selector(fluidGestureStart:), @selector(fluidGestureProgress:), @selector(fluidGestureEnd:) };
        compatible = YES;
        for (NSUInteger i = 0; i < 7; ++i)
            compatible &= WFHDockSameSignature(class_getInstanceMethod(launchpad, launchpadMethods[i]),
                                               class_getInstanceMethod(donor, launchpadMethods[i]));
        if (compatible) {
            IMP *originals[] = { &gVisibleSlow, &gVisible, &gGestureEnabled, NULL, NULL, NULL, NULL };
            for (NSUInteger i = 0; i < 7; ++i)
                WFHDockInstall(launchpad, donor, launchpadMethods[i], originals[i], NO);
            NSLog(@"[WFHDock] Launchpad activation and gestures disabled.");
        }
        else NSLog(@"[WFHDock] Unsupported Launchpad methods; Launchpad left unchanged.");
    }
    else if ([bundle isEqualToString:@"com.apple.finder"]) {
        if (!objc_getClass("TContextMenu")) return;
        installed = YES;
        gNodeCopyFromURL = (void *(*)(CFURLRef, void *, UInt32))dlsym(RTLD_DEFAULT, "NodeCopyFromURL");
        gDisposeNode = (void (*)(void *))dlsym(RTLD_DEFAULT, "DisposeNode");
        if (!gNodeCopyFromURL || !gDisposeNode || !WFHDockFinderCompatible()) {
            NSLog(@"[WFHDock] Unsupported Finder context-menu ABI; service disabled.");
            return;
        }
        if (!WFHDockInstallMenuStyling()) {
            NSLog(@"[WFHDock] Native List menu styling unavailable; Finder menu service disabled.");
            return;
        }
        CFMessagePortContext context = {0, NULL, NULL, NULL, NULL};
        gMenuPort = CFMessagePortCreateLocal(NULL, (CFStringRef)WFHDockPortName(),
                                           WFHDockReceive, &context, NULL);
        if (!gMenuPort) {
            NSLog(@"[WFHDock] Cannot register Finder menu service.");
            return;
        }
        CFRunLoopSourceRef source = CFMessagePortCreateRunLoopSource(NULL, gMenuPort, 0);
        CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
        CFRelease(source);
        NSLog(@"[WFHDock] Finder menu service ready with List styling and file callouts.");
    }
    if (installed)
        [[NSNotificationCenter defaultCenter] removeObserver:self name:NSBundleDidLoadNotification object:nil];
}
+ (void)load
{
    @autoreleasepool {
        NSString *bundle = [[NSBundle mainBundle] bundleIdentifier];
        if (![bundle isEqualToString:@"com.apple.dock"] && ![bundle isEqualToString:@"com.apple.finder"]) return;
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(install:)
                               name:NSBundleDidLoadNotification object:nil];
        [self install:nil];
    }
}
@end
