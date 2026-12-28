//
//  WFHDictionary.m
//  In the Lookup popover (Look Up, Command-Control-D, a three-finger tap),
//  "No results found" opens the Dictionary application on the search term,
//  as a section heading ("Dictionary") does for a match, and behaves the way
//  the heading does: the text turns black under the pointer, which becomes
//  the pointing hand; it shows a light background while pressed; and a click
//  opens the Dictionary application and closes the popover. At rest it looks
//  exactly as it does without the plugin.
//
//  Lookup.framework (private; AppKit or WebKit loads it the first time
//  something is looked up) runs the popover in the app's own process, and
//  the hook is installed as it loads. Its headings are
//  LUTitleLinks: borderless NSButtons (bezel style 2, momentary push-in)
//  whose text goes from grey to +[NSColor blackColor] on rollover, whose
//  cursor is the pointing hand, and whose action opens the module's -moreURL
//  ("x-dictionary:d:<term>:<dictionary identifier>") with NSWorkspace, then
//  calls +[LULookupDefinitionModule hideDefinition]. "No results found" is
//  an NSTextField in LUNoResultsViewController's noResultsView, which only
//  -[LUResultsViewController refreshView] shows or hides. After each refresh
//  that text field is given WFHDictionaryNoResultsField as its class (an
//  NSTextField subclass without instance variables of its own), so the
//  field still draws its text itself. Its link goes where the heading of the
//  popover's first dictionary would (the first one that is not on the
//  network, such as Wikipedia, if there is one): the term in that dictionary.
//  Its active area is the frame such a heading would have, a borderless
//  button sized to the text, centred on the text; the whole field when the
//  text wraps. The pressed background is drawn by a button cell set up like
//  the heading's.
//
//  In the Dictionary application, Wikipedia is fetched through the proxies
//  set in System Preferences. DictionaryServices makes those requests with
//  CFReadStreamCreateForHTTPRequest, and a stream made that way uses no proxy
//  unless it is given one, which DictionaryServices does not do. So in
//  Dictionary each such stream is given the system's proxy settings as it is
//  created: CFNetworkCopySystemProxySettings, a dictionary that
//  kCFStreamPropertyHTTPProxy takes as it is. MIP loads this bundle after
//  the app has launched, so the function is hooked with MIP's MSHookFunction.
//  The Lookup popover's Wikipedia requests are made by com.apple.lookupd,
//  which MIP does not load into.
//

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <mach-o/dyld_images.h>
#include <string.h>

// Lookup.framework's private API.
@interface NSObject (WFHDictionaryLookup)
+ (id)sharedPresenter;                  // LUPresenter
+ (void)hideDefinition;                 // LULookupDefinitionModule
- (id)resultsViewController;            // LUPresenter: the popover's LUResultsViewController
- (id)noResultsViewController;          // LUResultsViewController
- (NSArray *)modules;                   // LUResultsViewController: LUModuleInfos, in display order
- (id)module;                           // LUModuleInfo
- (BOOL)searchesNetwork;                // LUModule
- (NSURL *)moreURL;                     // LUModule
- (NSView *)noResultsView;              // LUNoResultsViewController
@end

static IMP gOriginalRefreshView;
static BOOL gInstallDecided;                    // hooked, or found incompatible
static char gStandardColorKey;                  // the field's own text colour
static NSString *const WFHDictionaryTrackingKey = @"WFHDictionaryNoResultsLink";
static NSTextField *gPressedField;              // while a press on the link is tracked

@interface WFHDictionaryNoResultsField : NSTextField
@end

#pragma mark - Link

// The URL the popover's first dictionary heading would open, for the popover
// this field is in.
static NSURL *WFHDictionaryLinkURL(NSView *field)
{
    Class presenterClass = objc_getClass("LUPresenter");
    Class dictionaryModule = objc_getClass("LUDictionaryServicesModule");
    if (!presenterClass || !dictionaryModule) return nil;

    @try {
        id results = [[presenterClass sharedPresenter] resultsViewController];
        if (![results respondsToSelector:@selector(noResultsViewController)] ||
            ![results respondsToSelector:@selector(modules)]) return nil;
        NSView *noResults = [[results noResultsViewController] view];
        if (!noResults || ![field isDescendantOf:noResults]) return nil;

        NSURL *networkURL = nil;
        for (id info in [results modules]) {
            id module = [info respondsToSelector:@selector(module)] ? [info module] : nil;
            if (![module isKindOfClass:dictionaryModule]) continue;
            NSURL *url = [module moreURL];
            if (![url isKindOfClass:[NSURL class]]) continue;
            if (![module searchesNetwork]) return url;
            if (!networkURL) networkURL = url;
        }
        return networkURL;
    }
    @catch (NSException *exception) {
        return nil;
    }
}

// What -[LUResultsTitleViewController openLinkURL:] does.
static void WFHDictionaryOpenLink(NSURL *url)
{
    [[NSWorkspace sharedWorkspace] openURL:url];
    [objc_getClass("LULookupDefinitionModule") hideDefinition];
}

// A button cell like a heading's (LUTitleLink's).
static NSButtonCell *WFHDictionaryHeadingCell(NSAttributedString *title)
{
    NSButtonCell *cell = [[[NSButtonCell alloc] initTextCell:@""] autorelease];
    [cell setButtonType:NSMomentaryPushInButton];
    [cell setBezelStyle:NSRegularSquareBezelStyle];
    [cell setBordered:NO];
    if (title) [cell setAttributedTitle:title];
    return cell;
}

#pragma mark - The "No results found" field

@implementation WFHDictionaryNoResultsField

// Where a heading with this text would be: a button sized to the text,
// centred on it (the text is centred in every localization).
- (NSRect)wfhDictionaryLinkRect
{
    NSRect bounds = [self bounds];
    NSSize size = [WFHDictionaryHeadingCell([self attributedStringValue]) cellSize];
    if (size.width > NSWidth(bounds)) return bounds;   // wrapped or filling the field
    size.height = MIN(size.height, NSHeight(bounds));
    NSRect rect = NSMakeRect(NSMidX(bounds) - size.width / 2, NSMidY(bounds) - size.height / 2, size.width, size.height);
    return NSIntersectionRect([self backingAlignedRect:rect options:NSAlignAllEdgesNearest], bounds);
}

- (NSTrackingArea *)wfhDictionaryTrackingArea
{
    for (NSTrackingArea *area in [self trackingAreas])
        if ([area owner] == self && [[area userInfo] objectForKey:WFHDictionaryTrackingKey]) return area;
    return nil;
}

- (BOOL)wfhDictionaryIsLinkEvent:(NSEvent *)event
{
    NSTrackingArea *area = [event trackingArea];
    return area && area == [self wfhDictionaryTrackingArea];
}

// The heading's rollover and standard looks.
- (void)wfhDictionarySetRollover:(BOOL)rollover
{
    NSColor *color = rollover ? [NSColor blackColor] : objc_getAssociatedObject(self, &gStandardColorKey);
    if (color && ![[self textColor] isEqual:color]) [self setTextColor:color];
}

// Back to the standard look unless the pointer is over the link: the popover
// can close, or its content change, while it is.
- (void)wfhDictionaryRefresh
{
    NSWindow *window = [self window];
    BOOL inside = NO;
    if (window && [window isVisible] && ![self isHiddenOrHasHiddenAncestor]) {
        NSPoint point = [self convertPoint:[window mouseLocationOutsideOfEventStream] fromView:nil];
        inside = NSMouseInRect(point, [self wfhDictionaryLinkRect], [self isFlipped]);
    }
    if (!inside) [self wfhDictionarySetRollover:NO];
}

- (void)updateTrackingAreas
{
    [super updateTrackingAreas];
    NSTrackingArea *old = [self wfhDictionaryTrackingArea];
    if (old) [self removeTrackingArea:old];
    // The heading's options, for the link's rectangle.
    NSTrackingAreaOptions options = NSTrackingMouseEnteredAndExited | NSTrackingCursorUpdate |
        NSTrackingActiveAlways | NSTrackingEnabledDuringMouseDrag;
    NSTrackingArea *area = [[NSTrackingArea alloc] initWithRect:[self wfhDictionaryLinkRect] options:options owner:self
                                                       userInfo:[NSDictionary dictionaryWithObject:@YES forKey:WFHDictionaryTrackingKey]];
    [self addTrackingArea:area];
    [area release];
}

- (void)mouseEntered:(NSEvent *)event
{
    if (![self wfhDictionaryIsLinkEvent:event]) { [super mouseEntered:event]; return; }
    if (![self isHiddenOrHasHiddenAncestor] && WFHDictionaryLinkURL(self)) [self wfhDictionarySetRollover:YES];
}

- (void)mouseExited:(NSEvent *)event
{
    if (![self wfhDictionaryIsLinkEvent:event]) { [super mouseExited:event]; return; }
    [self wfhDictionarySetRollover:NO];
}

- (void)cursorUpdate:(NSEvent *)event
{
    if ([self wfhDictionaryIsLinkEvent:event] && WFHDictionaryLinkURL(self)) [[NSCursor pointingHandCursor] set];
    else [super cursorUpdate:event];
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
    return WFHDictionaryLinkURL(self) ? YES : [super acceptsFirstMouse:event];
}

// Tracked as a button tracks a click: pressed while the pointer is inside,
// and acted on if the button comes up inside.
- (void)mouseDown:(NSEvent *)event
{
    NSRect link = [self wfhDictionaryLinkRect];
    NSURL *url = WFHDictionaryLinkURL(self);
    NSPoint point = [self convertPoint:[event locationInWindow] fromView:nil];
    if (!url || !NSMouseInRect(point, link, [self isFlipped])) { [super mouseDown:event]; return; }

    BOOL inside = YES;
    gPressedField = self;
    [self setNeedsDisplay:YES];
    for (;;) {
        NSEvent *next = [[self window] nextEventMatchingMask:NSLeftMouseUpMask | NSLeftMouseDraggedMask];
        point = [self convertPoint:[next locationInWindow] fromView:nil];
        inside = NSMouseInRect(point, link, [self isFlipped]);
        if (inside != (gPressedField == self)) {
            gPressedField = inside ? self : nil;
            [self setNeedsDisplay:YES];
        }
        if ([next type] == NSLeftMouseUp) break;
    }
    gPressedField = nil;
    [self setNeedsDisplay:YES];

    if (inside) {
        [self wfhDictionarySetRollover:NO];
        WFHDictionaryOpenLink(url);
    }
}

- (void)drawRect:(NSRect)dirtyRect
{
    if (gPressedField == self) {
        NSButtonCell *cell = WFHDictionaryHeadingCell(nil);
        [cell setHighlighted:YES];
        [cell drawWithFrame:[self wfhDictionaryLinkRect] inView:self];
    }
    [super drawRect:dirtyRect];
}

- (void)viewDidHide
{
    [super viewDidHide];
    [self wfhDictionarySetRollover:NO];
}

@end

#pragma mark - Hook

// The no-results text field, once it has become a WFHDictionaryNoResultsField.
static WFHDictionaryNoResultsField *WFHDictionaryPrepareField(id noResultsViewController)
{
    if (![noResultsViewController respondsToSelector:@selector(noResultsView)]) return nil;
    NSTextField *field = nil;
    for (NSView *subview in [[noResultsViewController noResultsView] subviews])
        if ([subview isKindOfClass:[NSTextField class]]) { field = (NSTextField *)subview; break; }

    if (field && object_getClass(field) == [NSTextField class]) {
        objc_setAssociatedObject(field, &gStandardColorKey, [field textColor], OBJC_ASSOCIATION_RETAIN);
        object_setClass(field, [WFHDictionaryNoResultsField class]);
        [field updateTrackingAreas];
    }
    return [field isKindOfClass:[WFHDictionaryNoResultsField class]] ? (WFHDictionaryNoResultsField *)field : nil;
}

static void WFHDictionaryRefreshView(id self, SEL selector)
{
    ((void (*)(id, SEL))gOriginalRefreshView)(self, selector);
    @try {
        [WFHDictionaryPrepareField([self noResultsViewController]) wfhDictionaryRefresh];
    }
    @catch (NSException *exception) {
        NSLog(@"[WFHDictionary] %@", exception);
    }
}

static BOOL WFHDictionaryHasMethod(const char *className, SEL selector, BOOL classMethod)
{
    Class cls = objc_getClass(className);
    return cls && (classMethod ? class_getClassMethod(cls, selector) : class_getInstanceMethod(cls, selector)) != NULL;
}

// Installs the hook, if Lookup.framework is loaded and its private API is the
// one described above.
static void WFHDictionaryInstall(void)
{
    @synchronized ([WFHDictionaryNoResultsField class]) {
        if (gInstallDecided) return;
        Class target = objc_getClass("LUResultsViewController");
        if (!target) return;

        Method method = class_getInstanceMethod(target, @selector(refreshView));
        NSMethodSignature *signature = method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
        BOOL compatible = signature && [signature numberOfArguments] == 2 && [signature methodReturnType][0] == 'v' &&
            WFHDictionaryHasMethod("LUResultsViewController", @selector(noResultsViewController), NO) &&
            WFHDictionaryHasMethod("LUResultsViewController", @selector(modules), NO) &&
            WFHDictionaryHasMethod("LUNoResultsViewController", @selector(noResultsView), NO) &&
            WFHDictionaryHasMethod("LUModuleInfo", @selector(module), NO) &&
            WFHDictionaryHasMethod("LUDictionaryServicesModule", @selector(moreURL), NO) &&
            WFHDictionaryHasMethod("LUDictionaryServicesModule", @selector(searchesNetwork), NO) &&
            WFHDictionaryHasMethod("LUPresenter", @selector(sharedPresenter), YES) &&
            WFHDictionaryHasMethod("LUPresenter", @selector(resultsViewController), NO) &&
            WFHDictionaryHasMethod("LULookupDefinitionModule", @selector(hideDefinition), YES);
        if (!compatible) {
            NSLog(@"[WFHDictionary] Lookup.framework is not the expected version; left unchanged");
            gInstallDecided = YES;
            return;
        }

        gOriginalRefreshView = method_getImplementation(method);
        if (!class_addMethod(target, @selector(refreshView), (IMP)WFHDictionaryRefreshView, method_getTypeEncoding(method)))
            method_setImplementation(method, (IMP)WFHDictionaryRefreshView);
        gInstallDecided = YES;
        NSLog(@"[WFHDictionary] Installed -[LUResultsViewController refreshView]");
    }
}

// dyld's per-image state notifications (dyld_priv.h). A handler for
// dyld_image_state_initialized is called once an image's initializers, its
// classes' +load methods included, have run - before the -[NSBundle load]
// (AppKit's way to Lookup.framework) or dlopen() (WebKit's) that loaded it
// returns - and, on registration, for the images already loaded. Returning
// anything but NULL would make the load fail.
enum { WFHDictionaryImageStateInitialized = 50 };
typedef const char *(*WFHDictionaryImageStateHandler)(int state, uint32_t count, const struct dyld_image_info info[]);

static const char *WFHDictionaryImageInitialized(int state, uint32_t count, const struct dyld_image_info info[])
{
    if (gInstallDecided) return NULL;
    for (uint32_t i = 0; i < count; i++)
        if (info[i].imageFilePath && strstr(info[i].imageFilePath, "/Lookup.framework/")) {
            @autoreleasepool {
                WFHDictionaryInstall();
            }
        }
    return NULL;
}

#pragma mark - Proxy settings in Dictionary

static CFReadStreamRef (*gOriginalCreateForHTTPRequest)(CFAllocatorRef, CFHTTPMessageRef);

static CFReadStreamRef WFHDictionaryCreateForHTTPRequest(CFAllocatorRef allocator, CFHTTPMessageRef request)
{
    CFReadStreamRef stream = gOriginalCreateForHTTPRequest(allocator, request);
    if (!stream) return NULL;
    CFDictionaryRef proxies = CFNetworkCopySystemProxySettings();
    if (proxies) {
        CFReadStreamSetProperty(stream, kCFStreamPropertyHTTPProxy, proxies);
        CFRelease(proxies);
    }
    return stream;
}

static void WFHDictionaryInstallProxySettings(void)
{
    typedef void (*HookFn)(void *symbol, void *replacement, void **original);
    HookFn hookFunction = (HookFn)dlsym(RTLD_DEFAULT, "MSHookFunction");
    void *target = dlsym(RTLD_DEFAULT, "CFReadStreamCreateForHTTPRequest");
    if (!hookFunction || !target) {
        NSLog(@"[WFHDictionary] No MSHookFunction or CFReadStreamCreateForHTTPRequest; proxy settings left unapplied");
        return;
    }
    hookFunction(target, (void *)WFHDictionaryCreateForHTTPRequest, (void **)&gOriginalCreateForHTTPRequest);
    NSLog(@"[WFHDictionary] Installed system proxy settings for CFReadStreamCreateForHTTPRequest");
}

@interface WFHDictionary : NSObject
@end

@implementation WFHDictionary

+ (void)load
{
    @autoreleasepool {
        if ([[[NSBundle mainBundle] bundleIdentifier] isEqualToString:@"com.apple.Dictionary"])
            WFHDictionaryInstallProxySettings();
    }
    void (*registerHandler)(int, bool, WFHDictionaryImageStateHandler) =
        (void (*)(int, bool, WFHDictionaryImageStateHandler))dlsym(RTLD_DEFAULT, "dyld_register_image_state_change_handler");
    if (registerHandler) registerHandler(WFHDictionaryImageStateInitialized, false, WFHDictionaryImageInitialized);
    else NSLog(@"[WFHDictionary] dyld_register_image_state_change_handler is missing; left unchanged");
}

@end
