// Exercise native window frames, deferred view attachment, drawing and nested
// submenu placement together. Test windows remain hidden throughout.
struct TestNativeMenuViews {
    WFHDockMenuRef menu;
    void *items, *shell, *content, *window;
    CGRect placement;
};

static NSRect TestBlueHighlight(CGImageRef image)
{
    size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image);
    NSMutableData *pixels = [NSMutableData dataWithLength:width * height * 4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate([pixels mutableBytes], width, height,
        8, width * 4, space, kCGImageAlphaPremultipliedLast);
    assert(context);
    CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
    NSUInteger left = width, right = 0, top = height, bottom = 0;
    const UInt8 *bytes = (const UInt8 *)[pixels bytes];
    BOOL found = NO;
    for (NSUInteger y = 0; y < height; ++y) for (NSUInteger x = 0; x < width; ++x) {
        const UInt8 *p = bytes + (y * width + x) * 4;
        if (p[3] && p[2] > p[0] + 40 && p[2] > p[1] + 20) {
            found = YES; left = MIN(left, x); right = MAX(right, x);
            top = MIN(top, y); bottom = MAX(bottom, y);
        }
    }
    CGContextRelease(context); CGColorSpaceRelease(space);
    assert(found);
    return NSMakeRect(left, top, right - left + 1, bottom - top + 1);
}

static void TestRenderedMenuHierarchy(const void *image, void *(*symbol)(const void *, const char *))
{
    OSStatus (*create)(SInt16, UInt32, WFHDockMenuRef *) = (typeof(create))dlsym(RTLD_DEFAULT, "CreateNewMenu");
    OSStatus (*append)(WFHDockMenuRef, CFStringRef, UInt32, UInt32, UInt16 *) =
        (typeof(append))dlsym(RTLD_DEFAULT, "AppendMenuItemTextWithCFString");
    OSStatus (*setSubmenu)(WFHDockMenuRef, UInt16, WFHDockMenuRef) =
        (typeof(setSubmenu))dlsym(RTLD_DEFAULT, "SetMenuItemHierarchicalMenu");
    OSStatus (*itemsView)(WFHDockMenuRef, UInt16, void **) =
        (typeof(itemsView))dlsym(RTLD_DEFAULT, "HIMenuGetContentView");
    OSStatus (*shellView)(WFHDockMenuRef, void **) = (typeof(shellView))symbol(image,
        "__ZN16HIMenuWindowView6CreateEP13OpaqueMenuRefPP16OpaqueControlRef");
    void *(*firstSubview)(void *) = (typeof(firstSubview))dlsym(RTLD_DEFAULT, "HIViewGetFirstSubview");
    OSStatus (*addSubview)(void *, void *) = (typeof(addSubview))dlsym(RTLD_DEFAULT, "HIViewAddSubview");
    OSStatus (*removeSubview)(void *) = (typeof(removeSubview))dlsym(RTLD_DEFAULT, "HIViewRemoveFromSuperview");
    OSStatus (*setFrame)(void *, const CGRect *) = (typeof(setFrame))dlsym(RTLD_DEFAULT, "HIViewSetFrame");
    OSStatus (*createWindow)(UInt32, UInt32, const WFHDockQDRect *, void **) =
        (typeof(createWindow))dlsym(RTLD_DEFAULT, "CreateNewWindow");
    void (*disposeWindow)(void *) = (typeof(disposeWindow))dlsym(RTLD_DEFAULT, "DisposeWindow");
    Boolean (*visibleWindow)(void *) = (typeof(visibleWindow))dlsym(RTLD_DEFAULT, "IsWindowVisible");
    void *(*windowRoot)(void *) = (typeof(windowRoot))dlsym(RTLD_DEFAULT, "HIViewGetRoot");
    OSStatus (*render)(void *, UInt32, CGRect *, CGImageRef *) =
        (typeof(render))dlsym(RTLD_DEFAULT, "HIViewCreateOffscreenImage");
    OSStatus (*focus)(void *, SInt16, UInt8, UInt8, SInt16 *, SInt16, UInt8, UInt8) =
        (typeof(focus))symbol(image, "__ZN6HIView20SetFocusPartInternalEshhPsshh");
    OSStatus (*partBounds)(void *, SInt16, CGRect *) =
        (typeof(partBounds))symbol(image, "__ZN6HIView13GetPartBoundsEsP6CGRect");
    WFHDockMenuFrameFn frameBounds = (WFHDockMenuFrameFn)symbol(image,
        "__ZN10HIMenuView18GetFrameBoundsSelfEthP16OpaqueControlRefPjPK6CGRectjS5_PK9__HIShapeP13OpaqueMenuReftjtS5_PS3_P7CGPoint");
    assert(create && append && setSubmenu && itemsView && shellView && firstSubview &&
        addSubview && removeSubview && setFrame && createWindow && disposeWindow &&
        visibleWindow && windowRoot && render && focus && partBounds && frameBounds);
    gTestMenuTypes = [[NSMutableDictionary alloc] init];
    CGFloat primaryTop = NSMaxY([[[NSScreen screens] firstObject] frame]);
    NSMenu *popup = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    for (UInt32 side = 1; side <= 4; ++side) for (NSUInteger layout = 0; layout < 4; ++layout) {
        TestNativeMenuViews views[4] = {};
        BOOL suppress = layout != 3;
        CGFloat sourceX = layout == 1 ? 1800 : layout == 2 ? -400 : 400;
        NSRect icon = NSMakeRect(suppress ? sourceX - 1000 : sourceX + 200,
            suppress ? 10 : primaryTop - 150, 64, 64);
        // Build the real frame hierarchy while the item views are detached,
        // exactly as GetMenuFrameRect does before DrawMDEF attaches the rows.
        for (NSUInteger i = 0; i < 4; ++i) {
            assert(create(0, 0xc0, &views[i].menu) == noErr);
            UInt16 type = i == 1 || i == 2 ? 2 : 1;
            [gTestMenuTypes setObject:@(type) forKey:[NSValue valueWithPointer:views[i].menu]];
            const UInt8 dark = 1;
            assert(gSetMenuProperty(views[i].menu, 0, 'dock', 'dark', 1, &dark) == noErr);
            for (NSUInteger row = 0; row < 6; ++row)
                assert(append(views[i].menu, (CFStringRef)[NSString stringWithFormat:@"Command %lu", (unsigned long)row],
                    0, 0, NULL) == noErr);
            assert(itemsView(views[i].menu, type, &views[i].items) == noErr);
        }
        assert(setSubmenu(views[0].menu, 2, views[1].menu) == noErr);
        assert(setSubmenu(views[1].menu, 2, views[2].menu) == noErr);
        assert(setSubmenu(views[3].menu, 2, views[1].menu) == noErr);
        for (NSUInteger i = 0; i < 4; ++i) {
            gCalcMenuSize(views[i].menu);
            if (i == 0 || (i == 3 && !suppress)) gSetMenuCallout(views[i].menu, side, 40);
            assert(shellView(views[i].menu, &views[i].shell) == noErr);
            views[i].content = firstSubview(views[i].shell);
            assert(views[i].content && !gViewSuperview(views[i].items));
        }
        WFHDockBeginMenuStyling(@{@"itemRect": NSStringFromRect(icon)});
        gStyledMenu = popup; gTrackingStyledMenu = YES; gRootTrackingMenu = views[0].menu;
        gRootItemsView = NULL; gRootFrameView = NULL;
        gRootCalloutSide = side; gRootCalloutOffset = 40;
        CGRect available = CGRectMake(layout == 2 ? -1200 : 0, 0, layout == 2 ? 1200 : 1920, 1080);
        CGRect anchor = CGRectMake(sourceX, 100, 1, 1), exclusion = CGRectZero;
        UInt32 direction = layout == 2 ? 1 : 0;
        CGPoint scroll;
        for (NSUInteger i = 0; i < 4; ++i) {
            if (i > 0 && i < 3) {
                assert(partBounds(gFindHIView(views[i - 1].items), 2, &anchor) == noErr);
                gConvertRect(&anchor, 4, views[i - 1].items, 1, NULL);
                // Reference placement runs the unmodified List-stack algorithm
                // against the parent's actual row on screen. Then simulate a
                // stale tracking rectangle with a gutter on either edge.
                gTrackingStyledMenu = NO;
                UInt32 expectedDirection = direction;
                CGPoint expectedScroll;
                CGRect expected, uncorrected, stale = anchor;
                assert(frameBounds(gFindHIView(views[i].items), 2, 0, views[i].shell,
                    &expectedDirection, &anchor, CGMainDisplayID(), &available, NULL,
                    views[i - 1].menu, 2, 0, 0, &exclusion, &expected, &expectedScroll) == noErr);
                stale.origin.x -= 14; stale.size.width += 28;
                UInt32 staleDirection = direction;
                assert(frameBounds(gFindHIView(views[i].items), 2, 0, views[i].shell,
                    &staleDirection, &stale, CGMainDisplayID(), &available, NULL,
                    views[i - 1].menu, 2, 0, 0, &exclusion, &uncorrected, &scroll) == noErr);
                assert(!CGRectEqualToRect(expected, uncorrected));
                gTrackingStyledMenu = YES;
                assert(frameBounds(gFindHIView(views[i].items), 2, 0, views[i].shell,
                    &direction, &stale, CGMainDisplayID(), &available, NULL,
                    views[i - 1].menu, 2, 0, 0, &exclusion, &views[i].placement, &scroll) == noErr);
                assert(CGRectEqualToRect(views[i].placement, expected) && direction == expectedDirection);
            }
            else if (i == 0) {
                assert(frameBounds(gFindHIView(views[i].items), 1, 0, views[i].shell,
                    &direction, &anchor, CGMainDisplayID(), &available, NULL, NULL,
                    0, 0, 0, &exclusion, &views[i].placement, &scroll) == noErr);
                assert(gRootItemsView == gFindHIView(views[i].items) && !gRootFrameView);
            }
            else views[i].placement = views[0].placement;
            CGRect local = CGRectMake(0, 0, views[i].placement.size.width, views[i].placement.size.height);
            assert(setFrame(views[i].shell, &local) == noErr);
            CGRect global = views[i].placement;
            WFHDockQDRect rect = {(SInt16)global.origin.y, (SInt16)global.origin.x,
                (SInt16)CGRectGetMaxY(global), (SInt16)CGRectGetMaxX(global)};
            assert(createWindow(13, (1 << 19) | (1 << 21), &rect, &views[i].window) == noErr);
            assert(!visibleWindow(views[i].window));
            assert(addSubview(windowRoot(views[i].window), views[i].shell) == noErr);
            assert(addSubview(views[i].content, views[i].items) == noErr);
            if (i == 0) assert(gRootFrameView == gFindHIView(views[i].content));
            SInt16 focused = 0;
            assert(focus(gFindHIView(views[i].items), 2, 0, 0, &focused, 0, 0, 0) == noErr && focused == 2);
        }
        CGImageRef actual = NULL, reference = NULL;
        // A child presented through a popup path must not replace the root
        // identity or change which file its callout belongs to.
        void *rootItems = gRootItemsView, *rootFrame = gRootFrameView;
        CGFloat childMetrics[4];
        assert(gGenericFrameMetrics(views[1].menu, childMetrics) == noErr);
        CGSize childSize = CGSizeMake(240, 140);
        CGRect childPopup;
        assert(WFHDockPopupFrame(gFindHIView(views[1].items), &childSize, childMetrics,
            &available, 0, CGPointMake(sourceX, 100), 0, &exclusion, &childPopup, &scroll) == noErr);
        assert(gRootItemsView == rootItems && gRootFrameView == rootFrame);
        assert(render(views[3].shell, 0, NULL, &reference) == noErr && reference);
        if (suppress && (side == kWFHDockCalloutLeft || side == kWFHDockCalloutRight)) {
            // Prove the rendered comparison detects the original bug, rather
            // than merely comparing two copies of our geometry calculation.
            gTrackingStyledMenu = NO;
            assert(gLayoutChildren(gFindHIView(views[0].content)) == noErr);
            CGImageRef stale = NULL;
            assert(render(views[0].shell, 0, NULL, &stale) == noErr && stale);
            assert(!NSEqualRects(TestBlueHighlight(stale), TestBlueHighlight(reference)));
            CGImageRelease(stale);
            gTrackingStyledMenu = YES;
        }
        // Reattachment also occurs when native tracking reuses an item view.
        assert(removeSubview(views[0].items) == noErr);
        assert(addSubview(views[0].content, views[0].items) == noErr);
        assert(render(views[0].shell, 0, NULL, &actual) == noErr && actual);
        assert(NSEqualRects(TestBlueHighlight(actual), TestBlueHighlight(reference)));
        CGImageRelease(actual); CGImageRelease(reference);
        gRootTrackingMenu = NULL; gRootItemsView = NULL; gRootFrameView = NULL;
        gTrackingStyledMenu = NO; gStyledMenu = nil; WFHDockEndMenuStyling();
        [gTestMenuTypes removeAllObjects];
        for (NSUInteger i = 0; i < 4; ++i) {
            assert(!visibleWindow(views[i].window));
            assert(removeSubview(views[i].items) == noErr);
            disposeWindow(views[i].window);
        }
        for (NSUInteger i = 0; i < 4; ++i) CFRelease(views[i].menu);
    }
    [gTestMenuTypes release]; gTestMenuTypes = nil;
    puts("WFHDock: rendered highlights and two-level native submenu attachment, deferred rows, arrows, flips and negative coordinates: passed.");
}
