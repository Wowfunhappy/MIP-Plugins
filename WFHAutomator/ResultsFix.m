#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>
#import "WFHAutomator.h"

// An action's results pane lists what the action produced, as icons or as a
// table. Neither view has a contextual menu, so a right-click on a result
// travels up the responder chain to -[AMActionView rightMouseDown:], which pops
// up the menu of the whole action. Show in Finder in that menu is
// -[AMActionView showInFinder:], and it always reveals the action's own bundle.
//
// This file makes it reveal the result that was clicked when that result is a
// file. -rightMouseDown: works out which results are under the click and keeps
// their paths for as long as the menu is up; the menu sends its action before
// -rightMouseDown: returns. -showInFinder: reveals those paths if there are any
// and calls Automator's own implementation otherwise, so the menu still reveals
// the action for clicks on the rest of it and for results that are not files.
// Action > Show in Finder in the menu bar ends up in -showInFinder: too
// and never finds any paths.

@interface NSObject (WFHAutomatorPrivate)
// IKImageBrowserView
- (NSInteger)indexOfItemAtPoint:(NSPoint)point;
- (NSIndexSet *)selectionIndexes;
// AMResultsViewController, the data source of both views. The item is an
// AMResultsItem from the filtered, sorted list that both views show.
- (id)imageBrowser:(id)browser itemAtIndex:(NSUInteger)index;
@end

typedef void (*ObjectArgIMP)(id, SEL, id);
static ObjectArgIMP gOriginalRightMouseDown = NULL;
static ObjectArgIMP gOriginalShowInFinder = NULL;

// Associates the paths under the click with the AMActionView.
static char kClickedPathsKey;

#pragma mark - From a result to a path

static NSString *pathFromString(NSString *string) {
	NSString *path = [string stringByExpandingTildeInPath];
	return [path isAbsolutePath] ? path : nil;
}

// Results are whatever object the action returned: usually a path, but also a
// file URL, or an Apple event descriptor when the action is an AppleScript.
static NSString *pathFromObject(id object) {
	if ([object isKindOfClass:[NSString class]])
		return pathFromString(object);

	if ([object isKindOfClass:[NSURL class]])
		return [object isFileURL] ? [object path] : nil;

	if ([object isKindOfClass:[NSAppleEventDescriptor class]]) {
		switch ([object descriptorType]) {
			case typeUnicodeText:
			case typeUTF8Text:
			case typeUTF16ExternalRepresentation:
			case typeChar:
				return pathFromString([object stringValue]);
		}
		// Aliases, bookmarks and file references all coerce to a file URL.
		NSData *data = [[object coerceToDescriptorType:typeFileURL] data];
		if (![data length])
			return nil;
		NSURL *url = [(NSURL *)CFURLCreateWithBytes(NULL, [data bytes], [data length],
			kCFStringEncodingUTF8, NULL) autorelease];
		return [url isFileURL] ? [url path] : nil;
	}

	return nil;
}

static NSString *pathFromResultsItem(id item) {
	// AMResultsItem keeps the object in an instance variable with no accessor.
	Ivar ivar = class_getInstanceVariable([item class], "_object");
	return ivar ? pathFromObject(object_getIvar(item, ivar)) : nil;
}

#pragma mark - From a click to results

// The results a contextual menu opened by this event applies to: the whole
// selection when the click is on part of it, otherwise the clicked result.
static NSArray *clickedPaths(NSView *actionView, NSEvent *event) {
	NSPoint location = [event locationInWindow];
	NSView *view = [actionView hitTest:
		[[actionView superview] convertPoint:location fromView:nil]];

	for (; view && view != actionView; view = [view superview]) {
		NSInteger index;
		NSIndexSet *selection;
		NSPoint point = [view convertPoint:location fromView:nil];
		if ([view isKindOfClass:objc_getClass("AMResultsTableView")]) {
			index = [(NSTableView *)view rowAtPoint:point];
			selection = [(NSTableView *)view selectedRowIndexes];
		} else if ([view isKindOfClass:objc_getClass("IKImageBrowserView")]) {
			index = [view indexOfItemAtPoint:point];
			selection = [view selectionIndexes];
		} else {
			continue;
		}

		// An action's own interface can hold an image browser as well.
		id results = [(id)view dataSource];
		if (index < 0 || index == NSNotFound
				|| ![results isKindOfClass:objc_getClass("AMResultsViewController")])
			return nil;

		if (![selection containsIndex:index])
			selection = [NSIndexSet indexSetWithIndex:index];

		NSMutableArray *paths = [NSMutableArray array];
		[selection enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
			NSString *path = pathFromResultsItem([results imageBrowser:view itemAtIndex:i]);
			if (path)
				[paths addObject:path];
		}];
		return paths;
	}
	return nil;
}

#pragma mark - Hooks

static void replacementRightMouseDown(id self, SEL _cmd, id event) {
	NSArray *paths = nil;
	@try { paths = clickedPaths(self, event); }
	@catch (NSException *exception) {
		NSLog(@"[WFHAutomator] could not read the clicked result: %@", exception);
	}

	objc_setAssociatedObject(self, &kClickedPathsKey, paths, OBJC_ASSOCIATION_RETAIN);
	@try { gOriginalRightMouseDown(self, _cmd, event); }
	@finally { objc_setAssociatedObject(self, &kClickedPathsKey, nil, OBJC_ASSOCIATION_RETAIN); }
}

static void replacementShowInFinder(id self, SEL _cmd, id sender) {
	NSArray *paths = objc_getAssociatedObject(self, &kClickedPathsKey);
	if (![paths count]) {
		gOriginalShowInFinder(self, _cmd, sender);
		return;
	}

	NSMutableArray *urls = [NSMutableArray array];
	for (NSString *path in paths) {
		if ([[NSFileManager defaultManager] fileExistsAtPath:path])
			[urls addObject:[NSURL fileURLWithPath:path]];
	}
	// The results stay listed after their files are moved or deleted.
	if ([urls count])
		[[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:urls];
	else
		NSBeep();
}

static Method methodWithTypes(Class cls, SEL selector, const char *expectedTypes) {
	Method method = class_getInstanceMethod(cls, selector);
	const char *types = method ? method_getTypeEncoding(method) : NULL;
	if (types && strcmp(types, expectedTypes) == 0)
		return method;
	NSLog(@"[WFHAutomator] -[%s %@] has signature \"%s\", expected \"%s\"",
		class_getName(cls), NSStringFromSelector(selector), types ? types : "(none)",
		expectedTypes);
	return NULL;
}

BOOL WFHInstallResultsFix(void) {
	// Hooking the hooks would make them call themselves.
	if (gOriginalRightMouseDown)
		return YES;

	Class actionView = objc_getClass("AMActionView");
	if (!actionView)
		return NO;

	Method rightMouseDown = methodWithTypes(actionView, @selector(rightMouseDown:),
		"v24@0:8@16");
	Method showInFinder = methodWithTypes(actionView, sel_getUid("showInFinder:"),
		"v24@0:8@16");
	if (!rightMouseDown || !showInFinder) {
		NSLog(@"[WFHAutomator] Show in Finder is unchanged");
		return YES;
	}

	gOriginalRightMouseDown = (ObjectArgIMP)method_setImplementation(rightMouseDown,
		(IMP)replacementRightMouseDown);
	gOriginalShowInFinder = (ObjectArgIMP)method_setImplementation(showInFinder,
		(IMP)replacementShowInFinder);
	NSLog(@"[WFHAutomator] Show in Finder reveals the clicked result");
	return YES;
}
