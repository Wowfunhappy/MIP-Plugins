// The real Lookup.framework and the real hook, off screen: a lookup with no
// results, drawn at rest, under the pointer and pressed, and clicked with
// NSWorkspace's -openURL: and +[LULookupDefinitionModule hideDefinition]
// recorded instead of performed. Then the proxy-settings hook, installed as
// in Dictionary, on streams this process makes. Nothing is opened or shown on
// screen, and no setting is changed.
#import "../WFHDictionary.m"
#include <assert.h>

@interface NSObject (WFHDictionaryTests)
- (void)setResultsPopover:(id)popover;
- (void)setSearchTerm:(id)term language:(id)language partOfSpeech:(id)partOfSpeech;
- (NSView *)searchingView;
- (void)refreshView;
- (id)titleText;
- (void)setTitle:(id)title subtitle:(id)subtitle menu:(id)menu backButton:(BOOL)back linkURL:(id)url linkDescription:(id)description;
@end

static NSMutableArray *openedURLs;
static NSUInteger hideCount;

static BOOL RecordOpenURL(id self, SEL _cmd, NSURL *url) { [openedURLs addObject:url]; return YES; }
static void RecordHideDefinition(id self, SEL _cmd) { hideCount++; }

static NSBitmapImageRep *Render(NSView *view)
{
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:[view bounds]];
    [view cacheDisplayInRect:[view bounds] toBitmapImageRep:rep];
    return rep;
}

static void Pixel(NSBitmapImageRep *rep, NSInteger x, NSInteger y, NSUInteger p[4]) { [rep getPixel:p atX:x y:y]; }

// Pixels that differ, as a rectangle in the image's (top-left) coordinates.
static NSRect DiffBox(NSBitmapImageRep *a, NSBitmapImageRep *b)
{
    assert([a pixelsWide] == [b pixelsWide] && [a pixelsHigh] == [b pixelsHigh]);
    NSInteger minX = NSIntegerMax, minY = NSIntegerMax, maxX = -1, maxY = -1;
    for (NSInteger y = 0; y < [a pixelsHigh]; y++)
        for (NSInteger x = 0; x < [a pixelsWide]; x++) {
            NSUInteger p[4], q[4];
            Pixel(a, x, y, p); Pixel(b, x, y, q);
            if (memcmp(p, q, sizeof p)) {
                minX = MIN(minX, x); maxX = MAX(maxX, x);
                minY = MIN(minY, y); maxY = MAX(maxY, y);
            }
        }
    return maxX < 0 ? NSZeroRect : NSMakeRect(minX, minY, maxX - minX + 1, maxY - minY + 1);
}

// A rectangle in a view's coordinates, in its rendering's (top-left) pixels.
static NSRect ImageRect(NSView *view, NSRect rect)
{
    if (![view isFlipped]) rect.origin.y = NSHeight([view bounds]) - NSMaxY(rect);
    return rect;
}

static NSEvent *MouseEvent(NSEventType type, NSView *view, NSPoint point)
{
    return [NSEvent mouseEventWithType:type location:[view convertPoint:point toView:nil] modifierFlags:0
                             timestamp:0 windowNumber:[[view window] windowNumber] context:nil
                           eventNumber:0 clickCount:1 pressure:1];
}

static void Click(NSView *field, NSPoint down, NSPoint drag, NSPoint up)
{
    [NSApp postEvent:MouseEvent(NSLeftMouseDragged, field, drag) atStart:NO];
    [NSApp postEvent:MouseEvent(NSLeftMouseUp, field, up) atStart:NO];
    [field mouseDown:MouseEvent(NSLeftMouseDown, field, down)];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        openedURLs = [NSMutableArray array];

        // Installed as Lookup.framework loads, the way AppKit loads it
        // (-[NSBundle load]) or, with WFHDICTIONARY_TEST_DLOPEN set, WebKit's.
        assert(!objc_getClass("LUResultsViewController") && !gInstallDecided);
        if (getenv("WFHDICTIONARY_TEST_DLOPEN"))
            assert(dlopen("/System/Library/PrivateFrameworks/Lookup.framework/Lookup", RTLD_LAZY));
        else
            assert([[NSBundle bundleWithPath:@"/System/Library/PrivateFrameworks/Lookup.framework"] load]);
        assert(gInstallDecided && gOriginalRefreshView);
        assert(method_getImplementation(class_getInstanceMethod(objc_getClass("LUResultsViewController"), @selector(refreshView))) == (IMP)WFHDictionaryRefreshView);

        method_setImplementation(class_getInstanceMethod([NSWorkspace class], @selector(openURL:)), (IMP)RecordOpenURL);
        method_setImplementation(class_getClassMethod(objc_getClass("LULookupDefinitionModule"), @selector(hideDefinition)), (IMP)RecordHideDefinition);

        // A lookup with no results, in the presenter's popover.
        id results = [[[objc_getClass("LUResultsViewController") alloc] init] autorelease];
        NSPopover *popover = [[[NSPopover alloc] init] autorelease];
        [popover setContentViewController:results];
        [[objc_getClass("LUPresenter") sharedPresenter] setResultsPopover:popover];
        [results setSearchTerm:@"xqzvbnk" language:nil partOfSpeech:nil];

        id noResults = [results noResultsViewController];
        NSView *noResultsView = [noResults noResultsView];
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:20];
        // Lookup puts the view in the popover when it refreshes, and shows it
        // once no search is pending.
        while ((![[noResults view] superview] || [noResultsView isHiddenOrHasHiddenAncestor]) && [deadline timeIntervalSinceNow] > 0)
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
        assert([[noResults view] superview] && ![noResultsView isHiddenOrHasHiddenAncestor]);

        WFHDictionaryNoResultsField *field = [[noResultsView subviews] objectAtIndex:0];
        assert(object_getClass(field) == [WFHDictionaryNoResultsField class]);
        assert(class_getInstanceSize([WFHDictionaryNoResultsField class]) == class_getInstanceSize([NSTextField class]));
        for (NSView *view in [[noResults searchingView] subviews])
            assert(object_getClass(view) != [WFHDictionaryNoResultsField class]);
        NSColor *standard = [field textColor];
        assert([standard isEqual:objc_getAssociatedObject(field, &gStandardColorKey)]);

        // The link: the first local dictionary's heading's.
        NSURL *expected = nil;
        for (id info in [results modules]) {
            id module = [info module];
            if ([module isKindOfClass:objc_getClass("LUDictionaryServicesModule")] && ![module searchesNetwork]) { expected = [module moreURL]; break; }
        }
        assert(expected && [[expected absoluteString] hasPrefix:@"x-dictionary:d:xqzvbnk:"]);
        assert([WFHDictionaryLinkURL(field) isEqual:expected]);
        id otherNoResults = [[[objc_getClass("LUNoResultsViewController") alloc] init] autorelease];
        assert(!WFHDictionaryLinkURL([[[otherNoResults noResultsView] subviews] objectAtIndex:0]));

        // Its rectangle: a heading's size for the text, centred, inside the field.
        NSRect link = [field wfhDictionaryLinkRect];
        NSSize headingSize = [WFHDictionaryHeadingCell([field attributedStringValue]) cellSize];
        assert(NSContainsRect([field bounds], link));
        assert(NSWidth(link) == ceil(headingSize.width) && NSHeight(link) == MIN(headingSize.height, NSHeight([field bounds])));
        assert(fabs(NSMidX(link) - NSMidX([field bounds])) <= 0.5);
        NSTrackingArea *area = [field wfhDictionaryTrackingArea];
        assert(area && NSEqualRects([area rect], link) && [area owner] == field);

        // The heading, for comparison: its cell, and its pressed background.
        id title = [[[objc_getClass("LUResultsTitleViewController") alloc] init] autorelease];
        NSView *titleView = [title view];
        [title setTitle:@"Dictionary" subtitle:nil menu:nil backButton:NO linkURL:expected linkDescription:@""];
        NSButton *heading = [title titleText];
        NSButtonCell *headingCell = [heading cell], *ourCell = WFHDictionaryHeadingCell([heading attributedTitle]);
        assert([ourCell highlightsBy] == [headingCell highlightsBy] && [ourCell showsStateBy] == [headingCell showsStateBy]);
        assert([ourCell isBordered] == [headingCell isBordered] && [ourCell bezelStyle] == [headingCell bezelStyle]);
        assert(NSEqualSizes([ourCell cellSize], [heading frame].size));
        [headingCell setHighlighted:YES];
        NSBitmapImageRep *headingPressed = Render(titleView);
        [headingCell setHighlighted:NO];
        NSRect headingBox = ImageRect(titleView, [heading frame]);
        NSUInteger headingFill[4];
        Pixel(headingPressed, NSMinX(headingBox), NSMinY(headingBox), headingFill);
        assert(headingFill[3] == 255);

        // At rest: exactly as Lookup draws it.
        NSBitmapImageRep *rest = Render(noResultsView);
        object_setClass(field, [NSTextField class]);
        NSBitmapImageRep *stock = Render(noResultsView);
        object_setClass(field, [WFHDictionaryNoResultsField class]);
        assert(NSIsEmptyRect(DiffBox(rest, stock)));

        // Under the pointer: black text, nothing else changed.
        [field wfhDictionarySetRollover:YES];
        assert([[field textColor] isEqual:[NSColor blackColor]]);
        NSRect fieldBox = ImageRect(noResultsView, [field frame]);
        NSRect hoverBox = DiffBox(rest, Render(noResultsView));
        assert(!NSIsEmptyRect(hoverBox) && NSContainsRect(fieldBox, hoverBox));
        [field wfhDictionarySetRollover:NO];
        assert([[field textColor] isEqual:standard]);
        assert(NSIsEmptyRect(DiffBox(rest, Render(noResultsView))));

        // Pressed: the heading's background, over the link's rectangle.
        gPressedField = field;
        NSBitmapImageRep *pressed = Render(noResultsView);
        gPressedField = nil;
        NSRect linkBox = ImageRect(noResultsView, [field convertRect:link toView:noResultsView]);
        assert(NSEqualRects(DiffBox(rest, pressed), linkBox));
        NSUInteger fill[4];
        Pixel(pressed, NSMinX(linkBox), NSMinY(linkBox), fill);
        assert(!memcmp(fill, headingFill, sizeof fill));
        Pixel(pressed, NSMaxX(linkBox) - 1, NSMaxY(linkBox) - 1, fill);
        assert(!memcmp(fill, headingFill, sizeof fill));

        // Clicks, in an off-screen window.
        NSView *noResultsContainer = [noResults view], *resultsView = [noResultsContainer superview];
        NSWindow *window = [[[NSWindow alloc] initWithContentRect:[noResultsContainer frame] styleMask:NSBorderlessWindowMask
                                                          backing:NSBackingStoreBuffered defer:NO] autorelease];
        [noResultsContainer retain];
        [noResultsContainer removeFromSuperview];
        [[window contentView] addSubview:noResultsContainer];
        assert([field acceptsFirstMouse:nil]);
        NSPoint center = NSMakePoint(NSMidX(link), NSMidY(link));
        NSPoint outside = NSMakePoint(NSMinX(link) - 1, NSMidY(link));

        [field wfhDictionarySetRollover:YES];
        Click(field, center, outside, outside);                 // dragged off: nothing
        assert([openedURLs count] == 0 && hideCount == 0 && !gPressedField);
        Click(field, center, outside, center);                  // and back: opens
        assert([openedURLs count] == 1 && [[openedURLs lastObject] isEqual:expected] && hideCount == 1);
        assert([[field textColor] isEqual:standard] && !gPressedField);
        if (NSMinX(link) > 0) {
            Click(field, outside, outside, outside);            // beside the link: the field's own handling
            assert([openedURLs count] == 1 && hideCount == 1);
        }

        [noResultsContainer removeFromSuperview];
        [resultsView addSubview:noResultsContainer];
        [noResultsContainer release];

        // A popover the link is not in: no link.
        [[objc_getClass("LUPresenter") sharedPresenter] setResultsPopover:nil];
        assert(!WFHDictionaryLinkURL(field));
        BOOL ownFirstMouse = [field acceptsFirstMouse:nil];
        object_setClass(field, [NSTextField class]);
        assert([field acceptsFirstMouse:nil] == ownFirstMouse);
        object_setClass(field, [WFHDictionaryNoResultsField class]);
        [[objc_getClass("LUPresenter") sharedPresenter] setResultsPopover:popover];

        // Back to the standard look on a refresh away from the pointer, and on hiding.
        [field wfhDictionarySetRollover:YES];
        [results refreshView];
        assert([[field textColor] isEqual:standard]);
        [field wfhDictionarySetRollover:YES];
        [noResultsView setHidden:YES];
        assert([[field textColor] isEqual:standard]);
        [noResultsView setHidden:NO];

        // Set up once.
        [results refreshView];
        NSUInteger ours = 0;
        for (NSTrackingArea *each in [field trackingAreas]) if ([[each userInfo] objectForKey:WFHDictionaryTrackingKey]) ours++;
        assert(ours == 1);

        // Proxy settings: installed only in Dictionary, then on every stream.
        assert(!gOriginalCreateForHTTPRequest);
        CFURLRef streamURL = CFURLCreateWithString(NULL, CFSTR("http://lookup-api.apple.com/en.wikipedia.org/w/api.php?action=opensearch&search=apple"), NULL);
        CFHTTPMessageRef message = CFHTTPMessageCreateRequest(NULL, CFSTR("GET"), streamURL, kCFHTTPVersion1_1);
        CFReadStreamRef plain = CFReadStreamCreateForHTTPRequest(NULL, message);
        CFTypeRef plainProxy = CFReadStreamCopyProperty(plain, kCFStreamPropertyHTTPProxy);
        assert(!plainProxy);
        CFRelease(plain);
        assert(dlsym(RTLD_DEFAULT, "MSHookFunction"));
        WFHDictionaryInstallProxySettings();
        assert(gOriginalCreateForHTTPRequest);
        CFReadStreamRef hooked = CFReadStreamCreateForHTTPRequest(NULL, message);
        CFTypeRef hookedProxy = CFReadStreamCopyProperty(hooked, kCFStreamPropertyHTTPProxy);
        CFDictionaryRef system = CFNetworkCopySystemProxySettings();
        assert(hookedProxy && system && CFEqual(hookedProxy, system));
        CFRelease(system); CFRelease(hookedProxy); CFRelease(hooked);
        CFRelease(message); CFRelease(streamURL);

        printf("WFHDictionary tests passed (%s, %s; link %s, area %s; system proxy settings on streams)\n", sizeof(void *) == 8 ? "x86_64" : "i386",
               getenv("WFHDICTIONARY_TEST_DLOPEN") ? "dlopen" : "NSBundle", [[expected absoluteString] UTF8String], [NSStringFromRect(link) UTF8String]);
    }
    return 0;
}
