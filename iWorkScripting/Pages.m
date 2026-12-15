//
//  Pages.m
//  What is particular to Pages: the page and its margins, sections with
//  their headers and footers, breaks, and page number fields.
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

static void IWSShowHeaderFooter(id document, int type, BOOL visible)
{
    id root = [document documentRoot];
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
// the order they have in the text.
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
        if (![attachment respondsToSelector:@selector(drawable)]) continue;
        id info = [attachment drawable];
        if (!info || ![info isInlineWithText] || [infos containsObject:info]) continue;
        if (!inlineInfos) inlineInfos = [NSMutableArray array];
        [inlineInfos addObject:info];
    }
    return inlineInfos ? [infos ?: @[] arrayByAddingObjectsFromArray:inlineInfos] : infos;
}

@end

// How an item sits in the text: where the Arrange inspector has Stay on Page
// and Move with Text, and Text Wrap with its Inline with Text.
@interface IWSPagesItem : NSObject
@end

@implementation IWSPagesItem

enum { IWSPlacementFixed = 'fixd', IWSPlacementMoving = 'move', IWSPlacementInline = 'inli' };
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
    if (placement == [self scriptPlacement]) return;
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

// iWork reads and sets the size of an item through the Arrange inspector's
// idea of the selected item, which an inline item is no part of: its width
// and height read as 0, and setting them does nothing. Here they are read
// from the model and set with the command that resizes any item.
@interface IWSPagesInlineItem : NSObject
@end

@implementation IWSPagesInlineItem

static void IWSResizeInlineItem(id proxy, CGSize size)
{
    id info = [proxy info];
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
    id info = [self info];
    if (![info isInlineWithText]) return ZKOrig(long long);
    return llround([(NSObject *)[info geometry] size].width);
}

- (long long)scriptHeight
{
    id info = [self info];
    if (![info isInlineWithText]) return ZKOrig(long long);
    return llround([(NSObject *)[info geometry] size].height);
}

- (void)setScriptWidth:(long long)width
{
    id info = [self info];
    if (![info isInlineWithText]) ZKOrig(void, width);
    else IWSResizeInlineItem(self, CGSizeMake(width, [(NSObject *)[info geometry] size].height));
}

- (void)setScriptHeight:(long long)height
{
    id info = [self info];
    if (![info isInlineWithText]) ZKOrig(void, height);
    else IWSResizeInlineItem(self, CGSizeMake([(NSObject *)[info geometry] size].width, height));
}

@end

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
    IWSRegisterCommandHandler([NSDeleteCommand class], ^BOOL(id command) { return IWSDeleteSections(command) || IWSDeletePages(command) || IWSDeletePageItems(command); });
    IWSRegisterCreator('cPag', ^id(NSCreateCommand *command, id container) { return IWSMakePage(command, container); });
}

@end
