//
//  PreviewPlus.m
//  Preview opens Markdown and SVG files when QuickLook can show them (as it
//  opens Office and iWork files), and holding Shift while resizing an image
//  annotation lets it stretch.
//
//  Modern image formats (WebP, AVIF, JPEG XL, HEIF, QOI) are not handled
//  here: ImageIO Plus adds them to ImageIO itself, with their types, icons
//  and Preview as their default application.
//
//  Opening: PVDocumentController's -init fills _readableQuickLookTypes (the
//  Office and iWork types) and _allReadableTypes (the union of everything
//  Preview opens). Every later check reads those two sets: whether a file
//  can be opened (-canOpenDocumentAtURL:typeID:, -addDocumentAtURL:...), the
//  Open panel's types, and the container a file gets
//  (-containerClassForFileUTI: returns PVQuickLookContainer for a
//  QuickLook type). So the types are added to both sets after -init, and
//  Preview does the rest.
//
//  A type is added only if a QuickLook generator is registered for that type
//  itself (SVG's is built in; Markdown needs one installed), not just for a
//  type it conforms to, such as plain text. The types are those of the
//  extensions (whatever LaunchServices maps them to, a dynamic type if no
//  app declares one) and the usual identifiers. Preview becomes the default
//  application for the types it opens, when it starts up.
//
//  Resizing: -[PVAnnotation resizeByMovingHandle:withModifiers:toPoint:inView:]
//  keeps the aspect ratio when -requiresFixedAspectRatio says so (image and
//  signature stamps), and otherwise when Shift is down. For an image stamp
//  with Shift down, the hook clears Shift and makes -requiresFixedAspectRatio
//  answer NO for the length of the call, so the drag is free.
//  -[PVPDFAnnotationImageStamp drawWithContext:zoomFactor:] then draws the
//  image at its width's scale on both axes; it is wrapped in a scale that
//  makes the image fill its bounds, so a stretched image stays stretched
//  (on screen, and in the PDF Preview saves, which is drawn the same way).
//
//  Move tool: Snow Leopard's Preview had a Move tool, for dragging the page
//  or image around, as a toolbar button (with Text and Select) and in the
//  Tools menu. Mavericks' Preview still has it underneath, as tool mode 0 of
//  its PDF and image views, but only while Option-Space is held. Here it
//  becomes a tool again: "Move Tool" in the Tools menu above Text Selection,
//  and a Move button (Preview's own hand image, TB_grab) in the toolbar,
//  after Zoom by default. Choosing it sets the view's tool mode to 0; it
//  stays on, through other pages and images in the window, until another
//  tool is chosen (or the button is clicked again).
//
//  Every tool choice goes through -[PVToolController _selectRealToolWithTag:],
//  which leaves the Move tool first. It returns early when the tag is
//  already current, which is why the view's previous mode is restored
//  before it runs, not by it. While the Move tool is on, a view that Preview
//  gives another mode (a new page or image) is put back in mode 0, and the
//  tool it would have had is kept for when the Move tool is left.
//
//  Image cursor: PVIKImageView2 (the image view) keeps the current tool's
//  cursor (the crosshair of Rectangular Selection, the Move tool's hand, an
//  annotation's handles) in _cursor, set by -setCursorForContentView:, and
//  its -resetCursorRects gives that cursor to the whole view, scroll bars
//  included. Here the cursor goes to the image's scroll view as its document
//  cursor instead, as Preview's PDF view does with its own, and the image
//  view adds no cursor rect. NSClipView keeps a document cursor to the part
//  of the clip view that is showing, without the overlay scroll bars that
//  are shown over it, so legacy and overlay scroll bars alike, and the
//  corner between legacy ones, get the arrow.
//
//  Find: the search field's magnifier offers Any Word (Preview's search)
//  and Exact Match (one literal phrase, trimmed at either end). Exact Match
//  scans page text on Preview's search worker and supplies its normal results
//  UI with matching pages and a literal pattern for highlights/navigation.
//

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <CoreServices/CoreServices.h>
#import "PDFSecurityR6.h"
#import "ZKSwizzle.h"

extern CFDictionaryRef _QLCopyPluginMapping(void);    // QuickLook (private): type -> generator

static NSString *const kPreviewIdentifier = @"com.apple.Preview";

// The types Preview opens through QuickLook: those with a generator of their
// own, among the extensions' types and these identifiers.
static NSSet *PreviewPlusTypes(void)
{
    static NSSet *types;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableSet *candidates = [NSMutableSet setWithObjects:@"net.daringfireball.markdown", @"public.svg-image", nil];
        for (NSString *extension in @[ @"md", @"markdown", @"svg" ]) {
            NSString *uti = CFBridgingRelease(UTTypeCreatePreferredIdentifierForTag(kUTTagClassFilenameExtension, (CFStringRef)extension, NULL));
            if (uti) [candidates addObject:uti];
        }
        NSDictionary *generators = CFBridgingRelease(_QLCopyPluginMapping());
        NSMutableSet *found = [NSMutableSet set];
        for (NSString *uti in candidates)
            if (generators[uti]) [found addObject:uti];
        types = [found copy];
    });
    return types;
}

#pragma mark - Opening

@interface PreviewPlus_PVDocumentController : NSObject
@end

@implementation PreviewPlus_PVDocumentController

- (id)init
{
    self = ZKOrig(id);
    NSSet *types = PreviewPlusTypes();
    if (self && [types count]) {
        for (NSString *name in @[ @"_readableQuickLookTypes", @"_allReadableTypes" ]) {
            NSSet **ivar = &ZKHookIvar(self, NSSet *, [name UTF8String]);
            NSSet *old = *ivar;
            *ivar = [[old setByAddingObjectsFromSet:types] retain];
            [old release];
        }
    }
    return self;
}

@end

#pragma mark - Default application

// A handler is only set when it isn't Preview already: changing one on 10.9
// can make LaunchServices rewrite its preferences without the apps set to
// open in 32-bit mode (see ArchiveUtilityPlus), so this happens only the
// first time Preview runs after installing (or after a generator was
// installed), or after a handler was changed.
static void PreviewPlusSetDefaultHandlers(void)
{
    for (NSString *uti in PreviewPlusTypes()) {
        CFStringRef current = LSCopyDefaultRoleHandlerForContentType((CFStringRef)uti, kLSRolesViewer);
        BOOL already = current && CFStringCompare(current, (CFStringRef)kPreviewIdentifier, kCFCompareCaseInsensitive) == kCFCompareEqualTo;
        if (current) CFRelease(current);
        if (!already) LSSetDefaultRoleHandlerForContentType((CFStringRef)uti, kLSRolesViewer | kLSRolesEditor, (CFStringRef)kPreviewIdentifier);
    }
}

#pragma mark - Resizing

@interface NSObject (PreviewPlusPreview)
- (id)pdfAnnotation;
- (BOOL)isRotated90;
- (double)scale;
@end

// Set while a Shift-drag resizes an image stamp.
static BOOL PreviewPlusFreeResize;

@interface PreviewPlus_PVAnnotation : NSObject
@end

@implementation PreviewPlus_PVAnnotation

- (BOOL)requiresFixedAspectRatio
{
    if (PreviewPlusFreeResize) return NO;
    return ZKOrig(BOOL);
}

- (unsigned long long)resizeByMovingHandle:(unsigned long long)handle withModifiers:(unsigned long long)modifiers toPoint:(CGPoint)point inView:(id)view
{
    static Class imageStamp;
    if (!imageStamp) imageStamp = NSClassFromString(@"PVPDFAnnotationImageStamp");
    if (!(modifiers & NSShiftKeyMask) || PreviewPlusFreeResize || ![[self pdfAnnotation] isKindOfClass:imageStamp])
        return ZKOrig(unsigned long long, handle, modifiers, point, view);

    PreviewPlusFreeResize = YES;
    unsigned long long result = ZKOrig(unsigned long long, handle, modifiers & ~(unsigned long long)NSShiftKeyMask, point, view);
    PreviewPlusFreeResize = NO;
    return result;
}

@end

@interface PreviewPlus_PVPDFAnnotationImageStamp : NSObject
@end

@implementation PreviewPlus_PVPDFAnnotationImageStamp

- (void)drawWithContext:(CGContextRef)context zoomFactor:(double)zoomFactor
{
    CGImageRef image = ZKHookIvar(self, CGImageRef, "_image");
    if (!image || !context) {
        ZKOrig(void, context, zoomFactor);
        return;
    }

    // Preview draws the image (EXIF-oriented) from the origin, scale times its
    // pixel size on both axes; scale fits its width to the bounds (to their
    // height, when the orientation turns it 90 degrees).
    NSRect bounds = ((NSRect (*)(id, SEL))objc_msgSend_stret)(self, @selector(bounds));
    double scale = [self scale];
    double width = CGImageGetWidth(image) * scale, height = CGImageGetHeight(image) * scale;
    if ([self isRotated90]) { double t = width; width = height; height = t; }
    double sx = bounds.size.width / width, sy = bounds.size.height / height;

    if (!(width > 0 && height > 0) || (fabs(sx - 1) < 1e-6 && fabs(sy - 1) < 1e-6)) {
        ZKOrig(void, context, zoomFactor);
        return;
    }
    CGContextSaveGState(context);
    CGContextScaleCTM(context, sx, sy);
    ZKOrig(void, context, zoomFactor);
    CGContextRestoreGState(context);
}

@end

#pragma mark - Find

static char kExactMatchKey, kPhraseKey;
// Only used during synchronous query construction. Each query keeps its own
// phrase, so changing modes cannot change a search already running elsewhere.
static __thread BOOL PreviewPlusCreatingPhraseQuery;

@interface NSObject (PreviewPlusFind)
- (void)performSearch:(NSString *)string;
- (void)startAsyncSearchQuery:(NSString *)string ofKind:(NSUInteger)kind;
- (id)searchField;
- (id)rawQuery;
- (void)setRawQuery:(NSString *)string;
- (BOOL)isCanceled;
- (BOOL)isPDFContainer;
- (id)pdfDocument;
- (void)waitUntilQuickLookDocumentIsLoaded;
- (id)quickLookDocument;
- (NSUInteger)numberOfPages;
- (NSString *)stringForPage:(NSUInteger)page;
- (NSUInteger)pageCount;
- (id)pageAtIndex:(NSUInteger)page;
- (void)setContainer:(id)container;
- (void)setPageIndex:(NSUInteger)page;
- (void)setRelevanceScore:(double)score;
- (void)textSearchQuery:(id)query foundResults:(NSArray *)results isDone:(BOOL)done;
- (void)clearResults;
- (NSUInteger)displayMode;
- (void)setSearchStrings:(NSArray *)strings;
- (void)setCurrentSelection:(id)selection;
- (void)enableFindNextPrevControl:(BOOL)enabled;
@end

static BOOL PreviewPlusExactMatch(id controller)
{
    return [objc_getAssociatedObject(controller, &kExactMatchKey) boolValue];
}

static NSString *PreviewPlusTrimmedPhrase(NSString *string)
{
    return [string stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

// Annotation searches use a separate filter, with no asynchronous text query.
// Keep the phrase together here too, including when switching to Notes view.
static void PreviewPlusUpdateAnnotationSearch(id controller)
{
    if (!PreviewPlusExactMatch(controller) || [ZKHookIvar(controller, id, "_searchResultsController") displayMode] != 2) return;
    NSString *phrase = PreviewPlusTrimmedPhrase(ZKHookIvar(controller, NSString *, "_lastSearchQuery"));
    [ZKHookIvar(controller, id, "_annotationsSidebarController") setSearchStrings:[phrase length] ? @[ phrase ] : nil];
}

static void PreviewPlusSetupFindMenu(id controller, NSSearchField *field)
{
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    NSBundle *plugin = [NSBundle bundleForClass:NSClassFromString(@"PreviewPlus")];
    NSArray *titles = @[
        [plugin localizedStringForKey:@"Any Word" value:@"Any Word" table:nil] ?: @"Any Word",
        [plugin localizedStringForKey:@"Exact Match" value:@"Exact Match" table:nil] ?: @"Exact Match"
    ];
    for (NSUInteger i = 0; i < [titles count]; ++i) {
        NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle:titles[i]
            action:@selector(previewPlusFindMode:) keyEquivalent:@""] autorelease];
        [item setTarget:controller];
        [item setTag:i];
        [item setState:PreviewPlusExactMatch(controller) == (BOOL)i ? NSOnState : NSOffState];
        [menu addItem:item];
    }
    // NSSearchFieldCell supplies the arrow, hit testing and popup behavior,
    // including its normal keyboard and accessibility support.
    [[field cell] setSearchMenuTemplate:menu];
}

static void PreviewPlusDeliverPhraseResults(id query, NSMutableArray *results, BOOL done)
{
    dispatch_sync(dispatch_get_main_queue(), ^{
        if (![query isCanceled])
            [[query delegate] textSearchQuery:query foundResults:results isDone:done];
    });
    [results removeAllObjects];
}

@interface PreviewPlus_PVTextSearchQuery : NSObject
@end

@implementation PreviewPlus_PVTextSearchQuery

- (id)initWithString:(NSString *)string searchBasis:(NSUInteger)basis
{
    BOOL exact = PreviewPlusCreatingPhraseQuery;
    // A neutral query initializes Preview's SearchKit reference without
    // interpreting quotes, wildcards or Boolean operators in the phrase.
    self = ZKOrig(id, exact ? @"*" : string, basis);
    if (self && exact) {
        NSString *phrase = PreviewPlusTrimmedPhrase(string);
        objc_setAssociatedObject(self, &kPhraseKey, phrase, OBJC_ASSOCIATION_COPY_NONATOMIC);
        [self setRawQuery:string];
    }
    return self;
}

- (NSArray *)termsArray
{
    NSString *phrase = objc_getAssociatedObject(self, &kPhraseKey);
    return phrase ? ([phrase length] ? @[ phrase ] : @[]) : ZKOrig(NSArray *);
}

- (NSString *)patternForMatchingTerms
{
    NSString *phrase = objc_getAssociatedObject(self, &kPhraseKey);
    if (!phrase) return ZKOrig(NSString *);
    // Match canonically equivalent accents in both PDF and QuickLook text,
    // without changing whitespace or interpreting punctuation as a pattern.
    NSMutableString *pattern = [NSMutableString string];
    [phrase enumerateSubstringsInRange:NSMakeRange(0, [phrase length])
        options:NSStringEnumerationByComposedCharacterSequences
        usingBlock:^(NSString *substring, NSRange range, NSRange enclosingRange, BOOL *stop) {
            NSString *composed = [substring precomposedStringWithCanonicalMapping];
            NSString *decomposed = [substring decomposedStringWithCanonicalMapping];
            NSString *escaped = [NSRegularExpression escapedPatternForString:composed];
            if ([composed isEqualToString:decomposed]) [pattern appendString:escaped];
            else [pattern appendFormat:@"(?:%@|%@)", escaped, [NSRegularExpression escapedPatternForString:decomposed]];
        }];
    return pattern;
}

- (void)_searchContainer:(id)container usingIndex:(id)index
{
    NSString *phrase = objc_getAssociatedObject(self, &kPhraseKey);
    if (!phrase) {
        ZKOrig(void, container, index);
        return;
    }

    // SearchKit indexes words, so it cannot reliably find literal punctuation
    // or exact spacing. Scan pages on Preview's existing search worker, then
    // feed its normal results UI, counts, highlights and next/previous actions.
    BOOL pdf = [container isPDFContainer];
    if (!pdf) [container waitUntilQuickLookDocumentIsLoaded];
    id document = pdf ? [container pdfDocument] : [container quickLookDocument];
    NSUInteger pages = pdf ? [document pageCount] : [document numberOfPages];
    NSRegularExpression *expression = [NSRegularExpression regularExpressionWithPattern:
        [self patternForMatchingTerms] options:NSRegularExpressionCaseInsensitive error:NULL];
    NSMutableArray *results = [NSMutableArray array];
    for (NSUInteger page = 0; page < pages && ![self isCanceled] && [phrase length]; ++page) {
        @autoreleasepool {
            NSString *text = pdf ? [[document pageAtIndex:page] string] : [document stringForPage:page];
            if (text && [expression firstMatchInString:text options:0 range:NSMakeRange(0, [text length])]) {
                id item = [[[NSClassFromString(@"PVTextSearchQueryItem") alloc] init] autorelease];
                [item setContainer:container];
                [item setPageIndex:page];
                [item setRelevanceScore:1.0];
                [results addObject:item];
            }
        }
        if ([results count] == 64) PreviewPlusDeliverPhraseResults(self, results, NO);
    }
    // Completion also matters when no page matched, or the final batch was
    // exactly full: the UI must be told that no more results are coming.
    PreviewPlusDeliverPhraseResults(self, results, YES);
}

@end

#pragma mark - Move tool

static NSString *const kMoveToolbarIdentifier = @"move";
static const NSInteger kMoveToolMode = 0;        // the views' scroll mode
static const NSInteger kTextSelectionTag = 800;  // Tools > Text Selection
static char kMoveActiveKey, kSavedModeKey;

@interface NSObject (PreviewPlusTools)
- (id)contentView;
- (NSInteger)toolMode;
- (void)setToolMode:(NSInteger)mode;
- (NSInteger)defaultToolMode;
- (void)_selectRealToolWithTag:(NSInteger)tag;
- (void)updateCursorForContentView:(NSEvent *)event;
- (id)initWithIdentifier:(NSString *)identifier tag:(NSInteger)tag itemProperties:(NSDictionary *)properties;
- (void)setSelected:(BOOL)selected forSegment:(NSInteger)segment;
@end

// The PDF and image views, the ones with the Move tool.
static BOOL PreviewPlusViewHasMoveTool(id view)
{
    static Class pdfView, imageView;
    if (!pdfView) {
        pdfView = NSClassFromString(@"PVPDFView");
        imageView = NSClassFromString(@"PVIKImageView2");
    }
    return view && ([view isKindOfClass:pdfView] || [view isKindOfClass:imageView]);
}

static BOOL PreviewPlusMoveFlag(id windowController)
{
    return [objc_getAssociatedObject(windowController, &kMoveActiveKey) boolValue];
}

static void PreviewPlusSetMoveFlag(id windowController, BOOL on)
{
    objc_setAssociatedObject(windowController, &kMoveActiveKey, on ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// Whether the window's Move tool is on: chosen, and its view in mode 0.
static BOOL PreviewPlusMoveActive(id windowController)
{
    if (!PreviewPlusMoveFlag(windowController)) return NO;
    id view = [windowController contentView];
    return PreviewPlusViewHasMoveTool(view) && [view toolMode] == kMoveToolMode;
}

static void PreviewPlusUpdateCursor(id view)
{
    if ([view respondsToSelector:@selector(updateCursorForContentView:)])
        [view updateCursorForContentView:[NSApp currentEvent]];
}

// Updates the toolbars and the edit toolbar as Preview does after a tool
// change (the edit toolbar listens for PVUpdateToolUINotification).
static void PreviewPlusToolChanged(id windowController)
{
    [[NSNotificationCenter defaultCenter] postNotificationName:@"PVUpdateToolUINotification" object:[windowController valueForKey:@"toolController"]];
    [[[windowController window] toolbar] validateVisibleItems];
}

// Set while the view's own mode is being put back.
static BOOL PreviewPlusRestoringMode;

// Leaves the Move tool: the view gets back the mode it had (or would have
// had) before.
static void PreviewPlusLeaveMoveTool(id windowController)
{
    if (!PreviewPlusMoveFlag(windowController)) return;
    PreviewPlusSetMoveFlag(windowController, NO);
    id view = [windowController contentView];
    NSNumber *saved = objc_getAssociatedObject(view, &kSavedModeKey);
    objc_setAssociatedObject(view, &kSavedModeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!PreviewPlusViewHasMoveTool(view) || [view toolMode] != kMoveToolMode) return;
    PreviewPlusRestoringMode = YES;
    [view setToolMode:saved ? [saved integerValue] : [view defaultToolMode]];
    PreviewPlusRestoringMode = NO;
    PreviewPlusUpdateCursor(view);
    PreviewPlusToolChanged(windowController);
}

static void PreviewPlusEnterMoveTool(id windowController)
{
    id view = [windowController contentView];
    if (!PreviewPlusViewHasMoveTool(view)) return;
    if ([view toolMode] != kMoveToolMode)
        objc_setAssociatedObject(view, &kSavedModeKey, @([view toolMode]), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    PreviewPlusSetMoveFlag(windowController, YES);
    [view setToolMode:kMoveToolMode];
    PreviewPlusUpdateCursor(view);
    PreviewPlusToolChanged(windowController);
}

@interface PreviewPlus_PVWindowController : NSWindowController
@end

@implementation PreviewPlus_PVWindowController

- (void)setupSearchField:(NSSearchField *)field
{
    ZKOrig(void, field);
    PreviewPlusSetupFindMenu(self, field);
}

- (void)previewPlusFindMode:(NSMenuItem *)sender
{
    BOOL exact = [sender tag] == 1;
    if (PreviewPlusExactMatch(self) == exact) return;
    objc_setAssociatedObject(self, &kExactMatchKey, exact ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // Drop the word-search refinement cache when the same text is searched
    // under a different interpretation.
    [ZKHookIvar(self, id, "_searchResultsController") clearResults];
    NSString *string = [[self searchField] stringValue];
    [self performSearch:exact ? PreviewPlusTrimmedPhrase(string) : string];
}

- (void)startAsyncSearchQuery:(NSString *)string ofKind:(NSUInteger)kind
{
    BOOL previous = PreviewPlusCreatingPhraseQuery;
    PreviewPlusCreatingPhraseQuery = PreviewPlusExactMatch(self);
    @try {
        ZKOrig(void, string, kind);
    } @finally {
        PreviewPlusCreatingPhraseQuery = previous;
    }
}

- (void)performSearch:(NSString *)string
{
    // Preview clears the yellow highlights here, but leaves the focused PDF
    // selection and Next/Previous's cached matches behind. With no new match,
    // nothing replaces them. Invalidate both before starting either search
    // mode; leave ordinary text selections alone when no search match owns
    // the selection.
    NSArray **matches = &ZKHookIvar(self, NSArray *, "_searchResultSelections");
    if ([*matches count] && ZKHookIvar(self, NSInteger, "_contentViewKind") == 2)
        [ZKHookIvar(self, id, "_pdfView") setCurrentSelection:nil];
    [*matches release];
    *matches = nil;
    ZKHookIvar(self, NSInteger, "_searchResultCurrentIndex") = 0;
    [ZKHookIvar(self, id, "_searchBannerViewController") enableFindNextPrevControl:NO];
    ZKOrig(void, PreviewPlusExactMatch(self) ? PreviewPlusTrimmedPhrase(string) : string);
}

- (void)_reallyPerformSearch:(NSString *)string
{
    ZKOrig(void, string);
    PreviewPlusUpdateAnnotationSearch(self);
}

- (void)refreshSearchResultsForDisplayMode:(NSUInteger)mode
{
    ZKOrig(void, mode);
    PreviewPlusUpdateAnnotationSearch(self);
}

- (void)previewPlusMoveTool:(id)sender
{
    if (PreviewPlusMoveActive(self)) PreviewPlusLeaveMoveTool(self);
    else PreviewPlusEnterMoveTool(self);
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    if ([item action] == @selector(previewPlusFindMode:)) {
        [item setState:PreviewPlusExactMatch(self) == ([item tag] == 1) ? NSOnState : NSOffState];
        return YES;
    }
    if ([item action] == @selector(previewPlusMoveTool:)) {
        [item setState:PreviewPlusMoveActive(self) ? NSOnState : NSOffState];
        return PreviewPlusViewHasMoveTool([self contentView]);
    }
    BOOL result = ZKOrig(BOOL, item);
    if ([item action] == @selector(pickToolFromSenderTag:) && PreviewPlusMoveActive(self) && [item state] == NSOnState)
        [item setState:NSOffState];
    return result;
}

// Toolbar items are validated a segment at a time, each through a stand-in
// item, so the Move button's own item is found to show whether it is on.
- (BOOL)validateToolbarItem:(NSToolbarItem *)item
{
    if ([item action] != @selector(previewPlusMoveTool:)) return ZKOrig(BOOL, item);
    BOOL active = PreviewPlusMoveActive(self);
    for (NSToolbarItem *button in [[[self window] toolbar] items])
        if ([[button itemIdentifier] isEqualToString:kMoveToolbarIdentifier] && [button respondsToSelector:@selector(setSelected:forSegment:)])
            [(id)button setSelected:active forSegment:0];
    return PreviewPlusViewHasMoveTool([self contentView]);
}

- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar
{
    NSArray *items = ZKOrig(NSArray *, toolbar);
    if ([items containsObject:kMoveToolbarIdentifier]) return items;
    NSMutableArray *result = [[items mutableCopy] autorelease];
    NSUInteger zoom = [result indexOfObject:@"zoom_to_fit"];
    [result insertObject:kMoveToolbarIdentifier atIndex:zoom == NSNotFound ? 0 : zoom + 1];
    return result;
}

- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar
{
    NSArray *items = ZKOrig(NSArray *, toolbar);
    if ([items containsObject:kMoveToolbarIdentifier]) return items;
    NSMutableArray *result = [[items mutableCopy] autorelease];
    NSUInteger zoom = [result indexOfObject:@"zoom"];
    [result insertObject:kMoveToolbarIdentifier atIndex:zoom == NSNotFound ? 0 : zoom + 1];
    return result;
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSString *)identifier willBeInsertedIntoToolbar:(BOOL)flag
{
    if (![identifier isEqualToString:kMoveToolbarIdentifier])
        return ZKOrig(NSToolbarItem *, toolbar, identifier, flag);

    // Made like Preview's own selection tool button, from the same kind of
    // description CommonToolbar.proplist holds.
    NSDictionary *properties = @{
        @"AXDescription": @"Move",
        @"action": @"previewPlusMoveTool:",
        @"class": @"PVSegmentedToolbarItem",
        @"identifier": kMoveToolbarIdentifier,
        @"label": @"Move",
        @"menuFormRep": @{ @"action": @"previewPlusMoveTool:", @"title": @"Move" },
        @"segments": @[ @{
            @"AXDescription": @"Move",
            @"action": @"previewPlusMoveTool:",
            @"identifier": @"move_segment",
            @"image": @"TB_grab",
            @"tag": @"0",
            @"toolTip": @"Move",
        } ],
        @"tag": @"0",
        @"toolTip": @"Move",
        @"trackingMode": @"1",
    };
    return [[[NSClassFromString(@"PVSegmentedToolbarItem") alloc] initWithIdentifier:identifier tag:0 itemProperties:properties] autorelease];
}

@end

@interface PreviewPlus_PVToolController : NSObject
@end

@implementation PreviewPlus_PVToolController

- (void)_selectRealToolWithTag:(NSInteger)tag
{
    PreviewPlusLeaveMoveTool([self valueForKey:@"windowController"]);
    ZKOrig(void, tag);
}

// Shows the current tool's button (the selection tool's, or one in the edit
// toolbar) as chosen; while the Move tool is on, none is.
- (BOOL)validateSender:(id)sender
{
    BOOL result = ZKOrig(BOOL, sender);
    if ([sender isKindOfClass:[NSSegmentedControl class]] && PreviewPlusMoveActive([self valueForKey:@"windowController"]))
        for (NSInteger i = 0; i < [sender segmentCount]; i++) [sender setSelected:NO forSegment:i];
    return result;
}

@end

// While the Move tool is on, a mode Preview gives the view is kept for later
// and the view stays in mode 0.
static NSInteger PreviewPlusModeForView(id view, NSInteger mode)
{
    if (PreviewPlusRestoringMode || mode == kMoveToolMode) return mode;
    id windowController = [[view window] windowController];
    if (!windowController || !PreviewPlusMoveFlag(windowController) || [windowController contentView] != view) return mode;
    objc_setAssociatedObject(view, &kSavedModeKey, @(mode), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return kMoveToolMode;
}

@interface PreviewPlus_PVPDFView : NSView
@end

@implementation PreviewPlus_PVPDFView

- (void)setToolMode:(NSInteger)mode
{
    ZKOrig(void, PreviewPlusModeForView(self, mode));
}

@end

@interface NSObject (PreviewPlusImageCursor)
- (NSScrollView *)scrollView;
@end

// The image view's scroll view (IKImageView2's), which shows the image.
static NSScrollView *PreviewPlusImageScrollView(NSView *view)
{
    NSScrollView *scrollView = [view respondsToSelector:@selector(scrollView)] ? [(id)view scrollView] : nil;
    return [scrollView isKindOfClass:[NSScrollView class]] && [scrollView isDescendantOf:view] ? scrollView : nil;
}

@interface PreviewPlus_PVIKImageView2 : NSView
@end

@implementation PreviewPlus_PVIKImageView2

- (void)setToolMode:(NSInteger)mode
{
    ZKOrig(void, PreviewPlusModeForView(self, mode));
}

// The tool's cursor covers the image, not the scroll bars (see the top of
// this file).
- (void)setCursorForContentView:(NSCursor *)cursor
{
    ZKOrig(void, cursor);
    [PreviewPlusImageScrollView(self) setDocumentCursor:cursor];
}

- (void)resetCursorRects
{
    if (!PreviewPlusImageScrollView(self)) ZKOrig(void);
}

@end

// "Move Tool" in the Tools menu, above Text Selection (the menu's own tool
// items are found by their tool tags, whatever their titles' language).
static void PreviewPlusAddMoveToolMenuItem(void)
{
    for (NSMenuItem *top in [[NSApp mainMenu] itemArray]) {
        NSMenu *menu = [top submenu];
        for (NSMenuItem *item in [menu itemArray]) {
            if ([item action] != @selector(pickToolFromSenderTag:) || [item tag] != kTextSelectionTag) continue;
            NSMenuItem *move = [[[NSMenuItem alloc] initWithTitle:@"Move Tool" action:@selector(previewPlusMoveTool:) keyEquivalent:@""] autorelease];
            [menu insertItem:move atIndex:[menu indexOfItem:item]];
            return;
        }
    }
    NSLog(@"PreviewPlus: Tools > Text Selection not found; no Move Tool menu item");
}

#pragma mark -

@interface PreviewPlus : NSObject
@end

@implementation PreviewPlus

+ (void)appDidFinishLaunching:(NSNotification *)note
{
    PreviewPlusAddMoveToolMenuItem();
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0), ^{
        PreviewPlusSetDefaultHandlers();
    });
}

+ (void)load
{
    PreviewPlusInstallPDFSecurityR6Hook();
    ZKSwizzle(PreviewPlus_PVDocumentController, PVDocumentController);
    ZKSwizzle(PreviewPlus_PVAnnotation, PVAnnotation);
    ZKSwizzle(PreviewPlus_PVPDFAnnotationImageStamp, PVPDFAnnotationImageStamp);
    ZKSwizzle(PreviewPlus_PVWindowController, PVWindowController);
    ZKSwizzle(PreviewPlus_PVToolController, PVToolController);
    ZKSwizzle(PreviewPlus_PVPDFView, PVPDFView);
    ZKSwizzle(PreviewPlus_PVIKImageView2, PVIKImageView2);
    ZKSwizzle(PreviewPlus_PVTextSearchQuery, PVTextSearchQuery);
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(appDidFinishLaunching:)
                                                 name:NSApplicationDidFinishLaunchingNotification object:nil];
}

@end
