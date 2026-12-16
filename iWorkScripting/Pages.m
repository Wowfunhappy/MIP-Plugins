//
//  Pages.m
//  What is particular to Pages: the page and its margins, sections with
//  their headers and footers, the columns of the text, breaks, page number
//  fields, tables of contents, items made at, or moved to, a place in the
//  text, the page that some text is on, and the options of an ePub book.
//
//  A Pages document has one page size and one set of margins (TPDocumentRoot)
//  and one or more sections (TPSection, which is also the object scripts see
//  as a section). Each section has three page masters, for its first page,
//  its left pages and the rest; Pages 5 gives them all the same headers and
//  footers, and offers only to leave them off the first page. A header or
//  footer is three small text storages, for the left, the middle and the
//  right of the page.
//

#import "iWorkScripting.h"
#import "Text.h"

enum { IWSMarginLeft, IWSMarginRight, IWSMarginTop, IWSMarginBottom, IWSMarginHeader, IWSMarginFooter };
enum { IWSHeader, IWSFooter };
enum { IWSPageMasterFirst, IWSPageMasterEven, IWSPageMasterOdd };

#define IWSPageNumbersKey @"scriptPageNumbers"
#define IWSPageCountsKey  @"scriptPageCounts"
#define IWSDateFieldsKey  @"scriptDateFields"
#define IWSPlaceholderTextsKey @"scriptPlaceholderTexts"

#pragma mark - The document

@interface IWSPagesDocument : NSObject
@end

@implementation IWSPagesDocument

static void IWSSetPageSize(id document, CGSize size)
{
    if (size.width < 72 || size.height < 72 || size.width > 5184 || size.height > 5184) {
        IWSFail(errAECoercionFail, @"A page is from 72 to 5184 points wide and high.");
        return;
    }
    id root = [document documentRoot];
    IWSEnqueue(root, [[NSClassFromString(@"TPChangeDocumentPrinterOptionsCommand") alloc] initWithContext:[root context] pageSize:size paperID:nil]);
}

- (double)scriptPageWidth { return [[self documentRoot] pageSize].width; }
- (void)setScriptPageWidth:(double)width { IWSSetPageSize(self, CGSizeMake(width, [[self documentRoot] pageSize].height)); }

- (double)scriptPageHeight { return [[self documentRoot] pageSize].height; }
- (void)setScriptPageHeight:(double)height { IWSSetPageSize(self, CGSizeMake([[self documentRoot] pageSize].width, height)); }

static void IWSSetMargin(id document, int margin, double value)
{
    if (value < 0) {
        IWSFail(errAECoercionFail, @"A margin can’t be negative.");
        return;
    }
    id root = [document documentRoot];
    IWSEnqueue(root, [[NSClassFromString(@"TPChangeMarginCommand") alloc] initWithContext:[root context] margin:margin value:value coalesceable:NO]);
}

#define IWS_MARGIN(Name, Margin) \
    - (double)script##Name { return [[self documentRoot] valueForMargin:Margin]; } \
    - (void)setScript##Name:(double)value { IWSSetMargin(self, Margin, value); }

IWS_MARGIN(LeftMargin, IWSMarginLeft)
IWS_MARGIN(RightMargin, IWSMarginRight)
IWS_MARGIN(TopMargin, IWSMarginTop)
IWS_MARGIN(BottomMargin, IWSMarginBottom)
IWS_MARGIN(HeaderMargin, IWSMarginHeader)
IWS_MARGIN(FooterMargin, IWSMarginFooter)

// The command turns the headers or footers on if they are off and off if
// they are on, whatever it is told.
static void IWSShowHeaderFooter(id document, int type, BOOL visible)
{
    id root = [document documentRoot], settings = [root settings];
    if ((type == IWSHeader ? [settings hasHeaders] : [settings hasFooters]) == visible) return;
    IWSEnqueue(root, [[NSClassFromString(@"TPChangeHeaderFooterVisibilityCommand") alloc] initWithContext:[root context] type:type visible:visible coalesceable:NO]);
}

- (BOOL)scriptHeaderShowing { return [[[self documentRoot] settings] hasHeaders]; }
- (void)setScriptHeaderShowing:(BOOL)flag { IWSShowHeaderFooter(self, IWSHeader, flag); }

- (BOOL)scriptFooterShowing { return [[[self documentRoot] settings] hasFooters]; }
- (void)setScriptFooterShowing:(BOOL)flag { IWSShowHeaderFooter(self, IWSFooter, flag); }

// The Hyphenation and Ligatures checkboxes of the Document inspector: they
// turn both on or off for the whole document, whatever its paragraphs and
// characters say. (Off, nothing is hyphenated, and no ligatures are used.)
- (BOOL)scriptHyphenation { return [[[self documentRoot] settings] autoHyphenation]; }

- (void)setScriptHyphenation:(BOOL)flag
{
    id root = [self documentRoot];
    if ([[root settings] autoHyphenation] == flag) return;
    IWSEnqueue(root, [[NSClassFromString(@"TPDocumentHyphenationCommand") alloc] initWithDocumentRoot:root shouldHyphenate:flag]);
}

- (BOOL)scriptUseLigatures { return [[[self documentRoot] settings] useLigatures]; }

- (void)setScriptUseLigatures:(BOOL)flag
{
    id root = [self documentRoot];
    if ([[root settings] useLigatures] == flag) return;
    IWSEnqueue(root, [[NSClassFromString(@"TPDocumentLigaturesCommand") alloc] initWithDocumentRoot:root useLigatures:flag]);
}

// The Document Body checkbox of the Document inspector. Without body text a
// document is one of separate pages (each a section, to Pages). Turning the
// body off does what the checkbox does, short of asking first: the items
// anchored in the text are left floating where they are, the text is
// deleted, and the pages there were stay as empty pages.
- (void)setScriptHasBodyText:(BOOL)flag
{
    id root = [self documentRoot];
    if ([[root settings] hasBody] == flag) return;
    if (!flag) [[root paginatedPageController] layoutThroughPageIndex:NSIntegerMax];
    IWSPerformGrouped(root, ^{
        if (!flag) {
            if ([root isChangeTrackingEnabled] && ![root isChangeTrackingPaused]) {
                IWSEnqueue(root, [[NSClassFromString(@"TPPauseChangeTrackingCommand") alloc] initWithContext:[root context] paused:YES]);
            }
            id storage = [root bodyStorage];
            NSMutableSet *anchored = [NSMutableSet set];
            for (NSUInteger index = 0; index < [storage attachmentCount]; index++) {
                id attachment = [storage attachmentAtAttachmentIndex:index outCharIndex:NULL];
                if (![attachment isKindOfClass:NSClassFromString(@"TSWPDrawableAttachment")]) continue;
                if ([attachment isAnchored] && ![attachment isPartitioned]) [anchored addObject:[attachment drawable]];
            }
            if ([anchored count]) {
                IWSEnqueue(root, [[NSClassFromString(@"TPMoveDrawablesFloatingCommand") alloc] initWithDocumentRoot:root pageController:[root paginatedPageController] drawables:anchored changeSelection:NO]);
            }
            IWSEnqueue(root, [[NSClassFromString(@"TPConvertBodyTextForPageLayoutCommand") alloc] initWithDocument:root]);
            if ([[root changeSessionHistory] count]) {
                IWSEnqueue(root, [[NSClassFromString(@"TPTrackChangesCommand") alloc] initWithDocumentRoot:root trackChanges:NO]);
            }
        }
        IWSEnqueue(root, [[NSClassFromString(@"TPDocumentHasBodyCommand") alloc] initWithDocument:root enable:flag]);
    });
}

@end

#pragma mark - Items in the text

// A document's items, to iWork's scripting, are the ones that float on its
// pages and the ones that are anchored in the text and move with it. One
// that is inline, set in a line of the text like a big character, was left
// out, and couldn't be reached at all. They come after the others here, in
// the order they have in the text. (A table of contents is inline too, but
// is no item: it is an object of its own.)
@interface IWSPagesDocumentItems : NSObject
@end

@implementation IWSPagesDocumentItems

- (NSArray *)childInfos
{
    NSArray *infos = ZKOrig(NSArray *);
    id storage = [[self documentRoot] bodyStorage];
    NSMutableArray *inlineInfos = nil;
    for (NSUInteger index = 0; index < [storage attachmentCount]; index++) {
        id attachment = [storage attachmentAtAttachmentIndex:index outCharIndex:NULL];
        if (![attachment respondsToSelector:@selector(drawable)] || [attachment isKindOfClass:NSClassFromString(@"TSWPTOCAttachment")]) continue;
        id info = [attachment drawable];
        if (!info || ![info isInlineWithText] || [infos containsObject:info]) continue;
        if (!inlineInfos) inlineInfos = [NSMutableArray array];
        [inlineInfos addObject:info];
    }
    return inlineInfos ? [infos ?: @[] arrayByAddingObjectsFromArray:inlineInfos] : infos;
}

@end

static id IWSDocumentForRoot(id root)
{
    for (id document in [[NSDocumentController sharedDocumentController] documents]) {
        if ([document respondsToSelector:@selector(documentRoot)] && [document documentRoot] == root) return document;
    }
    return nil;
}

// The controller of the document's window, and the editor of the text that
// is being edited in it, if any.
static id IWSWindowCanvas(id document, id *textEditor)
{
    id page = [[document scriptAllPages] firstObject];
    id controller = page ? [document interactiveCanvasControllerForInfoProxy:page] : nil;
    *textEditor = nil;
    for (id editor in [[controller editorController] currentEditors]) {
        if ([editor isKindOfClass:NSClassFromString(@"TSWPEditingController")]) *textEditor = editor;
    }
    return controller;
}

// Some of iWork's commands leave what they changed selected, as they do
// when they come from a menu. What was selected before is selected again
// after them: the items, or the text, which moves along if the block puts
// text into the same storage before it, at location.
static void IWSKeepingSelection(id document, id storage, NSUInteger location, void (^block)(void))
{
    id textEditor = nil;
    id controller = IWSWindowCanvas(document, &textEditor);
    // The canvas editor edits the body text too; its selection is a text
    // selection with no range when items, or nothing, are selected.
    id editedStorage = [textEditor storage], textSelection = [textEditor selection];
    id canvasSelection = [[controller canvasEditor] selection];
    BOOL isText = editedStorage && [textSelection respondsToSelector:@selector(range)] && [textSelection range].location != NSNotFound;
    NSUInteger length = [storage length];
    block();
    if (isText) {
        NSRange range = [textSelection range];
        if (editedStorage == storage && location != NSNotFound && location <= range.location && [storage length] > length) {
            range.location += [storage length] - length;
            textSelection = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:range];
        }
        [controller setSelection:textSelection onModel:editedStorage withFlags:0];
    } else if ([[canvasSelection infos] count]) {
        [[controller canvasEditor] setSelectionToInfos:[canvasSelection infos]];
    } else if (canvasSelection) {
        [[controller canvasEditor] setSelection:canvasSelection];
    }
}

// The document's scripting object for a model object, as what it is
// ("table 2 of document 1" rather than "iWork item 5 of document 1").
static id IWSDocumentItem(id document, id info)
{
    for (NSString *key in @[@"scriptAllShapes", @"scriptAllTextItems", @"scriptAllLines", @"scriptAllImages", @"scriptAllGroups", @"scriptAllMovies", @"scriptAllAudioClips", @"scriptAllCharts", @"scriptAllTables", @"scriptAllItems"]) {
        if (![document respondsToSelector:NSSelectorFromString(key)]) continue;
        for (id proxy in [document valueForKey:key]) {
            if ([proxy info] == info) return proxy;
        }
    }
    return nil;
}

// An item that moves with the text and is put at a line of it goes to the
// top of the line, a point down from it. Pages lays a page out wrongly when
// such an item, with text wrapping around it, is level with the top of its
// line or less than a tenth of a point above it, and the line before holds
// an inline item too wide to sit beside it: the page is laid out with all of
// its text but drawn only down to that line, and the rest of the page's text
// is lost. ("Move with Text" on an item that was inserted inline puts it
// exactly there.)
static const double IWSAnchoredItemDrop = 1;

// Anchors an attachment at a character, with offsets from it.
static void IWSAnchorAttachment(id attachment, NSUInteger index, int hOffsetType, double hOffset, int vOffsetType, double vOffset)
{
    id storage = [attachment parentStorage];
    IWSEnqueue(IWSDocumentRoot(storage), [[NSClassFromString(@"TSWPAnchorAttachmentCommand") alloc] initWithStorage:storage attachment:attachment charIndex:index
        hOffsetType:hOffsetType hOffset:hOffset vOffsetType:vOffsetType vOffset:vOffset dolcContext:nil]);
}

static BOOL IWSInsertionLine(id root, NSUInteger index, NSUInteger *pageIndex, double *top, double *height, double *left, double *width);

// Where an item in the body text is on its page, as the Arrange inspector
// has it.
static BOOL IWSFrameOnPage(id info, NSUInteger *pageIndex, CGRect *frame)
{
    __block BOOL found = NO;
    IWSWithPageLayouts(info, ^BOOL(id layout, NSUInteger index, CGPoint pageOrigin) {
        id geometry = [layout inspectorGeometry];
        if (!geometry) return NO;
        *frame = [geometry frame];
        *pageIndex = index;
        found = YES;
        return YES;
    });
    return found;
}

// The layout puts an item that moves with the text its offset down from the
// baseline of its anchor's line, which is below the top of the line by as
// much as the text there rises. This gives an item the offsets that put its
// top (and its left side, unless that is NAN) at a place on its page, from
// where the layout has put it. (In a group of commands, where each is
// performed at once.)
static void IWSSetAnchoredOrigin(id info, double left, double top)
{
    id attachment = [info owningAttachmentNoRecurse];
    for (int round = 0; round < 4; round++) {
        NSUInteger pageIndex = NSNotFound, index = [attachment findCharIndex];
        CGRect frame;
        if (index == NSNotFound || ![attachment isAnchored] || !IWSFrameOnPage(info, &pageIndex, &frame)) return;
        double across = isnan(left) ? 0 : left - frame.origin.x, down = top - frame.origin.y;
        if (fabs(across) < 0.01 && fabs(down) < 0.01) return;
        IWSAnchorAttachment(attachment, index, [attachment hOffsetType], [attachment hOffset] + across, [attachment vOffsetType], [attachment vOffset] + down);
    }
}

// The anchor of an item at the start of a paragraph is a character of that
// paragraph, but it takes the look of the character before it, the end of
// the paragraph before, as typing there would: a heading's bold and size
// that make the first line taller. It takes that of the text after it.
static void IWSMatchAnchorToText(id attachment)
{
    id storage = [attachment parentStorage];
    NSUInteger index = [attachment findCharIndex], length = [storage length];
    if (index == NSNotFound || index == 0 || index + 1 >= length) return;
    unichar before = [[storage string] characterAtIndex:index - 1];
    if (before != '\n' && before != 0x2029) return;
    id style = [storage characterStyleAtCharIndex:index + 1 effectiveRange:NULL];
    if (style == [storage characterStyleAtCharIndex:index effectiveRange:NULL]) return;
    id selection = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:NSMakeRange(index, 1)];
    IWSEnqueue(IWSDocumentRoot(storage), [[NSClassFromString(@"TSWPCharacterStyleCommand") alloc] initWithStorage:storage selection:selection characterStyle:style]);
}

// An item that moves with the text goes to the top of the line of its
// anchor, a point down from it (IWSAnchoredItemDrop).
static void IWSDropToAnchorLine(id info)
{
    id attachment = [info owningAttachmentNoRecurse];
    NSUInteger index = [attachment findCharIndex], pageIndex = NSNotFound;
    double top = 0, left = 0, width = 0;
    if (index == NSNotFound || ![attachment isAnchored]) return;
    IWSMatchAnchorToText(attachment);
    if (!IWSInsertionLine(IWSDocumentRoot(info), index, &pageIndex, &top, NULL, &left, &width)) return;
    IWSSetAnchoredOrigin(info, NAN, top + IWSAnchoredItemDrop);
}

// How an item sits in the text: where the Arrange inspector has Stay on Page
// and Move with Text, and Text Wrap with its Inline with Text.
@interface IWSPagesItem : NSObject
@end

@implementation IWSPagesItem

enum { IWSPlacementFixed = 'fixd', IWSPlacementMoving = 'move', IWSPlacementInline = 'inli' };

// Set while an item is being made for a place in the text: its placement
// waits until the item exists, or iWork would first anchor it where it saw
// fit.
static BOOL IWSPlacementDeferred;
enum { IWSWrapAutomatic, IWSWrapAround, IWSWrapAboveAndBelow, IWSWrapInline, IWSWrapNone };

static const unsigned int IWSWrapCodes[] = { IWSWrapAutomatic, 'wAut', IWSWrapAround, 'wArd', IWSWrapAboveAndBelow, 'wAbB', IWSWrapNone, 'wNon', IWSWrapInline, 'wNon' };

// The canvas editor changes the placement and wrap of the infos it is given;
// they needn't be selected.
static id IWSPagesCanvasEditor(id proxy)
{
    id editor = [[[proxy container] interactiveCanvasControllerForInfoProxy:proxy] canvasEditor];
    return [editor respondsToSelector:@selector(setObjectPlacementType:forInfos:)] ? editor : nil;
}

- (FourCharCode)scriptPlacement
{
    id info = [self info];
    if ([info isInlineWithText]) return IWSPlacementInline;
    return [info isAnchoredToText] ? IWSPlacementMoving : IWSPlacementFixed;
}

- (void)setScriptPlacement:(FourCharCode)placement
{
    id info = [self info], editor = IWSPagesCanvasEditor(self);
    NSArray *infos = @[info];
    if (IWSPlacementDeferred || placement == [self scriptPlacement]) return;
    // Move with Text, for a table, is inline: text doesn't wrap around a
    // table that isn't fixed to its page.
    if (placement == IWSPlacementMoving && [info isKindOfClass:NSClassFromString(@"TSTTableInfo")]) {
        IWSFail(errAEEventFailed, @"A table is fixed or inline.");
        return;
    }
    if (!editor || ![editor canSetObjectPlacementType:(placement != IWSPlacementFixed) forInfos:infos]) {
        IWSFail(errAEEventFailed, @"The placement of this item can’t be changed.");
        return;
    }
    BOOL wasInline = [info isInlineWithText];
    IWSPerformGrouped(IWSDocumentRoot(info), ^{
        // Inline is a kind of wrap of an item that moves with the text.
        if (wasInline) [editor setTextWrapType:IWSWrapAutomatic forInfos:infos];
        if (placement == IWSPlacementFixed) {
            [editor setObjectPlacementType:0 forInfos:infos];
        } else {
            if (![info isAnchoredToText]) [editor setObjectPlacementType:1 forInfos:infos];
            if (placement == IWSPlacementInline) [editor setTextWrapType:IWSWrapInline forInfos:infos];
        }
        // An inline item that now moves with the text stays at its line,
        // a point down from its top.
        id attachment = [info owningAttachmentNoRecurse];
        if (wasInline && placement == IWSPlacementMoving && [attachment isAnchored] && [attachment findCharIndex] != NSNotFound) {
            IWSAnchorAttachment(attachment, [attachment findCharIndex], [attachment hOffsetType], [attachment hOffset], 0, IWSAnchoredItemDrop);
            IWSDropToAnchorLine(info);
        }
    });
    if (placement != [self scriptPlacement]) IWSFail(errAEEventFailed, @"This item can’t be placed that way.");
}

- (FourCharCode)scriptWrap
{
    id editor = IWSPagesCanvasEditor(self);
    if (!editor) return 'wNon';
    return IWSCodeForValue(IWSWrapCodes, 10, (int)[editor textWrapTypeForInfos:@[[self info]]]);
}

- (void)setScriptWrap:(FourCharCode)code
{
    id info = [self info], editor = IWSPagesCanvasEditor(self);
    int wrap = IWSValueForCode(IWSWrapCodes, 8, code);
    if ([info isInlineWithText]) {
        IWSFail(errAEEventFailed, @"Text doesn’t wrap around an inline item. Change its placement first.");
    } else if (!editor || ![editor canSetTextWrapType:wrap forInfos:@[info]]) {
        IWSFail(errAEEventFailed, @"The text wrap of this item can’t be changed.");
    } else {
        [editor setTextWrapType:wrap forInfos:@[info]];
    }
}

- (double)scriptExtraSpace
{
    id editor = IWSPagesCanvasEditor(self);
    return editor ? [editor textWrapMarginForInfos:@[[self info]]] : 0;
}

- (void)setScriptExtraSpace:(double)space
{
    id info = [self info], editor = IWSPagesCanvasEditor(self);
    if (space < 0) {
        IWSFail(errAECoercionFail, @"The space around an item can’t be negative.");
    } else if (!editor || ![editor canSetTextWrapMarginForInfos:@[info]]) {
        IWSFail(errAEEventFailed, @"The space around this item can’t be changed.");
    } else {
        [editor setTextWrapMargin:space forInfos:@[info]];
    }
}

// The inspector's Text Fit: text goes around the box of the item, or follows
// its outline (in a picture, the edge of its opaque part).
static const unsigned int IWSTextFitCodes[] = { 0, 'IWfB', 1, 'IWfO' };

- (FourCharCode)scriptTextFit
{
    id editor = IWSPagesCanvasEditor(self);
    return IWSCodeForValue(IWSTextFitCodes, 4, editor ? (int)[editor textWrapFitTypeForInfos:@[[self info]]] : 0);
}

// The inspector's Text Fit is off for an inline item, as for one that text
// takes no notice of.
- (void)setScriptTextFit:(FourCharCode)code
{
    id info = [self info], editor = IWSPagesCanvasEditor(self);
    if ([info isInlineWithText]) {
        IWSFail(errAEEventFailed, @"Text doesn’t wrap around an inline item, so how it fits can’t be changed. Change its placement first.");
    } else if (!editor || ![editor canSetTextWrapFitTypeForInfos:@[info]]) {
        IWSFail(errAEEventFailed, @"How text fits around this item can’t be changed.");
    } else {
        [editor setTextWrapFitType:IWSValueForCode(IWSTextFitCodes, 4, code) forInfos:@[info]];
    }
}

// The inspector's Alpha, for a picture whose outline the text follows: how
// opaque its edge is, in percent. missing value for other items.
- (id)scriptWrapAlpha
{
    id info = [self info], editor = IWSPagesCanvasEditor(self);
    if (!editor || ![editor canSetTextWrapAlphaForInfos:@[info]]) return nil;
    return @(round([editor textWrapAlphaForInfos:@[info]] * 100));
}

- (void)setScriptWrapAlpha:(id)value
{
    id info = [self info], editor = IWSPagesCanvasEditor(self);
    if (![value isKindOfClass:[NSNumber class]] || [value doubleValue] < 0 || [value doubleValue] > 100) {
        IWSFail(errAECoercionFail, @"The alpha of a text wrap is a percentage from 0 to 100.");
    } else if (!editor || ![editor canSetTextWrapAlphaForInfos:@[info]]) {
        IWSFail(errAEEventFailed, @"Only a picture whose outline the text follows has an alpha.");
    } else {
        [editor setTextWrapAlpha:[value doubleValue] / 100 forInfos:@[info]];
    }
}

// Where in the body text an item that goes with the text is attached.
- (id)scriptCharacterOffset
{
    id attachment = [[self info] owningAttachment];
    if (!attachment) return nil;
    NSUInteger index = [attachment findCharIndex];
    return index == NSNotFound ? nil : @(index + 1);
}

@end

// Format ▸ Table ▸ Repeat Header Rows on Each Page: a table that runs on to
// another page (or column) has its header rows at the top there too.
@interface IWSPagesTable : NSObject
@end

@implementation IWSPagesTable

- (BOOL)scriptRepeatingHeaderRows
{
    return [[[self info] tableModel] repeatingHeaderRowsEnabled];
}

- (void)setScriptRepeatingHeaderRows:(BOOL)flag
{
    id info = [self info];
    if ([[info tableModel] repeatingHeaderRowsEnabled] == flag) return;
    IWSEnqueue(IWSDocumentRoot(info), [[NSClassFromString(@"TSTCommandSetRepeatingHeaderEnabled") alloc] initWithTableInfo:info enableRepeatingHeader:flag inDirection:0 context:nil]);
}

@end

// iWork sets the size of an item through the Arrange inspector's idea of the
// selected item, which an inline item is no part of: setting its width or
// height does nothing. Here they are set with the command that resizes any
// item. The size a script sees is that of the item as it is laid out; the
// model's is changed by the difference, and again until the two agree. A
// chart, whose labels and legend change with its size, is resized as the
// Arrange inspector resizes one (Charts.m). An inline item that isn't in
// the body text (one in a text box) is measured by the model alone.
@interface IWSPagesInlineItem : NSObject
@end

@implementation IWSPagesInlineItem

static void IWSResizeInlineItem(id proxy, CGSize change)
{
    id info = [proxy info];
    CGSize size = [(NSObject *)[info geometry] size];
    size = CGSizeMake(size.width + change.width, size.height + change.height);
    if (size.width < 1 || size.height < 1) {
        IWSFail(errAECoercionFail, @"The width and height of an item are 1 point or more.");
        return;
    }
    id geometry = [[info geometry] mutableCopy];
    [geometry setSize:size];
    IWSEnqueue(IWSDocumentRoot(info), [[NSClassFromString(@"TSDInfoGeometryCommand") alloc] initWithInfo:info newGeometry:geometry context:[info context]]);
}

- (long long)scriptWidth
{
    long long width = ZKOrig(long long);
    id info = [self info];
    return width > 0 || ![info isInlineWithText] ? width : llround([(NSObject *)[info geometry] size].width);
}

- (long long)scriptHeight
{
    long long height = ZKOrig(long long);
    id info = [self info];
    return height > 0 || ![info isInlineWithText] ? height : llround([(NSObject *)[info geometry] size].height);
}

- (void)iws_resizeInline:(long long)length height:(BOOL)isHeight
{
    if (length < 1) {
        IWSFail(errAECoercionFail, @"The width and height of an item are 1 point or more.");
        return;
    }
    // A chart's legend is resized with its body, or the legend keeps the
    // chart as wide as it is.
    if ([[self info] isKindOfClass:NSClassFromString(@"TSCHChartDrawableInfo")]) {
        IWSResizeChart([self info], isHeight ? -1 : length, isHeight ? length : -1);
        return;
    }
    // An item whose proportions are constrained keeps them, as in the
    // inspector: the other side changes in step.
    BOOL constrained = [[self info] aspectRatioLocked];
    IWSPerformGrouped(IWSDocumentRoot([self info]), ^{
        long long before = 0;
        for (int round = 0; round < 12; round++) {
            long long now = isHeight ? [self scriptHeight] : [self scriptWidth];
            if (now == length || now == before || now < 1 || [[NSScriptCommand currentCommand] scriptErrorNumber] != noErr) break;
            before = now;
            CGFloat change = length - now, other = 0;
            if (constrained) other = (isHeight ? [self scriptWidth] : [self scriptHeight]) * change / now;
            IWSResizeInlineItem(self, isHeight ? CGSizeMake(other, change) : CGSizeMake(change, other));
        }
    });
}

- (void)setScriptWidth:(long long)width
{
    if (![[self info] isInlineWithText]) ZKOrig(void, width);
    else [self iws_resizeInline:width height:NO];
}

- (void)setScriptHeight:(long long)height
{
    if (![[self info] isInlineWithText]) ZKOrig(void, height);
    else [self iws_resizeInline:height height:YES];
}

// An item is addressed as one of its page. One that has since gone from the
// page into the text (a new item that was made inline) is addressed as an
// item of the document.
- (NSScriptObjectSpecifier *)objectSpecifier
{
    NSScriptObjectSpecifier *specifier = ZKOrig(NSScriptObjectSpecifier *);
    if (specifier || ![[self container] isKindOfClass:NSClassFromString(@"TPPageScriptInfoProxy")]) return specifier;
    id info = [self info];
    return [IWSDocumentItem(IWSDocumentForRoot(IWSDocumentRoot(info)), info) objectSpecifier];
}

@end

#pragma mark - Items at places in the text

// An item in the text is the drawable of an attachment (TSWPDrawableAttachment),
// which is one character of the text. Where the item is drawn depends on its
// text wrap: with none it is inline, set in the line like a character;
// otherwise it floats at a distance from its anchor that the attachment
// keeps, across from the edge of the column and down from the anchor's line
// (or from the top of the page). TSWPAnchorAttachmentCommand, which ends the
// dragging of an anchored item, moves an attachment to another character.
// The place is counted in the text as it is before the move. An item that
// moves with the text goes to the top of its new line, a point down from it
// (IWSAnchoredItemDrop).

static NSUInteger IWSMoveAttachment(id attachment, NSUInteger location)
{
    NSUInteger index = [attachment findCharIndex];
    // Before or after itself is where it is.
    if (index == NSNotFound || location == index || location == index + 1) return index;
    BOOL moving = [attachment isAnchored];
    IWSPerformGrouped(IWSDocumentRoot([attachment parentStorage]), ^{
        IWSAnchorAttachment(attachment, location, [attachment hOffsetType], [attachment hOffset], moving ? 0 : [attachment vOffsetType], moving ? IWSAnchoredItemDrop : [attachment vOffset]);
        if (moving) IWSDropToAnchorLine([attachment drawable]);
    });
    return [attachment findCharIndex];
}

// Puts an item at a place in the body text, inline or moving with the text.
// Answers where its anchor then is, or NSNotFound.
static NSUInteger IWSPlaceItem(id proxy, NSUInteger location, FourCharCode placement)
{
    id info = [proxy info], root = IWSDocumentRoot(info);
    BOOL wasInText = [info owningAttachmentNoRecurse] != nil;
    if (placement != [proxy scriptPlacement]) {
        [proxy setScriptPlacement:placement];
        if ([[NSScriptCommand currentCommand] scriptErrorNumber] != noErr) return NSNotFound;
    }
    id attachment = [info owningAttachmentNoRecurse];
    if (!attachment || [attachment parentStorage] != [root bodyStorage]) {
        IWSFail(errAEEventFailed, @"This item can’t be put in the text.");
        return NSNotFound;
    }
    // Becoming part of the text put it somewhere in the text already, and
    // what comes after it a character further.
    if (!wasInText && [attachment findCharIndex] <= location) location++;
    return IWSMoveAttachment(attachment, location);
}

static FourCharCode IWSPlacementFromValue(id value, FourCharCode none)
{
    if ([value isKindOfClass:[NSAppleEventDescriptor class]]) return [value enumCodeValue];
    return [value isKindOfClass:[NSNumber class]] ? [value unsignedIntValue] : none;
}

static BOOL IWSIsPlaceInText(id place)
{
    if ([place isKindOfClass:[NSPositionalSpecifier class]]) place = [place objectSpecifier];
    if (![place isKindOfClass:[NSScriptObjectSpecifier class]]) return NO;
    id object = [place objectsByEvaluatingSpecifier];
    if ([object isKindOfClass:[NSArray class]]) object = [object firstObject];
    return IWSIsText(object);
}

static void IWSReplyWithItems(id document, NSArray *infos)
{
    NSAppleEventDescriptor *list = [NSAppleEventDescriptor listDescriptor];
    for (id info in infos) {
        NSAppleEventDescriptor *descriptor = [[IWSDocumentItem(document, info) objectSpecifier] descriptor];
        if (descriptor) [list insertDescriptor:descriptor atIndex:0];
    }
    NSAppleEventDescriptor *reply = [[NSAppleEventManager sharedAppleEventManager] currentReplyAppleEvent];
    if ([list numberOfItems]) [reply setParamDescriptor:[list numberOfItems] == 1 ? [list descriptorAtIndex:1] : list forKeyword:keyDirectObject];
}

// move table 1 of document 1 to after paragraph 20 of body text of document 1
// An item that is in the text already goes to the new place as it is, inline
// or moving with the text; one that was fixed on its page becomes inline.
static BOOL IWSMoveItemsIntoText(NSMoveCommand *command, NSArray *items)
{
    id text = nil;
    __block NSUInteger location = 0;
    id place = [[command arguments] objectForKey:@"ToLocation"];
    if (!IWSIsPlaceInText(place) || !IWSTextPlace(place, nil, &text, &location)) {
        [command setScriptErrorNumber:noErr];
        return NO;
    }
    id storage = [text storage], root = IWSDocumentRoot(storage);
    if (![root respondsToSelector:@selector(bodyStorage)] || storage != [root bodyStorage]) {
        IWSFail(errAEEventFailed, @"An item is put in the text at a place in the body text of a document.");
        return YES;
    }
    for (id item in items) {
        if (![item canExecuteCommand:command]) return YES;
    }
    NSArray *infos = [items valueForKey:@"info"];
    IWSPerformGrouped(root, ^{
        for (id item in items) {
            FourCharCode placement = [item scriptPlacement];
            NSUInteger index = IWSPlaceItem(item, location, placement == IWSPlacementFixed ? IWSPlacementInline : placement);
            if (index == NSNotFound) return;
            // The next goes after it.
            location = index + 1;
        }
    });
    if ([command scriptErrorNumber] == noErr) IWSReplyWithItems(IWSDocumentForRoot(root), infos);
    return YES;
}

// The width of the column of the body text that a character is in, or 0.
static double IWSColumnWidthAtCharIndex(id root, NSUInteger index)
{
    id pages = [root paginatedPageController];
    NSUInteger pageIndex = [pages pageIndexForAnchoredCharIndex:index forceLayout:YES];
    if (pageIndex == NSNotFound) return 0;
    __block double width = 0;
    [pages withPageLayoutAtIndex:pageIndex executeBlock:^(id pageLayout) {
        NSArray *columns = [(id <TSWPLayout>)[pageLayout bodyLayout] columns];
        for (id column in columns) {
            NSRange range = [column anchoredRange];
            if (index >= range.location && index < NSMaxRange(range)) width = [column frameBounds].size.width;
        }
        if (width == 0 && [columns count]) width = [[columns lastObject] frameBounds].size.width;
    }];
    return width;
}

// Insert, with the insertion point in the body text, puts an item that moves
// with the text in the middle of the insertion point's column, 12 points
// below the top of its line whatever the size of the text, and then anchors
// it as Move with Text does: to the end of the line above it, so that the
// line of the insertion point goes below it. This is that line's page, and
// the top of the line and the sides of the column on the page.
static const double IWSInsertedItemDrop = 12;

static BOOL IWSInsertionLine(id root, NSUInteger index, NSUInteger *pageIndex, double *top, double *height, double *left, double *width)
{
    id pages = [root paginatedPageController];
    NSUInteger page = [pages pageIndexForCharIndex:index forceLayout:YES];
    if (page == NSNotFound || page >= [pages pageCount]) return NO;
    __block BOOL found = NO;
    [pages withPageLayoutAtIndex:page executeBlock:^(id pageLayout) {
        id body = [pageLayout bodyLayout];
        NSArray *columns = [(id <TSWPLayout>)body columns];
        if (![columns count]) return;
        id column = [columns lastObject];
        for (id each in columns) {
            if (NSLocationInRange(index, [each anchoredRange])) { column = each; break; }
        }
        id insertion = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:NSMakeRange(index, 0)];
        CGRect caret = [NSClassFromString(@"TSWPColumn") caretRectForInsertionPoint:insertion withColumns:columns];
        if (CGRectIsNull(caret) || CGRectIsInfinite(caret)) return;
        CGAffineTransform toRoot = [body transformInRoot], origin = [pageLayout transformInRoot];
        caret = CGRectApplyAffineTransform(caret, toRoot);
        CGRect frame = CGRectApplyAffineTransform([column frameBounds], toRoot);
        *top = caret.origin.y - origin.ty;
        if (height) *height = caret.size.height;
        *left = frame.origin.x - origin.tx;
        *width = frame.size.width;
        found = YES;
    }];
    *pageIndex = page;
    return found;
}

// An item put in the text to move with it, with no position, sits in the
// middle of the column of its anchor, at the top of its line.
static void IWSCentreInColumn(id proxy)
{
    id info = [proxy info], attachment = [info owningAttachmentNoRecurse];
    NSUInteger index = [attachment findCharIndex];
    if (![attachment isAnchored] || [info isInlineWithText] || index == NSNotFound) return;
    double column = IWSColumnWidthAtCharIndex(IWSDocumentRoot(info), index);
    double width = [[proxy valueForKey:@"scriptWidth"] doubleValue];
    if (column <= 0) return;
    double offset = MAX(round((column - width) / 2), 0);
    if ([attachment hOffsetType] == 0 && fabs(offset - [attachment hOffset]) < 0.01) return;
    IWSAnchorAttachment(attachment, index, 0, offset, [attachment vOffsetType], [attachment vOffset]);
}

#pragma mark - Items that move with the text

// iWork sets the position and rotation of an item that moves with the text
// as the Arrange inspector does, which selects the item. The plugin moves
// and turns it as dragging it does instead: the item comes out of the text
// onto its page, changes there, and is anchored again to the text at its
// new place, as when it is dropped there. Nothing else is selected; text
// that was selected stays selected, though its anchor character may have
// gone from before it to after it, or the other way.

BOOL IWSMovesWithText(id info)
{
    if (![info respondsToSelector:@selector(owningAttachmentNoRecurse)]) return NO;
    id attachment = [info owningAttachmentNoRecurse], root = IWSDocumentRoot(info);
    if (![attachment isKindOfClass:NSClassFromString(@"TSWPDrawableAttachment")] || ![attachment isAnchored] || [info isInlineWithText]) return NO;
    return [root respondsToSelector:@selector(bodyStorage)] && [attachment parentStorage] == [root bodyStorage];
}

// Where a place in the text is after the character at from has moved to
// to (counted in the text as it is after the move). The end of a range, or
// an insertion point, stays before the character that comes to it, and the
// start of a range goes after it.
static NSUInteger IWSPlaceAfterMove(NSUInteger place, NSUInteger from, NSUInteger to, BOOL isEnd)
{
    if (place > from) place--;
    if (place > to || (place == to && !isEnd)) place++;
    return place;
}

BOOL IWSChangeMovingItem(id proxy, void (^change)(void))
{
    id info = [proxy info];
    if (!IWSMovesWithText(info)) return NO;
    id root = IWSDocumentRoot(info), pages = [root paginatedPageController], storage = [root bodyStorage];
    NSUInteger from = [[info owningAttachmentNoRecurse] findCharIndex];
    NSUInteger pageIndex = from == NSNotFound ? NSNotFound : [pages pageIndexForAnchoredCharIndex:from forceLayout:YES];
    if (pageIndex == NSNotFound || ![pages okToAnchorDrawable:info toPageIndex:pageIndex]) {
        IWSFail(errAEEventFailed, @"This item can’t be moved from its place in the text.");
        return YES;
    }
    id textEditor = nil;
    id controller = IWSWindowCanvas(IWSDocumentForRoot(root), &textEditor);
    id selection = [textEditor storage] == storage ? [textEditor selection] : nil;
    NSSet *infos = [NSSet setWithObject:info];
    IWSPerformGrouped(root, ^{
        IWSEnqueue(root, [[NSClassFromString(@"TPMoveDrawablesFloatingCommand") alloc] initWithDocumentRoot:root pageController:pages drawables:infos changeSelection:NO]);
        change();
        // Back into the text, whether or not the change could be made.
        IWSEnqueue(root, [[NSClassFromString(@"TPMoveDrawablesAttachedCommand") alloc] initWithDocumentRoot:root pageController:pages drawables:infos changeSelection:NO]);
    });
    NSUInteger to = [[info owningAttachmentNoRecurse] findCharIndex];
    if (![selection respondsToSelector:@selector(range)] || [selection range].location == NSNotFound || to == NSNotFound || to == from) return YES;
    NSRange range = [selection range];
    NSUInteger start = IWSPlaceAfterMove(range.location, from, to, range.length == 0);
    NSUInteger end = range.length ? IWSPlaceAfterMove(NSMaxRange(range), from, to, YES) : start;
    if (start != range.location || end != NSMaxRange(range)) {
        [controller setSelection:[[NSClassFromString(@"TSWPSelection") alloc] initWithRange:NSMakeRange(start, end - start)] onModel:storage withFlags:0];
    }
    return YES;
}

// Brings a chart to a frame as the Arrange inspector resizes one: its body
// is what fits the frame with the title, labels and legend it has, and its
// legend is resized with it, staying where it is on the body. The legend's
// size changes the body's, so this can take a few rounds.
static void IWSResizeChartKeepingLegend(id info, CGRect frame)
{
    id chart = [info chart], root = IWSDocumentRoot(info);
    id desired = [[NSClassFromString(@"TSDInfoGeometry") alloc] initWithPosition:frame.origin size:frame.size angle:0];
    for (int round = 0; round < 8; round++) {
        CGRect bounds = [info visibleBoundsForPositioning];
        if (fabs(bounds.origin.x - frame.origin.x) < 0.5 && fabs(bounds.origin.y - frame.origin.y) < 0.5
            && fabs(bounds.size.width - frame.size.width) < 0.5 && fabs(bounds.size.height - frame.size.height) < 0.5) return;
        id geometry = [chart infoGeometryForDesiredLayoutGeometry:desired], legend = [chart legend];
        if (!geometry) return;
        CGRect legendFrame = [chart resizedLegendFrame:(CGRect){ [legend legendOffset], [legend legendSize] } oldChartSize:[[info geometry] size] newChartSize:[geometry size]];
        IWSEnqueue(root, [[NSClassFromString(@"TSDInfoGeometryCommand") alloc] initWithInfo:info newGeometry:geometry context:[info context]]);
        IWSEnqueue(root, [[NSClassFromString(@"TSCHCommandSetLegendFrame") alloc] initWithChartInfo:info legendOffset:legendFrame.origin legendSize:legendFrame.size]);
    }
}

// Insert gives an item that it puts at the insertion point the size of its
// frame, no bigger than the body of the page, which is the size most items
// have. A chart's size is that of its body, without labels, title and
// legend, so a chart grows by those; and its legend, which a new chart has a
// title's height above the body, ends up on the body, with a title that is
// shown above it. An item made in the text is fitted the same way, unless it
// was given a size; a chart given one is fitted, then brought back to it.
// A chart whose proportions are constrained, a pie, keeps those it was
// fitted to and is brought back to the width it was given, or else to its
// height, as the inspector sizes it by one side.
static void IWSFitAsInserted(id proxy, NSDictionary *keys)
{
    id info = [proxy info], editor = IWSPagesCanvasEditor(proxy);
    BOOL sized = keys[@"scriptWidth"] || keys[@"scriptHeight"];
    BOOL isChart = [info isKindOfClass:NSClassFromString(@"TSCHChartDrawableInfo")];
    if ((sized && !isChart) || !editor) return;
    id positioner = [[NSClassFromString(@"TPDrawablePositioner") alloc] initWithCanvasEditor:editor];
    if (!positioner) return;
    CGRect fitted = [positioner boundsByFittingDrawable:info], frame = isChart ? [info visibleBoundsForPositioning] : CGRectZero;
    id geometry = [[info geometry] mutableCopy];
    if (CGRectIsEmpty(fitted) || [geometry angle] != 0) return;
    if (fabs(fitted.size.width - [geometry size].width) < 0.01 && fabs(fitted.size.height - [geometry size].height) < 0.01) return;
    [geometry setSize:fitted.size];
    IWSEnqueue(IWSDocumentRoot(info), [[NSClassFromString(@"TSDInfoGeometryCommand") alloc] initWithInfo:info newGeometry:geometry context:[info context]]);
    if (sized && [info aspectRatioLocked]) IWSResizeChart(info, keys[@"scriptWidth"] ? frame.size.width : -1, keys[@"scriptWidth"] ? -1 : frame.size.height);
    else if (sized) IWSResizeChartKeepingLegend(info, frame);
}

static NSArray *IWSItemAttachments(id storage, NSRange range);

// An item made at a place in the text with a position is anchored where it
// lands, as when it is dragged there: to the end of the line above it. When
// it lands beside the place that was given, the top of the item level with
// a line of it, it is anchored at the place instead; dragged level with the
// top of a paragraph it would go with the line above it, which can be the
// end of the paragraph before a heading. It stays where it was put (unless
// it is level with the top of the line and the paragraph before holds an
// inline item, beside which Pages lays the page out wrongly: then it goes a
// point down, IWSAnchoredItemDrop).
static void IWSAnchorBesidePlace(id proxy, NSUInteger location)
{
    id info = [proxy info], attachment = [info owningAttachmentNoRecurse], root = IWSDocumentRoot(info);
    id storage = [attachment parentStorage];
    NSUInteger index = [attachment findCharIndex];
    if (index == NSNotFound || ![attachment isAnchored] || index == location) return;
    // The place was counted before the item was in the text.
    NSUInteger place = index < location ? location + 1 : location;
    NSUInteger pageIndex = NSNotFound, linePage = NSNotFound;
    CGRect frame;
    double top = 0, height = 0, left = 0, width = 0;
    if (!IWSFrameOnPage(info, &pageIndex, &frame) || !IWSInsertionLine(root, place, &linePage, &top, &height, &left, &width)) return;
    if (linePage != pageIndex || frame.origin.y >= top + height || CGRectGetMaxY(frame) <= top) return;
    double itemTop = frame.origin.y;
    if (itemTop > top - 0.1 && itemTop <= top) {
        NSString *string = [storage string];
        NSRange paragraph = [string paragraphRangeForRange:NSMakeRange(MIN(place, [string length]), 0)];
        NSUInteger start = paragraph.location > 0 ? [string paragraphRangeForRange:NSMakeRange(paragraph.location - 1, 0)].location : 0;
        for (id each in IWSItemAttachments(storage, NSMakeRange(start, place - start))) {
            if (![each isAnchored]) itemTop = top + IWSAnchoredItemDrop;
        }
    }
    IWSAnchorAttachment(attachment, place, [attachment hOffsetType], [attachment hOffset], [attachment vOffsetType], [attachment vOffset]);
    IWSMatchAnchorToText(attachment);
    IWSSetAnchoredOrigin(info, frame.origin.x, itemTop);
}

// make new table at after paragraph 12 of body text of document 1
// The item is made on the page where that place is, by iWork's own "make",
// and then put in the text there: inline, unless its placement is given.
// One that moves with the text, given no position, is anchored where Insert
// anchors it for an insertion point at that place (IWSInsertionLine). Given
// a position, it stays where that put it on the page, and is anchored to the
// text there as Move with Text anchors it, which is also how a drag, or
// setting its position (IWSChangeMovingItem), leaves it; or at the place,
// if it is beside it (IWSAnchorBesidePlace).
// (Not in one group of commands: iWork sets the size of a new item as the
// Arrange inspector would, which an open group gets in the way of. Undo
// takes the item out of the text first, and then takes it away.)
static BOOL IWSMakeItemInText(NSCreateCommand *command)
{
    id place = [[command arguments] objectForKey:@"Location"], text = nil;
    NSUInteger location = 0;
    // A place in text is no container of items: whatever looked for one in
    // it (Cocoa, or a handler before this one) has left an error behind.
    [command setScriptErrorNumber:noErr];
    [command setScriptErrorString:nil];
    if (!IWSIsPlaceInText(place) || !IWSTextPlace(place, nil, &text, &location)) return NO;
    id storage = [text storage], root = IWSDocumentRoot(storage), document = IWSDocumentForRoot(root);
    if (![root respondsToSelector:@selector(bodyStorage)] || storage != [root bodyStorage]) {
        IWSFail(errAEEventFailed, @"An item is put in the text at a place in the body text of a document.");
        return YES;
    }
    FourCharCode placement = IWSPlacementFromValue([[command resolvedKeyDictionary] objectForKey:@"scriptPlacement"], IWSPlacementInline);
    BOOL isTable = [[[command createClassDescription] implementationClassName] isEqualToString:@"TMAScriptTableInfoProxy"];
    if (isTable && placement == IWSPlacementMoving) {
        IWSFail(errAEEventFailed, @"A table is fixed or inline.");
        return YES;
    }
    NSUInteger length = [storage length];
    NSUInteger pageIndex = [[root paginatedPageController] pageIndexForCharIndex:(location < length || !length ? location : length - 1) forceLayout:YES];
    NSArray *pages = [document scriptAllPages];
    if (pageIndex >= [pages count]) {
        IWSFail(errAEEventFailed, @"An item can’t be put there.");
        return YES;
    }
    // One that moves with the text, with no position, goes where Insert
    // puts it for an insertion point there, before the item takes room.
    NSDictionary *keys = [command resolvedKeyDictionary];
    BOOL positioned = keys[@"scriptPosition"] != nil;
    NSUInteger linePage = NSNotFound;
    double lineTop = 0, columnLeft = 0, columnWidth = 0;
    BOOL asInserted = placement == IWSPlacementMoving && !positioned && IWSInsertionLine(root, location, &linePage, &lineTop, NULL, &columnLeft, &columnWidth) && linePage == pageIndex;
    // The answer of the make is the item's index among those of its kind on
    // the page, which can name another of them (one that moves with the
    // text); the new item is the one that the page didn't have.
    id page = [pages objectAtIndex:pageIndex];
    NSArray *before = [[page scriptAllItems] valueForKey:@"info"];
    id made = nil;
    IWSPlacementDeferred = YES;
    @try {
        made = [page scriptHandleCreateCommand:command];
    }
    @finally {
        IWSPlacementDeferred = NO;
    }
    id proxy = nil;
    for (id item in [page scriptAllItems]) {
        if ([before indexOfObjectIdenticalTo:[item info]] == NSNotFound) proxy = item;
    }
    if (!made || ![proxy isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")] || [command scriptErrorNumber] != noErr) return YES;
    id info = [proxy info];
    if (placement != IWSPlacementFixed) {
        id editor = IWSPagesCanvasEditor(proxy);
        IWSPerformGrouped(root, ^{
            if (positioned && placement == IWSPlacementMoving) {
                // (Fitting a chart moves the top of its frame with its legend.)
                IWSFitAsInserted(proxy, keys);
                [proxy setValue:keys[@"scriptPosition"] forKey:@"scriptPosition"];
                [proxy setScriptPlacement:IWSPlacementMoving];
                IWSAnchorBesidePlace(proxy, location);
                return;
            }
            // Text wraps around the new item on its page, and the place it is
            // for may have gone on to the next page: there is no wrap until
            // the item is in the text.
            NSInteger wrap = [editor textWrapTypeForInfos:@[info]];
            if (wrap != IWSWrapNone) [editor setTextWrapType:IWSWrapNone forInfos:@[info]];
            if (asInserted) {
                // On the page where Insert puts it, and then moving with the text.
                IWSFitAsInserted(proxy, keys);
                double width = [[proxy valueForKey:@"scriptWidth"] doubleValue];
                CGPoint position = CGPointMake(columnLeft + MAX(round((columnWidth - width) / 2), 0), lineTop + IWSInsertedItemDrop);
                [proxy setValue:[NSClassFromString(@"TMAScriptUtilities") scriptValueForPoint:position] forKey:@"scriptPosition"];
                // A script's point is in whole points, and the top of a line
                // needn't be (below a line with an inline item, say); short
                // of it, the item would be anchored a line too high.
                CGPoint whole = CGPointMake(round(position.x), round(position.y));
                if (!CGPointEqualToPoint(whole, position)) {
                    id geometry = [[info geometry] mutableCopy];
                    CGPoint origin = [(id <TSDInfoGeometry>)geometry position];
                    [geometry setPosition:CGPointMake(origin.x + position.x - whole.x, origin.y + position.y - whole.y)];
                    IWSEnqueue(root, [[NSClassFromString(@"TSDInfoGeometryCommand") alloc] initWithInfo:info newGeometry:geometry context:[info context]]);
                }
                [proxy setScriptPlacement:IWSPlacementMoving];
                if (wrap != IWSWrapNone) [editor setTextWrapType:(int)wrap forInfos:@[info]];
                return;
            }
            NSUInteger index = IWSPlaceItem(proxy, location, placement);
            if (wrap != IWSWrapNone && (index == NSNotFound || placement == IWSPlacementMoving)) [editor setTextWrapType:(int)wrap forInfos:@[info]];
            if (index == NSNotFound) return;
            IWSFitAsInserted(proxy, keys);
            if (placement == IWSPlacementMoving) IWSCentreInColumn(proxy);
        });
    }
    IWSSetCommandResult(command, [IWSDocumentItem(document, info) objectSpecifier]);
    return YES;
}

// The drawable attachments in a range of a storage.
static NSArray *IWSItemAttachments(id storage, NSRange range)
{
    NSMutableArray *attachments = [NSMutableArray array];
    for (NSUInteger index = 0; index < [storage attachmentCount]; index++) {
        NSUInteger place = NSNotFound;
        id attachment = [storage attachmentAtAttachmentIndex:index outCharIndex:&place];
        if (NSLocationInRange(place, range) && [attachment isKindOfClass:NSClassFromString(@"TSWPDrawableAttachment")]) [attachments addObject:attachment];
    }
    return attachments;
}

// Cocoa moves text by making it anew at the place and deleting it where it
// was, which loses an item that is in it. The character that is an item's
// anchor is moved as the item is; other text with items in it isn't moved.
static BOOL IWSMoveTextWithItems(NSMoveCommand *command, NSArray *texts)
{
    id storage = [[texts objectAtIndex:0] storage];
    NSRange range = [[texts objectAtIndex:0] storageRange];
    for (id text in texts) {
        if ([text storage] != storage) return NO;
        range = NSUnionRange(range, [text storageRange]);
    }
    NSArray *attachments = IWSItemAttachments(storage, range);
    if (![attachments count]) return NO;
    id text = nil;
    NSUInteger location = 0;
    id place = [[command arguments] objectForKey:@"ToLocation"];
    if (range.length != 1 || !IWSIsPlaceInText(place) || !IWSTextPlace(place, nil, &text, &location) || [text storage] != storage) {
        IWSFail(errAEEventFailed, @"Text that has items anchored in it can’t be moved. Move the items, and the text without them.");
        return YES;
    }
    IWSMoveAttachment([attachments objectAtIndex:0], location);
    return YES;
}

static BOOL IWSMoveInText(NSMoveCommand *command)
{
    id moved = [[command keySpecifier] objectsByEvaluatingWithContainers:[command evaluatedReceivers]];
    if (moved && ![moved isKindOfClass:[NSArray class]]) moved = @[moved];
    if (![moved count]) return NO;
    BOOL items = YES, texts = YES;
    for (id object in moved) {
        if (![object isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")] || [object isKindOfClass:NSClassFromString(@"TPPageScriptInfoProxy")]) items = NO;
        if (!IWSIsText(object)) texts = NO;
    }
    if (items) return IWSMoveItemsIntoText(command, moved);
    return texts && IWSMoveTextWithItems(command, moved);
}

#pragma mark - Sections

@interface IWSPagesSection : NSObject
@end

@implementation IWSPagesSection

- (id)iwsDocumentRoot
{
    return IWSDocumentRoot(self);
}

// A section that reuses the headers and footers of the one before it still
// has storages of its own, which Pages neither shows nor edits: what its
// pages have are those of the nearest section before it that doesn't.
static NSUInteger IWSSectionIndex(id section)
{
    return [[IWSDocumentRoot(section) sections] indexOfObjectIdenticalTo:section];
}

static BOOL IWSSectionReuses(id section)
{
    NSUInteger index = IWSSectionIndex(section);
    return index != NSNotFound && index > 0 && [section inheritPreviousHeaderFooter];
}

static id IWSHeaderFooterSection(id section)
{
    NSArray *sections = [IWSDocumentRoot(section) sections];
    NSUInteger index = IWSSectionIndex(section);
    while (index != NSNotFound && index > 0 && [[sections objectAtIndex:index] inheritPreviousHeaderFooter]) index--;
    return index == NSNotFound ? section : [sections objectAtIndex:index];
}

// The text of one of the six parts, as a rich text object addressed as a
// property of the section.
static id IWSHeaderFooterText(id section, int type, int fragment, NSString *key)
{
    id storage = [[IWSHeaderFooterSection(section) pageMasterForType:IWSPageMasterOdd] headerFooter:type fragmentAtIndex:fragment];
    if (!storage) return nil;
    return [[NSClassFromString(@"TMAScriptTextStorage") alloc] initWithStorage:storage container:section key:key rangeProvider:^NSRange {
        return NSMakeRange(0, [storage length]);
    }];
}

// The three masters each have storages of their own.
static void IWSSetHeaderFooterText(id section, int type, int fragment, id value)
{
    NSString *string = IWSStringFromScriptValue(value);
    if (!string) {
        IWSFail(errAECoercionFail, @"A header or footer can only be set to text.");
        return;
    }
    id owner = IWSHeaderFooterSection(section);
    IWSPerformGrouped(IWSDocumentRoot(section), ^{
        for (int master = IWSPageMasterFirst; master <= IWSPageMasterOdd; master++) {
            id storage = [[owner pageMasterForType:master] headerFooter:type fragmentAtIndex:fragment];
            if (storage) IWSReplaceText(storage, NSMakeRange(0, [storage length]), string);
        }
    });
}

#define IWS_HEADER_FOOTER(Name, Type, Fragment) \
    - (id)script##Name { return IWSHeaderFooterText(self, Type, Fragment, @"script" #Name); } \
    - (void)setScript##Name:(id)value { IWSSetHeaderFooterText(self, Type, Fragment, value); }

IWS_HEADER_FOOTER(LeftHeader, IWSHeader, 0)
IWS_HEADER_FOOTER(CenterHeader, IWSHeader, 1)
IWS_HEADER_FOOTER(RightHeader, IWSHeader, 2)
IWS_HEADER_FOOTER(LeftFooter, IWSFooter, 0)
IWS_HEADER_FOOTER(CenterFooter, IWSFooter, 1)
IWS_HEADER_FOOTER(RightFooter, IWSFooter, 2)

static void IWSSetSectionProperty(id section, NSString *property, id value)
{
    id root = IWSDocumentRoot(section);
    NSUInteger index = [[root sections] indexOfObjectIdenticalTo:section];
    if (index == NSNotFound) return;
    IWSEnqueue(root, [[NSClassFromString(@"TPChangeSectionPropertyCommand") alloc] initWithDocumentRoot:root sectionIndex:index sectionProperty:property sectionValue:value]);
}

- (BOOL)scriptDifferentFirstPage { return [self pageMasterFirstPageHidesHeaderFooter]; }
- (void)setScriptDifferentFirstPage:(BOOL)flag { IWSSetSectionProperty(self, @"TPSectionPropertyFirstPageHidesHeaderFooter", @(flag)); }

- (BOOL)scriptReuseHeadersAndFooters { return IWSSectionReuses(self); }
- (void)setScriptReuseHeadersAndFooters:(BOOL)flag
{
    if (flag && IWSSectionIndex(self) == 0) {
        IWSFail(errAEEventFailed, @"The first section has no section before it.");
        return;
    }
    IWSSetSectionProperty(self, @"TPSectionPropertyInheritPreviousHeaderFooter", @(flag));
}

// The page numbers of a section either go on from the section before
// (kind 0) or start again at a number (kind 1).
- (id)scriptPageNumberStart
{
    return [self sectionPageNumberKind] == 1 ? @([self sectionPageNumberStart]) : nil;
}

- (void)setScriptPageNumberStart:(id)value
{
    BOOL restarts = [value isKindOfClass:[NSNumber class]];
    if (restarts && [value integerValue] < 1) {
        IWSFail(errAECoercionFail, @"Page numbers start at 1 or more.");
        return;
    }
    IWSPerformGrouped(IWSDocumentRoot(self), ^{
        IWSSetSectionProperty(self, @"TPSectionPropertyPageNumberKind", @(restarts ? 1 : 0));
        if (restarts) IWSSetSectionProperty(self, @"TPSectionPropertyPageNumberStart", @([value unsignedIntValue]));
    });
}

// The Format of the Section inspector's Page Numbering: how the page numbers
// in the headers and footers of the section are written. Each page number
// field (TSWPPageNumberAttachment) has a format of its own, and the inspector
// replaces those of the section with fields in the new format.
static const unsigned int IWSPageNumberFormats[] = { 0, 'IWn1', 1, 'IWnR', 2, 'IWnr', 3, 'IWnA', 4, 'IWna' };

static NSArray *IWSSectionPageNumbers(id section)
{
    id owner = IWSHeaderFooterSection(section);
    NSMutableArray *fields = [NSMutableArray array];
    for (int master = IWSPageMasterFirst; master <= IWSPageMasterOdd; master++) {
        for (int type = IWSHeader; type <= IWSFooter; type++) {
            for (int fragment = 0; fragment < 3; fragment++) {
                id storage = [[owner pageMasterForType:master] headerFooter:type fragmentAtIndex:fragment];
                for (NSUInteger index = 0; index < [storage attachmentCount]; index++) {
                    id attachment = [storage attachmentAtAttachmentIndex:index outCharIndex:NULL];
                    if ([attachment isMemberOfClass:NSClassFromString(@"TSWPPageNumberAttachment")]) [fields addObject:attachment];
                }
            }
        }
    }
    return fields;
}

- (id)scriptPageNumberFormat
{
    id field = [IWSSectionPageNumbers(self) firstObject];
    return field ? @(IWSCodeForValue(IWSPageNumberFormats, 10, [field numberFormat])) : nil;
}

- (void)setScriptPageNumberFormat:(id)value
{
    FourCharCode code = [value isKindOfClass:[NSNumber class]] ? [value unsignedIntValue] : 0;
    int format = IWSValueForCode(IWSPageNumberFormats, 10, code);
    if (IWSCodeForValue(IWSPageNumberFormats, 10, format) != code) {
        IWSFail(errAECoercionFail, @"That is not a format of page numbers.");
        return;
    }
    NSArray *fields = IWSSectionPageNumbers(self);
    if (![fields count]) {
        IWSFail(errAEEventFailed, @"The headers and footers of the section have no page numbers.");
        return;
    }
    id root = IWSDocumentRoot(self);
    IWSPerformGrouped(root, ^{
        for (id field in fields) {
            if ([field numberFormat] == format) continue;
            id storage = [field parentStorage];
            NSUInteger location = [field findCharIndex];
            if (!storage || location == NSNotFound) continue;
            id replacement = [[[field class] alloc] initWithContext:[root context]];
            [replacement setNumberFormat:format];
            id text = [storage newSubstorageWithRange:NSMakeRange(location, 1) context:nil flags:3];
            [text insertAttachmentOrFootnote:replacement range:NSMakeRange([text length], 0)];
            [text deleteRange:NSMakeRange(0, 1) undoTransaction:NULL];
            id command = [[NSClassFromString(@"TSWPReplaceTextCommand") alloc] initWithStorage:storage range:NSMakeRange(location, 1) insertText:text];
            [command setUpdateSelection:NO];
            IWSEnqueue(root, command);
        }
    });
}

@end

#pragma mark - Breaks and fields

// Things made at a place in text that are a single character there. A page
// break and a column break are just that; a section break makes a section,
// and the fields are attachments.
static id IWSMakeInText(NSCreateCommand *command, id subject, id (^make)(id text, id storage, NSUInteger location))
{
    id text = nil;
    NSUInteger location = 0;
    if (!IWSTextInsertion(command, subject, &text, &location)) return nil;
    return make(text, [text storage], location);
}

static id IWSMakeCharacter(NSCreateCommand *command, id subject, unichar character)
{
    return IWSMakeInText(command, subject, ^id(id text, id storage, NSUInteger location) {
        IWSReplaceText(storage, NSMakeRange(location, 0), [NSString stringWithCharacters:&character length:1]);
        return [IWSTextRange(text, NSMakeRange(location, 1)) objectSpecifier];
    });
}

static id IWSMakeField(NSCreateCommand *command, id subject, NSString *class)
{
    return IWSMakeInText(command, subject, ^id(id text, id storage, NSUInteger location) {
        id root = IWSDocumentRoot(storage);
        id attachment = [[NSClassFromString(class) alloc] initWithContext:[root context]];
        id selection = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:NSMakeRange(location, 0)];
        IWSEnqueue(root, [[IWSQuietTextCommandClass(@"TSWPInsertAttachmentCommand") alloc] initWithStorage:storage selection:selection attachment:attachment dolcContext:nil]);
        return [IWSTextRange(text, NSMakeRange(location, 1)) objectSpecifier];
    });
}

// The fields of some text are its elements, each a text object for the one
// character that the field is.
@interface IWSTextFields : NSObject
@end

@implementation IWSTextFields

static NSArray *IWSFieldsOfText(id text, NSString *class, NSString *key, FourCharCode code)
{
    id storage = [text storage];
    NSRange whole = [text storageRange];
    NSMutableArray *fields = [NSMutableArray array];
    for (NSUInteger index = 0; index < [storage attachmentCount]; index++) {
        NSUInteger place = NSNotFound;
        id attachment = [storage attachmentAtAttachmentIndex:index outCharIndex:&place];
        if (![attachment isMemberOfClass:NSClassFromString(class)] || !NSLocationInRange(place, whole)) continue;
        [fields addObject:IWSTextElementObject(text, storage, key, NSMakeRange(place, 1), [fields count], code)];
    }
    return fields;
}

- (NSArray *)scriptPageNumbers { return IWSFieldsOfText(self, @"TSWPPageNumberAttachment", IWSPageNumbersKey, 'cPgN'); }
- (NSArray *)scriptPageCounts { return IWSFieldsOfText(self, @"TSWPPageCountAttachment", IWSPageCountsKey, 'cPgC'); }

// Cocoa looks up the properties of a scripting object by its Cocoa class,
// and gives TMAScriptTextStorage those of the last of the dictionary's
// classes that share it, which have none of their own. A date field, which
// has, is TMAScriptTextStorage under a name of its own.
static Class IWSDateFieldTextClass(void)
{
    static Class class;
    if (!class) {
        class = objc_allocateClassPair(NSClassFromString(@"TMAScriptTextStorage"), "IWSDateFieldText", 0);
        if (class) objc_registerClassPair(class);
    }
    return class;
}

// A date and time field (Insert ▸ Date & Time) is no attachment but a smart
// field (TSWPDateTimeSmartField) over the text it shows, as a link is. Its
// elements are those that start in the text.
- (NSArray *)scriptDateFields
{
    id storage = [self storage];
    NSRange whole = [self storageRange];
    NSMutableArray *ranges = [NSMutableArray array];
    for (id <TSWPDateTimeSmartField> field in [storage smartFieldsWithAttributeKind:TSWPSmartFieldAttribute intersectingRange:whole]) {
        if (![(id)field isKindOfClass:NSClassFromString(@"TSWPDateTimeSmartField")] || !NSLocationInRange([field range].location, whole)) continue;
        [ranges addObject:[NSValue valueWithRange:[field range]]];
    }
    [ranges sortUsingComparator:^NSComparisonResult(NSValue *one, NSValue *other) {
        return [@([one rangeValue].location) compare:@([other rangeValue].location)];
    }];
    NSMutableArray *fields = [NSMutableArray array];
    for (NSValue *range in ranges) {
        id field = IWSTextElementObject(self, storage, IWSDateFieldsKey, [range rangeValue], [fields count], 'cDtF');
        object_setClass(field, IWSDateFieldTextClass());
        [fields addObject:field];
    }
    return fields;
}

// The field a date field object is: the one at its first character.
static id <TSWPDateTimeSmartField> IWSDateField(id text)
{
    id storage = [text storage];
    NSRange range = [text storageRange];
    if (range.location >= [storage length]) return nil;
    id field = [storage smartFieldAtCharIndex:range.location attributeKind:TSWPSmartFieldAttribute effectiveRange:NULL];
    return [field isKindOfClass:NSClassFromString(@"TSWPDateTimeSmartField")] ? field : nil;
}

// The formats of the field's Choose Date Format menu (a date style and a
// time style, NSDateFormatterStyle, each).
static const struct { long long dateStyle, timeStyle; FourCharCode code; } IWSDateFormats[] = {
    { 4, 0, 'DFfd' }, { 3, 0, 'DFld' }, { 2, 0, 'DFmd' }, { 1, 0, 'DFsd' },
    { 0, 1, 'DFst' }, { 0, 2, 'DFmt' }, { 3, 1, 'DFdt' },
};

static void IWSUpdateDateField(id text, NSDate *date, long long dateStyle, long long timeStyle)
{
    id <TSWPDateTimeSmartField> field = IWSDateField(text);
    if (!field) {
        IWSFail(errAEEventFailed, @"There is no date field there any more.");
        return;
    }
    id storage = [text storage];
    id selection = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:[field range]];
    IWSEnqueue(IWSDocumentRoot(storage), [[NSClassFromString(@"TSWPUpdateDateTimeFieldCommand") alloc] initWithStorage:storage selection:selection dateTimeField:field date:date dateStyle:dateStyle timeStyle:timeStyle]);
}

- (NSDate *)scriptFieldDate
{
    return [IWSDateField(self) date];
}

- (void)setScriptFieldDate:(NSDate *)date
{
    if (![date isKindOfClass:[NSDate class]]) {
        IWSFail(errAECoercionFail, @"The date of a date field must be a date.");
        return;
    }
    id <TSWPDateTimeSmartField> field = IWSDateField(self);
    IWSUpdateDateField(self, date, [field dateStyle], [field timeStyle]);
}

// missing value for a format of its own, as a field from a Word document
// can have.
- (id)scriptDateFormat
{
    id <TSWPDateTimeSmartField> field = IWSDateField(self);
    for (size_t i = 0; field && i < sizeof(IWSDateFormats) / sizeof(IWSDateFormats[0]); i++) {
        if (IWSDateFormats[i].dateStyle == [field dateStyle] && IWSDateFormats[i].timeStyle == [field timeStyle]) {
            return @(IWSDateFormats[i].code);
        }
    }
    return nil;
}

static BOOL IWSDateFormatForCode(id value, long long *dateStyle, long long *timeStyle)
{
    FourCharCode code = [value isKindOfClass:[NSNumber class]] ? [value unsignedIntValue] : ([value isKindOfClass:[NSAppleEventDescriptor class]] ? [value enumCodeValue] : 0);
    for (size_t i = 0; i < sizeof(IWSDateFormats) / sizeof(IWSDateFormats[0]); i++) {
        if (IWSDateFormats[i].code == code) {
            *dateStyle = IWSDateFormats[i].dateStyle;
            *timeStyle = IWSDateFormats[i].timeStyle;
            return YES;
        }
    }
    IWSFail(errAECoercionFail, @"The format of a date field is one of the date format kinds.");
    return NO;
}

- (void)setScriptDateFormat:(id)value
{
    long long dateStyle = 0, timeStyle = 0;
    if (!IWSDateFormatForCode(value, &dateStyle, &timeStyle)) return;
    IWSUpdateDateField(self, [IWSDateField(self) date], dateStyle, timeStyle);
}

@end

// Placeholder text (Format ▸ Advanced ▸ Define as Placeholder Text), which a
// click selects whole for typing over, is also a smart field over the text
// it shows (TSWPPlaceholderSmartField). Numbers has it too (Numbers.m).
@interface IWSTextPlaceholders : NSObject
@end

@implementation IWSTextPlaceholders

// The elements of some text are the placeholders that start in it, each as
// a whole.
static NSArray *IWSPlaceholderRanges(id storage, NSRange whole)
{
    NSMutableArray *ranges = [NSMutableArray array];
    for (id field in [storage smartFieldsWithAttributeKind:TSWPSmartFieldAttribute intersectingRange:whole]) {
        if (![field isMemberOfClass:NSClassFromString(@"TSWPPlaceholderSmartField")]) continue;
        [ranges addObject:[NSValue valueWithRange:[field range]]];
    }
    [ranges sortUsingComparator:^NSComparisonResult(NSValue *one, NSValue *other) {
        return [@([one rangeValue].location) compare:@([other rangeValue].location)];
    }];
    return ranges;
}

- (NSArray *)scriptPlaceholderTexts
{
    id storage = [self storage];
    NSRange whole = [self storageRange];
    NSMutableArray *placeholders = [NSMutableArray array];
    for (NSValue *range in IWSPlaceholderRanges(storage, whole)) {
        if (!NSLocationInRange([range rangeValue].location, whole)) continue;
        [placeholders addObject:IWSTextElementObject(self, storage, IWSPlaceholderTextsKey, [range rangeValue], [placeholders count], 'cpla')];
    }
    return placeholders;
}

// All of the text is placeholder text.
- (BOOL)scriptPlaceholder
{
    NSRange whole = [self storageRange];
    if (!whole.length) return NO;
    NSUInteger covered = whole.location;
    for (NSValue *value in IWSPlaceholderRanges([self storage], whole)) {
        NSRange range = [value rangeValue];
        if (range.location > covered) return NO;
        covered = MAX(covered, NSMaxRange(range));
    }
    return covered >= NSMaxRange(whole);
}

// As the menu item does, with the text for the selection; the command
// leaves the selection where it is.
- (void)setScriptPlaceholder:(BOOL)flag
{
    id storage = [self storage];
    NSRange range = [self storageRange];
    if (!range.length) {
        IWSFail(errAEEventFailed, @"Placeholder text needs at least one character.");
        return;
    }
    if (flag == [self scriptPlaceholder] && (flag || ![IWSPlaceholderRanges(storage, range) count])) return;
    id selection = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:range];
    IWSEnqueue(IWSDocumentRoot(storage), [[IWSQuietTextCommandClass(@"TSWPApplyPlaceholderTextCommand") alloc] initWithStorage:storage selection:selection remove:!flag]);
}

@end

// make new date field at after word 2 of body text of document 1, as
// Insert ▸ Date & Time makes it: today's date, in full, not kept up to date.
static id IWSMakeDateField(NSCreateCommand *command, id subject)
{
    return IWSMakeInText(command, subject, ^id(id text, id storage, NSUInteger location) {
        id root = IWSDocumentRoot(storage);
        NSMutableDictionary *properties = [[command resolvedKeyDictionary] mutableCopy];
        long long dateStyle = 4, timeStyle = 0;
        id format = [properties objectForKey:@"scriptDateFormat"];
        if (format && !IWSDateFormatForCode(format, &dateStyle, &timeStyle)) return nil;
        id date = [properties objectForKey:@"scriptFieldDate"];
        if (date && ![date isKindOfClass:[NSDate class]]) return IWSFail(errAECoercionFail, @"The date of a date field must be a date.");
        [properties removeObjectsForKeys:@[@"scriptDateFormat", @"scriptFieldDate"]];
        id <TSWPDateTimeSmartField> field = [[NSClassFromString(@"TSWPDateTimeSmartField") alloc] initWithLocaleIdentifier:nil dateStyle:dateStyle timeStyle:timeStyle format:nil autoUpdate:NO context:[root context]];
        if (![storage allowsSmartFieldKind:[(id)field smartFieldKind]]) return IWSFail(errAEEventFailed, @"A date field can’t be made there.");
        if (date) [field setDate:date];
        id selection = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:NSMakeRange(location, 0)];
        IWSKeepingSelection(IWSDocumentForRoot(root), storage, location, ^{
            IWSEnqueue(root, [[NSClassFromString(@"TSWPInsertDateTimeFieldCommand") alloc] initWithStorage:storage selection:selection dateTimeField:field]);
        });
        id object = nil;
        for (id other in [text scriptDateFields]) {
            if ([other storageRange].location == location) object = other;
        }
        if (!object) return IWSFail(errAEEventFailed, @"A date field can’t be made there.");
        for (NSString *key in properties) {
            if ([command scriptErrorNumber] != noErr) return nil;
            [object setValue:[properties objectForKey:key] forKey:key];
        }
        return [object objectSpecifier];
    });
}

static BOOL IWSDeleteFields(NSDeleteCommand *command)
{
    NSString *key = [[command keySpecifier] key];
    if (![@[IWSPageNumbersKey, IWSPageCountsKey, IWSDateFieldsKey, IWSPlaceholderTextsKey] containsObject:key]) return NO;
    id text = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
    id fields = [[command keySpecifier] objectsByEvaluatingWithContainers:text];
    // No such field: the error is the one getting it gives (Commands.m).
    if (!fields) return NO;
    if (![fields isKindOfClass:[NSArray class]]) fields = @[fields];
    for (id field in [fields reverseObjectEnumerator]) IWSReplaceText([field storage], [field storageRange], @"");
    return YES;
}

// The columns of body text (the Layout inspector) are a value of the text,
// a TSWPColumns, set like its formatting but kept for a whole section: set
// for any of its text, they change for all of it.
@interface IWSTextColumns : NSObject
@end

@implementation IWSTextColumns

- (NSInteger)scriptTextColumnCount
{
    id columns = [self iwsValueForProperty:TSWPColumns];
    return [columns respondsToSelector:@selector(columnCount)] ? [columns columnCount] : 1;
}

- (id)iws_columnsToChange
{
    id storage = [self storage];
    if (![storage supportsColumnStyles]) return IWSFail(errAEEventFailed, @"The columns of text in a shape are the shape’s. Body text has columns of its own.");
    return [[self iwsValueForProperty:TSWPColumns] copy] ?: [[NSClassFromString(@"TSWPColumns") alloc] init];
}

// The command that changes the columns leaves the text it was for selected.
- (void)iws_setColumns:(id)columns
{
    IWSKeepingSelection(IWSDocumentForRoot(IWSDocumentRoot([self storage])), nil, NSNotFound, ^{
        [self iwsSetValue:columns forProperty:TSWPColumns];
    });
}

- (void)setScriptTextColumnCount:(NSInteger)count
{
    if (count < 1 || count > 10) {
        IWSFail(errAECoercionFail, @"Column count must be a number between 1 and 10.");
        return;
    }
    id columns = [self iws_columnsToChange];
    if (!columns) return;
    [columns setColumnCount:count];
    [self iws_setColumns:columns];
}

// The space between two columns; the columns Pages makes are equally wide
// and equally far apart.
- (id)scriptColumnGutter
{
    id columns = [self iwsValueForProperty:TSWPColumns];
    id root = IWSDocumentRoot([self storage]);
    if (![columns respondsToSelector:@selector(columnCount)] || [columns columnCount] < 2 || ![root respondsToSelector:@selector(bodyWidth)]) return nil;
    return @(round([columns gapForColumnIndex:0 bodyWidth:[root bodyWidth]] * 100) / 100);
}

- (void)setScriptColumnGutter:(id)gutter
{
    id root = IWSDocumentRoot([self storage]);
    if (![gutter isKindOfClass:[NSNumber class]] || [gutter doubleValue] < 0) {
        IWSFail(errAECoercionFail, @"The gutter between columns is a number of points, 0 or more.");
        return;
    }
    id columns = [self iws_columnsToChange];
    if (!columns) return;
    if ([columns columnCount] < 2 || ![root respondsToSelector:@selector(bodyWidth)]) {
        IWSFail(errAEEventFailed, @"Text in one column has no gutter. Set its column count first.");
        return;
    }
    if ([gutter doubleValue] * ([columns columnCount] - 1) >= [root bodyWidth]) {
        IWSFail(errAECoercionFail, @"That leaves no room for the columns.");
        return;
    }
    for (NSUInteger index = 0; index + 1 < [columns columnCount]; index++) [columns setGap:[gutter doubleValue] forColumnIndex:index bodyWidth:[root bodyWidth]];
    [self iws_setColumns:columns];
}

@end

// A section break put in the middle of a paragraph splits it. Between two
// paragraphs it takes the place of the paragraph break (as it does when
// Pages itself adds a section), so that the new section begins with the
// paragraph that follows and not with an empty one.
static id IWSMakeSection(NSCreateCommand *command, id subject)
{
    return IWSMakeInText(command, subject, ^id(id text, id storage, NSUInteger location) {
        id root = IWSDocumentRoot(storage);
        if (storage != [root bodyStorage]) return IWSFail(errAEEventFailed, @"A section begins in the body text of a document.");
        NSString *string = [storage string];
        BOOL replaces = NO;
        if (location < [string length] && [string characterAtIndex:location] == '\n') {
            location++;
            replaces = YES;
        } else if (location > 0 && [string characterAtIndex:location - 1] == '\n') {
            replaces = YES;
        }
        NSUInteger count = [[root sections] count];
        id selection = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:NSMakeRange(location, 0)];
        IWSEnqueue(root, [[IWSQuietTextCommandClass(@"TPInsertSectionBreakCommand") alloc] initWithStorage:storage selection:selection replaceParagraphBreak:replaces]);
        NSArray *sections = [root sections];
        if ([sections count] == count) return IWSFail(errAEEventFailed, @"A section can’t begin there.");
        // The break ends the section it is put in; the new one comes after.
        NSUInteger index = [storage sectionIndexForCharIndex:(replaces ? location - 1 : location)] + 1;
        return index < [sections count] ? [[sections objectAtIndex:index] objectSpecifier] : nil;
    });
}

// Deleting a section deletes its text and what is anchored in it, as
// deleting it in the page thumbnails does. The only section of a document
// is left empty.
static BOOL IWSDeleteSections(NSDeleteCommand *command)
{
    if (![[[command keySpecifier] key] isEqualToString:@"scriptAllSections"]) return NO;
    id document = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
    if (![document isKindOfClass:[NSDocument class]]) return NO;
    id sections = [[command keySpecifier] objectsByEvaluatingWithContainers:document];
    if (!sections) return NO;
    if (![sections isKindOfClass:[NSArray class]]) sections = @[sections];
    id root = [document documentRoot];
    NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
    for (id section in sections) {
        NSUInteger index = [[root sections] indexOfObjectIdenticalTo:section];
        if (index != NSNotFound) [indexes addIndex:index];
    }
    [indexes enumerateIndexesWithOptions:NSEnumerationReverse usingBlock:^(NSUInteger index, BOOL *stop) {
        IWSEnqueue(root, [[NSClassFromString(@"TPDeleteSectionCommand") alloc] initWithDocumentRoot:root sectionIndex:index]);
    }];
    return YES;
}

#pragma mark - Pages

// In a document without body text pages are made and deleted. iWork's make
// puts the new page after the one the window shows; with "at" it goes where
// the script says. (Each page is a section, and the section editor of the
// canvas makes one before or after the section of a page.)
static id IWSMakePage(NSCreateCommand *command, id container)
{
    NSPositionalSpecifier *location = [[command arguments] objectForKey:@"Location"];
    if (![location isKindOfClass:[NSPositionalSpecifier class]]) return nil;
    BOOL isPage = [container isKindOfClass:NSClassFromString(@"TPPageScriptInfoProxy")];
    id document = isPage ? [container container] : container;
    while (document && ![document isKindOfClass:[NSDocument class]]) {
        document = [document respondsToSelector:@selector(container)] ? [document container] : nil;
    }
    if (!document) return nil;
    id root = [document documentRoot];
    if ([[root settings] hasBody]) {
        return IWSFail(errAEEventFailed, @"The pages of a document with body text come from its text. Pages are made in a document whose document body is false.");
    }
    NSArray *pages = [document scriptAllPages];
    if (![pages count]) return nil;
    NSInsertionPosition position = [location position];
    BOOL after = position == NSPositionAfter || position == NSPositionEnd;
    NSUInteger index = after ? [pages count] - 1 : 0;
    // "before page 2", "after page 2"; "beginning of pages" and "end of pages" name them all.
    id named = [[location objectSpecifier] objectsByEvaluatingSpecifier];
    if ((position == NSPositionBefore || position == NSPositionAfter) && [named isKindOfClass:NSClassFromString(@"TPPageScriptInfoProxy")]) {
        index = MIN([[named info] pageIndex], [pages count] - 1);
    }
    id page = [pages objectAtIndex:index];
    id editor = [[document interactiveCanvasControllerForInfoProxy:page] canvasEditor];
    if (![editor respondsToSelector:@selector(sectionEditingController)]) return IWSFail(errAEEventFailed, @"A page can’t be made there.");
    // The section editor makes a page after another. A page before the
    // first is made after it, and the first then moved behind it.
    NSUInteger made = after ? index + 1 : index;
    NSUInteger where = made ? made : 1;
    id floating = [root floatingDrawables];
    NSArray *items = [[floating allDrawables] allObjects];
    NSMutableArray *places = [NSMutableArray array];
    for (id item in items) [places addObject:@([floating pageIndexForDrawable:item])];
    [[editor sectionEditingController] createSectionOnPageIndex:where - 1 afterSection:YES overrideInheritPrevious:NO];
    // The items of the pages after the new one go a page further, which
    // Pages sees to itself, except for those of the page straight after a
    // new page that is the last but one.
    for (NSUInteger page = [pages count]; page-- > where; ) {
        NSMutableSet *left = [NSMutableSet set];
        for (NSUInteger i = 0; i < [items count]; i++) {
            id item = [items objectAtIndex:i];
            if ([[places objectAtIndex:i] unsignedIntegerValue] == page && [floating pageIndexForDrawable:item] == page) [left addObject:item];
        }
        if ([left count]) IWSEnqueue(root, [[NSClassFromString(@"TPMoveDrawablesPageIndexCommand") alloc] initWithDocumentRoot:root drawables:left pageIndex:page + 1 subcommandProvider:nil]);
    }
    if (made == 0) IWSEnqueue(root, [[NSClassFromString(@"TPMoveSectionCommand") alloc] initWithDocumentRoot:root moveSectionIndex:0 toSectionIndex:1]);
    pages = [document scriptAllPages];
    return made < [pages count] ? [[pages objectAtIndex:made] objectSpecifier] : nil;
}

static BOOL IWSDeletePages(NSDeleteCommand *command)
{
    if (![[[command keySpecifier] key] isEqualToString:@"scriptAllPages"]) return NO;
    id container = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
    id pages = [[command keySpecifier] objectsByEvaluatingWithContainers:container];
    if (!pages) return NO;
    if (![pages isKindOfClass:[NSArray class]]) pages = @[pages];
    id root = IWSDocumentRootForScriptObject(container);
    if (![root respondsToSelector:@selector(paginatedPageController)]) return NO;
    if ([[root settings] hasBody]) {
        IWSFail(errAEEventFailed, @"The pages of a document with body text come from its text. Delete the text, or the section.");
        return YES;
    }
    NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
    for (id page in pages) [indexes addIndex:[[page info] pageIndex]];
    [indexes enumerateIndexesWithOptions:NSEnumerationReverse usingBlock:^(NSUInteger index, BOOL *stop) {
        NSUInteger section = [[root paginatedPageController] sectionIndexForPageIndex:index forceLayout:YES];
        IWSEnqueue(root, [[NSClassFromString(@"TPDeleteSectionCommand") alloc] initWithDocumentRoot:root sectionIndex:section]);
    }];
    // So that the pages can be counted at once.
    [[root paginatedPageController] layoutThroughPageIndex:NSIntegerMax];
    return YES;
}

// move page 3 of document 1 (or move current page of document 1): Cocoa
// would remove the page and insert it again, which a document can't do,
// and raise an exception.
static BOOL IWSMovePages(NSMoveCommand *command)
{
    if (![[[command keySpecifier] key] isEqualToString:@"scriptAllPages"]) return NO;
    id root = IWSDocumentRootForScriptObject([[command receiversSpecifier] objectsByEvaluatingSpecifier]);
    if ([[root settings] hasBody]) IWSFail(errAEEventFailed, @"The pages of a document with body text come from its text. Move the text instead.");
    else IWSFail(errAEEventFailed, @"A page can’t be moved.");
    return YES;
}

#pragma mark - Where text is

// The page that some text begins on, and where on it: the left of its first
// character and the top and height of the line that is in, in points from
// the top left corner of the page, as the caret would be put there. Body
// text is where the pages are laid out to have it; the text of a shape or
// text box is where its shape is, on whatever page. The text of a table
// cell is laid out only while it is being edited, and is given by its cell:
// the cell's top left corner, on the page that the cell's row is on.
// Text in a header or footer, or in an item of a section master, is on
// every page of its section, and has no one page.

static BOOL IWSCaretLine(NSArray *columns, id layout, NSUInteger index, CGPoint pageOrigin, CGRect *line)
{
    if (![columns count]) return NO;
    id insertion = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:NSMakeRange(index, 0)];
    CGRect caret = [NSClassFromString(@"TSWPColumn") caretRectForInsertionPoint:insertion withColumns:columns];
    if (CGRectIsNull(caret) || CGRectIsInfinite(caret) || caret.size.height <= 0) return NO;
    caret = CGRectApplyAffineTransform(caret, [layout transformInRoot]);
    *line = CGRectOffset(caret, -pageOrigin.x, -pageOrigin.y);
    return YES;
}

// isCell is YES if line is the frame of a cell.
static BOOL IWSLocateText(id text, NSUInteger *pageIndex, CGRect *line, BOOL *isCell)
{
    id storage = [text storage], root = IWSDocumentRoot(storage);
    if (![root respondsToSelector:@selector(paginatedPageController)]) return NO;
    NSUInteger index = [text storageRange].location;
    *isCell = NO;
    if (storage == [root bodyStorage]) {
        id pages = [root paginatedPageController];
        NSUInteger page = [pages pageIndexForCharIndex:index forceLayout:YES];
        if (page == NSNotFound || page >= [pages pageCount]) return NO;
        __block BOOL found = NO;
        [pages withPageLayoutAtIndex:page executeBlock:^(id pageLayout) {
            id body = [pageLayout bodyLayout];
            CGAffineTransform origin = [pageLayout transformInRoot];
            found = body && IWSCaretLine([(id <TSWPLayout>)body columns], body, index, CGPointMake(origin.tx, origin.ty), line);
        }];
        *pageIndex = page;
        return found;
    }
    id owner = [storage parentInfo];
    if ([owner isKindOfClass:NSClassFromString(@"TSWPShapeInfo")]) {
        return IWSWithPageLayouts(owner, ^BOOL(id layout, NSUInteger page, CGPoint pageOrigin) {
            id contained = [layout respondsToSelector:@selector(containedLayout)] ? [layout containedLayout] : nil;
            *pageIndex = page;
            return contained && IWSCaretLine([(id <TSWPLayout>)contained columns], contained, index, pageOrigin, line);
        });
    }
    id cell = text;
    while (cell && ![cell isKindOfClass:NSClassFromString(@"TMAScriptCellRangeWrapper")]) cell = [cell respondsToSelector:@selector(container)] ? [cell container] : nil;
    id table = [cell tableInfoProxy], tableInfo = [table info], model = [tableInfo tableModel];
    if (!tableInfo) return NO;
    IWSCellID origin = [cell cellRange].origin;
    *isCell = YES;
    return IWSWithPageLayouts(tableInfo, ^BOOL(id layout, NSUInteger page, CGPoint pageOrigin) {
        // Each page has the rows of the table that it shows, after the
        // header rows again when they repeat.
        NSUInteger first = 0;
        id hint = [layout layoutHint];
        if (hint) {
            IWSCellRange rows = [hint cellRange];
            if (origin.row < rows.origin.row || origin.row >= rows.origin.row + rows.size.rows) return NO;
            first = rows.origin.row;
        }
        CGRect frame;
        if (!IWSGetTableFrame(layout, &frame)) return NO;
        // Across the columns and down the rows before the cell, as wide and
        // as high as a script has them.
        CGPoint corner = CGPointMake(frame.origin.x - pageOrigin.x, frame.origin.y - pageOrigin.y);
        for (NSUInteger column = 0; column < origin.column; column++) {
            if (![model hidingStateForColumn:(unsigned char)column]) corner.x += [[[table objectInScriptColumnsAtIndex:column] valueForKey:@"scriptWidth"] doubleValue];
        }
        NSUInteger headers = first > 0 && [model repeatingHeaderRowsEnabled] ? MIN([model numberOfHeaderRows], first) : 0;
        for (NSUInteger row = 0; row < origin.row; row++) {
            if ((row >= headers && row < first) || [model hidingStateForRow:(unsigned short)row]) continue;
            corner.y += [[[table objectInScriptRowsAtIndex:row] valueForKey:@"scriptHeight"] doubleValue];
        }
        *line = (CGRect){ corner, CGSizeZero };
        *pageIndex = page;
        return YES;
    });
}

@interface IWSTextOnPage : NSObject
@end

@implementation IWSTextOnPage

- (id)scriptContainingPage
{
    NSUInteger page = NSNotFound;
    CGRect line;
    BOOL isCell;
    if (!IWSLocateText(self, &page, &line, &isCell)) return nil;
    NSArray *pages = [IWSDocumentForRoot(IWSDocumentRoot([(id)self storage])) scriptAllPages];
    return page < [pages count] ? [pages objectAtIndex:page] : nil;
}

- (id)scriptPosition
{
    NSUInteger page = NSNotFound;
    CGRect line;
    BOOL isCell;
    if (!IWSLocateText(self, &page, &line, &isCell)) return nil;
    return [NSClassFromString(@"TMAScriptUtilities") scriptValueForPoint:line.origin];
}

- (id)scriptLineHeight
{
    NSUInteger page = NSNotFound;
    CGRect line;
    BOOL isCell;
    if (!IWSLocateText(self, &page, &line, &isCell) || isCell) return nil;
    return @(round(line.size.height * 100) / 100);
}

@end

#pragma mark - Section masters

// Arrange ▸ Section Masters ▸ Move Object to Section Master puts an item on
// the master of its page (TPPageMaster): it is then drawn on every page that
// shows the master, behind the text, and can be selected only once Make
// Master Objects Selectable is on. Which master a page shows is up to the
// section (TPPageController): that of its first page if the first page of
// the section is different, that of its left pages (the second, the fourth…
// page of the document) if left and right pages are different, and otherwise
// the one that every page then shows. (Pages 5 sets neither; a document from
// Pages '09 or Word can have them.) An item on a master has its position on
// the page, as an item of a page has.
//
// The masters in use are the elements of a section, each a container of
// items as a page is. iWork's own scripting of a container inserts and
// deletes items through the canvas, which knows nothing of masters; those
// are done here with the commands of the menu command.

#define IWSSectionMastersKey @"scriptSectionMasters"

enum { IWSMasterPagesAll = 'SMal', IWSMasterPagesFirst = 'SMfp', IWSMasterPagesLeft = 'SMlp', IWSMasterPagesRight = 'SMrp' };

static Class IWSSectionMasterClass(void);

// The types of the masters a section has in use, in the order of the pages.
static NSArray *IWSMasterTypes(id section)
{
    NSMutableArray *types = [NSMutableArray array];
    if ([section pageMasterFirstPageDifferent]) [types addObject:@(IWSPageMasterFirst)];
    [types addObject:@(IWSPageMasterOdd)];
    if ([section pageMasterEvenOddPagesDifferent]) [types addObject:@(IWSPageMasterEven)];
    return types;
}

static int IWSMasterType(id master)
{
    id section = [master section];
    for (int type = IWSPageMasterFirst; type <= IWSPageMasterOdd; type++) {
        if ([section pageMasterForType:type] == master) return type;
    }
    return -1;
}

static id IWSSectionMasterObject(id master)
{
    if (!master || IWSMasterType(master) < 0) return nil;
    return [[IWSSectionMasterClass() alloc] initWithInfo:master inContainer:[master section] withContainerIdentifier:IWSSectionMastersKey];
}

static BOOL IWSIsSectionMaster(id object)
{
    return [object isKindOfClass:IWSSectionMasterClass()];
}

// The scripting object of an item in a container, of its own kind.
static id IWSItemInContainer(id container, id info)
{
    for (NSString *key in @[@"scriptAllShapes", @"scriptAllTextItems", @"scriptAllLines", @"scriptAllImages", @"scriptAllGroups", @"scriptAllMovies", @"scriptAllAudioClips", @"scriptAllCharts", @"scriptAllTables", @"scriptAllItems"]) {
        for (id item in [container valueForKey:key]) {
            if ([item info] == info) return item;
        }
    }
    return nil;
}

static void IWSReplyWithItemsIn(id container, NSArray *infos)
{
    NSAppleEventDescriptor *list = [NSAppleEventDescriptor listDescriptor];
    for (id info in infos) {
        NSAppleEventDescriptor *descriptor = [[IWSItemInContainer(container, info) objectSpecifier] descriptor];
        if (descriptor) [list insertDescriptor:descriptor atIndex:[list numberOfItems] + 1];
    }
    NSAppleEventDescriptor *reply = [[NSAppleEventManager sharedAppleEventManager] currentReplyAppleEvent];
    if ([list numberOfItems]) [reply setParamDescriptor:[list numberOfItems] == 1 ? [list descriptorAtIndex:1] : list forKeyword:keyDirectObject];
}

// Items of pages onto a master, as the menu command moves them: an item
// that moves with the text is first fixed on its page where it is.
static BOOL IWSPutOnMaster(NSArray *infos, id master)
{
    id root = IWSDocumentRoot(master);
    NSMutableSet *anchored = [NSMutableSet set];
    for (id info in infos) {
        if ([[info parentInfo] isKindOfClass:NSClassFromString(@"TSDGroupInfo")]) {
            IWSFail(errAEEventFailed, @"An item of a group can’t go on a section master by itself; move the group.");
            return NO;
        }
        if (![root pageMastersAllowDrawable:info]) {
            IWSFail(errAEEventFailed, @"Only an item that is fixed on its page or moves with the text, and isn’t locked, can go on a section master; an inline item can’t.");
            return NO;
        }
        if ([info owningAttachmentNoRecurse]) [anchored addObject:info];
    }
    // Master objects aren't selected while they can't be: what was selected
    // of the items is no more, as with the menu command.
    id editor = [[IWSSectionMasterObject(master) interactiveCanvasControllerForInfoProxy:nil] canvasEditor];
    if ([[[editor canvasSelection] infos] intersectsSet:[NSSet setWithArray:infos]]) {
        [editor setSelection:[NSClassFromString(@"TSDCanvasSelection") emptySelection]];
    }
    if ([anchored count]) IWSEnqueue(root, [[NSClassFromString(@"TPMoveDrawablesFloatingCommand") alloc] initWithDocumentRoot:root pageController:[root paginatedPageController] drawables:anchored changeSelection:NO]);
    IWSEnqueue(root, [[NSClassFromString(@"TPRemoveDrawablesCommand") alloc] initWithDocumentRoot:root drawables:[NSSet setWithArray:infos]]);
    IWSEnqueue(root, [[NSClassFromString(@"TPInsertMasterDrawablesCommand") alloc] initWithContext:[root context] masterDrawableProvider:master drawables:infos drawableIndex:[master countOfMasterDrawables]]);
    return YES;
}

// Items of a master onto a page, in front of its other items. Pages puts a
// copy there, as the menu command does, and answers the copies.
static NSArray *IWSPutOnPage(NSArray *infos, id master, NSUInteger pageIndex)
{
    id root = IWSDocumentRoot(master);
    IWSEnqueue(root, [[NSClassFromString(@"TPRemoveMasterDrawablesCommand") alloc] initWithContext:[root context] masterDrawableProvider:master drawables:infos]);
    NSMutableArray *copies = [NSMutableArray array];
    for (id info in infos) {
        id copy = [info copyWithContext:[root context]];
        IWSEnqueue(root, [[NSClassFromString(@"TPInsertDrawablesCommand") alloc] initWithDocumentRoot:root drawables:@[copy] pageIndex:pageIndex zOrder:[[root drawablesZOrder] drawableCount]]);
        [copies addObject:copy];
    }
    return copies;
}

// move shape 1 of page 1 to section master 1 of section 1, and back:
// move shape 1 of section master 1 of section 1 to page 3.
static BOOL IWSMoveToOrFromMaster(NSMoveCommand *command)
{
    id moved = [[command keySpecifier] objectsByEvaluatingWithContainers:[command evaluatedReceivers]];
    if (moved && ![moved isKindOfClass:[NSArray class]]) moved = @[moved];
    if (![moved count]) return NO;
    for (id item in moved) {
        // Items, and groups, but not pages or masters.
        if (![item isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")]) return NO;
        if ([item isKindOfClass:NSClassFromString(@"TMAScriptDrawableContainerInfoProxy")] && ![item isKindOfClass:NSClassFromString(@"TMAScriptGroupInfoProxy")]) return NO;
    }
    NSPositionalSpecifier *location = [[command arguments] objectForKey:@"ToLocation"];
    if (![location isKindOfClass:[NSPositionalSpecifier class]]) return NO;
    [location setInsertionClassDescription:[NSScriptClassDescription classDescriptionForClass:NSClassFromString(@"TMAScriptInfoProxy")]];
    [location evaluate];
    id container = [location insertionContainer], from = [[moved objectAtIndex:0] container];
    BOOL toMaster = IWSIsSectionMaster(container), fromMaster = IWSIsSectionMaster(from);
    // Moving in front of or behind the others of the same master is for Drawables.m.
    if (!toMaster && !fromMaster) return NO;
    if (toMaster && fromMaster && [container info] == [from info]) return NO;
    NSArray *infos = [moved valueForKey:@"info"];
    for (id item in moved) {
        if (IWSIsSectionMaster([item container]) != fromMaster || (fromMaster && [[item container] info] != [from info])) {
            IWSFail(errAEEventFailed, @"The items moved must all be on the same section master, or all on pages.");
            return YES;
        }
    }
    id root = IWSDocumentRoot([infos objectAtIndex:0]);
    if (toMaster) {
        __block NSArray *items = infos;
        __block BOOL put = NO;
        IWSPerformGrouped(root, ^{
            if (fromMaster) {
                // From one master to another: off the first onto a page, and on.
                items = IWSPutOnPage(infos, [from info], 0);
            }
            put = IWSPutOnMaster(items, [container info]);
        });
        if (put) IWSReplyWithItemsIn(container, items);
        return YES;
    }
    if (![container isKindOfClass:NSClassFromString(@"TPPageScriptInfoProxy")]) {
        IWSFail(errAEEventFailed, @"An item on a section master is moved to a page (move shape 1 of section master 1 of section 1 to page 1), or to another section master.");
        return YES;
    }
    __block NSArray *copies = nil;
    IWSPerformGrouped(root, ^{ copies = IWSPutOnPage(infos, [from info], [[container info] pageIndex]); });
    [[root paginatedPageController] layoutThroughPageIndex:[[container info] pageIndex]];
    IWSReplyWithItemsIn(container, copies);
    return YES;
}

// delete every shape of section master 1 of section 1, as one change.
static BOOL IWSDeleteSectionMasterItems(NSDeleteCommand *command)
{
    id master = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
    if (!IWSIsSectionMaster(master)) return NO;
    id items = [[command keySpecifier] objectsByEvaluatingWithContainers:master];
    if (items && ![items isKindOfClass:[NSArray class]]) items = @[items];
    if (![items count]) return NO;
    for (id item in items) {
        if (![item isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")]) return NO;
        if ([item isLocked]) {
            IWSFail(errAEEventFailed, @"A locked item can’t be deleted.");
            return YES;
        }
    }
    id root = IWSDocumentRoot([master info]);
    IWSEnqueue(root, [[NSClassFromString(@"TPRemoveMasterDrawablesCommand") alloc] initWithContext:[root context] masterDrawableProvider:[master info] drawables:[items valueForKey:@"info"]]);
    return YES;
}

@interface IWSSectionMasterMethods : NSObject
@end

@implementation IWSSectionMasterMethods

- (NSArray *)childInfos
{
    return [[self info] masterDrawables] ?: @[];
}

- (NSScriptObjectSpecifier *)objectSpecifier
{
    id section = [self container];
    NSUInteger index = [IWSMasterTypes(section) indexOfObject:@(IWSMasterType([self info]))];
    NSScriptObjectSpecifier *sectionSpecifier = [section objectSpecifier];
    if (index == NSNotFound || !sectionSpecifier) return nil;
    return [[NSIndexSpecifier alloc] initWithContainerClassDescription:[sectionSpecifier keyClassDescription] containerSpecifier:sectionSpecifier key:IWSSectionMastersKey index:index];
}

- (BOOL)isEqual:(id)object
{
    return IWSIsSectionMaster(object) && [object info] == [self info];
}

- (NSUInteger)hash
{
    return [[self info] hash];
}

// A master is shown by changing what is on it, not by selecting it.
- (void)becomeSelected
{
}

// What a selection of items of the master is a selection in, for iWork's
// setters that select an item: the document, as for the master objects
// selected in the window.
- (id)modelForSelection:(id)selection
{
    return IWSDocumentRoot([self info]);
}

- (BOOL)isLocked
{
    return NO;
}

- (id)scriptShownOn
{
    id section = [self container];
    switch (IWSMasterType([self info])) {
        case IWSPageMasterFirst: return @(IWSMasterPagesFirst);
        case IWSPageMasterEven: return @(IWSMasterPagesLeft);
        default: return @([section pageMasterEvenOddPagesDifferent] ? IWSMasterPagesRight : IWSMasterPagesAll);
    }
}

// The items made, duplicated or moved here, in front of the others.
- (void)iwsInsertInfos:(NSArray *)infos
{
    id root = IWSDocumentRoot([self info]);
    IWSEnqueue(root, [[NSClassFromString(@"TPInsertMasterDrawablesCommand") alloc] initWithContext:[root context] masterDrawableProvider:[self info] drawables:infos drawableIndex:[[self info] countOfMasterDrawables]]);
}

// What puts the items of a master in front of or behind each other, as the
// Arrange menu does with master objects selectable.
- (id)iwsZOrderArranger
{
    id editor = [[self interactiveCanvasControllerForInfoProxy:self] canvasEditor];
    return [[NSClassFromString(@"TPDrawableDocSetupZOrderArranger") alloc] initWithCanvasEditor:editor masterDrawableProvider:[self info]];
}

// make new shape at section master 1 of section 1 with properties {…}
// iWork makes the item on a page of the section, as Insert does, which is
// then moved onto the master: two changes, as in the window.
- (id)scriptHandleCreateCommand:(NSScriptCommand *)command
{
    NSString *className = [[(NSCreateCommand *)command createClassDescription] implementationClassName];
    if ([className isEqualToString:@"TMAScriptGroupInfoProxy"]) {
        return IWSFail(errAEEventFailed, @"A group is made of the items of a page; make it there, and move it to the section master.");
    }
    id master = [self info], root = IWSDocumentRoot(master);
    id document = IWSDocumentForRoot(root);
    NSArray *pages = [document scriptAllPages];
    id page = [pages firstObject];
    for (id each in pages) {
        if ([[root paginatedPageController] masterDrawableProviderForPageIndex:[[each info] pageIndex]] == master) { page = each; break; }
    }
    if (!page) return IWSFail(errAEEventFailed, @"The item couldn’t be made.");
    id made = [page scriptHandleCreateCommand:command];
    if ([command scriptErrorNumber] != noErr) return nil;
    id item = [made isKindOfClass:[NSScriptObjectSpecifier class]] ? [made objectsByEvaluatingSpecifier] : made;
    if (![item isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")]) return made;
    id info = [item info];
    if (!IWSPutOnMaster(@[info], master)) return nil;
    return [IWSItemInContainer(self, info) objectSpecifier];
}

- (void)removeValueAtIndex:(NSUInteger)index fromPropertyWithKey:(NSString *)key
{
    NSArray *items = [self valueForKey:key];
    if (index >= [items count]) return;
    id item = [items objectAtIndex:index];
    if ([item isLocked]) {
        IWSFail(errAEEventFailed, @"A locked item can’t be deleted.");
        return;
    }
    id root = IWSDocumentRoot([self info]);
    IWSEnqueue(root, [[NSClassFromString(@"TPRemoveMasterDrawablesCommand") alloc] initWithContext:[root context] masterDrawableProvider:[self info] drawables:@[[item info]]]);
}

@end

// The class of the scripting object of a master: iWork's container of items,
// with the methods above.
static Class IWSSectionMasterClass(void)
{
    static Class class;
    if (!class) {
        class = objc_allocateClassPair(NSClassFromString(@"TMAScriptDrawableContainerInfoProxy"), "IWSSectionMaster", 0);
        if (class) {
            objc_registerClassPair(class);
            IWSCopyMethods("IWSSectionMasterMethods", "IWSSectionMaster");
        }
    }
    return class;
}

@interface IWSSectionMasters : NSObject
@end

@implementation IWSSectionMasters

- (NSArray *)scriptSectionMasters
{
    NSMutableArray *masters = [NSMutableArray array];
    for (NSNumber *type in IWSMasterTypes(self)) {
        id master = IWSSectionMasterObject([self pageMasterForType:[type intValue]]);
        if (master) [masters addObject:master];
    }
    return masters;
}

@end

@interface IWSPageSectionMaster : NSObject
@end

@implementation IWSPageSectionMaster

// The master whose items the page shows.
- (id)scriptSectionMaster
{
    id root = IWSDocumentRootForScriptObject(self);
    return IWSSectionMasterObject([[root paginatedPageController] masterDrawableProviderForPageIndex:[[self info] pageIndex]]);
}

@end

#pragma mark - Tables of contents

// A table of contents is a character of the body text, an attachment
// (TSWPTOCAttachment) whose drawable lists the headings: the paragraphs
// whose styles its settings show, with their page numbers.
@interface IWSTableOfContents : NSObject
@property (strong) id document;
@property (strong) id attachment;
@end

@implementation IWSTableOfContents

// The scope of Insert > Table of Contents > Document.
enum { IWSTOCScopeDocument = 1 };

static NSArray *IWSTOCAttachments(id root)
{
    id storage = [root bodyStorage];
    NSMutableArray *attachments = [NSMutableArray array];
    for (NSUInteger index = 0; index < [storage attachmentCount]; index++) {
        id attachment = [storage attachmentAtAttachmentIndex:index outCharIndex:NULL];
        if ([attachment isKindOfClass:NSClassFromString(@"TSWPTOCAttachment")]) [attachments addObject:attachment];
    }
    return attachments;
}

static NSArray *IWSTablesOfContents(id document)
{
    NSMutableArray *tables = [NSMutableArray array];
    for (id attachment in IWSTOCAttachments([document documentRoot])) {
        IWSTableOfContents *table = [[IWSTableOfContents alloc] init];
        table.document = document;
        table.attachment = attachment;
        [tables addObject:table];
    }
    return tables;
}

- (NSScriptObjectSpecifier *)objectSpecifier
{
    NSUInteger index = [IWSTOCAttachments([_document documentRoot]) indexOfObjectIdenticalTo:_attachment];
    if (index == NSNotFound) return nil;
    NSScriptClassDescription *description = [NSScriptClassDescription classDescriptionForClass:[_document class]];
    return [[NSIndexSpecifier alloc] initWithContainerClassDescription:description containerSpecifier:[_document objectSpecifier] key:@"scriptTablesOfContents" index:index];
}

- (id)scriptCharacterOffset
{
    NSUInteger index = [_attachment findCharIndex];
    return index == NSNotFound ? nil : @(index + 1);
}

// Pages lists the headings again a moment after the pages have been laid
// out; a script that has just changed the text, or made the table, gets
// the list as it is going to be.
- (NSArray *)scriptEntries
{
    id root = [_document documentRoot], controller = [root tocController];
    [[root paginatedPageController] layoutThroughPageIndex:NSIntegerMax];
    if ([controller enabled]) {
        [[root accessController] performWrite:^{
            @synchronized (controller) {
                [controller p_buildTOCData];
            }
        }];
    }
    NSMutableArray *entries = [NSMutableArray array];
    for (id entry in [[_attachment tocInfo] tocEntries]) [entries addObject:[entry heading] ?: @""];
    return entries;
}

// The settings are those of the inspector's Table of Contents pane. Each
// change is a new copy of them, as the inspector makes.
static void IWSChangeTOCSettings(IWSTableOfContents *table, void (^change)(id settings))
{
    id info = [table.attachment tocInfo], root = [table.document documentRoot];
    id settings = [[info tocSettings] copy];
    change(settings);
    IWSEnqueueTOCChange(root, [[NSClassFromString(@"TSWPModifyTOCSettingsForTOCInfoCommand") alloc] initWithTOCInfo:info tocSettings:settings]);
}

// TSWPTOCScope, in the order of the pane's menu.
static const unsigned int IWSTOCScopes[] = { 1, 'TCdc', 2, 'TCsc', 0, 'TCnx' };

- (FourCharCode)scriptScope
{
    return IWSCodeForValue(IWSTOCScopes, 6, [[[_attachment tocInfo] tocSettings] scope]);
}

- (void)setScriptScope:(FourCharCode)code
{
    int scope = IWSValueForCode(IWSTOCScopes, 6, code);
    if (scope == [[[_attachment tocInfo] tocSettings] scope]) return;
    IWSChangeTOCSettings(self, ^(id settings) {
        [settings setScope:scope];
    });
}

// The styles the table lists, in the order of the style menu (any others
// after them).
static NSArray *IWSTOCParagraphStyles(id tocInfo, id root)
{
    NSSet *shown = [[tocInfo tocSettings] paragraphStylesShownInTOC];
    NSMutableArray *styles = [NSMutableArray array];
    for (id style in IWSNamedParagraphStyles(root)) {
        if ([shown containsObject:style]) [styles addObject:style];
    }
    for (id style in shown) {
        if (![styles containsObject:style]) [styles addObject:style];
    }
    return styles;
}

- (NSArray *)scriptIncludedStyles
{
    NSMutableArray *objects = [NSMutableArray array];
    for (id style in IWSTOCParagraphStyles([_attachment tocInfo], [_document documentRoot])) [objects addObject:IWSParagraphStyleObject(style)];
    return objects;
}

// As ticking and unticking styles in the pane does: a style the table has
// listed before gets back the entry style it had, and a new one starts with
// the theme's.
- (void)setScriptIncludedStyles:(id)value
{
    id root = [_document documentRoot];
    NSMutableArray *styles = [NSMutableArray array];
    for (id item in ([value isKindOfClass:[NSArray class]] ? value : @[value])) {
        id style = IWSParagraphStyleFromScriptValue(item, root);
        if (!style) return;
        if (![styles containsObject:style]) [styles addObject:style];
    }
    id fallback = [[[root theme] stylesheet] styleWithIdentifier:@"toc-entry-style-default"];
    IWSChangeTOCSettings(self, ^(id settings) {
        for (id style in [settings paragraphStylesShownInTOC]) {
            if (![styles containsObject:style]) [settings addIndexedStyle:style withEntryStyle:[settings entryStyleForParagraphStyle:style] showInTOC:NO];
        }
        for (id style in styles) {
            id entryStyle = [settings entryStyleForParagraphStyle:style] ?: fallback;
            if (!entryStyle) continue;
            if (![entryStyle stylesheet]) [[root stylesheet] addStyle:entryStyle withIdentifier:[entryStyle name]];
            [settings addIndexedStyle:style withEntryStyle:entryStyle showInTOC:YES];
        }
    });
}

// The pane's "#'s" column, for all the styles at once: missing value if
// some have page numbers and some don't.
- (id)scriptShowingPageNumbers
{
    id settings = [[_attachment tocInfo] tocSettings];
    NSMutableSet *values = [NSMutableSet set];
    for (id style in [settings paragraphStylesShownInTOC]) {
        [values addObject:@([[settings entryStyleForParagraphStyle:style] intValueForProperty:TSWPTOCShowPageNumber] != 0)];
    }
    return [values count] == 1 ? [values anyObject] : ([values count] ? nil : @YES);
}

- (void)setScriptShowingPageNumbers:(id)value
{
    if (![value isKindOfClass:[NSNumber class]]) {
        IWSFail(errAECoercionFail, @"Showing page numbers is true or false.");
        return;
    }
    id info = [_attachment tocInfo], root = [_document documentRoot];
    id map = [NSClassFromString(@"TSSPropertyMap") propertyMap];
    [map setIntValue:([value boolValue] ? 1 : 0) forProperty:TSWPTOCShowPageNumber];
    NSSet *styles = [[info tocSettings] paragraphStylesShownInTOC];
    if (![styles count]) return;
    IWSEnqueueTOCChange(root, [[NSClassFromString(@"TSWPModifyTOCSettingsForTOCInfoCommand") alloc] initWithTOCInfo:info coalesceable:NO paragraphStyles:styles stylesheet:[root stylesheet] propertyMap:map]);
}

- (NSArray *)scriptEntryStyles
{
    id info = [_attachment tocInfo];
    NSScriptObjectSpecifier *specifier = [self objectSpecifier];
    NSMutableArray *objects = [NSMutableArray array];
    for (id style in IWSTOCParagraphStyles(info, [_document documentRoot])) [objects addObject:IWSTOCEntryStyleObject(info, style, specifier)];
    return objects;
}

@end

@interface IWSPagesTablesOfContents : NSObject
@end

@implementation IWSPagesTablesOfContents

- (NSArray *)scriptTablesOfContents
{
    return IWSTablesOfContents(self);
}

@end

// make new table of contents at before paragraph 1 of body text of document 1
// As with the Insert menu, a page break follows it.
static id IWSMakeTableOfContents(NSCreateCommand *command, id subject)
{
    id text = nil;
    NSUInteger location = 0;
    BOOL inText = IWSTextInsertion(command, subject, &text, &location);
    if ([command scriptErrorNumber] != noErr) return nil;
    id storage = [text storage], root = IWSDocumentRoot(storage);
    if (!inText || ![root respondsToSelector:@selector(bodyStorage)] || storage != [root bodyStorage]) {
        return IWSFail(errAEEventFailed, @"A table of contents is made at a place in the body text: make new table of contents at before paragraph 1 of body text of document 1.");
    }
    id settings = [[[root theme] presetsOfKind:@"TSSTOCSettingsPresetKind"] firstObject];
    if (!settings) {
        settings = [[NSClassFromString(@"TSWPTOCSettings") alloc] initWithContext:[root context]];
        [settings setScope:IWSTOCScopeDocument];
    }
    // The command selects what it put in.
    id document = IWSDocumentForRoot(root);
    IWSKeepingSelection(document, storage, location, ^{
        id selection = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:NSMakeRange(location, 0)];
        IWSEnqueue(root, [[NSClassFromString(@"TSWPInsertTOCCommand") alloc] initWithStorage:storage selection:selection tocSettings:settings withScope:IWSTOCScopeDocument]);
    });
    for (IWSTableOfContents *table in IWSTablesOfContents(document)) {
        if ([table.attachment findCharIndex] != location) continue;
        // The styles first: the rest of the properties are about them.
        NSDictionary *properties = [command resolvedKeyDictionary];
        NSMutableArray *keys = [[properties allKeys] mutableCopy];
        for (NSString *key in @[@"scriptIncludedStyles", @"scriptScope"]) {
            if ([keys containsObject:key]) {
                [keys removeObject:key];
                [keys insertObject:key atIndex:0];
            }
        }
        for (NSString *key in keys) {
            if ([command scriptErrorNumber] != noErr) return nil;
            [table setValue:[table coerceValue:[properties objectForKey:key] forKey:key] forKey:key];
        }
        return [command scriptErrorNumber] == noErr ? [table objectSpecifier] : nil;
    }
    return IWSFail(errAEEventFailed, @"A table of contents can’t be made there.");
}

// Deleting one deletes its character; the page break after it stays.
static BOOL IWSDeleteTablesOfContents(NSDeleteCommand *command)
{
    if (![[[command keySpecifier] key] isEqualToString:@"scriptTablesOfContents"]) return NO;
    id document = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
    id tables = [[command keySpecifier] objectsByEvaluatingWithContainers:document];
    if (!tables) return NO;
    if (![tables isKindOfClass:[NSArray class]]) tables = @[tables];
    NSMutableIndexSet *places = [NSMutableIndexSet indexSet];
    for (IWSTableOfContents *table in tables) {
        if ([table isKindOfClass:[IWSTableOfContents class]] && [table.attachment findCharIndex] != NSNotFound) [places addIndex:[table.attachment findCharIndex]];
    }
    id root = [document documentRoot], storage = [root bodyStorage];
    IWSPerformGrouped(root, ^{
        [places enumerateIndexesWithOptions:NSEnumerationReverse usingBlock:^(NSUInteger place, BOOL *stop) {
            IWSReplaceText(storage, NSMakeRange(place, 1), @"");
        }];
    });
    return YES;
}

#pragma mark - Export as ePub

#define IWSExportEPub @"com.apple.iWork.Pages.exportEPub"

// The Export panel lists languages by their names in the user's language,
// and the ePub exporter looks the name it is given up in that list to write
// its code (taking the user's own language for a name it doesn't know). A
// script gives the name or the ISO 639 code: this is the name for either,
// or nil.
static NSString *IWSEPubLanguageName(NSString *given)
{
    NSLocale *locale = [NSLocale currentLocale];
    for (NSString *code in [NSLocale ISOLanguageCodes]) {
        NSString *name = [locale displayNameForKey:NSLocaleLanguageCode value:code];
        if (!name) continue;
        if ([given caseInsensitiveCompare:name] == NSOrderedSame || [given caseInsensitiveCompare:code] == NSOrderedSame) return name;
    }
    return nil;
}

@interface IWSPagesExport : NSObject
@end

@implementation IWSPagesExport

// export document 1 to file "…" as epub with properties {title:…, author:…,
// genre:…, language:…, cover:…}
// The exporter takes the options of the panel under its own keys, which the
// dictionary's record now names. What a script leaves out starts as the
// panel starts it: the document's name for the title and the user's full
// name for the author.
- (id)handleExportScriptCommand:(NSScriptCommand *)command
{
    NSDictionary *arguments = [command evaluatedArguments];
    if (![arguments[@"ExportFormat"] isEqual:IWSExportEPub]) return ZKOrig(id, command);
    id given = arguments[@"ExportProperties"];
    NSMutableDictionary *options = [given isKindOfClass:[NSDictionary class]] ? [given mutableCopy] : [NSMutableDictionary dictionary];
    for (NSString *key in @[@"title", @"author", @"genre", @"language"]) {
        if (options[key] && ![options[key] isKindOfClass:[NSString class]]) return IWSFail(errAECoercionFail, @"The %@ of an ePub book is text.", key);
    }
    if (!options[@"title"]) options[@"title"] = [[(NSDocument *)self displayName] stringByDeletingPathExtension];
    if (!options[@"author"]) options[@"author"] = NSFullUserName();
    if (options[@"language"]) {
        NSString *name = IWSEPubLanguageName(options[@"language"]);
        if (!name) return IWSFail(errAEEventFailed, @"The language of an ePub book is a language’s name, as the Export panel lists it (\"French\"), or its ISO 639 code (\"fr\").");
        options[@"language"] = name;
    }
    NSMutableDictionary *changed = [[command arguments] mutableCopy];
    changed[@"ExportProperties"] = options;
    [command setArguments:changed];
    return ZKOrig(id, command);
}

@end

#pragma mark - The inspector of a new window

// A document made by "make new document" takes the view state of its
// template, which has the inspector showing and no pane of it (Format or
// Document) chosen; the window's inspector then says "Nothing selected",
// whatever is selected, till Format is clicked twice. (A document made
// from the template chooser has no view state, and shows Format.) An
// inspector that shows keeps the pane the window starts with.
@interface IWSPagesCanvasViewState : NSObject
@end

@implementation IWSPagesCanvasViewState

- (void)archivedViewState:(id)viewState setSelectedInspectorSwitchSegmentIdentifier:(NSString *)identifier
{
    if (!identifier && ![self macInspectorHidden]) identifier = [self macSelectedInspectorSwitchSegmentIdentifier];
    ZKOrig(void, viewState, identifier);
}

@end

@interface IWSPages : NSObject
@end

@implementation IWSPages

+ (void)load
{
    if (!IWSIsPages()) return;
    IWSCopyMethods("IWSPagesDocument", "TPMacDocument");
    IWSCopyMethods("IWSPagesSection", "TPSection");
    IWSAddMethods("IWSPagesDocumentItems", "TPMacDocument");
    IWSCopyMethods("IWSPagesItem", "TMAScriptInfoProxy");
    IWSAddMethods("IWSPagesInlineItem", "TMAScriptInfoProxy");
    IWSCopyMethods("IWSPagesTable", "TMAScriptTableInfoProxy");
    IWSRegisterCreator('cPBk', ^id(NSCreateCommand *command, id container) { return IWSMakeCharacter(command, container, 0x0005); });
    IWSRegisterCreator('cCBk', ^id(NSCreateCommand *command, id container) { return IWSMakeCharacter(command, container, 0x000C); });
    IWSRegisterCreator('cPgN', ^id(NSCreateCommand *command, id container) { return IWSMakeField(command, container, @"TSWPPageNumberAttachment"); });
    IWSRegisterCreator('cPgC', ^id(NSCreateCommand *command, id container) { return IWSMakeField(command, container, @"TSWPPageCountAttachment"); });
    IWSDateFieldTextClass();
    IWSRegisterCreator('cDtF', ^id(NSCreateCommand *command, id container) { return IWSMakeDateField(command, container); });
    IWSRegisterCreator('cSec', ^id(NSCreateCommand *command, id container) { return IWSMakeSection(command, container); });
    IWSCopyMethods("IWSTextFields", "TMAScriptTextStorage");
    IWSCopyMethods("IWSTextOnPage", "TMAScriptTextStorage");
    IWSCopyMethods("IWSTextPlaceholders", "TMAScriptTextStorage");
    IWSCopyMethods("IWSTextColumns", "TMAScriptTextStorage");
    IWSCopyMethods("IWSPagesTablesOfContents", "TPMacDocument");
    IWSRegisterCreator('cTOC', ^id(NSCreateCommand *command, id container) { return IWSMakeTableOfContents(command, container); });
    IWSRegisterCommandHandler([NSDeleteCommand class], ^BOOL(id command) { return IWSDeleteSections(command) || IWSDeletePages(command) || IWSDeleteFields(command) || IWSDeleteTablesOfContents(command) || IWSDeleteSectionMasterItems(command); });
    IWSRegisterCreator('cPag', ^id(NSCreateCommand *command, id container) { return IWSMakePage(command, container); });
    IWSRegisterCommandHandler([NSCreateCommand class], ^BOOL(id command) { return IWSMakeItemInText(command); });
    IWSRegisterCommandHandler([NSMoveCommand class], ^BOOL(id command) { return IWSMoveInText(command) || IWSMoveToOrFromMaster(command) || IWSMovePages(command); });
    IWSSectionMasterClass();
    IWSCopyMethods("IWSSectionMasters", "TPSection");
    IWSCopyMethods("IWSPageSectionMaster", "TPPageScriptInfoProxy");
    IWSAddMethods("IWSPagesCanvasViewState", "TPInteractiveCanvasController");
    IWSAddMethods("IWSPagesExport", "TPMacDocument");
}

@end
