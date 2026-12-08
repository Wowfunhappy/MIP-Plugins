#import <AppKit/AppKit.h>
#import <Quartz/Quartz.h>
#import <CoreText/CoreText.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <dlfcn.h>
#include <assert.h>

@interface NSObject (PreviewFindTests)
- (void)setupSearchField:(NSSearchField *)field;
- (void)previewPlusFindMode:(id)sender;
- (void)startAsyncSearchQuery:(NSString *)string ofKind:(NSUInteger)kind;
- (id)initWithString:(NSString *)string searchBasis:(NSUInteger)basis;
- (NSArray *)termsArray;
- (NSString *)patternForMatchingTerms;
- (void)_searchContainer:(id)container usingIndex:(id)index;
- (void)setDelegate:(id)delegate;
- (void)setCanceled:(BOOL)canceled;
- (NSUInteger)pageIndex;
- (NSArray *)findStringsMatchingPattern:(NSString *)pattern withinSelection:(id)selection caseInsensitive:(BOOL)insensitive;
- (void)_reallyPerformSearch:(NSString *)string;
- (void)refreshSearchResultsForDisplayMode:(NSUInteger)mode;
- (void)clearHighlightedSearchResults;
- (BOOL)isCanceled;
- (void)doFindNext:(id)sender;
- (void)performSearch:(NSString *)string;
@end

static id capturedQuery;
static NSString *lastSearch;
static NSSearchField *searchField;
static id testContainer;
static BOOL throwOnStart;

static void CaptureStart(id self, SEL cmd)
{
    if (throwOnStart) [NSException raise:@"TestStartException" format:@"query construction"];
    [capturedQuery release];
    capturedQuery = [self retain];
}
static id TestSearchField(id self, SEL cmd) { return searchField; }
static id CurrentTestContainer(id self, SEL cmd) { return testContainer; }
static id TestContainers(id self, SEL cmd) { return @[testContainer]; }
static id NoWindow(id self, SEL cmd) { return nil; }
static void NoUI(id self, SEL cmd) {}
static NSInteger NotesView(id self, SEL cmd) { return 5; }
static void CaptureSearch(id self, SEL cmd, NSString *string)
{
    [lastSearch release];
    lastSearch = [string copy];
}

@interface TestDocument : NSObject
@property(copy) NSArray *texts;
@end
@implementation TestDocument
@synthesize texts;
- (NSUInteger)numberOfPages { return [texts count]; }
- (NSString *)stringForPage:(NSUInteger)page { return texts[page]; }
- (void)dealloc { [texts release]; [super dealloc]; }
@end

@interface TestContainer : NSObject
@property(retain) id document;
@property BOOL pdf;
@end
@implementation TestContainer
@synthesize document, pdf;
- (BOOL)isPDFContainer { return pdf; }
- (id)pdfDocument { return document; }
- (id)quickLookDocument { return document; }
- (void)waitUntilQuickLookDocumentIsLoaded {}
- (BOOL)isPDFDocumentLocked { return NO; }
- (void)dealloc { [document release]; [super dealloc]; }
@end

@interface TestSearchDelegate : NSObject
@property(retain) NSMutableArray *pages;
@property NSUInteger deliveries;
@property NSUInteger completions;
@end
@implementation TestSearchDelegate
@synthesize pages, deliveries, completions;
- (id)init { if ((self = [super init])) pages = [[NSMutableArray alloc] init]; return self; }
- (void)textSearchQuery:(id)query foundResults:(NSArray *)results isDone:(BOOL)done
{
    assert([NSThread isMainThread]);
    ++deliveries;
    if (done) ++completions;
    for (id result in results) [pages addObject:@([result pageIndex])];
}
- (void)dealloc { [pages release]; [super dealloc]; }
@end

@interface TestFindView : NSObject
@property(retain) id currentSelection;
@property(copy) NSArray *highlightedSelections;
@end
@implementation TestFindView
@synthesize currentSelection, highlightedSelections;
- (void)dealloc { [currentSelection release]; [highlightedSelections release]; [super dealloc]; }
@end

@interface TestFindBanner : NSObject
@property BOOL navigationEnabled;
@end
@implementation TestFindBanner
@synthesize navigationEnabled;
- (void)enableFindNextPrevControl:(BOOL)enabled { navigationEnabled = enabled; }
- (NSUInteger)searchResultsOrder { return 0; }
@end

static void SetIntegerIvar(id object, const char *name, NSInteger value)
{
    Ivar ivar = class_getInstanceVariable([object class], name);
    assert(ivar);
    *(NSInteger *)((char *)(void *)object + ivar_getOffset(ivar)) = value;
}

@interface TestSearchResults : NSObject
@property NSUInteger displayMode;
@end
@implementation TestSearchResults
@synthesize displayMode;
- (void)clearResults {}
- (void)setResultsSortOrder:(NSUInteger)order {}
@end

@interface TestAnnotationFilter : NSObject
@property(copy) NSArray *searchStrings;
@end
@implementation TestAnnotationFilter
@synthesize searchStrings;
- (void)dealloc { [searchStrings release]; [super dealloc]; }
@end

static NSArray *Scan(id query, TestContainer *container)
{
    TestSearchDelegate *delegate = [[[TestSearchDelegate alloc] init] autorelease];
    [query setDelegate:delegate];
    __block BOOL finished = NO;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            [query _searchContainer:container usingIndex:nil];
            dispatch_async(dispatch_get_main_queue(), ^{ finished = YES; });
        }
    });
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:15];
    while (!finished && [deadline timeIntervalSinceNow] > 0)
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    assert(finished);
    assert(delegate.completions == ([query isCanceled] ? 0 : 1));
    [query setDelegate:nil];
    return [[delegate.pages copy] autorelease];
}

static id Query(id controller, NSString *string)
{
    [controller startAsyncSearchQuery:string ofKind:0];
    assert(capturedQuery);
    return [[capturedQuery retain] autorelease];
}

static PDFDocument *MakePDF(NSArray *pages)
{
    NSMutableData *data = [NSMutableData data];
    CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData((CFMutableDataRef)data);
    CGRect mediaBox = CGRectMake(0, 0, 600, 800);
    CGContextRef context = CGPDFContextCreate(consumer, &mediaBox, NULL);
    CTFontRef font = CTFontCreateWithName(CFSTR("Courier"), 12, NULL);
    for (NSString *text in pages) {
        CGPDFContextBeginPage(context, NULL);
        NSAttributedString *string = [[[NSAttributedString alloc] initWithString:text
            attributes:@{(id)kCTFontAttributeName:(id)font}] autorelease];
        CTLineRef line = CTLineCreateWithAttributedString((CFAttributedStringRef)string);
        CGContextSetTextPosition(context, 30, 700);
        CTLineDraw(line, context);
        CFRelease(line);
        CGPDFContextEndPage(context);
    }
    CGPDFContextClose(context);
    CGContextRelease(context);
    CGDataConsumerRelease(consumer);
    CFRelease(font);
    return [[[PDFDocument alloc] initWithData:data] autorelease];
}

int main(int argc, const char **argv)
{
    @autoreleasepool {
        assert(argc >= 3);
        void *preview = dlopen(argv[1], RTLD_LAZY);
        if (!preview) { fprintf(stderr, "%s\n", dlerror()); return 1; }
        Class queryClass = NSClassFromString(@"PVTextSearchQuery");
        assert(queryClass);
        IMP stockClearHighlights = class_getMethodImplementation(NSClassFromString(@"PVWindowController"),
            @selector(clearHighlightedSearchResults));
        // Let the real query constructor run, and capture the result before it
        // starts asynchronous work or opens UI. Page scanning is tested below.
        Method start = class_getInstanceMethod(queryClass, @selector(startQuery));
        method_setImplementation(start, (IMP)CaptureStart);
        NSBundle *plugin = [NSBundle bundleWithPath:[NSString stringWithUTF8String:argv[2]]];
        assert([plugin load]);

        Class window = objc_allocateClassPair(NSClassFromString(@"PVWindowController"), "FindTestWindow", 0);
        class_addMethod(window, @selector(searchField), (IMP)TestSearchField, "@@:");
        class_addMethod(window, @selector(currentMediaContainer), (IMP)CurrentTestContainer, "@@:");
        class_addMethod(window, @selector(mediaContainers), (IMP)TestContainers, "@@:");
        class_addMethod(window, @selector(window), (IMP)NoWindow, "@@:");
        class_addMethod(window, @selector(searchBannerViewController), (IMP)NoWindow, "@@:");
        class_addMethod(window, @selector(clearHighlightedSearchResults), (IMP)NoUI, "v@:");
        class_addMethod(window, @selector(_setupSearchResultsControllerIfNecessary), (IMP)NoUI, "v@:");
        class_addMethod(window, @selector(_setupAnnotationsSidebarControllerIfNecessary), (IMP)NoUI, "v@:");
        class_addMethod(window, @selector(viewMode), (IMP)NotesView, "q@:");
        class_addMethod(window, @selector(performSearch:), (IMP)CaptureSearch, "v@:@");
        objc_registerClassPair(window);
        // Bypass document/window initialization: only search setup and query
        // construction run, with the real methods and ivar layout from Preview.
        id first = [window alloc], second = [window alloc];
        TestContainer *container = [[[TestContainer alloc] init] autorelease];
        TestDocument *document = [[[TestDocument alloc] init] autorelease];
        container.document = document;
        testContainer = container;
        searchField = [[[NSSearchField alloc] initWithFrame:NSMakeRect(0, 0, 200, 24)] autorelease];
        [searchField setStringValue:@"  dog  fox  "];
        [first setupSearchField:searchField];
        NSMenu *menu = [[searchField cell] searchMenuTemplate];
        assert([menu numberOfItems] == 2);
        NSMenuItem *normal = [menu itemAtIndex:0], *exact = [menu itemAtIndex:1];
        assert([[normal title] length] && [[exact title] length]);
        NSDictionary *environment = [[NSProcessInfo processInfo] environment];
        if (environment[@"PREVIEWPLUS_WORD_TITLE"])
            assert([[normal title] isEqual:environment[@"PREVIEWPLUS_WORD_TITLE"]]);
        if (environment[@"PREVIEWPLUS_EXACT_TITLE"])
            assert([[exact title] isEqual:environment[@"PREVIEWPLUS_EXACT_TITLE"]]);
        assert([normal state] == NSOnState && [exact state] == NSOffState);
        assert([exact target] == first);

        id baseline = Query(first, @"dog fox");
        NSString *baselinePattern = [[baseline patternForMatchingTerms] copy];
        [first previewPlusFindMode:exact];
        assert([lastSearch isEqualToString:@"dog  fox"]);
        [first validateMenuItem:normal]; [first validateMenuItem:exact];
        assert([normal state] == NSOffState && [exact state] == NSOnState);
        id phrase = Query(first, @"  dog  fox  ");
        assert([[phrase termsArray] isEqual:@[@"dog  fox"]]);
        assert([[phrase patternForMatchingTerms] isEqualToString:@"dog  fox"]);
        id other = Query(second, @"dog fox");
        assert([[other patternForMatchingTerms] isEqual:baselinePattern]);

        document.texts = @[@"dog fox", @"dog  fox", @"DOG  FOX", @"dog other fox", @"fox dog", @"dog\tfox"];
        assert(([Scan(phrase, container) isEqual:@[@1, @2]]));
        assert([Scan(Query(first, @" \t\n "), container) count] == 0);
        assert([Scan(Query(first, @"missing phrase"), container) count] == 0);
        document.texts = @[@"dog fox", @"dog\u00a0fox", @"dog\tfox", @"dog\nfox"];
        assert([Scan(Query(first, @"dog fox"), container) isEqual:@[@0]]);
        for (NSString *literal in @[@"a.b [c] (d) + ? ^ $ \\ *", @"\"quoted\"", @"“quoted”", @"AND OR NOT", @"!!!", @"café"]) {
            document.texts = @[literal, @"unrelated"];
            id query = Query(first, literal);
            assert([[query termsArray] isEqual:@[literal]]);
            assert([Scan(query, container) isEqual:@[@0]]);
        }
        document.texts = @[@"cafe\u0301"];
        assert([Scan(Query(first, @"café"), container) isEqual:@[@0]]);
        document.texts = [NSArray arrayWithObjects:@"dog", @"fox", nil];
        assert([Scan(Query(first, @"dog fox"), container) count] == 0);
        NSMutableArray *many = [NSMutableArray array];
        for (NSUInteger i = 0; i < 130; ++i) [many addObject:@"dog fox"];
        document.texts = many;
        id batch = Query(first, @"dog fox");
        assert([Scan(batch, container) count] == 130);
        [batch setCanceled:YES];
        assert([Scan(batch, container) count] == 0);
        document.texts = [many subarrayWithRange:NSMakeRange(0, 64)];
        assert([Scan(Query(first, @"dog fox"), container) count] == 64);
        document.texts = @[];
        assert([Scan(Query(first, @"dog fox"), container) count] == 0);

        PDFDocument *pdf = MakePDF(@[@"dog fox", @"dog  fox", @"DOG  FOX", @"dog other fox"]);
        assert([pdf pageCount] == 4);
        container.pdf = YES; container.document = pdf;
        // PDFKit extracts consecutive drawn spaces as one space in this
        // fixture. Match the extracted text, as the find UI does.
        id pdfPhrase = Query(first, @"dog fox");
        assert(([Scan(pdfPhrase, container) isEqual:@[@0, @1, @2]]));
        // Use Preview's actual PDF selection routine, which drives highlights
        // and Find Next/Previous, as well as our candidate-page scanner.
        NSArray *selections = [pdf findStringsMatchingPattern:[pdfPhrase patternForMatchingTerms]
            withinSelection:[pdf selectionForEntireDocument] caseInsensitive:YES];
        assert([selections count] == 3);
        for (PDFSelection *selection in selections)
            assert([[selection string] caseInsensitiveCompare:@"dog fox"] == NSOrderedSame);
        pdf = MakePDF(@[@"caf\u00e9", @"a.b [c]", @"aXb c"]);
        container.document = pdf;
        for (NSString *literal in @[@"caf\u00e9", @"a.b [c]"]) {
            id query = Query(first, literal);
            assert([Scan(query, container) count] == 1);
            assert([[pdf findStringsMatchingPattern:[query patternForMatchingTerms]
                withinSelection:[pdf selectionForEntireDocument] caseInsensitive:YES] count] == 1);
        }

        throwOnStart = YES;
        @try { Query(first, @"phrase"); assert(NO); }
        @catch (NSException *exception) { assert([[exception name] isEqual:@"TestStartException"]); }
        throwOnStart = NO;
        id independent = [[[queryClass alloc] initWithString:@"dog fox" searchBasis:0] autorelease];
        assert([[independent patternForMatchingTerms] isEqual:baselinePattern]);
        [first previewPlusFindMode:normal];
        assert([lastSearch isEqualToString:@"  dog  fox  "]);
        assert([[Query(first, @"dog fox") patternForMatchingTerms] isEqual:baselinePattern]);
        // Existing queries retain their semantics after the window changes.
        assert([[phrase patternForMatchingTerms] isEqualToString:@"dog  fox"]);
        // Exercise the real Notes-view search and view-switch methods, with
        // stand-ins for their UI outlets. They must pass one complete phrase
        // to the annotation filter, while the normal mode retains its split.
        TestSearchResults *results = [[[TestSearchResults alloc] init] autorelease];
        TestAnnotationFilter *annotations = [[[TestAnnotationFilter alloc] init] autorelease];
        object_setIvar(first, class_getInstanceVariable(window, "_searchResultsController"), results);
        object_setIvar(first, class_getInstanceVariable(window, "_annotationsSidebarController"), annotations);
        [first previewPlusFindMode:exact];
        [first _reallyPerformSearch:@"  dog  fox  "];
        assert([annotations.searchStrings isEqual:@[@"dog  fox"]]);
        [first refreshSearchResultsForDisplayMode:2];
        assert([annotations.searchStrings isEqual:@[@"dog  fox"]]);
        [first previewPlusFindMode:normal];
        [first _reallyPerformSearch:@"dog  fox"];
        assert(([annotations.searchStrings isEqual:@[@"dog", @"", @"fox"]]));

        // Reproduce stock Preview's incomplete cleanup, then exercise the
        // real performSearch: path with a selected match followed by no match.
        Class searchingWindow = objc_allocateClassPair(window, "FindTransitionTestWindow", 0);
        class_addMethod(searchingWindow, @selector(performSearch:), class_getMethodImplementation(
            NSClassFromString(@"PVWindowController"), @selector(performSearch:)), "v@:@");
        class_addMethod(searchingWindow, @selector(clearHighlightedSearchResults), stockClearHighlights, "v@:");
        class_addMethod(searchingWindow, @selector(setViewMode:), (IMP)NoUI, "v@:q");
        class_addMethod(searchingWindow, @selector(resetSearchCount), (IMP)NoUI, "v@:");
        class_addMethod(searchingWindow, @selector(synchronizeWindowTitleWithDocumentName), (IMP)NoUI, "v@:");
        class_addMethod(searchingWindow, @selector(currentUtilitySubview), (IMP)NoWindow, "@@:");
        objc_registerClassPair(searchingWindow);
        id transition = [searchingWindow alloc];
        TestFindView *view = [[[TestFindView alloc] init] autorelease];
        TestFindBanner *banner = [[[TestFindBanner alloc] init] autorelease];
        object_setIvar(transition, class_getInstanceVariable(searchingWindow, "_pdfView"), view);
        object_setIvar(transition, class_getInstanceVariable(searchingWindow, "_searchBannerViewController"), banner);
        object_setIvar(transition, class_getInstanceVariable(searchingWindow, "_searchResultsController"), results);
        SetIntegerIvar(transition, "_contentViewKind", 2);
        id oldSelection = [[pdf selectionForEntireDocument] copy];
        NSArray *oldMatches = @[oldSelection];
        view.currentSelection = oldSelection;
        view.highlightedSelections = oldMatches;
        object_setIvar(transition, class_getInstanceVariable(searchingWindow, "_searchResultSelections"), [oldMatches retain]);
        ((void (*)(id, SEL))stockClearHighlights)(transition, @selector(clearHighlightedSearchResults));
        assert(!view.highlightedSelections && view.currentSelection == oldSelection);
        assert(object_getIvar(transition, class_getInstanceVariable(searchingWindow, "_searchResultSelections")));
        for (NSUInteger mode = 0; mode < 2; ++mode) {
            NSMenuItem *choice = mode ? exact : normal;
            [transition previewPlusFindMode:choice];
            // Re-create the state left by the previous successful search.
            Ivar cache = class_getInstanceVariable(searchingWindow, "_searchResultSelections");
            [object_getIvar(transition, cache) release];
            object_setIvar(transition, cache, [oldMatches retain]);
            view.currentSelection = oldSelection;
            view.highlightedSelections = oldMatches;
            banner.navigationEnabled = YES;
            [transition performSearch:@"a phrase with no matches"];
            assert(!view.currentSelection && !view.highlightedSelections);
            assert(!object_getIvar(transition, cache));
            assert(!banner.navigationEnabled);
            [transition doFindNext:nil];
            assert(!view.currentSelection);
            // A user's ordinary text selection must survive a new search
            // when it was not backed by a cached search match.
            view.currentSelection = oldSelection;
            [transition performSearch:@""];
            assert(view.currentSelection == oldSelection);
        }
        [oldSelection release];
        [baselinePattern release];
        NSLog(@"PASS: menus, per-window modes, query isolation, literal whitespace/punctuation, Unicode, cancellation, batching, QuickLook pages, PDF pages, PDF highlights, annotation filtering and stale-match cleanup");
    }
    return 0;
}
