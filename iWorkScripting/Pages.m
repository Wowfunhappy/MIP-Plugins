//
//  Pages.m
//  What is particular to Pages: the page and its margins, sections with
//  their headers and footers, the columns of the text, breaks, page number
//  fields, tables of contents, and items made at, or moved to, a place in
//  the text.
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

// Some of iWork's commands leave what they changed selected, as they do
// when they come from a menu. What was selected before is selected again
// after them: the items, or the text, which moves along if the block puts
// text into the same storage before it, at location.
static void IWSKeepingSelection(id document, id storage, NSUInteger location, void (^block)(void))
{
    id page = [[document scriptAllPages] firstObject];
    id controller = page ? [document interactiveCanvasControllerForInfoProxy:page] : nil;
    id textEditor = nil;
    for (id editor in [[controller editorController] currentEditors]) {
        if ([editor isKindOfClass:NSClassFromString(@"TSWPEditingController")]) textEditor = editor;
    }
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
    IWSPerformGrouped(IWSDocumentRoot(info), ^{
        // Inline is a kind of wrap of an item that moves with the text.
        if ([info isInlineWithText]) [editor setTextWrapType:IWSWrapAutomatic forInfos:infos];
        if (placement == IWSPlacementFixed) {
            [editor setObjectPlacementType:0 forInfos:infos];
        } else {
            if (![info isAnchoredToText]) [editor setObjectPlacementType:1 forInfos:infos];
            if (placement == IWSPlacementInline) [editor setTextWrapType:IWSWrapInline forInfos:infos];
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

// Where in the body text an item that goes with the text is attached.
- (id)scriptCharacterOffset
{
    id attachment = [[self info] owningAttachment];
    if (!attachment) return nil;
    NSUInteger index = [attachment findCharIndex];
    return index == NSNotFound ? nil : @(index + 1);
}

@end

// iWork sets the size of an item through the Arrange inspector's idea of the
// selected item, which an inline item is no part of: setting its width or
// height does nothing. Here they are set with the command that resizes any
// item. The size a script sees is that of the item as it is laid out (a
// chart with its labels and legend); the model's is changed by the
// difference, and again until the two agree, as the labels and legend of a
// chart change with its size. An inline item that isn't in the body text
// (one in a text box) is measured by the model alone.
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
    IWSPerformGrouped(IWSDocumentRoot([self info]), ^{
        long long before = 0;
        for (int round = 0; round < 12; round++) {
            long long now = isHeight ? [self scriptHeight] : [self scriptWidth];
            if (now == length || now == before || [[NSScriptCommand currentCommand] scriptErrorNumber] != noErr) break;
            before = now;
            IWSResizeInlineItem(self, isHeight ? CGSizeMake(0, length - now) : CGSizeMake(length - now, 0));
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
// The place is counted in the text as it is before the move.
//
// An item that moves with the text goes to the top of its new line, a point
// down from it. Pages lays a page out wrongly when such an item, with text
// wrapping around it, is level with the top of its line or less than a tenth
// of a point above it, and the line before holds an inline item too wide to
// sit beside it: the page is laid out with all of its text but drawn only
// down to that line, and the rest of the page's text is lost. ("Move with
// Text" on an item that was inserted inline puts it exactly there.)
static const double IWSAnchoredItemDrop = 1;

static NSUInteger IWSMoveAttachment(id attachment, NSUInteger location)
{
    id storage = [attachment parentStorage];
    NSUInteger index = [attachment findCharIndex];
    // Before or after itself is where it is.
    if (index == NSNotFound || location == index || location == index + 1) return index;
    BOOL moving = [attachment isAnchored];
    id command = [[NSClassFromString(@"TSWPAnchorAttachmentCommand") alloc] initWithStorage:storage attachment:attachment charIndex:location
        hOffsetType:[attachment hOffsetType] hOffset:[attachment hOffset] vOffsetType:(moving ? 0 : [attachment vOffsetType]) vOffset:(moving ? IWSAnchoredItemDrop : [attachment vOffset]) dolcContext:nil];
    IWSEnqueue(IWSDocumentRoot(storage), command);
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

// make new table at after paragraph 12 of body text of document 1
// The item is made on the page where that place is, by iWork's own "make",
// and then put in the text there: inline, unless its placement is given.
// (Not in one group of commands: iWork sets the size of a new item as the
// Arrange inspector would, which an open group gets in the way of. Undo
// takes the item out of the text first, and then takes it away.)
static BOOL IWSMakeItemInText(NSCreateCommand *command)
{
    id place = [[command arguments] objectForKey:@"Location"], text = nil;
    NSUInteger location = 0;
    if (!IWSIsPlaceInText(place) || !IWSTextPlace(place, nil, &text, &location)) {
        [command setScriptErrorNumber:noErr];
        return NO;
    }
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
    id made = nil;
    IWSPlacementDeferred = YES;
    @try {
        made = [[pages objectAtIndex:pageIndex] scriptHandleCreateCommand:command];
    }
    @finally {
        IWSPlacementDeferred = NO;
    }
    id proxy = [made isKindOfClass:[NSScriptObjectSpecifier class]] ? [made objectsByEvaluatingSpecifier] : nil;
    if (![proxy isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")] || [command scriptErrorNumber] != noErr) return YES;
    id info = [proxy info];
    if (placement != IWSPlacementFixed) {
        IWSPerformGrouped(root, ^{ IWSPlaceItem(proxy, location, placement); });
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
        IWSEnqueue(root, [[NSClassFromString(@"TSWPInsertAttachmentCommand") alloc] initWithStorage:storage selection:selection attachment:attachment dolcContext:nil]);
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

@end

static BOOL IWSDeleteFields(NSDeleteCommand *command)
{
    NSString *key = [[command keySpecifier] key];
    if (![key isEqualToString:IWSPageNumbersKey] && ![key isEqualToString:IWSPageCountsKey]) return NO;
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
        IWSEnqueue(root, [[NSClassFromString(@"TPInsertSectionBreakCommand") alloc] initWithStorage:storage selection:selection replaceParagraphBreak:replaces]);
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

// Several items of a page deleted at once (delete every shape of page 1).
// The items of a page that are anchored in the text aren't counted among
// its items from the moment the text changes until it is laid out again, as
// when the first of them goes; iWork then looks for the others at places in
// a list that has got shorter. Each is looked up afresh here.
static BOOL IWSDeletePageItems(NSDeleteCommand *command)
{
    id page = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
    if (![page isKindOfClass:NSClassFromString(@"TPPageScriptInfoProxy")] || [page isLocked]) return NO;
    NSString *key = [[command keySpecifier] key];
    id items = [[command keySpecifier] objectsByEvaluatingWithContainers:page];
    if (![items isKindOfClass:[NSArray class]] || [items count] < 2) return NO;
    for (id item in items) {
        if (![item isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")]) return NO;
    }
    id root = IWSDocumentRootForScriptObject(page);
    for (id info in [[items valueForKey:@"info"] reverseObjectEnumerator]) {
        [[root paginatedPageController] layoutThroughPageIndex:NSIntegerMax];
        NSArray *now = [page valueForKey:key];
        for (NSUInteger index = 0; index < [now count]; index++) {
            if ([[now objectAtIndex:index] info] != info) continue;
            [page removeValueAtIndex:index fromPropertyWithKey:key];
            break;
        }
    }
    return YES;
}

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
        if ([table.attachment findCharIndex] == location) return [table objectSpecifier];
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
    IWSRegisterCreator('cPBk', ^id(NSCreateCommand *command, id container) { return IWSMakeCharacter(command, container, 0x0005); });
    IWSRegisterCreator('cCBk', ^id(NSCreateCommand *command, id container) { return IWSMakeCharacter(command, container, 0x000C); });
    IWSRegisterCreator('cPgN', ^id(NSCreateCommand *command, id container) { return IWSMakeField(command, container, @"TSWPPageNumberAttachment"); });
    IWSRegisterCreator('cPgC', ^id(NSCreateCommand *command, id container) { return IWSMakeField(command, container, @"TSWPPageCountAttachment"); });
    IWSRegisterCreator('cSec', ^id(NSCreateCommand *command, id container) { return IWSMakeSection(command, container); });
    IWSCopyMethods("IWSTextFields", "TMAScriptTextStorage");
    IWSCopyMethods("IWSTextColumns", "TMAScriptTextStorage");
    IWSCopyMethods("IWSPagesTablesOfContents", "TPMacDocument");
    IWSRegisterCreator('cTOC', ^id(NSCreateCommand *command, id container) { return IWSMakeTableOfContents(command, container); });
    IWSRegisterCommandHandler([NSDeleteCommand class], ^BOOL(id command) { return IWSDeleteSections(command) || IWSDeletePages(command) || IWSDeletePageItems(command) || IWSDeleteFields(command) || IWSDeleteTablesOfContents(command); });
    IWSRegisterCreator('cPag', ^id(NSCreateCommand *command, id container) { return IWSMakePage(command, container); });
    IWSRegisterCommandHandler([NSCreateCommand class], ^BOOL(id command) { return IWSMakeItemInText(command); });
    IWSRegisterCommandHandler([NSMoveCommand class], ^BOOL(id command) { return IWSMoveInText(command); });
}

@end
