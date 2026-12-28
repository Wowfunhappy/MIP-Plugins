// Use the same HIToolbox menu material and callout as Mavericks' original
// List stacks. AppKit still tracks Finder's NSMenu and executes its commands.
#import "WFHDockMenu.h"
#import <objc/runtime.h>
#import <dlfcn.h>
#include <math.h>

struct OpaqueMenuRef;
typedef OpaqueMenuRef *WFHDockMenuRef;
struct WFHDockQDPoint { SInt16 v, h; };
struct WFHDockQDRect { SInt16 top, left, bottom, right; };

// _HandlePopUpMenuSelection7 is also used by Dock's List stack. The pointer
// arguments we do not alter are forwarded unchanged. Point/Rect are Carbon's
// packed 16-bit global coordinates, not Cocoa NSPoint/NSRect.
typedef OSStatus (*WFHDockTrackMenuFn)(WFHDockMenuRef, void *, UInt32, WFHDockQDPoint,
    UInt16, UInt32, const WFHDockQDRect *, UInt16, void *, const WFHDockQDRect *,
    CFStringRef, void *, void *);
static WFHDockTrackMenuFn gOriginalTrackMenu;
static OSStatus (*gSetMenuProperty)(WFHDockMenuRef, UInt16, OSType, OSType, ByteCount, const void *);
static OSStatus (*gGetMenuProperty)(WFHDockMenuRef, UInt16, OSType, OSType, ByteCount, ByteCount *, void *);
static OSStatus (*gRemoveMenuProperty)(WFHDockMenuRef, UInt16, OSType, OSType);
static OSStatus (*gSetMenuCallout)(WFHDockMenuRef, UInt32, UInt32);
static OSStatus (*gGetCalloutDimensions)(CGSize *);
static void (*gCalcMenuSize)(WFHDockMenuRef);
static SInt16 (*gMenuWidth)(WFHDockMenuRef);
static SInt16 (*gMenuHeight)(WFHDockMenuRef);
static UInt16 (*gMenuItemCount)(WFHDockMenuRef);
static OSStatus (*gGetSubmenu)(WFHDockMenuRef, UInt16, WFHDockMenuRef *);
static IMP gOriginalPopup;
static NSDictionary *gStyledRequest;
static NSMenu *gStyledMenu;
static BOOL gTrackingStyledMenu;
static NSDictionary *gReplacementClick;
static BOOL gQuickLookChosen;
static NSInteger (*gOriginalServicesSubmenuMinimum)(void);
struct WFHDockEventType { OSType eventClass; UInt32 kind; };
typedef OSStatus (*WFHDockEventHandlerFn)(void *, void *, void *);
static void *(*gMenuEventTarget)(WFHDockMenuRef);
static OSStatus (*gInstallEventHandler)(void *, WFHDockEventHandlerFn, UInt32, const WFHDockEventType *, void *, void **);
static OSStatus (*gRemoveEventHandler)(void *);
static OSStatus (*gEventParameter)(void *, OSType, OSType, OSType *, UInt32, UInt32 *, void *);
static OSType (*gEventClass)(void *);
static UInt32 (*gEventKind)(void *);
static WFHDockMenuRef gRootTrackingMenu;
static void *gRootItemsView;
static void *gRootFrameView;
static UInt32 gRootCalloutSide, gRootCalloutOffset;
static Boolean (*gOriginalMenuIsDark)(WFHDockMenuRef);
typedef OSStatus (*WFHDockPopupFrameFn)(void *, const CGSize *, const void *, const CGRect *,
    UInt32, CGPoint, UInt16, const CGRect *, CGRect *, CGPoint *);
static WFHDockPopupFrameFn gOriginalPopupFrame;
typedef void (*WFHDockLayoutItemsFn)(void *, const CGFloat *, const CGSize *, const CGSize *, const CGPoint *);
static WFHDockLayoutItemsFn gOriginalLayoutItems;
static OSStatus (*gGenericFrameMetrics)(WFHDockMenuRef, CGFloat *);
static void *(*gViewSuperview)(void *);
static void *(*gFindHIView)(void *);
static void *(*gEncodedViewRef)(const void *);
static OSStatus (*gLayoutChildren)(void *);
typedef OSStatus (*WFHDockMenuFrameFn)(void *, UInt16, UInt8, void *, UInt32 *, const CGRect *,
    UInt32, const CGRect *, const void *, WFHDockMenuRef, UInt16, UInt32, UInt16,
    const CGRect *, CGRect *, CGPoint *);
static WFHDockMenuFrameFn gOriginalMenuFrame;
static void *(*gMenuData)(WFHDockMenuRef);
static void *(*gPrimaryView)(void *);
static OSStatus (*gViewBounds)(void *, CGRect *);
static void (*gConvertRect)(CGRect *, UInt32, void *, UInt32, void *);
static void *(*gViewWindow)(void *);

enum {
    kWFHDockCalloutLeft = 1, kWFHDockCalloutTop = 2,
    kWFHDockCalloutRight = 3, kWFHDockCalloutBottom = 4
};
struct WFHDockMenuPlacement {
    NSRect body;
    UInt32 side;
    UInt32 offset;
};

static CGFloat WFHDockClamp(CGFloat value, CGFloat low, CGFloat high)
{
    return MAX(low, MIN(value, MAX(low, high)));
}

// Choose an edge that has room for the menu and point its callout at the
// clicked icon. Clamp along that edge so the menu remains on the same display.
static WFHDockMenuPlacement WFHDockPlaceMenu(NSRect item, NSSize size, NSRect screen, CGFloat depth)
{
    NSRect usable = NSInsetRect(screen, 4, 4);
    CGFloat width = MIN(size.width, usable.size.width);
    CGFloat height = MIN(size.height, usable.size.height);
    CGFloat left = NSMinX(item) - NSMinX(usable);
    CGFloat right = NSMaxX(usable) - NSMaxX(item);
    CGFloat above = NSMaxY(usable) - NSMaxY(item);
    CGFloat below = NSMinY(item) - NSMinY(usable);
    WFHDockMenuPlacement result;
    result.body = NSMakeRect(0, 0, width, height);
    BOOL horizontal = MAX(left, right) >= width + depth;
    if (horizontal) {
        BOOL onLeft = left >= width + depth;
        result.side = onLeft ? kWFHDockCalloutRight : kWFHDockCalloutLeft;
        result.body.origin.x = onLeft ? NSMinX(item) - depth - width : NSMaxX(item) + depth;
        result.body.origin.y = WFHDockClamp(NSMidY(item) - height / 2,
                                            NSMinY(usable), NSMaxY(usable) - height);
        result.offset = (UInt32)lround(WFHDockClamp(NSMaxY(result.body) - NSMidY(item), 12, height - 12));
    }
    else {
        BOOL onTop = above >= height + depth || above >= below;
        result.side = onTop ? kWFHDockCalloutBottom : kWFHDockCalloutTop;
        result.body.origin.x = WFHDockClamp(NSMidX(item) - width / 2,
                                            NSMinX(usable), NSMaxX(usable) - width);
        result.body.origin.y = onTop ? NSMaxY(item) + depth : NSMinY(item) - depth - height;
        result.body.origin.y = WFHDockClamp(result.body.origin.y, NSMinY(usable), NSMaxY(usable) - height);
        result.offset = (UInt32)lround(WFHDockClamp(NSMidX(item) - NSMinX(result.body), 12, width - 12));
    }
    return result;
}

// The commands offered for a stack item, in display order. An empty entry
// starts a new group. The last group is the Services submenu, which AppKit adds
// when it presents the menu.
static NSString *const kShareCommand = @"Share";
static NSString *const kMenuCommands[] = {
    @"cmdOpen:", @"cmdOpenWith:", @"",
    @"cmdMoveToTrash:", @"",
    @"cmdShowStaticInfo:", @"cmdQuickLook:", kShareCommand, @"",
    @"copy:", @""
};

static NSString *WFHDockCommandForItem(NSMenuItem *item)
{
    // Match Finder's command, not its localized title. A submenu's heading is
    // identified by the controller that fills it.
    if ([item isSeparatorItem] || [item isAlternate]) return nil;
    id filler = [[item submenu] delegate];
    if ([filler isKindOfClass:objc_getClass("TShareKitMenuController")]) return kShareCommand;
    if ([filler isKindOfClass:objc_getClass("TOpenWithMenuController")]) return @"cmdOpenWith:";
    return [item action] ? NSStringFromSelector([item action]) : nil;
}

// Whether a command shows, or may have to ask, something in Finder itself. An
// alert from a background Finder is hidden behind the front application.
static BOOL WFHDockCommandNeedsFinder(SEL action, NSString *path)
{
    if (action == NSSelectorFromString(@"cmdOpenWithOther:") ||
        action == NSSelectorFromString(@"cmdShowStaticInfo:") ||
        action == NSSelectorFromString(@"cmdShare:")) return YES;
    BOOL opens = action == NSSelectorFromString(@"cmdOpen:");
    if (![path length] || (!opens && action != NSSelectorFromString(@"cmdMoveToTrash:"))) return NO;
    NSURL *url = [NSURL fileURLWithPath:path];
    NSDictionary *values = [url resourceValuesForKeys:@[NSURLIsDirectoryKey, NSURLIsPackageKey, NSURLIsAliasFileKey,
        NSURLVolumeIsLocalKey, NSURLIsUserImmutableKey] error:NULL];
    if (opens) // A folder, what may lead to one, or a file that no application opens.
        return [[values objectForKey:NSURLIsAliasFileKey] boolValue] ||
            ([[values objectForKey:NSURLIsDirectoryKey] boolValue] && ![[values objectForKey:NSURLIsPackageKey] boolValue]) ||
            ![[NSWorkspace sharedWorkspace] URLForApplicationToOpenURL:url];
    // Finder asks about a locked file, and before deleting at once from a
    // volume that has no Trash.
    return ![[values objectForKey:NSURLVolumeIsLocalKey] boolValue] ||
        [[values objectForKey:NSURLIsUserImmutableKey] boolValue];
}

// Finder has already titled each item for the file and left out commands that
// do not apply to it. Keep its items, so it still performs the commands.
static void WFHDockArrangeMenu(NSMenu *menu)
{
    NSArray *items = [[[menu itemArray] copy] autorelease];
    for (NSMenuItem *item in items) [menu removeItem:item];
    BOOL startsGroup = NO;
    for (NSUInteger i = 0; i < sizeof kMenuCommands / sizeof *kMenuCommands; ++i) {
        NSString *command = kMenuCommands[i];
        if (![command length]) { startsGroup = YES; continue; }
        for (NSMenuItem *item in items) {
            if (![WFHDockCommandForItem(item) isEqualToString:command]) continue;
            if (startsGroup && [menu numberOfItems]) [menu addItem:[NSMenuItem separatorItem]];
            startsGroup = NO;
            [menu addItem:item];
            if ([command isEqualToString:@"cmdQuickLook:"]) {
                // Finder's command previews a Finder window's selection. The
                // stack's own Quick Look shows the clicked file in place.
                [item setTarget:objc_getClass("WFHDockMenuHooks")];
                [item setAction:@selector(quickLookStackItem:)];
            }
            break;
        }
    }
    // Finder's menus hide a separator that ends up last, as this one does when
    // no service applies to the file.
    if (startsGroup && [menu numberOfItems]) [menu addItem:[NSMenuItem separatorItem]];
}

static void WFHDockSetDarkMenu(WFHDockMenuRef menu, NSMutableArray *saved)
{
    if (!menu) return;
    NSValue *identity = [NSValue valueWithPointer:menu];
    for (NSDictionary *entry in saved)
        if ([[entry objectForKey:@"menu"] isEqual:identity]) return;
    ByteCount size = 0;
    UInt8 originalDark = 0;
    id original = [NSNull null];
    // Dock and HIToolbox use a one-byte Boolean for this private property.
    if (gGetMenuProperty(menu, 0, 0x646f636b, 0x6461726b, sizeof originalDark, &size, &originalDark) == noErr)
        original = [NSData dataWithBytes:&originalDark length:MIN(size, sizeof originalDark)];
    [saved addObject:@{@"menu": identity, @"value": original}];
    CFRetain(menu); // A command can change or release a shared submenu while tracking.
    // Exactly the menu-level property set by Dock when it creates its menus.
    const UInt8 dark = 1;
    gSetMenuProperty(menu, 0, 0x646f636b /* dock */, 0x6461726b /* dark */, sizeof dark, &dark);
    UInt16 count = gMenuItemCount(menu);
    for (UInt32 i = 1; i <= count; ++i) {
        WFHDockMenuRef submenu = NULL;
        if (gGetSubmenu(menu, (UInt16)i, &submenu) == noErr && submenu)
            WFHDockSetDarkMenu(submenu, saved);
    }
}

static void WFHDockRestoreMenuStyles(NSArray *saved)
{
    for (NSDictionary *entry in saved) {
        WFHDockMenuRef menu = (WFHDockMenuRef)[[entry objectForKey:@"menu"] pointerValue];
        id value = [entry objectForKey:@"value"];
        if (value == [NSNull null]) gRemoveMenuProperty(menu, 0, 0x646f636b, 0x6461726b);
        else gSetMenuProperty(menu, 0, 0x646f636b, 0x6461726b, [value length], [value bytes]);
        CFRelease(menu);
    }
}

static NSRect WFHDockItemRect(NSDictionary *request)
{
    id value = [request objectForKey:@"itemRect"];
    NSRect rect = [value isKindOfClass:[NSString class]] ? NSRectFromString(value) : NSZeroRect;
    if (!isfinite(rect.origin.x) || !isfinite(rect.origin.y) ||
        !isfinite(rect.size.width) || !isfinite(rect.size.height) ||
        rect.size.width <= 0 || rect.size.height <= 0)
        rect = NSMakeRect([[request objectForKey:@"x"] doubleValue],
                          [[request objectForKey:@"y"] doubleValue], 1, 1);
    return rect;
}

static Boolean WFHDockMenuIsDark(WFHDockMenuRef menu)
{
    // Services and other lazy submenus may not exist when the root menu is
    // created. Use the same dark background style for every menu in this
    // scoped popup, including AppKit's text/background-style queries.
    if (gStyledRequest && gStyledMenu) return true;
    return gOriginalMenuIsDark(menu);
}

// AppKit lists a small number of services directly in a contextual menu. Give
// this scoped popup a Services submenu however many apply to the file.
static NSInteger WFHDockServicesSubmenuMinimum(void)
{
    if (gStyledRequest && gStyledMenu) return 1;
    return gOriginalServicesSubmenuMinimum();
}

// HIToolbox positions submenus using a parent row's screen bounds. Obtain
// its horizontal extent from the actual laid-out items view: cached tracking
// rectangles can still include an obsolete callout gutter. The native frame
// calculation retains its own padding, choice of side and screen constraints.
static OSStatus WFHDockMenuFrame(void *self, UInt16 type, UInt8 popup, void *frameView,
    UInt32 *direction, const CGRect *anchor, UInt32 display, const CGRect *available,
    const void *shape, WFHDockMenuRef parent, UInt16 parentItem, UInt32 options,
    UInt16 selected, const CGRect *exclusion, CGRect *frame, CGPoint *scroll)
{
    CGRect row;
    if (type == 2 && gTrackingStyledMenu && gRootTrackingMenu && parent && anchor) {
        void *data = gMenuData(parent);
        void *items = data ? gPrimaryView(data) : NULL;
        CGRect body;
        if (items && gViewWindow(gFindHIView(items)) && gViewBounds(items, &body) == noErr) {
            gConvertRect(&body, 4 /* view */, items, 1 /* global points */, NULL);
            if (isfinite(body.origin.x) && isfinite(body.size.width) && body.size.width > 0) {
                row = *anchor;
                row.origin.x = body.origin.x;
                row.size.width = body.size.width;
                anchor = &row;
            }
        }
    }
    return gOriginalMenuFrame(self, type, popup, frameView, direction, anchor, display,
        available, shape, parent, parentItem, options, selected, exclusion, frame, scroll);
}

static BOOL WFHDockShouldHideCallout(NSRect menu, NSRect item)
{
    if (NSIsEmptyRect(menu) || NSIsEmptyRect(item)) return NO;
    BOOL outsideX = NSMinX(item) >= NSMaxX(menu) || NSMaxX(item) <= NSMinX(menu);
    BOOL outsideY = NSMinY(item) >= NSMaxY(menu) || NSMaxY(item) <= NSMinY(menu);
    return outsideX && outsideY;
}

static void WFHDockLayoutItems(void *self, const CGFloat *metrics, const CGSize *content,
    const CGSize *viewport, const CGPoint *scroll)
{
    CGFloat fresh[4];
    if (gTrackingStyledMenu && gRootTrackingMenu && gRootItemsView) {
        // The menu manager can attach the items only after popup placement.
        // Resolve the parent when layout actually runs, including reparenting.
        void *parent = gViewSuperview(gEncodedViewRef(gRootItemsView));
        gRootFrameView = parent ? gFindHIView(parent) : NULL;
    }
    if (gTrackingStyledMenu && gRootTrackingMenu && self == gRootFrameView &&
        gGenericFrameMetrics(gRootTrackingMenu, fresh) == noErr) {
        // Refresh only the items' layout. Frame metrics also describe the
        // padding used to attach submenus; changing those shared queries
        // moves their windows away from the parent menu's visible edge.
        CGSize visible = *viewport;
        visible.width += metrics[1] + metrics[3] - fresh[1] - fresh[3];
        visible.height += metrics[0] + metrics[2] - fresh[0] - fresh[2];
        gOriginalLayoutItems(self, fresh, content, &visible, scroll);
        return;
    }
    gOriginalLayoutItems(self, metrics, content, viewport, scroll);
}

static OSStatus WFHDockPopupFrame(void *self, const CGSize *size, const void *metrics,
    const CGRect *available, UInt32 display, CGPoint point, UInt16 selected,
    const CGRect *exclusion, CGRect *frame, CGPoint *scroll)
{
    void *rootData = gTrackingStyledMenu && gRootTrackingMenu ? gMenuData(gRootTrackingMenu) : NULL;
    void *rootItems = rootData ? gPrimaryView(rootData) : NULL;
    BOOL isRoot = rootItems && gFindHIView(rootItems) == self;
    if (isRoot) {
        gRootItemsView = self;
        // The items view's parent owns the frame metrics. Do not call
        // HIMenuGetContentView from its layout callback: that API itself
        // resizes the items view while resolving the requested menu type.
        void *parent = gViewSuperview(gEncodedViewRef(self));
        gRootFrameView = parent ? gFindHIView(parent) : NULL;
    }
    OSStatus result = gOriginalPopupFrame(self, size, metrics, available, display, point,
                                         selected, exclusion, frame, scroll);
    if (result != noErr || !isRoot || !frame) return result;
    // HIToolbox has now accounted for custom rows, menu padding and screen
    // constraints. Use its final frame rather than the earlier size estimate.
    CGFloat primaryTop = NSMaxY([[[NSScreen screens] firstObject] frame]);
    NSRect body = NSMakeRect(frame->origin.x, primaryTop - CGRectGetMaxY(*frame),
                              frame->size.width, frame->size.height);
    // An edge arrow cannot point to an icon diagonally beyond a menu corner.
    // Omit it in that layout, keeping the native menu and its normal position.
    if (WFHDockShouldHideCallout(body, WFHDockItemRect(gStyledRequest)))
        gSetMenuCallout(gRootTrackingMenu, 0, 0);
    else
        gSetMenuCallout(gRootTrackingMenu, gRootCalloutSide, gRootCalloutOffset);
    if (gRootFrameView) gLayoutChildren(gRootFrameView);
    return result;
}

static WFHDockQDRect WFHDockCarbonRect(NSRect rect, CGFloat primaryTop)
{
    WFHDockQDRect result = { (SInt16)lround(primaryTop - NSMaxY(rect)), (SInt16)lround(NSMinX(rect)),
        (SInt16)lround(primaryTop - NSMinY(rect)), (SInt16)lround(NSMaxX(rect)) };
    return result;
}

static NSDictionary *WFHDockReplacementClickForEvent(void *event)
{
    UInt32 reason = 0;
    void *mouse = NULL;
    if (gEventParameter(event, 0x6d646973 /* mdis */, 0x6d61676e /* magn */, NULL, sizeof reason, NULL, &reason) != noErr ||
        (reason != 2 && reason != 3 && reason != 4 && reason != 6 && reason != 9 && reason != 10) ||
        gEventParameter(event, 0x65766e74 /* evnt */, 0x65767266 /* evrf */, NULL, sizeof mouse, NULL, &mouse) != noErr ||
        !mouse || gEventClass(mouse) != 0x6d6f7573 /* mous */ ||
        (gEventKind(mouse) != 1 && gEventKind(mouse) != 2)) return nil;
    UInt16 button = 0;
    UInt32 modifiers = 0;
    CGPoint point;
    gEventParameter(mouse, 0x6b6d6f64 /* kmod */, 0x6d61676e, NULL, sizeof modifiers, NULL, &modifiers);
    if (gEventParameter(mouse, 0x6d62746e /* mbtn */, 0x6d62746e, NULL, sizeof button, NULL, &button) != noErr ||
        !(button == 2 || (button == 1 && (modifiers & ((1 << 12) | (1 << 15))))) ||
        gEventParameter(mouse, 0x6d6c6f63 /* mloc */, 0x68697074 /* hipt */, NULL, sizeof point, NULL, &point) != noErr ||
        !isfinite(point.x) || !isfinite(point.y)) return nil;
    CGFloat primaryTop = NSMaxY([[[NSScreen screens] firstObject] frame]);
    return @{@"x": @(point.x), @"y": @(primaryTop - point.y), @"button": @(button)};
}

static OSStatus WFHDockMenuEnded(void *call, void *event, void *menu)
{
    WFHDockMenuRef ended = NULL;
    if (gTrackingStyledMenu && menu == gRootTrackingMenu &&
        gEventParameter(event, 0x2d2d2d2d /* ---- */, 0x6d656e75 /* menu */, NULL, sizeof ended, NULL, &ended) == noErr && ended == menu) {
        NSDictionary *click = WFHDockReplacementClickForEvent(event);
        [gReplacementClick release];
        gReplacementClick = [click retain];
    }
    return -9874; // eventNotHandledErr: preserve AppKit's ordinary end-tracking handlers.
}

static OSStatus WFHDockTrackMenu(WFHDockMenuRef menu, void *item, UInt32 options,
    WFHDockQDPoint point, UInt16 type, UInt32 display, const WFHDockQDRect *bounds,
    UInt16 checked, void *selection, const WFHDockQDRect *exclusion,
    CFStringRef mode, void *callback, void *context)
{
    if (!gStyledMenu || !gStyledRequest || gTrackingStyledMenu)
        return gOriginalTrackMenu(menu, item, options, point, type, display, bounds,
                                  checked, selection, exclusion, mode, callback, context);
    gTrackingStyledMenu = YES;
    NSMutableArray *saved = [NSMutableArray array];
    void *endHandler = NULL;
    @try {
        WFHDockSetDarkMenu(menu, saved);
        gCalcMenuSize(menu);
        NSRect anchor = WFHDockItemRect(gStyledRequest);
        NSScreen *screen = [NSScreen mainScreen];
        for (NSScreen *candidate in [NSScreen screens])
            if (NSPointInRect(NSMakePoint(NSMidX(anchor), NSMidY(anchor)), [candidate frame])) { screen = candidate; break; }
        CGFloat primaryTop = NSMaxY([[[NSScreen screens] firstObject] frame]);
        CGSize callout = CGSizeMake(12, 8);
        gGetCalloutDimensions(&callout);
        CGFloat depth = MAX(1, MIN(callout.width, callout.height));
        WFHDockMenuPlacement placement = WFHDockPlaceMenu(anchor,
            NSMakeSize(gMenuWidth(menu), gMenuHeight(menu)), [screen visibleFrame], depth);
        gSetMenuCallout(menu, placement.side, placement.offset);
        gRootTrackingMenu = menu;
        gRootCalloutSide = placement.side;
        gRootCalloutOffset = placement.offset;
        const WFHDockEventType endEvent = { 0x6d656e75 /* menu */, 2 /* end tracking */ };
        gInstallEventHandler(gMenuEventTarget(menu), WFHDockMenuEnded, 1, &endEvent, menu, &endHandler);
        WFHDockQDRect confinement = WFHDockCarbonRect([screen visibleFrame], primaryTop);
        WFHDockQDRect source = WFHDockCarbonRect(anchor, primaryTop);
        WFHDockQDPoint origin = { (SInt16)lround(primaryTop - NSMaxY(placement.body)),
                                 (SInt16)lround(NSMinX(placement.body)) };
        UInt32 screenID = [[[screen deviceDescription] objectForKey:@"NSScreenNumber"] unsignedIntValue];
        return gOriginalTrackMenu(menu, item, options, origin, type, screenID, &confinement,
                                  checked, selection, &source, mode, callback, context);
    }
    @finally {
        if (endHandler) gRemoveEventHandler(endHandler);
        gRootTrackingMenu = NULL;
        gRootItemsView = NULL;
        gRootFrameView = NULL;
        gSetMenuCallout(menu, 0, 0);
        WFHDockRestoreMenuStyles(saved);
        gTrackingStyledMenu = NO;
    }
}

@interface WFHDockMenuHooks : NSObject
@end
@implementation WFHDockMenuHooks
+ (void)popUpContextMenu:(NSMenu *)menu withEvent:(NSEvent *)event forView:(NSView *)view
{
    if (!gStyledRequest || gStyledMenu) {
        ((void (*)(id, SEL, id, id, id))gOriginalPopup)(self, _cmd, menu, event, view);
        return;
    }
    WFHDockArrangeMenu(menu);
    gStyledMenu = menu;
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    id observer = objc_getClass("WFHDockMenuHooks");
    [center addObserver:observer selector:@selector(menuWillSendAction:) name:NSMenuWillSendActionNotification object:nil];
    @try { ((void (*)(id, SEL, id, id, id))gOriginalPopup)(self, _cmd, menu, event, view); }
    @finally {
        [center removeObserver:observer name:NSMenuWillSendActionNotification object:nil];
        gStyledMenu = nil;
    }
}
// Finder comes forward only for a command that needs it. The others leave the
// front application, and Finder's windows, as they are.
+ (void)menuWillSendAction:(NSNotification *)notification
{
    if (WFHDockCommandNeedsFinder([[[notification userInfo] objectForKey:@"MenuItem"] action],
                                  [gStyledRequest objectForKey:@"path"]))
        [NSApp activateIgnoringOtherApps:YES];
}
// Dock shows the preview once the menu has closed and the stack has its input.
+ (void)quickLookStackItem:(id)sender { gQuickLookChosen = YES; }
@end

static BOOL WFHDockResolveMenuAPIs(void)
{
    gSetMenuProperty = (typeof(gSetMenuProperty))dlsym(RTLD_DEFAULT, "SetMenuItemProperty");
    gGetMenuProperty = (typeof(gGetMenuProperty))dlsym(RTLD_DEFAULT, "GetMenuItemProperty");
    gRemoveMenuProperty = (typeof(gRemoveMenuProperty))dlsym(RTLD_DEFAULT, "RemoveMenuItemProperty");
    gSetMenuCallout = (typeof(gSetMenuCallout))dlsym(RTLD_DEFAULT, "_SetMenuCallout");
    gGetCalloutDimensions = (typeof(gGetCalloutDimensions))dlsym(RTLD_DEFAULT, "_HIThemeGetMenuCalloutDimensions");
    gCalcMenuSize = (typeof(gCalcMenuSize))dlsym(RTLD_DEFAULT, "CalcMenuSize");
    gMenuWidth = (typeof(gMenuWidth))dlsym(RTLD_DEFAULT, "GetMenuWidth");
    gMenuHeight = (typeof(gMenuHeight))dlsym(RTLD_DEFAULT, "GetMenuHeight");
    gMenuItemCount = (typeof(gMenuItemCount))dlsym(RTLD_DEFAULT, "CountMenuItems");
    gGetSubmenu = (typeof(gGetSubmenu))dlsym(RTLD_DEFAULT, "GetMenuItemHierarchicalMenu");
    gMenuEventTarget = (typeof(gMenuEventTarget))dlsym(RTLD_DEFAULT, "GetMenuEventTarget");
    gInstallEventHandler = (typeof(gInstallEventHandler))dlsym(RTLD_DEFAULT, "InstallEventHandler");
    gRemoveEventHandler = (typeof(gRemoveEventHandler))dlsym(RTLD_DEFAULT, "RemoveEventHandler");
    gEventParameter = (typeof(gEventParameter))dlsym(RTLD_DEFAULT, "GetEventParameter");
    gEventClass = (typeof(gEventClass))dlsym(RTLD_DEFAULT, "GetEventClass");
    gEventKind = (typeof(gEventKind))dlsym(RTLD_DEFAULT, "GetEventKind");
    return gSetMenuProperty && gGetMenuProperty && gRemoveMenuProperty &&
        gSetMenuCallout && gGetCalloutDimensions && gCalcMenuSize &&
        gMenuWidth && gMenuHeight && gMenuItemCount && gGetSubmenu && gMenuEventTarget &&
        gInstallEventHandler && gRemoveEventHandler && gEventParameter && gEventClass && gEventKind;
}

BOOL WFHDockInstallMenuStyling(void)
{
    if (gOriginalPopup) return YES;
    void *track = dlsym(RTLD_DEFAULT, "_HandlePopUpMenuSelection7");
    typedef void (*HookFn)(void *, void *, void **);
    HookFn hook = (HookFn)dlsym(RTLD_DEFAULT, "MSHookFunction");
    if (!WFHDockResolveMenuAPIs() || !track || !hook) return NO;
    typedef const void *(*ImageFn)(const char *);
    typedef void *(*SymbolFn)(const void *, const char *);
    ImageFn getImage = (ImageFn)dlsym(RTLD_DEFAULT, "MSGetImageByName");
    SymbolFn findSymbol = (SymbolFn)dlsym(RTLD_DEFAULT, "MSFindSymbol");
    Dl_info imageInfo;
    if (!getImage || !findSymbol || !dladdr(track, &imageInfo)) return NO;
    const void *image = getImage(imageInfo.dli_fname);
    void *popupFrame = image ? findSymbol(image,
        "__ZN10HIMenuView13GetPopupFrameEPK6CGSizePK18HIViewFrameMetricsPK6CGRectj7CGPointtS8_PS6_PS9_") : NULL;
    void *menuIsDark = dlsym(RTLD_DEFAULT, "_HIMenuIsDark");
    void *layoutItems = image ? findSymbol(image,
        "__ZN17HIMenuContentView15LayoutItemsViewERK18HIViewFrameMetricsRK6CGSizeS5_RK7CGPoint") : NULL;
    void *menuFrame = image ? findSymbol(image,
        "__ZN10HIMenuView18GetFrameBoundsSelfEthP16OpaqueControlRefPjPK6CGRectjS5_PK9__HIShapeP13OpaqueMenuReftjtS5_PS3_P7CGPoint") : NULL;
    gMenuData = image ? (typeof(gMenuData))findSymbol(image, "__Z11GetMenuDataP13OpaqueMenuRef") : NULL;
    gPrimaryView = image ? (typeof(gPrimaryView))findSymbol(image, "__ZN8MenuData14GetPrimaryViewEv") : NULL;
    gViewWindow = image ? (typeof(gViewWindow))findSymbol(image, "__ZN6HIView12GetWindowRefEv") : NULL;
    gViewBounds = (typeof(gViewBounds))dlsym(RTLD_DEFAULT, "HIViewGetBounds");
    gConvertRect = (typeof(gConvertRect))dlsym(RTLD_DEFAULT, "HIRectConvert");
    gGenericFrameMetrics = image ? (typeof(gGenericFrameMetrics))findSymbol(image,
        "__ZN17HIMenuContentView22GetGenericFrameMetricsEP13OpaqueMenuRefP18HIViewFrameMetrics") : NULL;
    gFindHIView = image ? (typeof(gFindHIView))findSymbol(image,
        "__ZN6HIView10FindHIViewEP16OpaqueControlRef") : NULL;
    gEncodedViewRef = image ? (typeof(gEncodedViewRef))findSymbol(image,
        "__ZNK8HIObject13GetEncodedRefEv") : NULL;
    gLayoutChildren = image ? (typeof(gLayoutChildren))findSymbol(image,
        "__ZN6HIView14LayoutChildrenEv") : NULL;
    gViewSuperview = (typeof(gViewSuperview))dlsym(RTLD_DEFAULT, "HIViewGetSuperview");
    if (!popupFrame || !menuIsDark || !layoutItems || !menuFrame || !gMenuData ||
        !gPrimaryView || !gViewWindow || !gViewBounds || !gConvertRect || !gGenericFrameMetrics ||
        !gFindHIView || !gEncodedViewRef || !gLayoutChildren || !gViewSuperview) return NO;
    const void *appKit = dladdr((void *)NSApplicationLoad, &imageInfo) ? getImage(imageInfo.dli_fname) : NULL;
    void *servicesMinimum = appKit ? findSymbol(appKit, "__NSServicesMinimumItemCountForContextSubmenu") : NULL;
    if (!servicesMinimum) return NO;
    Method original = class_getClassMethod([NSMenu class], @selector(popUpContextMenu:withEvent:forView:));
    Method replacement = class_getClassMethod([WFHDockMenuHooks class], @selector(popUpContextMenu:withEvent:forView:));
    if (!original || !replacement || strcmp(method_getTypeEncoding(original), method_getTypeEncoding(replacement))) return NO;
    hook(track, (void *)WFHDockTrackMenu, (void **)&gOriginalTrackMenu);
    if (!gOriginalTrackMenu) return NO;
    hook(menuIsDark, (void *)WFHDockMenuIsDark, (void **)&gOriginalMenuIsDark);
    hook(popupFrame, (void *)WFHDockPopupFrame, (void **)&gOriginalPopupFrame);
    // The root callout can change after placement. Remove its obsolete gutter
    // from the rows without altering native window/submenu frame calculations.
    hook(layoutItems, (void *)WFHDockLayoutItems, (void **)&gOriginalLayoutItems);
    hook(menuFrame, (void *)WFHDockMenuFrame, (void **)&gOriginalMenuFrame);
    hook(servicesMinimum, (void *)WFHDockServicesSubmenuMinimum, (void **)&gOriginalServicesSubmenuMinimum);
    if (!gOriginalMenuIsDark || !gOriginalPopupFrame || !gOriginalLayoutItems || !gOriginalMenuFrame ||
        !gOriginalServicesSubmenuMinimum) return NO;
    gOriginalPopup = method_setImplementation(original, method_getImplementation(replacement));
    return YES;
}

void WFHDockBeginMenuStyling(NSDictionary *request)
{
    gStyledRequest = [request retain];
    [gReplacementClick release]; gReplacementClick = nil;
    gQuickLookChosen = NO;
}
void WFHDockEndMenuStyling(void) { [gStyledRequest release]; gStyledRequest = nil; }
void WFHDockCancelStyledMenu(void) { [gStyledMenu cancelTracking]; }
NSDictionary *WFHDockTakeReplacementClick(void)
{
    NSDictionary *click = [gReplacementClick autorelease];
    gReplacementClick = nil;
    return click;
}
BOOL WFHDockTakeQuickLookChoice(void)
{
    BOOL chosen = gQuickLookChosen;
    gQuickLookChosen = NO;
    return chosen;
}
