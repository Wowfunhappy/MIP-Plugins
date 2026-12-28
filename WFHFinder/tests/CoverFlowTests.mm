// Lays out stand-in Cover Flow views with real AppKit views and autoresizing:
// TFlowSplitView and TFlowViewController below do what Finder 10.9.5's do
// (split view layout, limits), first as they are, then with WFH Finder's
// -adjustSubviews installed. No hooks are installed in the running Finder.
#import "../WFHFinder.mm"
#include <stdio.h>

static int gChecks, gFailures;
#define CHECK(cond, ...) do { \
    gChecks++; \
    if (!(cond)) { gFailures++; printf("FAIL %s:%d: ", __FILE__, __LINE__); printf(__VA_ARGS__); printf("\n"); } \
} while (0)

static NSUInteger gFinderLayouts;  // calls of the stand-in's own -adjustSubviews

// Finder's TFlowSplitView: Cover Flow keeps its height (at least 180) and the
// list gets the rest, unless the list was below its minimum before the
// resize; then the list gets its minimum and Cover Flow the rest.
@interface TFlowSplitView : NSSplitView
@end

@implementation TFlowSplitView

+ (CGFloat)flowViewMinHeight { return 180; }

- (CGFloat)dividerThickness { return 0; }

- (void)adjustSubviews
{
    gFinderLayouts++;
    id<WFHFlowViewController> controller = (id<WFHFlowViewController>)[self delegate];
    NSRect flow = [controller flowView] ? [[controller flowView] frame] : NSZeroRect;
    NSRect list = [controller listContainerView] ? [[controller listContainerView] frame] : NSZeroRect;
    NSSize size = [self frame].size;
    CGFloat listMin = [controller minimumViewSize].height - [TFlowSplitView flowViewMinHeight];
    if (listMin > NSHeight(list)) {
        flow = NSMakeRect(0, 0, size.width, size.height - listMin);
        list = NSMakeRect(0, size.height - listMin, size.width, listMin);
    } else {
        CGFloat height = MAX([TFlowSplitView flowViewMinHeight], NSHeight(flow));
        flow = NSMakeRect(0, 0, size.width, height);
        list = NSMakeRect(0, height, size.width, size.height - height);
    }
    [[controller flowView] setFrame:flow];
    [[controller listContainerView] setFrame:list];
}

@end

// Finder's TFlowViewController, as far as the layout goes: minimumViewSize's
// height is max(super's, 180 + 128).
@interface TFlowViewController : NSObject <NSSplitViewDelegate>
{
@public
    NSView *_flowView, *_listContainerView;
}
- (NSView *)flowView;
- (NSView *)listContainerView;
- (NSSize)minimumViewSize;
@end

@implementation TFlowViewController
- (NSView *)flowView { return _flowView; }
- (NSView *)listContainerView { return _listContainerView; }
- (NSSize)minimumViewSize { return NSMakeSize(452, 308); }
@end

// The list's container, recording the smallest height it is given.
@interface TestListContainer : NSView
@property CGFloat smallestHeight;
@end

@implementation TestListContainer
@synthesize smallestHeight;
- (void)setFrame:(NSRect)frame
{
    if (NSHeight(frame) < smallestHeight) smallestHeight = NSHeight(frame);
    [super setFrame:frame];
}
@end

struct Fixture {
    TFlowSplitView *split;
    TFlowViewController *controller;
    NSView *flow;
    TestListContainer *list;
    NSScrollView *scroll;
};

static const CGFloat kWidth = 577;

// A split view of the given height with Cover Flow at flowHeight, set up as
// Finder sets it up (nib autoresizing masks; the scroll view fills the list's
// container, -[TFlowViewController viewLoaded]).
static Fixture MakeFixture(CGFloat height, CGFloat flowHeight)
{
    Fixture f;
    f.split = [[[TFlowSplitView alloc] initWithFrame:NSMakeRect(0, 0, kWidth, height)] autorelease];
    [f.split setVertical:NO];
    f.controller = [[TFlowViewController alloc] init];  // the split view doesn't retain its delegate
    [f.split setDelegate:f.controller];
    f.flow = [[[NSView alloc] initWithFrame:NSZeroRect] autorelease];
    f.list = [[[TestListContainer alloc] initWithFrame:NSZeroRect] autorelease];
    [f.flow setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [f.list setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [f.split addSubview:f.flow];
    [f.split addSubview:f.list];
    f.controller->_flowView = f.flow;
    f.controller->_listContainerView = f.list;
    [f.flow setFrame:NSMakeRect(0, 0, kWidth, flowHeight)];
    [f.list setFrame:NSMakeRect(0, flowHeight, kWidth, height - flowHeight)];
    f.scroll = [[[NSScrollView alloc] initWithFrame:[f.list bounds]] autorelease];
    [f.scroll setHasVerticalScroller:YES];
    [f.scroll setHasHorizontalScroller:YES];
    [f.scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [f.list addSubview:f.scroll];
    f.list.smallestHeight = NSHeight([f.list frame]);
    return f;
}

// The window changes height (the split view is resized and lays out its
// subviews), then lays out again, as Finder's windows do after a resize.
static void Resize(Fixture &f, CGFloat height)
{
    [f.split setFrameSize:NSMakeSize(kWidth, height)];
    [f.split adjustSubviews];
}

static BOOL ScrollFillsList(const Fixture &f)
{
    return NSEqualRects([f.scroll frame], [f.list bounds]);
}

static NSString *Describe(const Fixture &f)
{
    return [NSString stringWithFormat:@"flow %g, list %g, scroll view %g",
            NSHeight([f.flow frame]), NSHeight([f.list frame]), NSHeight([f.scroll frame])];
}

static void TestFinderAsItIs(void)
{
    // Full screen (split view 1012 high), the divider dragged to its limit,
    // then out of full screen (444).
    Fixture f = MakeFixture(1012, 884);
    Resize(f, 444);
    printf("Finder as it is, leaving full screen: %s; list's container went down to %g\n",
           [Describe(f) UTF8String], f.list.smallestHeight);
    CHECK(f.list.smallestHeight < 0, "the stand-in should give the list a negative height");
    // AppKit stopped the scroll view at zero, so it is too tall by as much
    // as the list's container went below zero.
    CHECK(NSHeight([f.list frame]) == 128 && NSHeight([f.scroll frame]) == 128 - f.list.smallestHeight,
          "the stand-in should leave the scroll view taller than the list: %s", [Describe(f) UTF8String]);
}

static void TestLeavingFullScreen(void)
{
    Fixture f = MakeFixture(1012, 884);
    Resize(f, 444);
    printf("Leaving full screen: %s; list's container went down to %g\n",
           [Describe(f) UTF8String], f.list.smallestHeight);
    CHECK(NSHeight([f.flow frame]) == 316 && NSHeight([f.list frame]) == 128, "%s", [Describe(f) UTF8String]);
    CHECK(NSMinY([f.list frame]) == 316, "list at %g", NSMinY([f.list frame]));
    CHECK(f.list.smallestHeight == 128, "list went down to %g", f.list.smallestHeight);
    CHECK(ScrollFillsList(f), "%s", [Describe(f) UTF8String]);

    // Cover Flow keeps the height it has when the window grows (as in Finder).
    Resize(f, 1012);
    CHECK(NSHeight([f.flow frame]) == 316 && NSHeight([f.list frame]) == 696, "%s", [Describe(f) UTF8String]);
    CHECK(ScrollFillsList(f), "%s", [Describe(f) UTF8String]);
}

static void TestRoomForBoth(void)
{
    // While the list keeps its minimum, Cover Flow keeps its height.
    Fixture f = MakeFixture(444, 254);
    Resize(f, 1012);
    CHECK(NSHeight([f.flow frame]) == 254 && NSHeight([f.list frame]) == 758, "%s", [Describe(f) UTF8String]);
    Resize(f, 382);
    CHECK(NSHeight([f.flow frame]) == 254 && NSHeight([f.list frame]) == 128, "%s", [Describe(f) UTF8String]);
    CHECK(ScrollFillsList(f), "%s", [Describe(f) UTF8String]);
    // Cover Flow below its minimum is put back to it.
    Fixture g = MakeFixture(444, 100);
    Resize(g, 500);
    CHECK(NSHeight([g.flow frame]) == 180 && NSHeight([g.list frame]) == 320, "%s", [Describe(g) UTF8String]);
}

static void TestLiveResize(void)
{
    // A slow drag of the window's edge: small steps down to the smallest
    // window, then back up.
    Fixture f = MakeFixture(1012, 884);
    BOOL fits = YES;
    for (CGFloat height = 1002; height >= 308; height -= 10) {
        Resize(f, height);
        fits = fits && ScrollFillsList(f) && NSHeight([f.list frame]) >= 128;
    }
    Resize(f, 308);
    CHECK(fits, "scroll view or list off during the resize");
    CHECK(NSHeight([f.flow frame]) == 180 && NSHeight([f.list frame]) == 128, "%s", [Describe(f) UTF8String]);
    Resize(f, 700);
    CHECK(NSHeight([f.flow frame]) == 180 && NSHeight([f.list frame]) == 520, "%s", [Describe(f) UTF8String]);
    CHECK(ScrollFillsList(f), "%s", [Describe(f) UTF8String]);
}

static void TestTooSmallForBoth(void)
{
    // A split view shorter than both minimums (not reachable by resizing the
    // window, whose minimum size has room for both): the list keeps its
    // minimum, as in Finder, and nothing gets a negative height.
    Fixture f = MakeFixture(444, 254);
    Resize(f, 200);
    CHECK(NSHeight([f.flow frame]) == 72 && NSHeight([f.list frame]) == 128, "%s", [Describe(f) UTF8String]);
    Resize(f, 100);
    CHECK(NSHeight([f.flow frame]) == 0 && NSHeight([f.list frame]) == 100, "%s", [Describe(f) UTF8String]);
    CHECK(f.list.smallestHeight >= 0, "list went down to %g", f.list.smallestHeight);
    CHECK(ScrollFillsList(f), "%s", [Describe(f) UTF8String]);
    Resize(f, 444);
    CHECK(NSHeight([f.flow frame]) == 180 && NSHeight([f.list frame]) == 264, "%s", [Describe(f) UTF8String]);
    CHECK(ScrollFillsList(f), "%s", [Describe(f) UTF8String]);
}

static void TestScrollViewRefitted(void)
{
    Fixture f = MakeFixture(444, 316);
    [f.scroll setFrame:NSMakeRect(0, 0, kWidth, 536)];
    [f.split adjustSubviews];
    CHECK(ScrollFillsList(f), "%s", [Describe(f) UTF8String]);
}

static void TestFallback(void)
{
    // Not set up as expected: Finder's own layout runs.
    NSUInteger before = gFinderLayouts;
    Fixture f = MakeFixture(444, 316);
    Resize(f, 400);
    CHECK(gFinderLayouts == before, "Finder's layout ran for a Cover Flow split view");
    [f.split setDelegate:nil];
    [f.split adjustSubviews];
    CHECK(gFinderLayouts == before + 1, "Finder's layout didn't run without a delegate");
    [f.split setDelegate:f.controller];
    [f.flow removeFromSuperview];
    [f.split adjustSubviews];
    CHECK(gFinderLayouts == before + 2, "Finder's layout didn't run with the Cover Flow view elsewhere");
}

static void TestFlowHeight(void)
{
    CHECK(WFHFlowHeight(1012, 884, 180, 128) == 884, "room for both");
    CHECK(WFHFlowHeight(444, 884, 180, 128) == 316, "list at its minimum");
    CHECK(WFHFlowHeight(444, 100, 180, 128) == 180, "Cover Flow at its minimum");
    CHECK(WFHFlowHeight(200, 254, 180, 128) == 72, "list's minimum first");
    CHECK(WFHFlowHeight(100, 254, 180, 128) == 0, "never below zero");
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        TestFinderAsItIs();

        Method finder = class_getInstanceMethod([TFlowSplitView class], @selector(adjustSubviews));
        IMP finderLayout = method_getImplementation(finder);
        WFHInstallCoverFlowLayout();
        CHECK(method_getImplementation(finder) != finderLayout, "WFH Finder's layout isn't installed");

        TestLeavingFullScreen();
        TestRoomForBoth();
        TestLiveResize();
        TestTooSmallForBoth();
        TestScrollViewRefitted();
        TestFallback();
        TestFlowHeight();
    }
    printf("%d checks, %d failed\n", gChecks, gFailures);
    return gFailures ? 1 : 0;
}
