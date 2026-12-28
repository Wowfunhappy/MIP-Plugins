#import <Automator/Automator.h>
#import <Cocoa/Cocoa.h>
#import <Quartz/Quartz.h>
#import <objc/runtime.h>
#import "../WFHAutomator.h"

// Shows a workflow in Automator.framework's own AMWorkflowView, gives its action
// some output, and right-clicks the views at points in the window. Two things
// are intercepted: the contextual menu, from which Show in Finder is chosen at
// once, and the calls that make Finder reveal something.

@interface NSObject (AutomatorPrivate)
- (NSArray *)actionViews;
- (void)setIgnoringSubviewFrameChanges:(BOOL)ignoring;
- (void)showResults:(id)sender;
- (NSBezierPath *)headerPath;
- (id)resultsViewController;
- (void)setResultsOverlayViewString;
- (void)createResults;
- (NSArray *)results;
- (NSTabView *)tabView;
- (IKImageBrowserView *)imageBrowserView;
- (void)setSelectedSegment:(NSInteger)segment;
- (void)setOutput:(id)output;
- (void)showActionViewInFinder:(id)sender;
- (void)selectActionView:(id)view byExtendingSelection:(BOOL)extend;
@end

enum { kIcons = 0, kList = 1 };

static int gFailures, gChecks, gMenus;
static NSArray *gRevealed; // paths, from either way of asking Finder

static void popUpContextMenu(id self, SEL _cmd, NSMenu *menu, NSEvent *event, NSView *view) {
	gMenus++;
	for (NSMenuItem *item in [menu itemArray]) {
		if ([item action] != @selector(showInFinder:))
			continue;
		// The item has no target, so the action goes up from the menu's view.
		NSResponder *target = view;
		while (target && ![target respondsToSelector:[item action]])
			target = [target nextResponder];
		[target performSelector:[item action] withObject:item];
	}
}

static void activateFileViewer(id self, SEL _cmd, NSArray *urls) {
	[gRevealed release];
	gRevealed = [[urls valueForKey:@"path"] retain];
}

static BOOL selectFile(id self, SEL _cmd, NSString *path, NSString *root) {
	[gRevealed release];
	gRevealed = [[NSArray alloc] initWithObjects:path, nil];
	return YES;
}

// One spelling per file: no symbolic links, accents composed.
static NSArray *canonical(NSArray *paths) {
	NSMutableArray *result = [NSMutableArray array];
	for (NSString *path in paths) {
		char *real = realpath([path fileSystemRepresentation], NULL);
		if (real)
			path = [NSString stringWithUTF8String:real];
		free(real);
		[result addObject:[path precomposedStringWithCanonicalMapping]];
	}
	return result;
}

static void expectRevealed(NSString *name, NSArray *expected) {
	gChecks++;
	if ([canonical(gRevealed) isEqual:canonical(expected)])
		return;
	gFailures++;
	printf("FAIL %s: revealed %s, expected %s\n", [name UTF8String],
		[[gRevealed description] UTF8String], [[expected description] UTF8String]);
}

static void setUp(BOOL condition, NSString *what) {
	if (condition)
		return;
	printf("FAIL setup: %s\n", [what UTF8String]);
	exit(1);
}

// Runs the run loop until the condition holds.
static void waitUntil(NSString *what, BOOL (^condition)(void)) {
	NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];
	while (!condition()) {
		setUp([deadline timeIntervalSinceNow] > 0, what);
		[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
			beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
	}
}

static NSWindow *gWindow;
static id gActionView;
static AMAction *gAction;

static void rightClick(NSView *view, NSPoint point) {
	[gRevealed release];
	gRevealed = nil;
	int menus = gMenus;
	[view scrollRectToVisible:NSMakeRect(point.x - 2, point.y - 2, 4, 4)];
	// The window stays off screen, where it ignores events, so the view under the
	// click gets the event from here.
	NSPoint inWindow = [view convertPoint:point toView:nil];
	[[[gWindow contentView] hitTest:inWindow] rightMouseDown:
		[NSEvent mouseEventWithType:NSRightMouseDown location:inWindow modifierFlags:0 timestamp:0
			windowNumber:[gWindow windowNumber] context:nil eventNumber:0 clickCount:1 pressure:1]];
	if (gMenus != menus + 1) {
		NSMutableArray *chain = [NSMutableArray array];
		for (NSView *hit = [[gWindow contentView] hitTest:inWindow]; hit; hit = [hit superview])
			[chain addObject:NSStringFromClass([hit class])];
		setUp(NO, [NSString stringWithFormat:@"a click at %@ opened the action's menu; it hit %@",
			NSStringFromPoint(inWindow), [chain componentsJoinedByString:@" < "]]);
	}
}

static NSPoint middle(NSRect rect) {
	return NSMakePoint(NSMidX(rect), NSMidY(rect));
}

static NSTableView *table(void) {
	id view = nil;
	object_getInstanceVariable([gActionView resultsViewController], "_resultsTableView", (void **)&view);
	return view;
}

static IKImageBrowserView *browser(void) {
	return [[gActionView resultsViewController] imageBrowserView];
}

static void waitForResults(NSInteger segment, NSInteger count) {
	waitUntil(@"the results are on screen", ^BOOL {
		[gWindow layoutIfNeeded];
		if (segment == kList)
			return [table() window] && [table() numberOfRows] == count;
		return [browser() window] && [[browser() dataSource] numberOfItemsInImageBrowser:browser()]
			== (NSUInteger)count && !NSIsEmptyRect([browser() itemFrameAtIndex:count - 1]);
	});
}

static void showOutput(NSArray *output, NSInteger segment) {
	[gAction setOutput:output];
	id controller = [gActionView resultsViewController];
	[controller createResults];
	// Uncovers the results, as Automator does when an action finishes.
	[gActionView setResultsOverlayViewString];
	[controller setSelectedSegment:segment];
	waitForResults(segment, [output count]);
}

static void clickRow(NSInteger row) {
	[table() scrollRowToVisible:row];
	rightClick(table(), middle([table() rectOfRow:row]));
}

static void clickIcon(NSUInteger index) {
	[browser() scrollIndexToVisible:index];
	rightClick(browser(), middle([browser() itemFrameAtIndex:index]));
}

static NSString *makeFile(NSString *folder, NSString *name) {
	NSString *path = [folder stringByAppendingPathComponent:name];
	NSView *page = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)] autorelease];
	[[page dataWithPDFInsideRect:[page bounds]] writeToFile:path atomically:NO];
	return path;
}

static void testObject(NSString *kind, id object, NSArray *expected) {
	for (NSInteger segment = kIcons; segment <= kList; segment++) {
		showOutput([NSArray arrayWithObject:object], segment);
		if (segment == kList)
			clickRow(0);
		else
			clickIcon(0);
		expectRevealed([NSString stringWithFormat:@"%@, %@", kind, segment == kList ? @"list" : @"icons"],
			expected);
	}
}

int main(void) {
	NSAutoreleasePool *pool = [NSAutoreleasePool new];
	[NSApplication sharedApplication];
	[NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];

	class_replaceMethod(object_getClass([NSMenu class]),
		@selector(popUpContextMenu:withEvent:forView:), (IMP)popUpContextMenu, "v@:@@@");
	class_replaceMethod([NSWorkspace class], @selector(activateFileViewerSelectingURLs:),
		(IMP)activateFileViewer, "v@:@");
	class_replaceMethod([NSWorkspace class], @selector(selectFile:inFileViewerRootedAtPath:),
		(IMP)selectFile, "c@:@@");

	NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:
		[[NSProcessInfo processInfo] globallyUniqueString]];
	[[NSFileManager defaultManager] createDirectoryAtPath:folder
		withIntermediateDirectories:YES attributes:nil error:NULL];
	folder = [folder stringByResolvingSymlinksInPath];
	NSString *a = makeFile(folder, @"a.pdf");
	NSString *b = makeFile(folder, @"b \u00e9 100%.pdf");
	NSString *c = makeFile(folder, @"c.txt");

	NSString *bundle = @"/System/Library/Automator/Run Shell Script.action";
	NSArray *action = [NSArray arrayWithObject:bundle];
	NSError *error = nil;
	AMWorkflow *workflow = [[AMWorkflow alloc] init];
	gAction = [[AMBundleAction alloc] initWithContentsOfURL:[NSURL fileURLWithPath:bundle] error:&error];
	setUp(gAction != nil, [NSString stringWithFormat:@"the action loaded (%@)", error]);
	[workflow addAction:gAction];

	gWindow = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 700, 1600)
		styleMask:NSTitledWindowMask backing:NSBackingStoreBuffered defer:NO];
	NSScrollView *scroller = [[NSScrollView alloc] initWithFrame:[[gWindow contentView] bounds]];
	[scroller setHasVerticalScroller:YES];
	[[gWindow contentView] addSubview:scroller];
	AMWorkflowView *view = [[AMWorkflowView alloc] initWithFrame:[[scroller contentView] bounds]];
	[view setAutoresizingMask:NSViewWidthSizable];
	[scroller setDocumentView:view];
	// Automator loads the view from a nib, and it sets itself up here.
	[view awakeFromNib];
	AMWorkflowController *controller = [[AMWorkflowController alloc] init];
	[controller setWorkflow:workflow];
	[controller setWorkflowView:view];
	waitUntil(@"the workflow view shows the action", ^BOOL {
		return [[view actionViews] count] == 1 && [[[view actionViews] objectAtIndex:0] window];
	});
	// So that the view makes room for the results pane.
	[view setIgnoringSubviewFrameChanges:NO];
	gActionView = [[view actionViews] objectAtIndex:0];
	[gActionView showResults:nil];
	waitUntil(@"the results pane is open", ^BOOL {
		return [[[gActionView resultsViewController] view] window] != nil;
	});

	BOOL stock = getenv("WFH_STOCK") != NULL;
	// Twice, as the second time has to change nothing.
	if (!stock)
		setUp(WFHInstallResultsFix() && WFHInstallResultsFix(), @"the hooks installed");

	// Every kind of object a file can arrive as.
	testObject(@"path", a, [NSArray arrayWithObject:a]);
	testObject(@"path with accents", b, [NSArray arrayWithObject:b]);
	testObject(@"folder", folder, [NSArray arrayWithObject:folder]);
	testObject(@"file URL", [NSURL fileURLWithPath:b], [NSArray arrayWithObject:b]);
	NSAppleEventDescriptor *fileURL = [NSAppleEventDescriptor descriptorWithDescriptorType:typeFileURL
		data:[[[NSURL fileURLWithPath:b] absoluteString] dataUsingEncoding:NSUTF8StringEncoding]];
	testObject(@"file URL descriptor", fileURL, [NSArray arrayWithObject:b]);
	NSAppleEventDescriptor *alias = [fileURL coerceToDescriptorType:typeAlias];
	setUp(alias != nil, @"an alias descriptor");
	testObject(@"alias descriptor", alias, [NSArray arrayWithObject:b]);
	testObject(@"text descriptor", [NSAppleEventDescriptor descriptorWithString:a],
		[NSArray arrayWithObject:a]);

	// Results that are not files leave the menu to the action.
	testObject(@"text", @"hello", action);
	testObject(@"web URL", [NSURL URLWithString:@"http://example.com/a.pdf"], action);
	testObject(@"number", [NSNumber numberWithInt:3], action);
	testObject(@"number descriptor", [NSAppleEventDescriptor descriptorWithInt32:3], action);

	// A file that is gone reveals nothing, rather than the action.
	testObject(@"missing file", [folder stringByAppendingPathComponent:@"gone.pdf"], nil);

	// Which results a click applies to.
	NSArray *files = [NSArray arrayWithObjects:a, b, c, nil];
	NSMutableIndexSet *firstAndLast = [NSMutableIndexSet indexSetWithIndex:0];
	[firstAndLast addIndex:2];

	showOutput(files, kList);
	clickRow(1);
	expectRevealed(@"list, second row", [NSArray arrayWithObject:b]);
	[table() selectRowIndexes:firstAndLast byExtendingSelection:NO];
	clickRow(2);
	expectRevealed(@"list, in the selection", [NSArray arrayWithObjects:a, c, nil]);
	clickRow(1);
	expectRevealed(@"list, outside the selection", [NSArray arrayWithObject:b]);
	NSRect last = [table() rectOfRow:2];
	if (NSMaxY([table() visibleRect]) > NSMaxY(last) + 4) {
		rightClick(table(), NSMakePoint(NSMidX(last), NSMaxY(last) + 3));
		expectRevealed(@"list, below the rows", action);
	} else {
		setUp(NO, @"empty space below the rows");
	}

	NSArrayController *results = nil;
	object_getInstanceVariable([gActionView resultsViewController], "_resultsController", (void **)&results);
	[results setFilterPredicate:[NSPredicate predicateWithFormat:@"humanReadableName ENDSWITH 'txt'"]];
	waitForResults(kList, 1);
	clickRow(0);
	expectRevealed(@"list, filtered", [NSArray arrayWithObject:c]);
	[results setFilterPredicate:nil];
	waitForResults(kList, 3);

	showOutput(files, kIcons);
	clickIcon(2);
	expectRevealed(@"icons, third icon", [NSArray arrayWithObject:c]);
	[browser() setSelectionIndexes:firstAndLast byExtendingSelection:NO];
	clickIcon(0);
	expectRevealed(@"icons, in the selection", [NSArray arrayWithObjects:a, c, nil]);

	// The rest of the action, straight after a click on a file.
	rightClick(gActionView, middle(NSIntersectionRect([[gActionView headerPath] bounds],
		[gActionView visibleRect])));
	expectRevealed(@"the action's header", action);

	// The menu bar's Show in Finder.
	clickIcon(0);
	[view selectActionView:gActionView byExtendingSelection:NO];
	[view showActionViewInFinder:nil];
	expectRevealed(@"menu bar", action);

	[[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
	printf("%s%d checks, %d failures\n", stock ? "Without the plugin: " : "", gChecks, gFailures);
	[pool drain];
	return gFailures ? 1 : 0;
}
