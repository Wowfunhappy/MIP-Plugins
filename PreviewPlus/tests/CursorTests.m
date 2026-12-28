// The image view's tool cursor and its scroll bars, with Preview's real
// PVIKImageView2 and AppKit's scroll view, scrollers and cursor rects.
//
// CursorAt() collects the cursor rects every view in the window adds, in
// the order the window asks for them, and returns the cursor at a point: the
// arrow where there is no rect, nil where rects with different cursors
// overlap (which AppKit leaves to the order of the rects).

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <assert.h>

@interface NSObject (PreviewCursorTests)
- (NSScrollView *)scrollView;
- (void)setCursorForContentView:(NSCursor *)cursor;
- (void)_setOverlayScrollerState:(NSUInteger)state forceImmediately:(BOOL)immediately;
@end

static NSMutableArray *recorded;
static void (*stockAddCursorRect)(id, SEL, NSRect, NSCursor *);

static void RecordCursorRect(NSView *self, SEL cmd, NSRect rect, NSCursor *cursor)
{
    if (cursor && !NSIsEmptyRect(rect))
        [recorded addObject:@[ [NSValue valueWithRect:[self convertRect:rect toView:nil]], cursor ]];
    stockAddCursorRect(self, cmd, rect, cursor);
}

static void ResetCursorRects(NSView *view)
{
    if ([view isHidden]) return;
    [view resetCursorRects];
    for (NSView *subview in [view subviews]) ResetCursorRects(subview);
}

static NSCursor *CursorAt(NSWindow *window, NSPoint point)
{
    [recorded removeAllObjects];
    ResetCursorRects([[window contentView] superview]);
    [window discardCursorRects];
    NSCursor *cursor = nil;
    for (NSArray *entry in recorded) {
        if (!NSPointInRect(point, [entry[0] rectValue])) continue;
        if (cursor && cursor != entry[1]) return nil;
        cursor = entry[1];
    }
    return cursor ?: [NSCursor arrowCursor];
}

// The middle of a view, in window coordinates.
static NSPoint Middle(NSView *view)
{
    NSRect rect = [view convertRect:[view bounds] toView:nil];
    return NSMakePoint(NSMidX(rect), NSMidY(rect));
}

int main(int argc, const char **argv)
{
    @autoreleasepool {
        assert(argc >= 3);
        void *preview = dlopen(argv[1], RTLD_LAZY);
        if (!preview) { fprintf(stderr, "%s\n", dlerror()); return 1; }
        Class imageViewClass = NSClassFromString(@"PVIKImageView2");
        assert(imageViewClass);
        Method resetMethod = class_getInstanceMethod(imageViewClass, @selector(resetCursorRects));
        IMP stockReset = method_getImplementation(resetMethod);
        NSBundle *plugin = [NSBundle bundleWithPath:[NSString stringWithUTF8String:argv[2]]];
        assert([plugin load]);
        IMP pluginReset = method_getImplementation(resetMethod);
        assert(pluginReset != stockReset);

        [NSApplication sharedApplication];
        recorded = [[NSMutableArray alloc] init];
        Method add = class_getInstanceMethod([NSView class], @selector(addCursorRect:cursor:));
        stockAddCursorRect = (void *)method_setImplementation(add, (IMP)RecordCursorRect);

        // Never shown: cursor rects are collected from the views themselves.
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 640, 480)
            styleMask:NSTitledWindowMask | NSResizableWindowMask backing:NSBackingStoreBuffered defer:YES];
        [window setReleasedWhenClosed:NO];
        NSView *imageView = [[[imageViewClass alloc] initWithFrame:[[window contentView] bounds]] autorelease];
        [imageView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
        [[window contentView] addSubview:imageView];
        NSScrollView *scrollView = [imageView scrollView];
        assert([scrollView isKindOfClass:[NSScrollView class]] && [scrollView isDescendantOf:imageView]);
        [scrollView setHasVerticalScroller:YES];
        [scrollView setHasHorizontalScroller:YES];
        [scrollView setAutohidesScrollers:NO];

        // Always-shown scroll bars, beside the clip view.
        [scrollView setScrollerStyle:NSScrollerStyleLegacy];
        [scrollView tile];
        NSScroller *vertical = [scrollView verticalScroller], *horizontal = [scrollView horizontalScroller];
        NSClipView *clip = [scrollView contentView];
        assert(![vertical isHidden] && ![horizontal isHidden]);
        assert(NSWidth([vertical frame]) > 0 && NSHeight([horizontal frame]) > 0);
        assert(NSIsEmptyRect(NSIntersectionRect([clip frame], [vertical frame])));
        NSPoint image = Middle(clip), right = Middle(vertical), bottom = Middle(horizontal);
        NSRect verticalRect = [vertical convertRect:[vertical bounds] toView:nil];
        NSRect horizontalRect = [horizontal convertRect:[horizontal bounds] toView:nil];
        NSPoint corner = NSMakePoint(NSMidX(verticalRect), NSMidY(horizontalRect));
        assert(NSPointInRect(corner, [imageView convertRect:[imageView bounds] toView:nil]));
        assert(!NSPointInRect(corner, verticalRect) && !NSPointInRect(corner, horizontalRect));

        // Rectangular Selection, Text Selection, the Move tool.
        for (NSCursor *tool in @[ [NSCursor crosshairCursor], [NSCursor IBeamCursor], [NSCursor openHandCursor] ]) {
            [imageView setCursorForContentView:tool];
            assert(CursorAt(window, image) == tool);
            assert(CursorAt(window, right) == [NSCursor arrowCursor]);
            assert(CursorAt(window, bottom) == [NSCursor arrowCursor]);
            assert(CursorAt(window, corner) == [NSCursor arrowCursor]);
            assert(CursorAt(window, image) == tool);
        }

        // Preview's own rect covers the scroll bars with the tool's cursor.
        [imageView setCursorForContentView:[NSCursor crosshairCursor]];
        method_setImplementation(resetMethod, stockReset);
        assert(CursorAt(window, right) == [NSCursor crosshairCursor]);
        assert(CursorAt(window, bottom) == [NSCursor crosshairCursor]);
        method_setImplementation(resetMethod, pluginReset);
        assert(CursorAt(window, right) == [NSCursor arrowCursor]);

        // Without scroll bars the image fills the view.
        [scrollView setHasVerticalScroller:NO];
        [scrollView setHasHorizontalScroller:NO];
        [scrollView tile];
        assert(CursorAt(window, right) == [NSCursor crosshairCursor]);
        assert(CursorAt(window, corner) == [NSCursor crosshairCursor]);
        [scrollView setHasVerticalScroller:YES];
        [scrollView setHasHorizontalScroller:YES];

        // Overlay scroll bars lie over the clip view: the image's cursor
        // while they are hidden, the arrow while they are shown.
        [scrollView setScrollerStyle:NSScrollerStyleOverlay];
        [scrollView tile];
        vertical = [scrollView verticalScroller];
        assert(NSContainsRect([clip frame], [vertical frame]));
        right = Middle(vertical);
        [vertical _setOverlayScrollerState:0 forceImmediately:YES];
        assert(CursorAt(window, right) == [NSCursor crosshairCursor]);
        [vertical _setOverlayScrollerState:1 forceImmediately:YES];
        assert(CursorAt(window, right) == [NSCursor arrowCursor]);
        assert(CursorAt(window, image) == [NSCursor crosshairCursor]);

        NSLog(@"PASS: image cursor over legacy scroll bars, their corner and the image for each tool; without scroll bars; under hidden and shown overlay scroll bars");
        [window release];
    }
    return 0;
}
