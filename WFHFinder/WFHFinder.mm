//
//  WFHFinder.mm
//  Finder tweaks (OS X 10.9.5 Finder, build 10.9.5):
//
//  1. Dragging items out of /Applications moves them, as from any other
//     folder, instead of making aliases.
//  2. New windows (File > New Finder Window) and new tabs (File > New Tab,
//     the tab bar's +) open to the folder you're looking at, when there is one.
//  3. A spinner shows over the file view while a folder takes more than half
//     a second to load.
//  4. In Cover Flow, the list under the Cover Flow pane keeps its whole
//     scroll view (header, scroll bar) when the window gets shorter.
//
//  1. Applications. Finder decides what a drop does in a C++ function
//     (0x1000c8398 in the unslid binary; the drop-kind enum it returns is
//     mapped to a CoreDrag action by 0x1000c8064). One of its rules: if the
//     dragged items' common parent is the Applications folder or inside it,
//     and the drop target isn't, the drop makes aliases. It gets the
//     Applications folder from 0x10001d880, a cached accessor on Finder's
//     globals (it reads the "ApplicationsFolder" default, then FindFolder
//     kApplicationsFolderType). That accessor has ten other callers (Go >
//     Applications, the toolbar item, the Open With chooser...), which is why
//     setting the default has side effects. WFH Finder hooks the accessor with
//     MIP's MSHookFunction and returns no folder only when it is called from
//     the drop code (its return address is the instruction after the call at
//     0x1000c8872); with no folder the rule doesn't apply and the usual
//     move/copy rules decide. Every other caller gets the real folder.
//     The hook is installed only if the bytes at both addresses are the ones
//     this was written against; otherwise this part stays off.
//
//  2. New windows and tabs. -[TGlobalWindowController cmdNewFileViewer:]
//     (New Finder Window) and -[TBrowserWindowController newTab] (New Tab)
//     both ask +[TGlobalWindowController defaultWindowTarget] where to open
//     (the "New Finder windows show" setting). While one of them runs,
//     defaultWindowTarget answers with the current window's folder instead:
//       - New Tab: the folder of the window getting the tab.
//       - New Finder Window: the folder of the main browser window, with
//         Finder active. With the desktop or another app active, and always
//         from the Dock's Finder menu (a menu item outside the menu bar), you
//         get the usual location.
//     Only real folders count (containers that aren't virtual or search
//     results): with All My Files, AirDrop, a search or Computer showing, the
//     usual location opens.
//
//  3. Loading spinner. Each window or tab's TBrowserContainerController is
//     told -setIsPopulationInProgress: when its folder starts and stops
//     loading. Half a second into a load, a spinner is put in the middle of
//     the file view (the browser view controller's view: the scroll view, in
//     icon view). It's a subview of the container's browserViewContainer
//     placed above the file view, not of the browser view itself, which is
//     the scrolling document view: inside it the spinner would be centred on
//     the whole content and scroll with it. It ignores the mouse, and goes
//     away when the load ends.
//
//  4. Cover Flow list. In Cover Flow the file view is a TFlowSplitView
//     holding TFlowViewController's -flowView (Cover Flow, on top) and
//     -listContainerView (below), which the list's scroll view fills.
//     Finder's limits: Cover Flow is at least
//     +[TFlowSplitView flowViewMinHeight] (180), and the list at least the
//     controller's -minimumViewSize height less that (308 - 180 = 128); the
//     divider can't be dragged past either. Finder's -adjustSubviews keeps
//     the Cover Flow height and gives the list the rest, and makes room for
//     the list's minimum only if the list was already below it before the
//     resize. So when the window loses more height in one step than the list
//     has above its minimum (leaving full screen, zooming, a quick drag of
//     the window's edge), the list's container gets a negative height. AppKit
//     stops shrinking the scroll view at zero, and when the next layout gives
//     the list its 128 points, the scroll view grows by the whole difference:
//     it ends up taller than its container, its top (column headers, the top
//     of the scroll bar) behind the Cover Flow pane, and stays too tall by
//     that much when the window grows again.
//     WFH Finder replaces -adjustSubviews with the same layout checked
//     against the new height: Cover Flow keeps its height while the list
//     gets at least its minimum, and otherwise shrinks to leave the list
//     exactly that (the result Finder's next layout pass reaches). As in
//     Finder, Cover Flow stays at the smaller height when the window grows
//     again, and Finder saves it as the Cover Flow height for new windows.
//     The scroll view is also put back to the container's size if it isn't.
//
//  TFENode (Finder's handle on a node) is a C++ class holding an
//  OpaqueNodeRef: copying it retains (CopyNodeRef), destroying it releases
//  (DisposeNode). It has a destructor, so it is returned in memory
//  (objc_msgSend_stret); hence Objective-C++ here, with the same class shape,
//  so that the hooks are called and return it exactly as Finder does.
//

#import <Cocoa/Cocoa.h>
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <string.h>
#import "ZKSwizzle.h"

typedef struct OpaqueNodeRef *WFHNodeRef;

static void (*WFHCopyNodeRef)(WFHNodeRef);
static void (*WFHDisposeNode)(WFHNodeRef);
static Boolean (*WFHNodeIsContainer)(WFHNodeRef);
static Boolean (*WFHNodeIsVirtual)(WFHNodeRef);
static Boolean (*WFHNodeIsQueryHitsContainer)(WFHNodeRef);

// Finder's TFENode: same layout, copy and destruction.
struct TFENode {
    WFHNodeRef ref;
    TFENode() : ref(NULL) {}
    TFENode(const TFENode &other) : ref(other.ref) { if (ref) WFHCopyNodeRef(ref); }
    TFENode &operator=(const TFENode &other)
    {
        if (other.ref) WFHCopyNodeRef(other.ref);
        if (ref) WFHDisposeNode(ref);
        ref = other.ref;
        return *this;
    }
    ~TFENode() { if (ref) WFHDisposeNode(ref); }
};

@protocol WFHBrowserWindowController
- (TFENode)target;
- (NSWindow *)window;
@end

@protocol WFHGlobalWindowController
+ (id)frontmostBrowserWindowControllerExcludingDesktop;
@end

#pragma mark - Applications drags

// Unslid addresses in Finder 10.9.5 (build 10.9.5).
static const uintptr_t kAppsFolderAccessor = 0x10001d880;  // TNodePtr *(TNodePtr *out, FinderGlobals *)
static const uintptr_t kDropCodeCall       = 0x1000c8872;  // call kAppsFolderAccessor, in the drop-kind function

static const unsigned char kAccessorPrologue[] = {
    0x55, 0x48, 0x89, 0xe5, 0x41, 0x57, 0x41, 0x56, 0x41, 0x55,
    0x41, 0x54, 0x53, 0x48, 0x83, 0xec, 0x28, 0x49, 0x89, 0xf4,
};

typedef void *(*WFHAppsFolderFn)(void *outNode, void *globals);
static WFHAppsFolderFn orig_AppsFolder;
static void *gDropCodeReturn;       // slid address of the instruction after the call

static void *WFHAppsFolder(void *outNode, void *globals)
{
    if (__builtin_return_address(0) == gDropCodeReturn) {
        *(WFHNodeRef *)outNode = NULL;  // no Applications folder: no alias rule
        return outNode;
    }
    return orig_AppsFolder(outNode, globals);
}

static void WFHInstallDragHook(void)
{
    const char *image = _dyld_get_image_name(0);
    const char *suffix = "/Finder.app/Contents/MacOS/Finder";
    if (!image || strlen(image) < strlen(suffix) || strcmp(image + strlen(image) - strlen(suffix), suffix) != 0) {
        NSLog(@"WFH Finder: main image isn't Finder; Applications drags unchanged.");
        return;
    }
    intptr_t slide = _dyld_get_image_vmaddr_slide(0);
    const unsigned char *accessor = (const unsigned char *)(kAppsFolderAccessor + slide);
    const unsigned char *call = (const unsigned char *)(kDropCodeCall + slide);

    int32_t rel;
    memcpy(&rel, call + 1, sizeof rel);
    BOOL callMatches = call[0] == 0xe8 && (uintptr_t)(call + 5 + rel) == (uintptr_t)accessor;
    BOOL accessorMatches = memcmp(accessor, kAccessorPrologue, sizeof kAccessorPrologue) == 0;
    if (!callMatches || !accessorMatches) {
        NSLog(@"WFH Finder: this Finder build isn't the one it knows (10.9.5); Applications drags unchanged.");
        return;
    }

    typedef void (*MSHookFunctionFn)(void *symbol, void *replace, void **result);
    MSHookFunctionFn hookFunction = (MSHookFunctionFn)dlsym(RTLD_DEFAULT, "MSHookFunction");
    if (!hookFunction) {
        NSLog(@"WFH Finder: MSHookFunction unavailable (not loaded by MIP?); Applications drags unchanged.");
        return;
    }
    gDropCodeReturn = (void *)(call + 5);
    hookFunction((void *)accessor, (void *)WFHAppsFolder, (void **)&orig_AppsFolder);
}

#pragma mark - New windows and tabs

static TFENode *gNewTarget;         // set while a New Window / New Tab command runs

// The window's folder, if it's a real folder; otherwise an empty node.
static TFENode WFHFolderOfWindowController(id controller)
{
    TFENode target;
    if (!controller || ![controller respondsToSelector:@selector(target)]) return target;
    target = [(id<WFHBrowserWindowController>)controller target];
    if (target.ref && (!WFHNodeIsContainer(target.ref) || WFHNodeIsVirtual(target.ref) || WFHNodeIsQueryHitsContainer(target.ref))) {
        target = TFENode();
    }
    return target;
}

// A menu item that isn't in the menu bar: the Dock's Finder menu (AppKit sends
// its items' actions from -_sendDockMenuCommand:withTag:modifierFlags:).
static BOOL WFHIsDockMenuItem(id sender)
{
    if (![sender isKindOfClass:[NSMenuItem class]]) return NO;
    NSMenu *menu = [(NSMenuItem *)sender menu];
    while ([menu supermenu]) menu = [menu supermenu];
    return menu != [NSApp mainMenu];
}

// TGlobalWindowController
@interface WFHFinder_GlobalWindowController : NSObject
@end

@implementation WFHFinder_GlobalWindowController

- (void)cmdNewFileViewer:(id)sender
{
    // The browser window you're in: the frontmost one, if Finder is active
    // and it is the main window. Not when the desktop is active or another
    // app is, and never from the Dock's Finder menu (you're looking at the
    // Dock, not a window): then the usual location opens.
    id front = [(Class<WFHGlobalWindowController>)objc_getClass("TGlobalWindowController") frontmostBrowserWindowControllerExcludingDesktop];
    TFENode target;
    if (front && !WFHIsDockMenuItem(sender) && [NSApp isActive]
        && [(id<WFHBrowserWindowController>)front window] == [NSApp mainWindow]) {
        target = WFHFolderOfWindowController(front);
    }
    TFENode *saved = gNewTarget;
    gNewTarget = target.ref ? &target : NULL;
    ZKOrig(void, sender);
    gNewTarget = saved;
}

+ (TFENode)defaultWindowTarget
{
    if (gNewTarget) return *gNewTarget;
    return ZKOrig(TFENode);
}

@end

// TBrowserWindowController
@interface WFHFinder_BrowserWindowController : NSObject
@end

@implementation WFHFinder_BrowserWindowController

- (void)newTab
{
    TFENode target = WFHFolderOfWindowController(self);
    TFENode *saved = gNewTarget;
    gNewTarget = target.ref ? &target : NULL;
    ZKOrig(void);
    gNewTarget = saved;
}

@end

#pragma mark - Loading spinner

static const NSTimeInterval kSpinnerDelay = 0.5;
static char kSpinnerKey;            // associated object: a container's spinner

@protocol WFHBrowserContainerController
- (BOOL)isPopulationInProgress;
- (id)browserViewController;
- (NSView *)browserViewContainer;
@end

// A spinner that the mouse goes through, to the file view under it.
@interface WFHLoadingSpinner : NSProgressIndicator
@end

@implementation WFHLoadingSpinner
- (NSView *)hitTest:(NSPoint)point { return nil; }
@end

// TBrowserContainerController
@interface WFHFinder_BrowserContainerController : NSObject
@end

@implementation WFHFinder_BrowserContainerController

- (void)wfh_removeLoadingSpinner
{
    WFHLoadingSpinner *spinner = objc_getAssociatedObject(self, &kSpinnerKey);
    if (!spinner) return;
    [spinner stopAnimation:nil];
    [spinner removeFromSuperview];
    objc_setAssociatedObject(self, &kSpinnerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// Shows the spinner, or moves it back to the middle of the file view and on
// top (the file view is replaced when the view style changes), if the folder
// is still loading and the container is in a window.
- (void)wfh_showLoadingSpinner
{
    id<WFHBrowserContainerController> container = (id<WFHBrowserContainerController>)self;
    if (![container isPopulationInProgress]) return;
    NSView *host = [container browserViewContainer];
    id controller = [container browserViewController];
    NSView *fileView = [controller isKindOfClass:[NSViewController class]] ? [(NSViewController *)controller view] : nil;
    if (![host window] || !fileView || ![fileView isDescendantOf:host]) return;

    WFHLoadingSpinner *spinner = objc_getAssociatedObject(self, &kSpinnerKey);
    if (!spinner) {
        spinner = [[[WFHLoadingSpinner alloc] init] autorelease];
        [spinner setStyle:NSProgressIndicatorSpinningStyle];
        [spinner setControlSize:NSRegularControlSize];
        [spinner setIndeterminate:YES];
        [spinner setDisplayedWhenStopped:NO];
        [spinner sizeToFit];
        [spinner setAutoresizingMask:NSViewMinXMargin | NSViewMaxXMargin | NSViewMinYMargin | NSViewMaxYMargin];
        objc_setAssociatedObject(self, &kSpinnerKey, spinner, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSRect area = [host convertRect:[fileView bounds] fromView:fileView];
    NSSize size = [spinner frame].size;
    [spinner setFrameOrigin:NSMakePoint(round(NSMidX(area) - size.width / 2), round(NSMidY(area) - size.height / 2))];
    [host addSubview:spinner positioned:NSWindowAbove relativeTo:nil];
    [spinner startAnimation:nil];
}

- (void)wfh_updateLoadingSpinner
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(wfh_showLoadingSpinner) object:nil];
    if (![(id<WFHBrowserContainerController>)self isPopulationInProgress]) {
        [self wfh_removeLoadingSpinner];
    } else if (objc_getAssociatedObject(self, &kSpinnerKey)) {
        [self wfh_showLoadingSpinner];  // already showing: keep it in place
    } else {
        [self performSelector:@selector(wfh_showLoadingSpinner) withObject:nil
                   afterDelay:kSpinnerDelay inModes:@[NSRunLoopCommonModes]];
    }
}

- (void)setIsPopulationInProgress:(BOOL)inProgress
{
    ZKOrig(void, inProgress);
    if ([NSThread isMainThread]) {
        [self wfh_updateLoadingSpinner];
    } else {
        [self performSelectorOnMainThread:@selector(wfh_updateLoadingSpinner) withObject:nil waitUntilDone:NO];
    }
}

@end

#pragma mark - Cover Flow list

@protocol WFHFlowViewController
- (NSView *)flowView;
- (NSView *)listContainerView;
- (NSSize)minimumViewSize;
@end

@protocol WFHFlowSplitViewClass
+ (CGFloat)flowViewMinHeight;
@end

// The Cover Flow view's height in a split view of the given height: its
// current height, at least flowMin, as long as that leaves the list at least
// listMin; otherwise whatever leaves the list listMin (never below zero).
static CGFloat WFHFlowHeight(CGFloat splitHeight, CGFloat currentFlowHeight, CGFloat flowMin, CGFloat listMin)
{
    return MAX(MIN(MAX(currentFlowHeight, flowMin), splitHeight - listMin), 0);
}

// TFlowSplitView
@interface WFHFinder_FlowSplitView : NSObject
@end

@implementation WFHFinder_FlowSplitView

- (void)adjustSubviews
{
    NSSplitView *split = (NSSplitView *)self;
    id controller = [split delegate];
    NSView *flow = nil, *list = nil;
    if ([controller respondsToSelector:@selector(flowView)]
        && [controller respondsToSelector:@selector(listContainerView)]
        && [controller respondsToSelector:@selector(minimumViewSize)]) {
        flow = [(id<WFHFlowViewController>)controller flowView];
        list = [(id<WFHFlowViewController>)controller listContainerView];
    }
    if (!flow || !list || [flow superview] != split || [list superview] != split) {
        ZKOrig(void);
        return;
    }

    CGFloat flowMin = [(Class<WFHFlowSplitViewClass>)objc_getClass("TFlowSplitView") flowViewMinHeight];
    CGFloat listMin = [(id<WFHFlowViewController>)controller minimumViewSize].height - flowMin;
    NSSize size = [split frame].size;
    CGFloat flowHeight = WFHFlowHeight(size.height, NSHeight([flow frame]), flowMin, listMin);
    [flow setFrame:NSMakeRect(0, 0, size.width, flowHeight)];
    [list setFrame:NSMakeRect(0, flowHeight, size.width, MAX(size.height - flowHeight, 0))];

    // Finder sets the list's scroll view to fill its container
    // (-[TFlowViewController viewLoaded]); autoresizing keeps it so.
    NSRect bounds = [list bounds];
    for (NSView *view in [list subviews]) {
        if ([view isKindOfClass:[NSScrollView class]] && !NSEqualRects([view frame], bounds)) [view setFrame:bounds];
    }
}

@end

static void WFHInstallCoverFlowLayout(void)
{
    Class split = objc_getClass("TFlowSplitView");
    Class controller = objc_getClass("TFlowViewController");
    if (split && controller && [split isSubclassOfClass:[NSSplitView class]]
        && class_getInstanceMethod(split, @selector(adjustSubviews))
        && class_getClassMethod(split, @selector(flowViewMinHeight))
        && class_getInstanceMethod(controller, @selector(flowView))
        && class_getInstanceMethod(controller, @selector(listContainerView))
        && class_getInstanceMethod(controller, @selector(minimumViewSize))) {
        _ZKSwizzle(objc_getClass("WFHFinder_FlowSplitView"), split);
    } else {
        NSLog(@"WFH Finder: Finder's Cover Flow classes aren't as expected; Cover Flow layout unchanged.");
    }
}

#pragma mark - Setup

static BOOL WFHResolveNodeFunctions(void)
{
    void *ds = dlopen("/System/Library/PrivateFrameworks/DesktopServicesPriv.framework/DesktopServicesPriv", RTLD_LAZY | RTLD_NOLOAD);
    if (!ds) return NO;
    WFHCopyNodeRef = (void (*)(WFHNodeRef))dlsym(ds, "CopyNodeRef");
    WFHDisposeNode = (void (*)(WFHNodeRef))dlsym(ds, "DisposeNode");
    WFHNodeIsContainer = (Boolean (*)(WFHNodeRef))dlsym(ds, "NodeIsContainer");
    WFHNodeIsVirtual = (Boolean (*)(WFHNodeRef))dlsym(ds, "NodeIsVirtual");
    WFHNodeIsQueryHitsContainer = (Boolean (*)(WFHNodeRef))dlsym(ds, "NodeIsQueryHitsContainer");
    return WFHCopyNodeRef && WFHDisposeNode && WFHNodeIsContainer && WFHNodeIsVirtual && WFHNodeIsQueryHitsContainer;
}

__attribute__((constructor))
static void WFHFinderInit(void)
{
    @autoreleasepool {
        if (![[[NSBundle mainBundle] bundleIdentifier] isEqualToString:@"com.apple.finder"]) return;

        WFHInstallDragHook();

        Class container = objc_getClass("TBrowserContainerController");
        if (container
            && class_getInstanceMethod(container, @selector(setIsPopulationInProgress:))
            && class_getInstanceMethod(container, @selector(isPopulationInProgress))
            && class_getInstanceMethod(container, @selector(browserViewController))
            && class_getInstanceMethod(container, @selector(browserViewContainer))) {
            _ZKSwizzle(objc_getClass("WFHFinder_BrowserContainerController"), container);
        } else {
            NSLog(@"WFH Finder: Finder's container class isn't as expected; no loading spinner.");
        }

        WFHInstallCoverFlowLayout();

        Class global = objc_getClass("TGlobalWindowController");
        Class browser = objc_getClass("TBrowserWindowController");
        if (!WFHResolveNodeFunctions() || !global || !browser
            || !class_getInstanceMethod(global, @selector(cmdNewFileViewer:))
            || !class_getClassMethod(global, @selector(defaultWindowTarget))
            || !class_getClassMethod(global, @selector(frontmostBrowserWindowControllerExcludingDesktop))
            || !class_getInstanceMethod(browser, @selector(newTab))
            || !class_getInstanceMethod(browser, @selector(target))) {
            NSLog(@"WFH Finder: Finder's window classes aren't as expected; new windows and tabs unchanged.");
            return;
        }
        _ZKSwizzle(objc_getClass("WFHFinder_GlobalWindowController"), global);
        _ZKSwizzle(objc_getClass("WFHFinder_BrowserWindowController"), browser);
    }
}
