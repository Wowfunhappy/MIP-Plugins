// Menu tests run without presenting a menu or driving the desktop.
static BOOL gExpectedStyledTracking;
static BOOL gThrowDuringTracking;
static Boolean (*gNativeMenuIsDark)(WFHDockMenuRef);
static WFHDockQDPoint gExpectedUnstyledPoint;
static void *gTestMenuEndEvent;
static void *gTestChildEndEvent;
static OSStatus (*gTestOriginalMenuType)(WFHDockMenuRef, UInt16 *);
static NSMutableDictionary *gTestMenuTypes;
static OSStatus TestMenuType(WFHDockMenuRef menu, UInt16 *type)
{
    NSNumber *value = [gTestMenuTypes objectForKey:[NSValue valueWithPointer:menu]];
    if (!value) return gTestOriginalMenuType(menu, type);
    *type = [value unsignedShortValue];
    return noErr;
}

static OSStatus TestTrackMenu(WFHDockMenuRef menu, void *item, UInt32 options,
    WFHDockQDPoint point, UInt16 type, UInt32 display, const WFHDockQDRect *bounds,
    UInt16 checked, void *selection, const WFHDockQDRect *exclusion,
    CFStringRef mode, void *callback, void *context)
{
    assert(options == 0x30 && type == 1 && checked == 0 && mode == CFSTR("TestMode"));
    assert(gTrackingStyledMenu == gExpectedStyledTracking);
    if (gExpectedStyledTracking) {
        assert(gNativeMenuIsDark(menu) && bounds && exclusion);
        WFHDockMenuRef child = NULL;
        if (gGetSubmenu(menu, 1, &child) == noErr && child) assert(gNativeMenuIsDark(child));
        assert(exclusion->right > exclusion->left && exclusion->bottom > exclusion->top);
        assert(point.h >= bounds->left && point.v >= bounds->top);
    }
    else {
        assert(point.v == gExpectedUnstyledPoint.v && point.h == gExpectedUnstyledPoint.h);
        assert(display == 42 && !bounds && !exclusion && !gNativeMenuIsDark(menu));
    }
    if (gThrowDuringTracking) [NSException raise:@"TestTracking" format:@"test cleanup"];
    if (gTestMenuEndEvent) {
        OSStatus (*send)(void *, void *) = (OSStatus (*)(void *, void *))dlsym(RTLD_DEFAULT, "SendEventToEventTarget");
        assert(send);
        send(gTestMenuEndEvent, gMenuEventTarget(menu));
        if (gTestChildEndEvent) send(gTestChildEndEvent, gMenuEventTarget(menu));
    }
    return noErr;
}

static void TestPopup(id self, SEL selector, NSMenu *menu, NSEvent *event, NSView *view)
{
    if (gStyledRequest) {
        assert(gStyledMenu == menu);
        assert([menu numberOfItems] == 2 && [[menu itemAtIndex:1] isSeparatorItem]);
        assert([[[menu itemAtIndex:0] title] isEqual:@"Open"]);
    }
    else assert([menu numberOfItems] == 4); // Ordinary Finder menu is untouched.
}

static void TestMenuDismissalEvents(WFHDockMenuRef menu)
{
    OSStatus (*create)(CFAllocatorRef, OSType, UInt32, double, UInt32, void **) =
        (OSStatus (*)(CFAllocatorRef, OSType, UInt32, double, UInt32, void **))dlsym(RTLD_DEFAULT, "CreateEvent");
    OSStatus (*set)(void *, OSType, OSType, UInt32, const void *) =
        (OSStatus (*)(void *, OSType, OSType, UInt32, const void *))dlsym(RTLD_DEFAULT, "SetEventParameter");
    void (*release)(void *) = (void (*)(void *))dlsym(RTLD_DEFAULT, "ReleaseEvent");
    assert(create && set && release);
    void *mouse = NULL, *end = NULL, *childEnd = NULL;
    assert(create(NULL, 0x6d6f7573 /* mous */, 1, 0, 0, &mouse) == noErr);
    assert(create(NULL, 0x6d656e75 /* menu */, 2, 0, 0, &end) == noErr);
    UInt16 button = 2;
    UInt32 reason = 3, modifiers = 0;
    CGPoint point = CGPointMake(520, 220);
    assert(set(mouse, 0x6d62746e, 0x6d62746e, sizeof button, &button) == noErr);
    assert(set(mouse, 0x6b6d6f64, 0x6d61676e, sizeof modifiers, &modifiers) == noErr);
    assert(set(mouse, 0x6d6c6f63, 0x68697074, sizeof point, &point) == noErr);
    assert(set(end, 0x6d646973, 0x6d61676e, sizeof reason, &reason) == noErr);
    assert(set(end, 0x65766e74, 0x65767266, sizeof mouse, &mouse) == noErr);
    assert(set(end, 0x2d2d2d2d, 0x6d656e75, sizeof menu, &menu) == noErr);
    NSDictionary *click = WFHDockReplacementClickForEvent(end);
    assert([click[@"button"] unsignedIntegerValue] == 2 && [click[@"x"] doubleValue] == 520);
    CGFloat top = NSMaxY([[[NSScreen screens] firstObject] frame]);
    assert([click[@"y"] doubleValue] == top - 220);

    // Exercise the actual menu-target handler registered by the tracking hook.
    WFHDockMenuRef child = NULL;
    assert(gGetSubmenu(menu, 1, &child) == noErr && child);
    assert(create(NULL, 0x6d656e75, 2, 0, 0, &childEnd) == noErr);
    assert(set(childEnd, 0x2d2d2d2d, 0x6d656e75, sizeof child, &child) == noErr);
    assert(set(childEnd, 0x6d646973, 0x6d61676e, sizeof reason, &reason) == noErr);
    gTestMenuEndEvent = end;
    gTestChildEndEvent = childEnd;
    assert(WFHDockTrackMenu(menu, NULL, 0x30, gExpectedUnstyledPoint, 1, 42,
                           NULL, 0, NULL, NULL, CFSTR("TestMode"), NULL, NULL) == noErr);
    gTestMenuEndEvent = NULL;
    gTestChildEndEvent = NULL;
    click = WFHDockTakeReplacementClick();
    assert([click[@"button"] unsignedIntegerValue] == 2 && !WFHDockTakeReplacementClick());

    button = 1;
    assert(set(mouse, 0x6d62746e, 0x6d62746e, sizeof button, &button) == noErr);
    assert(!WFHDockReplacementClickForEvent(end)); // Ordinary outside click closes normally.
    modifiers = 1 << 12;
    assert(set(mouse, 0x6b6d6f64, 0x6d61676e, sizeof modifiers, &modifiers) == noErr);
    assert([WFHDockReplacementClickForEvent(end)[@"button"] unsignedIntegerValue] == 1);
    reason = 1; // Choosing a command is not a replacement request.
    assert(set(end, 0x6d646973, 0x6d61676e, sizeof reason, &reason) == noErr);
    assert(!WFHDockReplacementClickForEvent(end));
    reason = 8; // Cancellation during ownership takeover is not a replacement either.
    assert(set(end, 0x6d646973, 0x6d61676e, sizeof reason, &reason) == noErr);
    assert(!WFHDockReplacementClickForEvent(end));
    release(childEnd); release(end); release(mouse);
    puts("WFHDock: native menu-dismissal event and secondary-click routing checks passed.");
}

static void TestMenuRowGeometry(const void *image, void *(*findSymbol)(const void *, const char *))
{
    // GetMenuType deliberately fails outside a real tracking loop. Supply
    // only that piece of tracking state for these offscreen native views.
    // Otherwise GetGenericFrameMetrics reads an uninitialized menu type.
    void (*hook)(void *, void *, void **) = (typeof(hook))dlsym(RTLD_DEFAULT, "MSHookFunction");
    hook(dlsym(RTLD_DEFAULT, "GetMenuType"), (void *)TestMenuType, (void **)&gTestOriginalMenuType);
    assert(gTestOriginalMenuType);
    gTestMenuTypes = [[NSMutableDictionary alloc] init];
    OSStatus (*create)(SInt16, UInt32, WFHDockMenuRef *) =
        (typeof(create))dlsym(RTLD_DEFAULT, "CreateNewMenu");
    OSStatus (*append)(WFHDockMenuRef, CFStringRef, UInt32, UInt32, UInt16 *) =
        (typeof(append))dlsym(RTLD_DEFAULT, "AppendMenuItemTextWithCFString");
    OSStatus (*createFrameView)(WFHDockMenuRef, void **) = (typeof(createFrameView))findSymbol(image,
        "__ZN17HIMenuContentView6CreateEP13OpaqueMenuRefPP16OpaqueControlRef");
    OSStatus (*addSubview)(void *, void *) = (typeof(addSubview))dlsym(RTLD_DEFAULT, "HIViewAddSubview");
    OSStatus (*setFrame)(void *, const CGRect *) = (typeof(setFrame))dlsym(RTLD_DEFAULT, "HIViewSetFrame");
    OSStatus (*getFrame)(void *, CGRect *) = (typeof(getFrame))dlsym(RTLD_DEFAULT, "HIViewGetFrame");
    OSStatus (*removeSubview)(void *) = (typeof(removeSubview))dlsym(RTLD_DEFAULT, "HIViewRemoveFromSuperview");
    OSStatus (*contentView)(WFHDockMenuRef, UInt16, void **) =
        (typeof(contentView))dlsym(RTLD_DEFAULT, "HIMenuGetContentView");
    Boolean (*cachedMetrics)(void *, CGFloat *) = (typeof(cachedMetrics))findSymbol(image,
        "__ZN17HIMenuContentView19GetFrameMetricsSelfEP18HIViewFrameMetrics");
    OSStatus (*metrics)(void *, CGFloat *) = (typeof(metrics))findSymbol(image,
        "__ZN6HIView15GetFrameMetricsEP18HIViewFrameMetrics");
    assert(create && append && createFrameView && addSubview && setFrame && getFrame && removeSubview && metrics);
    NSDictionary *request = @{@"itemRect": NSStringFromRect(NSMakeRect(800, 10, 64, 64))};
    NSMenu *popup = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    // Exercise the real AppKit menu implementation, with a cached callout on
    // every edge. Native List stacks create their menus with the final callout;
    // our popup can suppress it later, after the frame metrics were cached.
    for (UInt32 side = 1; side <= 4; ++side) {
        NSMenu *menu = [[[NSMenu alloc] initWithTitle:@""] autorelease];
        [menu addItemWithTitle:@"Open" action:@selector(copy:) keyEquivalent:@""];
        id impl = ((id (*)(id, SEL))objc_msgSend)(menu, NSSelectorFromString(@"_menuImpl"));
        WFHDockMenuRef root = ((WFHDockMenuRef (*)(id, SEL, id, BOOL, BOOL))objc_msgSend)(impl,
            NSSelectorFromString(@"_checkoutMenuRefWithToken:creating:populating:"), menu, YES, YES);
        WFHDockMenuRef list = NULL;
        assert(root && create(0, 0xc0, &list) == noErr);
        [gTestMenuTypes setObject:@1 forKey:[NSValue valueWithPointer:root]];
        [gTestMenuTypes setObject:@1 forKey:[NSValue valueWithPointer:list]];
        assert(append(list, CFSTR("Open"), 0, 0, NULL) == noErr);
        const UInt8 dark = 1;
        WFHDockMenuRef natives[] = { root, list };
        for (NSUInteger i = 0; i < 2; ++i) {
            WFHDockMenuRef native = natives[i];
            assert(gSetMenuProperty(native, 0, 'dock', 'dark', 1, &dark) == noErr);
            gCalcMenuSize(native);
        }
        assert(gSetMenuCallout(root, side, 40) == noErr);
        void *items = NULL, *outer = NULL, *listItems = NULL, *listOuter = NULL;
        assert(contentView(root, 1, &items) == noErr && items);
        assert(contentView(list, 1, &listItems) == noErr && listItems);
        assert(createFrameView(root, &outer) == noErr && outer);
        assert(createFrameView(list, &listOuter) == noErr && listOuter);
        assert(addSubview(outer, items) == noErr && addSubview(listOuter, listItems) == noErr);
        CGFloat cached[4], fresh[4];
        assert(cachedMetrics(gFindHIView(outer), cached));
        assert(gSetMenuCallout(root, 0, 0) == noErr);
        assert(gGenericFrameMetrics(root, fresh) == noErr);
        assert(memcmp(cached, fresh, sizeof fresh)); // Reproduces the obsolete callout gutter.
        CGFloat stale[4];
        assert(cachedMetrics(gFindHIView(outer), stale));
        assert(!memcmp(cached, stale, sizeof stale)); // Ordinary menus retain native caching.
        CGRect initial = CGRectMake(0, 0, 300, 140), ours, reference;
        assert(setFrame(outer, &initial) == noErr && setFrame(listOuter, &initial) == noErr);
        WFHDockBeginMenuStyling(request); gStyledMenu = popup;
        gTrackingStyledMenu = YES; gRootTrackingMenu = root;
        gRootFrameView = NULL; gRootCalloutSide = side; gRootCalloutOffset = 40;
        CGSize size = CGSizeMake(240, 140);
        CGRect available = CGRectMake(0, 0, 1200, 900), exclusion = CGRectZero, placed;
        CGPoint scroll;
        assert(WFHDockPopupFrame(gFindHIView(items), &size, cached, &available, 0,
            CGPointMake(200, 100), 0, &exclusion, &placed, &scroll) == noErr);
        assert(gRootFrameView == gFindHIView(outer));
        assert(getFrame(items, &ours) == noErr && getFrame(listItems, &reference) == noErr);
        assert(CGRectEqualToRect(ours, reference)); // Reflows even without resizing the menu.
        assert(metrics(gFindHIView(outer), cached) == noErr);
        // Window/submenu placement must retain exactly the native metrics.
        // The previous highlight fix replaced these shared queries with fresh
        // values too, which changed submenu attachment after a callout moved.
        assert(!memcmp(cached, stale, sizeof stale));
        for (CGFloat width = 160; width <= 640; width *= 2) {
            CGRect frame = CGRectMake(0, 0, width, 140), ours, reference;
            assert(setFrame(outer, &frame) == noErr && setFrame(listOuter, &frame) == noErr);
            assert(getFrame(items, &ours) == noErr && getFrame(listItems, &reference) == noErr);
            // The native drawing path uses this view's full width for the
            // highlight. Compare actual layout, not just estimated metrics.
            assert(CGRectEqualToRect(ours, reference));
            assert(ours.origin.x == 1 && ours.size.width == width - 2);
            assert(metrics(gFindHIView(outer), cached) == noErr);
            assert(!memcmp(cached, stale, sizeof stale));
        }
        // An unrelated menu remains on its original cached metrics even while
        // our root is being styled. No changes to real List stacks are needed.
        assert(metrics(gFindHIView(listOuter), cached) == noErr);
        assert(!memcmp(cached, fresh, sizeof fresh));
        gRootTrackingMenu = NULL; gRootItemsView = NULL; gRootFrameView = NULL; gTrackingStyledMenu = NO; gStyledMenu = nil;
        WFHDockEndMenuStyling();
        [gTestMenuTypes removeAllObjects];
        assert(removeSubview(items) == noErr && removeSubview(listItems) == noErr);
        CFRelease(outer); CFRelease(listOuter); CFRelease(list);
        ((void (*)(id, SEL, id))objc_msgSend)(impl, NSSelectorFromString(@"_returnMenuRefWithToken:"), menu);
    }
    [gTestMenuTypes release]; gTestMenuTypes = nil;
    puts("WFHDock: full-width highlights preserve native window/submenu frame metrics: passed.");
}

#include "RenderedMenuTests.inc"

@interface TShareKitMenuController : NSObject <NSMenuDelegate> @end
@implementation TShareKitMenuController @end
@interface TOpenWithMenuController : NSObject <NSMenuDelegate> @end
@implementation TOpenWithMenuController @end

static NSMenuItem *TestAddItem(NSMenu *menu, NSString *title, NSString *action)
{
    return [menu addItemWithTitle:title action:action ? NSSelectorFromString(action) : NULL keyEquivalent:@""];
}

static NSMenuItem *TestAddSubmenu(NSMenu *menu, NSString *title, NSString *action, id filler)
{
    NSMenuItem *item = TestAddItem(menu, title, action);
    NSMenu *submenu = [[[NSMenu alloc] initWithTitle:title] autorelease];
    [submenu setDelegate:filler];
    [item setSubmenu:submenu];
    return item;
}

static NSString *TestMenuTitles(NSMenu *menu)
{
    NSMutableArray *titles = [NSMutableArray array];
    for (NSMenuItem *item in [menu itemArray]) [titles addObject:[item isSeparatorItem] ? @"-" : [item title]];
    return [titles componentsJoinedByString:@"|"];
}

// A menu in Finder's own order, with localized titles, the commands that are
// not offered for stack items, and Option-key alternates.
static void TestMenuContents(void)
{
    id share = [[[TShareKitMenuController alloc] init] autorelease];
    id openWith = [[[TOpenWithMenuController alloc] init] autorelease];
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    NSMenuItem *open = TestAddItem(menu, @"Ouvrir", @"cmdOpen:");
    [TestAddItem(menu, @"Ouvrir dans un onglet", @"cmdOpen:") setAlternate:YES];
    NSMenuItem *with = TestAddSubmenu(menu, @"Ouvrir avec", nil, openWith);
    [TestAddSubmenu(menu, @"Toujours ouvrir avec", nil, openWith) setAlternate:YES];
    TestAddItem(menu, @"Afficher dans le dossier", @"cmdShowInEnclosingFolder:");
    [menu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *trash = TestAddItem(menu, @"Placer dans la corbeille", @"cmdMoveToTrash:");
    [menu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *info = TestAddItem(menu, @"Lire les informations", @"cmdShowStaticInfo:");
    [TestAddItem(menu, @"Inspecteur", @"cmdShowInspector:") setAlternate:YES];
    TestAddItem(menu, @"Compresser", @"cmdArchive:");
    TestAddItem(menu, @"Dupliquer", @"cmdDuplicate:");
    TestAddItem(menu, @"Alias", @"cmdMakeAlias:");
    NSMenuItem *look = TestAddItem(menu, @"Coup d’œil sur « a »", @"cmdQuickLook:");
    [TestAddItem(menu, @"Diaporama", @"cmdSlideshow:") setAlternate:YES];
    NSMenuItem *shareItem = TestAddSubmenu(menu, @"Partager", nil, share);
    [menu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *copy = TestAddItem(menu, @"Copier « a »", @"copy:");
    [menu addItem:[NSMenuItem separatorItem]];
    TestAddItem(menu, @"Présentation", @"cmdToggleViewOptions:");
    TestAddItem(menu, @"Nettoyer", @"cmdCleanUpSelection:");
    TestAddSubmenu(menu, @"Étiquettes", @"cmdSetLabel:", nil);
    WFHDockArrangeMenu(menu);
    assert([TestMenuTitles(menu) isEqual:@"Ouvrir|Ouvrir avec|-|Placer dans la corbeille|-|"
        "Lire les informations|Coup d’œil sur « a »|Partager|-|Copier « a »|-"]);
    // The items are Finder's own, still attached to the submenus it fills and
    // still carrying its commands.
    assert([menu itemAtIndex:0] == open && [menu itemAtIndex:1] == with && [menu itemAtIndex:3] == trash);
    assert([menu itemAtIndex:5] == info && [menu itemAtIndex:6] == look && [menu itemAtIndex:7] == shareItem);
    assert([menu itemAtIndex:9] == copy);
    assert([[with submenu] supermenu] == menu && [[with submenu] delegate] == openWith);
    assert([[shareItem submenu] supermenu] == menu && [[shareItem submenu] delegate] == share);
    assert([open action] == NSSelectorFromString(@"cmdOpen:") && ![open target]);
    assert([trash action] == NSSelectorFromString(@"cmdMoveToTrash:") && [copy action] == @selector(copy:));

    // Quick Look must reach the stack, never Finder's preview panel.
    assert([look action] == @selector(quickLookStackItem:) && [look target] == [WFHDockMenuHooks class]);
    [menu update];
    assert([look isEnabled] && !WFHDockTakeQuickLookChoice());
    [NSApplication sharedApplication];
    [menu performActionForItemAtIndex:6];
    assert(WFHDockTakeQuickLookChoice() && !WFHDockTakeQuickLookChoice());
    [menu performActionForItemAtIndex:6];
    WFHDockBeginMenuStyling(@{});
    assert(!WFHDockTakeQuickLookChoice()); // A choice never carries over to another menu.
    WFHDockEndMenuStyling();

    // Only commands that show or ask something in Finder bring it forward.
    NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
    NSString *file = [folder stringByAppendingPathComponent:@"a.txt"], *link = [folder stringByAppendingPathComponent:@"link"];
    NSString *unknown = [folder stringByAppendingPathComponent:@"a.wfhdock-no-such-type"];
    NSFileManager *files = [NSFileManager defaultManager];
    assert([files createDirectoryAtPath:folder withIntermediateDirectories:NO attributes:nil error:NULL]);
    assert([@"a" writeToFile:file atomically:NO encoding:NSUTF8StringEncoding error:NULL]);
    const UInt8 noText[] = { 0, 1, 0xff, 0xfe, 0, 2 };
    assert([[NSData dataWithBytes:noText length:sizeof noText] writeToFile:unknown atomically:NO]);
    assert([files createSymbolicLinkAtPath:link withDestinationPath:folder error:NULL]);
    SEL openAction = [open action], trashAction = [trash action];
    assert(WFHDockCommandNeedsFinder(openAction, folder) && WFHDockCommandNeedsFinder(openAction, link));
    assert(WFHDockCommandNeedsFinder(openAction, unknown) && !WFHDockCommandNeedsFinder(openAction, file));
    assert(!WFHDockCommandNeedsFinder(openAction, @"/Applications/Calculator.app"));
    assert(!WFHDockCommandNeedsFinder(trashAction, file) && !WFHDockCommandNeedsFinder(trashAction, folder));
    assert([files setAttributes:@{NSFileImmutable: @YES} ofItemAtPath:file error:NULL]);
    assert(WFHDockCommandNeedsFinder(trashAction, file));
    assert([files setAttributes:@{NSFileImmutable: @NO} ofItemAtPath:file error:NULL]);
    assert([files removeItemAtPath:folder error:NULL]);
    assert(WFHDockCommandNeedsFinder([info action], @"/etc/hosts") && !WFHDockCommandNeedsFinder(NULL, @"/etc/hosts"));
    assert(!WFHDockCommandNeedsFinder([look action], @"/etc") && !WFHDockCommandNeedsFinder([copy action], @"/etc"));
    assert(WFHDockCommandNeedsFinder(NSSelectorFromString(@"cmdOpenWithOther:"), @"/etc/hosts"));
    assert(WFHDockCommandNeedsFinder(NSSelectorFromString(@"cmdShare:"), @"/etc/hosts"));

    // Finder leaves out what does not apply. The only separator
    // left at the end is the one for Services.
    NSMenu *few = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    TestAddItem(few, @"Get Info", @"cmdShowStaticInfo:");
    TestAddItem(few, @"Eject", @"cmdEject:");
    TestAddItem(few, @"Open", @"cmdOpen:");
    WFHDockArrangeMenu(few);
    assert([TestMenuTitles(few) isEqual:@"Open|-|Get Info|-"]);
    few = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    TestAddItem(few, @"Copy", @"copy:");
    WFHDockArrangeMenu(few);
    assert([TestMenuTitles(few) isEqual:@"Copy|-"]);
    puts("WFHDock: menu contents, order, Finder command ownership and Quick Look routing checks passed.");
}

static void TestMenuPresentation(void)
{
    assert(NSApplicationLoad());
    assert(!strcmp(method_getTypeEncoding(class_getClassMethod([NSMenu class], @selector(popUpContextMenu:withEvent:forView:))),
                   method_getTypeEncoding(class_getClassMethod([WFHDockMenuHooks class], @selector(popUpContextMenu:withEvent:forView:)))));
    TestMenuContents();

    NSMenu *popup = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    [popup addItemWithTitle:@"Open" action:@selector(cmdOpen:) keyEquivalent:@""];
    [popup addItemWithTitle:@"Show View Options" action:NSSelectorFromString(@"cmdToggleViewOptions:") keyEquivalent:@""];
    [popup addItemWithTitle:@"Clean Up Selection" action:NSSelectorFromString(@"cmdCleanUpSelection:") keyEquivalent:@""];
    [popup addItemWithTitle:@"View As List" action:NSSelectorFromString(@"cmdViewAsList:") keyEquivalent:@""];
    gOriginalPopup = (IMP)TestPopup;
    [WFHDockMenuHooks popUpContextMenu:popup withEvent:nil forView:nil];
    NSDictionary *request = @{@"x": @900, @"y": @100, @"itemRect": NSStringFromRect(NSMakeRect(900, 100, 64, 64))};
    WFHDockBeginMenuStyling(request);
    [WFHDockMenuHooks popUpContextMenu:popup withEvent:nil forView:nil];
    assert(!gStyledMenu);
    WFHDockEndMenuStyling();
    gOriginalPopup = NULL;
    assert(!gStyledRequest);

    NSRect screen = NSMakeRect(0, 0, 1920, 1080);
    NSRect anchor = NSMakeRect(1600, 80, 64, 64);
    WFHDockMenuPlacement placement = WFHDockPlaceMenu(anchor, NSMakeSize(500, 500), screen, 8);
    assert(placement.side == kWFHDockCalloutRight && NSContainsRect(screen, placement.body));
    assert(fabs(NSMaxX(placement.body) + 8 - NSMinX(anchor)) < 1);
    assert(fabs(NSMaxY(placement.body) - placement.offset - NSMidY(anchor)) < 1);
    anchor = NSMakeRect(12, 900, 64, 64);
    placement = WFHDockPlaceMenu(anchor, NSMakeSize(500, 500), screen, 8);
    assert(placement.side == kWFHDockCalloutLeft && NSContainsRect(screen, placement.body));
    screen = NSMakeRect(0, 0, 360, 600);
    placement = WFHDockPlaceMenu(NSMakeRect(145, 190, 64, 64), NSMakeSize(300, 180), screen, 8);
    assert(placement.side == kWFHDockCalloutBottom && NSContainsRect(screen, placement.body));
    placement = WFHDockPlaceMenu(NSMakeRect(145, 430, 64, 64), NSMakeSize(300, 180), screen, 8);
    assert(placement.side == kWFHDockCalloutTop && NSContainsRect(screen, placement.body));
    screen = NSMakeRect(-1280, 0, 1280, 1024);
    placement = WFHDockPlaceMenu(NSMakeRect(-150, 600, 64, 64), NSMakeSize(500, 500), screen, 8);
    assert(placement.side == kWFHDockCalloutRight && NSContainsRect(screen, placement.body));
    assert(NSEqualRects(WFHDockItemRect(@{@"itemRect": @3, @"x": @15, @"y": @20}), NSMakeRect(15, 20, 1, 1)));

    // Screenshot regression: the menu is above and left of the selected PDF.
    NSRect cornerMenu = NSMakeRect(26, 120, 450, 382);
    NSRect cornerItem = NSMakeRect(500, 53, 52, 64);
    assert(WFHDockShouldHideCallout(cornerMenu, cornerItem));
    // Suppress the arrow in each diagonal corner layout.
    for (NSUInteger i = 0; i < 4; ++i) {
        NSRect body = NSMakeRect(200, 200, 200, 200);
        NSRect file = NSMakeRect(i & 1 ? 420 : 120, i & 2 ? 420 : 120, 60, 60);
        assert(WFHDockShouldHideCallout(body, file));
    }
    assert(!WFHDockShouldHideCallout(cornerMenu, NSMakeRect(500, 200, 64, 64)));
    assert(!WFHDockShouldHideCallout(cornerMenu, NSMakeRect(100, 53, 64, 64)));
    assert(WFHDockShouldHideCallout(cornerMenu, NSMakeRect(800, 53, 64, 64)));

    // Exercise the real native menu property and callout functions, but replace
    // the tracking loop so the tests never display a window or capture input.
    assert(WFHDockResolveMenuAPIs());
    typedef OSStatus (*CreateMenuFn)(SInt16, UInt32, WFHDockMenuRef *);
    CreateMenuFn create = (CreateMenuFn)dlsym(RTLD_DEFAULT, "CreateNewMenu");
    typedef OSStatus (*AppendItemFn)(WFHDockMenuRef, CFStringRef, UInt32, UInt32, UInt16 *);
    AppendItemFn append = (AppendItemFn)dlsym(RTLD_DEFAULT, "AppendMenuItemTextWithCFString");
    gNativeMenuIsDark = (typeof(gNativeMenuIsDark))dlsym(RTLD_DEFAULT, "_HIMenuIsDark");
    assert(create && append && gNativeMenuIsDark);
    gOriginalMenuIsDark = gNativeMenuIsDark;
    typedef OSStatus (*SetSubmenuFn)(WFHDockMenuRef, UInt16, WFHDockMenuRef);
    SetSubmenuFn setSubmenu = (SetSubmenuFn)dlsym(RTLD_DEFAULT, "SetMenuItemHierarchicalMenu");
    WFHDockMenuRef native = NULL, ordinary = NULL, submenu = NULL;
    assert(create(0, 0xc0, &native) == noErr && create(0, 0xc0, &ordinary) == noErr);
    assert(setSubmenu && create(0, 0xc0, &submenu) == noErr);
    assert(append(native, CFSTR("Open"), 0, 0, NULL) == noErr);
    assert(setSubmenu(native, 1, submenu) == noErr);
    assert(!gNativeMenuIsDark(native) && !gNativeMenuIsDark(ordinary));
    gOriginalTrackMenu = TestTrackMenu;
    gExpectedUnstyledPoint = (WFHDockQDPoint){ 100, 900 };
    assert(WFHDockTrackMenu(ordinary, NULL, 0x30, gExpectedUnstyledPoint, 1, 42,
                           NULL, 0, NULL, NULL, CFSTR("TestMode"), NULL, NULL) == noErr);
    gExpectedStyledTracking = YES;
    WFHDockBeginMenuStyling(request);
    gStyledMenu = popup;
    assert(WFHDockMenuIsDark(ordinary)); // An untagged, late Services submenu must also be dark.
    assert(WFHDockTrackMenu(native, NULL, 0x30, gExpectedUnstyledPoint, 1, 42,
                           NULL, 0, NULL, NULL, CFSTR("TestMode"), NULL, NULL) == noErr);
    assert(!gTrackingStyledMenu && !gNativeMenuIsDark(ordinary) && !gNativeMenuIsDark(native) && !gNativeMenuIsDark(submenu));
    TestMenuDismissalEvents(native);
    const UInt8 alreadyDark = 1;
    assert(gSetMenuProperty(submenu, 0, 0x646f636b, 0x6461726b, sizeof alreadyDark, &alreadyDark) == noErr);
    gThrowDuringTracking = YES;
    @try { WFHDockTrackMenu(native, NULL, 0x30, gExpectedUnstyledPoint, 1, 42,
                           NULL, 0, NULL, NULL, CFSTR("TestMode"), NULL, NULL); }
    @catch (NSException *exception) { assert([[exception name] isEqual:@"TestTracking"]); }
    assert(!gTrackingStyledMenu && !gNativeMenuIsDark(native) && gNativeMenuIsDark(submenu));
    gThrowDuringTracking = NO;
    gStyledMenu = nil;
    WFHDockEndMenuStyling();
    assert(!WFHDockMenuIsDark(ordinary));
    gOriginalTrackMenu = NULL;
    CFRelease(native);
    CFRelease(ordinary);
    CFRelease(submenu);
    puts("WFHDock: native menu styling, callout placement, filtering and cleanup checks passed.");

    // Exercise MIP's real trampolines in this isolated test executable. This
    // installs no bundle and presents no menus, windows or input capture.
    void *mip = dlopen("/usr/share/mip/loader.dylib", RTLD_NOW | RTLD_GLOBAL);
    if (mip) {
        assert(WFHDockInstallMenuStyling());
        // The native threshold lists a few services inline. Only this popup lowers it.
        NSInteger servicesMinimum = gOriginalServicesSubmenuMinimum();
        assert(servicesMinimum > 1 && servicesMinimum < 100);
        assert(WFHDockServicesSubmenuMinimum() == servicesMinimum);
        WFHDockBeginMenuStyling(request); gStyledMenu = popup;
        assert(WFHDockServicesSubmenuMinimum() == 1);
        gStyledMenu = nil; WFHDockEndMenuStyling();
        WFHDockMenuRef lateServices = NULL;
        assert(create(0, 0xc0, &lateServices) == noErr);
        assert(!gNativeMenuIsDark(lateServices));
        WFHDockBeginMenuStyling(request); gStyledMenu = popup;
        assert(gNativeMenuIsDark(lateServices)); // The actual native hook, not a stub.
        typedef OSStatus (*ContentViewFn)(WFHDockMenuRef, UInt16, void **);
        ContentViewFn contentView = (ContentViewFn)dlsym(RTLD_DEFAULT, "HIMenuGetContentView");
        typedef const void *(*ImageFn)(const char *);
        typedef void *(*SymbolFn)(const void *, const char *);
        ImageFn getImage = (ImageFn)dlsym(RTLD_DEFAULT, "MSGetImageByName");
        SymbolFn findSymbol = (SymbolFn)dlsym(RTLD_DEFAULT, "MSFindSymbol");
        Dl_info info;
        assert(dladdr((void *)contentView, &info));
        const void *image = getImage(info.dli_fname);
        gStyledMenu = nil; WFHDockEndMenuStyling();
        TestMenuRowGeometry(image, findSymbol);
        TestRenderedMenuHierarchy(image, findSymbol);
        WFHDockBeginMenuStyling(request); gStyledMenu = popup;
        gTestMenuTypes = [[NSMutableDictionary alloc] init];
        [gTestMenuTypes setObject:@2 forKey:[NSValue valueWithPointer:lateServices]];
        void *(*findView)(void *) = (void *(*)(void *))findSymbol(image, "__ZN6HIView10FindHIViewEP16OpaqueControlRef");
        typedef OSStatus (*SubmenuFrameFn)(void *, const CGSize *, const void *, const CGRect *,
            const CGRect *, const void *, UInt32 *, CGRect *);
        SubmenuFrameFn submenuFrame = (SubmenuFrameFn)findSymbol(image,
            "__ZN10HIMenuView15GetSubmenuFrameEPK6CGSizePK18HIViewFrameMetricsPK6CGRectS8_PK9__HIShapePjPS6_");
        OSStatus (*frameMetrics)(WFHDockMenuRef, CGFloat *) = (OSStatus (*)(WFHDockMenuRef, CGFloat *))findSymbol(image,
            "__ZN17HIMenuContentView22GetGenericFrameMetricsEP13OpaqueMenuRefP18HIViewFrameMetrics");
        assert(contentView && findView && submenuFrame && frameMetrics);
        void *view = NULL;
        assert(contentView(lateServices, 2, &view) == noErr && view);
        CGSize nativeSize = CGSizeMake(240, 300);
        CGFloat metrics[4] = {0};
        assert(frameMetrics(lateServices, metrics) == noErr);
        CGRect parentBounds = CGRectMake(200, 100, 300, 24), availableBounds = CGRectMake(0, 0, 1200, 900);
        CGRect nativeFrame = CGRectZero;
        UInt32 direction = 0;
        gTrackingStyledMenu = YES;
        assert(submenuFrame(findView(view), &nativeSize, metrics, &parentBounds, &availableBounds,
                             NULL, &direction, &nativeFrame) == noErr);
        gTrackingStyledMenu = NO;
        assert(fabs(CGRectGetMinX(nativeFrame) + metrics[1] - CGRectGetMaxX(parentBounds) - 1) < 0.001);
        CGRect finderFrame = nativeFrame;
        // Compare with an ordinary native dark menu constructed exactly as
        // Dock constructs a List-stack submenu, outside our styling scope.
        gStyledMenu = nil; WFHDockEndMenuStyling();
        assert(!gNativeMenuIsDark(lateServices));
        WFHDockMenuRef listSubmenu = NULL;
        assert(create(0, 0xc0, &listSubmenu) == noErr);
        [gTestMenuTypes setObject:@2 forKey:[NSValue valueWithPointer:listSubmenu]];
        const UInt8 listDark = 1;
        assert(gSetMenuProperty(listSubmenu, 0, 0x646f636b, 0x6461726b, sizeof listDark, &listDark) == noErr);
        void *listView = NULL;
        assert(contentView(listSubmenu, 2, &listView) == noErr && listView);
        CGFloat listMetrics[4] = {0};
        assert(frameMetrics(listSubmenu, listMetrics) == noErr);
        direction = 0;
        assert(submenuFrame(findView(listView), &nativeSize, listMetrics, &parentBounds, &availableBounds,
                            NULL, &direction, &nativeFrame) == noErr);
        assert(CGRectEqualToRect(finderFrame, nativeFrame));
        for (NSUInteger edge = 0; edge < 3; ++edge) {
            parentBounds = CGRectMake(edge == 0 ? 850 : edge == 1 ? -400 : 200, 100, 300, 24);
            availableBounds = CGRectMake(edge == 1 ? -1200 : 0, 0, 1200, 900);
            direction = edge == 2 ? 1 : 0;
            assert(submenuFrame(findView(listView), &nativeSize, listMetrics, &parentBounds, &availableBounds,
                                NULL, &direction, &nativeFrame) == noErr);
            WFHDockBeginMenuStyling(request); gStyledMenu = popup; gTrackingStyledMenu = YES;
            UInt32 finderDirection = edge == 2 ? 1 : 0;
            assert(submenuFrame(findView(view), &nativeSize, metrics, &parentBounds, &availableBounds,
                                NULL, &finderDirection, &finderFrame) == noErr);
            gTrackingStyledMenu = NO; gStyledMenu = nil; WFHDockEndMenuStyling();
            assert(CGRectEqualToRect(finderFrame, nativeFrame) && finderDirection == direction);
        }
        CFRelease(listSubmenu);
        CFRelease(lateServices);
        [gTestMenuTypes release]; gTestMenuTypes = nil;
        puts("WFHDock: MIP hooks, late Services styling and native List-stack submenu spacing: passed.");
    }
    else puts("WFHDock: MIP hook integration skipped (MIP loader is not installed).");
}
