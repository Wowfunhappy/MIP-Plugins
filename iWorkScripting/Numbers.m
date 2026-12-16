//
//  Numbers.m
//  What is particular to Numbers: sheets.
//
//  Numbers' own dictionary can make, rename and delete sheets. This adds
//  duplicating and moving them, making one at a given place, and the page
//  settings of a sheet.
//
//  It adds the selection of a document: the cells, the items or the text
//  that are selected in its window, to read and to set. And it keeps the
//  window on its sheet, with its selection, when a script sets the size of
//  an item of another sheet.
//
//  It also adds the rules of a table's filter, which only Numbers has: they
//  can be read, made with any condition the Sort & Filter pane offers (or as
//  the Quick Filter makes them), changed, switched on and off and deleted,
//  and a row tells whether the filter hides it.
//
//  A PDF can be exported of one sheet, and with the pages that File > Print
//  prints, as Print Setup lays them out, rather than with each sheet whole
//  on a page, as the Export panel makes it.
//
//  Sheets are made and duplicated with the command that pastes a sheet at a
//  place, and moved with the one that dragging a tab uses; Numbers' own
//  scripting deletes them, through the tab bar's controller
//  (TNMacTabNavigatorViewController). The tab bar shows a sheet that has
//  been put in or moved; when a script did it, the window keeps showing the
//  sheet it showed.
//

#import "Tables.h"
#import "Text.h"

static NSArray *IWSSheets(id document)
{
    return [[document documentRoot] sheets];
}

// The tab bar hears of each sheet that is put in, pasted or moved as the
// command is done, and shows that sheet, as is right when the user has
// clicked + or dragged a tab. While it does that for a script's command,
// the window keeps the sheet it shows, unless that sheet has gone.
static BOOL IWSTabBarCatchingUp;

@interface IWSNumbersTabBar : NSObject
@end

@implementation IWSNumbersTabBar

- (void)asyncProcessChanges:(NSArray *)changes forChangeSource:(id)source
{
    BOOL catchingUp = IWSTabBarCatchingUp;
    IWSTabBarCatchingUp = [NSScriptCommand currentCommand] != nil;
    @try {
        ZKOrig(void, changes, source);
    }
    @finally {
        IWSTabBarCatchingUp = catchingUp;
    }
}

@end

@interface IWSNumbersWindow : NSObject
@end

@implementation IWSNumbersWindow

- (void)setActiveSheet:(id)sheet
{
    id shown = [self activeSheet];
    if (IWSTabBarCatchingUp && shown && [[[[(NSWindowController *)self document] documentRoot] sheets] containsObject:shown]) return;
    ZKOrig(void, sheet);
}

@end

// index is where the sheet would be inserted if it weren't there already.
static void IWSMoveSheet(id document, id sheet, NSUInteger index)
{
    id documentRoot = [document documentRoot];
    NSUInteger source = [IWSSheets(document) indexOfObject:sheet];
    if (source == NSNotFound) return;
    if (index > source) index--;
    if (index == source) return;
    IWSEnqueue(documentRoot, [[NSClassFromString(@"TNCommandDocumentReorderSheet") alloc] initWithDocumentRoot:documentRoot sheet:sheet sourceIndex:source destIndex:index context:[documentRoot context]]);
}

#pragma mark - Sheets

@interface IWSNumbersSheet : NSObject
@end

@implementation IWSNumbersSheet

#pragma mark Page settings

// With auto fit the model has no scale of its own (-1).
- (id)scriptContentScale
{
    double scale = [[self sheet] contentScale];
    return scale > 0 ? @(round(scale * 10000) / 100) : nil;
}

- (void)setScriptContentScale:(id)value
{
    double percent = [value isKindOfClass:[NSNumber class]] ? [value doubleValue] : 0;
    if (!(percent >= 1 && percent <= 1000)) {
        IWSFail(errAECoercionFail, @"The content scale must be a percentage between 1 and 1000.");
        return;
    }
    id sheet = [self sheet];
    IWSEnqueue(IWSDocumentRoot(sheet), [[NSClassFromString(@"TNCommandSetContentScale") alloc] initWithSheet:sheet newContentScale:percent / 100 coalescable:NO context:[sheet context]]);
}

- (id)scriptPageOrientation
{
    return @([[self sheet] inPortraitPageOrientation] ? 'NsPo' : 'NsLa');
}

- (void)setScriptPageOrientation:(id)code
{
    FourCharCode orientation = [code unsignedIntValue];
    if (orientation != 'NsPo' && orientation != 'NsLa') {
        IWSFail(errAECoercionFail, @"Not a page orientation.");
        return;
    }
    id sheet = [self sheet];
    if ((orientation == 'NsPo') == [sheet inPortraitPageOrientation]) return;
    IWSEnqueue(IWSDocumentRoot(sheet), [[NSClassFromString(@"TNCommandSetPageOrientation") alloc] initWithSheet:sheet portraitOrientationBool:orientation == 'NsPo' context:[sheet context]]);
}

- (BOOL)scriptAutoFit
{
    return [[self sheet] isAutofitOn];
}

// The command switches it on or off.
- (void)setScriptAutoFit:(BOOL)flag
{
    id sheet = [self sheet];
    if (flag == [sheet isAutofitOn]) return;
    IWSEnqueue(IWSDocumentRoot(sheet), [[NSClassFromString(@"TNCommandSetAutofitValue") alloc] initWithSheet:sheet context:[sheet context]]);
}

// The rest of the Print Setup inspector of a sheet, set with the commands
// its controls use.

// Page Order: the pages of a sheet too large for one are numbered down its
// columns of pages first (0), or across its rows of pages first (1).
- (id)scriptPageOrder
{
    return @([(id <TNSheet>)[self sheet] pageOrder] == 1 ? 'NsAD' : 'NsDA');
}

- (void)setScriptPageOrder:(id)code
{
    FourCharCode order = [code unsignedIntValue];
    if (order != 'NsDA' && order != 'NsAD') { IWSFail(errAECoercionFail, @"Not a page order."); return; }
    id sheet = [self sheet];
    if ((order == 'NsAD') == ([(id <TNSheet>)sheet pageOrder] == 1)) return;
    IWSEnqueue(IWSDocumentRoot(sheet), [[NSClassFromString(@"TNCommandSetPageOrder") alloc] initWithSheet:sheet pageOrder:order == 'NsAD' context:[sheet context]]);
}

// Page Numbers: "Continue from previous sheet" (missing value), or "Start
// at" a number.
- (id)scriptPageNumberStart
{
    id sheet = [self sheet];
    return [sheet isUsingStartPageNumber] ? @([sheet startPageNumber]) : nil;
}

- (void)setScriptPageNumberStart:(id)value
{
    BOOL starts = [value isKindOfClass:[NSNumber class]];
    if (!starts && [value isKindOfClass:[NSString class]]) { IWSFail(errAECoercionFail, @"The page number start is a number, or missing value."); return; }
    if (starts && [value longLongValue] < 1) { IWSFail(errAECoercionFail, @"Page numbers start at 1 or more."); return; }
    id sheet = [self sheet], root = IWSDocumentRoot(sheet);
    IWSPerformGrouped(root, ^{
        if (starts != [sheet isUsingStartPageNumber]) {
            IWSEnqueue(root, [[NSClassFromString(@"TNCommandSetUsingStartPageNumber") alloc] initWithSheet:sheet enableUsingStartPageNumber:starts context:[sheet context]]);
        }
        if (starts && [value longLongValue] != [sheet startPageNumber]) {
            IWSEnqueue(root, [[NSClassFromString(@"TNCommandSetStartPageNumber") alloc] initWithSheet:sheet startPageNumber:[value longLongValue] context:[sheet context]]);
        }
    });
}

// Page Margins, in points, and the distance of the header from the top of
// the page and of the footer from the bottom.
enum { IWSMarginTop, IWSMarginLeft, IWSMarginBottom, IWSMarginRight, IWSMarginHeader, IWSMarginFooter };

- (double)iwsMargin:(int)margin
{
    id sheet = [self sheet];
    IWSPrintMargins margins = [sheet printMargins];
    switch (margin) {
        case IWSMarginTop: return margins.top;
        case IWSMarginLeft: return margins.left;
        case IWSMarginBottom: return margins.bottom;
        case IWSMarginRight: return margins.right;
        case IWSMarginHeader: return [sheet pageHeaderInset];
    }
    return [sheet pageFooterInset];
}

- (void)iwsSetMargin:(int)margin to:(double)value
{
    id sheet = [self sheet], root = IWSDocumentRoot(sheet);
    CGSize page = [root pageSize];
    if (![sheet inPortraitPageOrientation]) page = CGSizeMake(page.height, page.width);
    IWSPrintMargins margins = [sheet printMargins];
    double header = [sheet pageHeaderInset], footer = [sheet pageFooterInset];
    switch (margin) {
        case IWSMarginTop: margins.top = value; break;
        case IWSMarginLeft: margins.left = value; break;
        case IWSMarginBottom: margins.bottom = value; break;
        case IWSMarginRight: margins.right = value; break;
        case IWSMarginHeader: header = value; break;
        default: footer = value; break;
    }
    if (!(value >= 0) || margins.left + margins.right >= page.width || margins.top + margins.bottom >= page.height || header + footer >= page.height) {
        IWSFail(errAECoercionFail, @"A margin can’t be negative, and the margins must leave room on the page.");
        return;
    }
    if (margin == IWSMarginHeader || margin == IWSMarginFooter) {
        IWSEnqueue(root, [[NSClassFromString(@"TNCommandSetPrinterHeaderFooterInsets") alloc] initWithSheet:sheet headerInset:header footerInset:footer context:[sheet context]]);
    } else {
        IWSEnqueue(root, [[NSClassFromString(@"TNCommandSetPrinterMargins") alloc] initWithSheet:sheet printMargins:margins context:[sheet context]]);
    }
}

#define IWS_MARGIN(Name, Margin) \
    - (double)script##Name { return [self iwsMargin:Margin]; } \
    - (void)setScript##Name:(double)value { [self iwsSetMargin:Margin to:value]; }

IWS_MARGIN(TopMargin, IWSMarginTop)
IWS_MARGIN(LeftMargin, IWSMarginLeft)
IWS_MARGIN(BottomMargin, IWSMarginBottom)
IWS_MARGIN(RightMargin, IWSMarginRight)
IWS_MARGIN(HeaderMargin, IWSMarginHeader)
IWS_MARGIN(FooterMargin, IWSMarginFooter)

// The header and footer of the printed pages, each in three parts, typed
// in the Print Setup view (where Insert > Page Number and Page Count put
// their fields). A rich text object of the sheet; setting it replaces the
// text.
enum { IWSHeader, IWSFooter };

- (id)iwsHeaderFooter:(int)type part:(int)part key:(NSString *)key
{
    id storage = [[self sheet] headerFooter:type fragmentAtIndex:part];
    if (!storage) return nil;
    return [[NSClassFromString(@"TMAScriptTextStorage") alloc] initWithStorage:storage container:self key:key rangeProvider:^NSRange {
        return NSMakeRange(0, [storage length]);
    }];
}

- (void)iwsSetHeaderFooter:(int)type part:(int)part to:(id)value
{
    NSString *string = IWSStringFromScriptValue(value);
    if (!string) { IWSFail(errAECoercionFail, @"A header or footer can only be set to text."); return; }
    id sheet = [self sheet], storage = [sheet headerFooter:type fragmentAtIndex:part];
    if (!storage) return;
    IWSPerformGrouped(IWSDocumentRoot(sheet), ^{
        IWSReplaceText(storage, NSMakeRange(0, [storage length]), string);
    });
}

#define IWS_HEADER_FOOTER(Name, Type, Part) \
    - (id)script##Name { return [self iwsHeaderFooter:Type part:Part key:@"script" #Name]; } \
    - (void)setScript##Name:(id)value { [self iwsSetHeaderFooter:Type part:Part to:value]; }

IWS_HEADER_FOOTER(LeftHeader, IWSHeader, 0)
IWS_HEADER_FOOTER(CenterHeader, IWSHeader, 1)
IWS_HEADER_FOOTER(RightHeader, IWSHeader, 2)
IWS_HEADER_FOOTER(LeftFooter, IWSFooter, 0)
IWS_HEADER_FOOTER(CenterFooter, IWSFooter, 1)
IWS_HEADER_FOOTER(RightFooter, IWSFooter, 2)

// "Repeat table headers": the header rows and columns of every table of the
// sheet, on each page. On if any table has either, as in the inspector.
- (BOOL)scriptHeadersRepeated
{
    for (id table in [[self sheet] tableInfos]) {
        id model = [table tableModel];
        if ([model repeatingHeaderRowsEnabled] || [model repeatingHeaderColumnsEnabled]) return YES;
    }
    return NO;
}

- (void)setScriptHeadersRepeated:(BOOL)flag
{
    id root = IWSDocumentRoot([self sheet]);
    IWSPerformGrouped(root, ^{
        for (id table in [[self sheet] tableInfos]) {
            for (int direction = 0; direction <= 1; direction++) {
                IWSEnqueue(root, [[NSClassFromString(@"TSTCommandSetRepeatingHeaderEnabled") alloc] initWithTableInfo:table enableRepeatingHeader:flag inDirection:direction context:[table context]]);
            }
        }
    });
}

+ (void)load
{
    IWSAddMethods("IWSNumbersSheet", "TNSheetScriptInfoProxy");
}

@end

#pragma mark - Page numbers, page counts and dates in text

// make new page number at end of center footer of sheet 1
// Insert > Page Number, Page Count and Date & Time, for the header and
// footer of a sheet (and any other text that can have them). A page number
// or count is an attachment, a single character of the text; a date is a
// smart field over the text that shows it. Each kind is an element of the
// text it is in.
#define IWSPageNumbersKey @"scriptPageNumbers"
#define IWSPageCountsKey  @"scriptPageCounts"
#define IWSDateFieldsKey  @"scriptDateFields"
// Placeholder text (Format ▸ Advanced ▸ Define as Text Placeholder) is Pages'
// (IWSTextPlaceholders, Pages.m); its elements are deleted as fields are.
#define IWSPlaceholderTextsKey @"scriptPlaceholderTexts"

enum { IWSPageFieldElementKind = 0x20, IWSDateTimeSmartFieldKind = 8 };

// The commands that insert a field, and the one that changes a date, leave
// the insertion point after it, as typing does, and the window goes there:
// to the field's sheet, into the header or footer. For a script the
// selection stays where it was.
static BOOL IWSSelectionKept;

static void IWSEnqueueKeepingSelection(id documentRoot, id command)
{
    IWSSelectionKept = YES;
    @try {
        IWSEnqueue(documentRoot, command);
    }
    @finally {
        IWSSelectionKept = NO;
    }
}

@interface IWSFieldCommand : NSObject
@end

@implementation IWSFieldCommand

- (void)setSelection:(id)selection onStorage:(id)storage withFlags:(unsigned long long)flags
{
    if (!IWSSelectionKept) ZKOrig(void, selection, storage, flags);
}

@end

static NSArray *IWSFieldsOfText(id text, NSString *key)
{
    id storage = [text storage];
    NSRange whole = [text storageRange];
    NSMutableArray *fields = [NSMutableArray array];
    if ([key isEqualToString:IWSDateFieldsKey]) {
        for (id field in [storage smartFieldsWithAttributeKind:TSWPSmartFieldAttribute intersectingRange:whole]) {
            NSRange range = [field range];
            if (![field isKindOfClass:NSClassFromString(@"TSWPDateTimeSmartField")] || NSIntersectionRange(range, whole).length != range.length) continue;
            [fields addObject:IWSTextElementObject(text, storage, key, range, [fields count], 'cDtF')];
        }
        return fields;
    }
    BOOL numbers = [key isEqualToString:IWSPageNumbersKey];
    Class class = NSClassFromString(numbers ? @"TSWPPageNumberAttachment" : @"TSWPPageCountAttachment");
    for (NSUInteger index = 0; index < [storage attachmentCount]; index++) {
        NSUInteger place = NSNotFound;
        id attachment = [storage attachmentAtAttachmentIndex:index outCharIndex:&place];
        if (![attachment isMemberOfClass:class] || !NSLocationInRange(place, whole)) continue;
        [fields addObject:IWSTextElementObject(text, storage, key, NSMakeRange(place, 1), [fields count], numbers ? 'cPgN' : 'cPgC')];
    }
    return fields;
}

// The new field is answered as itself (date field 1 of …), so that a date
// can be given its format straight away.
static id IWSMakeTextField(NSCreateCommand *command, id subject, NSString *key)
{
    id text = nil;
    NSUInteger location = 0;
    if (!IWSTextInsertion(command, subject, &text, &location)) return nil;
    id storage = [text storage], root = IWSDocumentRoot(storage);
    id selection = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:NSMakeRange(location, 0)];
    if ([key isEqualToString:IWSDateFieldsKey]) {
        if (![storage allowsSmartFieldKind:IWSDateTimeSmartFieldKind]) return IWSFail(errAEEventFailed, @"This text can’t have a date.");
        // As the menu item makes it: today's date, in full, with no time.
        id field = [[NSClassFromString(@"TSWPDateTimeSmartField") alloc] initWithLocaleIdentifier:nil dateStyle:NSDateFormatterFullStyle timeStyle:NSDateFormatterNoStyle format:nil autoUpdate:NO context:[root context]];
        IWSEnqueueKeepingSelection(root, [[NSClassFromString(@"TSWPInsertDateTimeFieldCommand") alloc] initWithStorage:storage selection:selection dateTimeField:field]);
    } else {
        if (![storage allowsElementKind:IWSPageFieldElementKind]) return IWSFail(errAEEventFailed, @"This text can’t have a page number or page count.");
        NSString *class = [key isEqualToString:IWSPageNumbersKey] ? @"TSWPPageNumberAttachment" : @"TSWPPageCountAttachment";
        id attachment = [[NSClassFromString(class) alloc] initWithContext:[root context]];
        IWSEnqueueKeepingSelection(root, [[NSClassFromString(@"TSWPInsertAttachmentCommand") alloc] initWithStorage:storage selection:selection attachment:attachment dolcContext:nil]);
    }
    for (id field in IWSFieldsOfText(text, key)) {
        if ([field storageRange].location == location) return [field objectSpecifier];
    }
    return nil;
}

// delete page number 1 of center footer of sheet 1: its text is deleted.
static BOOL IWSDeleteTextFields(NSDeleteCommand *command)
{
    NSString *key = [[command keySpecifier] key];
    if (![@[IWSPageNumbersKey, IWSPageCountsKey, IWSDateFieldsKey, IWSPlaceholderTextsKey] containsObject:key ?: @""]) return NO;
    id text = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
    id fields = [[command keySpecifier] objectsByEvaluatingWithContainers:text];
    // No such field: the error is the one getting it gives (Commands.m).
    if (!fields) return NO;
    if (![fields isKindOfClass:[NSArray class]]) fields = @[fields];
    for (id field in [fields reverseObjectEnumerator]) IWSReplaceText([field storage], [field storageRange], @"");
    return YES;
}

// The Date & Time pop-over: Set Date (and Set to Today), and the Format
// menu, whose formats are a style of date and one of time. The date's text
// changes with them.
static const unsigned int IWSDateFieldStyles[] = {
    NSDateFormatterNoStyle, 'mvrn', NSDateFormatterShortStyle, 'NsF1', NSDateFormatterMediumStyle, 'NsF2',
    NSDateFormatterLongStyle, 'NsF3', NSDateFormatterFullStyle, 'NsF4',
};

@interface IWSNumbersTextFields : NSObject
@end

@implementation IWSNumbersTextFields

- (NSArray *)scriptPageNumbers { return IWSFieldsOfText(self, IWSPageNumbersKey); }
- (NSArray *)scriptPageCounts { return IWSFieldsOfText(self, IWSPageCountsKey); }
- (NSArray *)scriptDateFields { return IWSFieldsOfText(self, IWSDateFieldsKey); }

- (id)iwsDateField
{
    NSRange range = [(id)self storageRange];
    id field = [[(id)self storage] smartFieldAtCharIndex:range.location attributeKind:TSWPSmartFieldAttribute effectiveRange:NULL];
    return [field isKindOfClass:NSClassFromString(@"TSWPDateTimeSmartField")] ? field : nil;
}

- (void)iwsUpdateDateField:(NSDate *)date dateStyle:(long long)dateStyle timeStyle:(long long)timeStyle
{
    id field = [self iwsDateField];
    if (!field) { IWSFail(errAEEventFailed, @"This text isn’t a date."); return; }
    if (dateStyle == NSDateFormatterNoStyle && timeStyle == NSDateFormatterNoStyle) {
        IWSFail(errAEEventFailed, @"A date shows a date, a time or both: its date style and time style can’t both be none.");
        return;
    }
    id storage = [(id)self storage];
    id selection = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:[field range]];
    IWSEnqueueKeepingSelection(IWSDocumentRoot(storage), [[NSClassFromString(@"TSWPUpdateDateTimeFieldCommand") alloc] initWithStorage:storage selection:selection dateTimeField:field date:date dateStyle:dateStyle timeStyle:timeStyle]);
}

- (NSDate *)scriptFieldDate { return [[self iwsDateField] date]; }

- (void)setScriptFieldDate:(NSDate *)date
{
    id field = [self iwsDateField];
    if (![date isKindOfClass:[NSDate class]]) { IWSFail(errAECoercionFail, @"A date field is set to a date."); return; }
    [self iwsUpdateDateField:date dateStyle:[field dateStyle] timeStyle:[field timeStyle]];
}

#define IWSStyleCount (sizeof(IWSDateFieldStyles) / sizeof(*IWSDateFieldStyles))

- (id)scriptDateStyle
{
    id field = [self iwsDateField];
    return field ? @(IWSCodeForValue(IWSDateFieldStyles, IWSStyleCount, (int)[field dateStyle])) : nil;
}

- (id)scriptTimeStyle
{
    id field = [self iwsDateField];
    return field ? @(IWSCodeForValue(IWSDateFieldStyles, IWSStyleCount, (int)[field timeStyle])) : nil;
}

static BOOL IWSDateFieldStyle(id value, long long *style)
{
    FourCharCode code = [value isKindOfClass:[NSNumber class]] ? [value unsignedIntValue] : 0;
    for (size_t i = 0; i + 1 < IWSStyleCount; i += 2) {
        if (IWSDateFieldStyles[i + 1] == code) { *style = IWSDateFieldStyles[i]; return YES; }
    }
    IWSFail(errAECoercionFail, @"A style of a date field is none, short, medium, long or full.");
    return NO;
}

- (void)setScriptDateStyle:(id)value
{
    id field = [self iwsDateField];
    long long style = 0;
    if (IWSDateFieldStyle(value, &style)) [self iwsUpdateDateField:[field date] dateStyle:style timeStyle:[field timeStyle]];
}

- (void)setScriptTimeStyle:(id)value
{
    id field = [self iwsDateField];
    long long style = 0;
    if (IWSDateFieldStyle(value, &style)) [self iwsUpdateDateField:[field date] dateStyle:[field dateStyle] timeStyle:style];
}

// The pattern the date is shown with, like “EEEE, MMMM d, y”: what the
// styles come to in the language of the document.
- (NSString *)scriptDateFormat { return [[self iwsDateField] format]; }

+ (void)load
{
    if (!IWSIsNumbers()) return;
    IWSAddMethods("IWSNumbersTextFields", "TMAScriptTextStorage");
    IWSCopyMethods("IWSTextPlaceholders", "TMAScriptTextStorage");
    IWSAddMethods("IWSFieldCommand", "TSWPTextBaseCommand");
    IWSRegisterCreator('cPgN', ^id(NSCreateCommand *command, id container) { return IWSMakeTextField(command, container, IWSPageNumbersKey); });
    IWSRegisterCreator('cPgC', ^id(NSCreateCommand *command, id container) { return IWSMakeTextField(command, container, IWSPageCountsKey); });
    IWSRegisterCreator('cDtF', ^id(NSCreateCommand *command, id container) { return IWSMakeTextField(command, container, IWSDateFieldsKey); });
    IWSRegisterCommandHandler([NSDeleteCommand class], ^BOOL(id command) { return IWSDeleteTextFields(command); });
}

@end

#pragma mark - Export

// The options of export that the plugin adds (Numbers.sdef). The sheet goes on
// to the exporter as the sheet of the model.
#define IWSExportSheetKey     @"IWSExportSheet"
#define IWSExportPaginatedKey @"IWSExportPaginated"
#define IWSExportPDF          @"com.apple.iWork.Numbers.exportPDF"

static char IWSExportedSheetKey;

// The sheet of the document that the options of export name, by name or as
// a reference; nil if they don't name one.
static id IWSExportedSheet(id document, id given)
{
    if ([given isKindOfClass:[NSScriptObjectSpecifier class]]) given = [given objectsByEvaluatingSpecifier];
    if ([given isKindOfClass:[NSArray class]] && [given count] == 1) given = [given firstObject];
    if ([given isKindOfClass:[NSString class]]) {
        for (id sheet in IWSSheets(document)) {
            if ([[sheet name] caseInsensitiveCompare:given] == NSOrderedSame) return sheet;
        }
        return nil;
    }
    id sheet = [given respondsToSelector:@selector(sheet)] ? [given sheet] : nil;
    return sheet && [IWSSheets(document) containsObject:sheet] ? sheet : nil;
}

// The exporter of a PDF, which also draws the pages that are printed
// (TNMacPrintView), renders the sheet shown, or every sheet; given a sheet,
// it renders that one as if it were shown, and no other. (The pages that
// are printed of the sheet shown are laid out by its page controller, which
// is given the other sheet too.)
@interface IWSNumbersExporter : NSObject
@end

@implementation IWSNumbersExporter

- (id)p_activeSheet
{
    return objc_getAssociatedObject(self, &IWSExportedSheetKey) ?: ZKOrig(id);
}

- (id)p_canvasBasedSheets
{
    id sheet = objc_getAssociatedObject(self, &IWSExportedSheetKey);
    return sheet ? @[sheet] : ZKOrig(id);
}

@end

@interface IWSNumbersPDFExporter : NSObject
@end

@implementation IWSNumbersPDFExporter

- (void)setOptions:(NSDictionary *)options
{
    ZKOrig(void, options);
    id sheet = options[IWSExportSheetKey];
    if (sheet) objc_setAssociatedObject(self, &IWSExportedSheetKey, sheet, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

@end

// The pages that File ▸ Print prints, saved as a PDF: those of the sheet
// shown, or of every sheet with Print: All Sheets; given a sheet, those it
// would print if that sheet were shown, in that sheet's page orientation.
static id IWSExportPrintedPages(NSDocument *document, NSURL *url, id sheet, NSString *password)
{
    NSError *error = nil;
    NSPrintOperation *operation = [document printOperationWithSettings:@{} error:&error];
    id view = [operation view];
    id exporter = [view respondsToSelector:@selector(exporter)] ? [view exporter] : nil;
    BOOL done = NO;
    if (exporter) {
        NSPrintInfo *printInfo = [operation printInfo];
        NSPrintingOrientation orientation = [printInfo orientation];
        if (sheet) {
            objc_setAssociatedObject(exporter, &IWSExportedSheetKey, sheet, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [exporter setRenderingAllSheets:NO];
            [[exporter pageController] setSheet:sheet];
            [printInfo setOrientation:[sheet inPortraitPageOrientation] ? NSPortraitOrientation : NSLandscapeOrientation];
        }
        done = IWSPrintToPDF(operation, url, password, &error);
        [printInfo setOrientation:orientation];
    }
    if (!done) return IWSFail(errAEEventFailed, @"The PDF couldn’t be made%@", error ? [@": " stringByAppendingString:[error localizedDescription]] : @".");
    return nil;
}

#pragma mark - Documents

@interface IWSNumbersDocument : NSObject
@end

@implementation IWSNumbersDocument

// Without this the specifiers Cocoa makes for sheets it has moved or
// duplicated have no container class, and the commands answer nothing.
- (NSClassDescription *)classDescription
{
    return [NSScriptClassDescription classDescriptionForClass:[self class]];
}

// make new sheet [at …] [with properties {name:…}]
// New Sheet (the + of the tab bar) makes a sheet with a table in its top
// left corner, puts it after the sheet that the window shows, and shows it.
// A script's sheet is made the same way and goes where "at" says (after the
// sheet that is showing, without one), but in the model, with the command
// that pastes a sheet at a place: the window goes on showing the sheet and
// the selection it had, and the new sheet goes with one Undo.
- (id)scriptHandleCreateCommand:(NSScriptCommand *)command
{
    NSCreateCommand *create = (NSCreateCommand *)command;
    Class madeClass = NSClassFromString([[create createClassDescription] implementationClassName]);
    if (![madeClass isSubclassOfClass:NSClassFromString(@"TNSheetScriptInfoProxy")]) return ZKOrig(id, command);
    id root = [self documentRoot];
    NSArray *sheets = IWSSheets(self);
    NSMutableDictionary *properties = [[create resolvedKeyDictionary] mutableCopy];
    NSString *name = [properties objectForKey:@"scriptName"];
    if (name && (![name isKindOfClass:[NSString class]] || ![root validNameForNewSheet:name])) {
        return IWSFail(errAEEventFailed, @"The name “%@” can't be used for the sheet.", name);
    }
    [properties removeObjectForKey:@"scriptName"];
    NSUInteger index = [sheets indexOfObject:[[self p_scriptingDocumentWindowController] activeSheet]];
    index = index == NSNotFound ? [sheets count] : index + 1;
    NSPositionalSpecifier *location = [[command evaluatedArguments] objectForKey:@"Location"];
    if ([location isKindOfClass:[NSPositionalSpecifier class]]) {
        [location setInsertionClassDescription:[create createClassDescription]];
        [location evaluate];
        if ([location insertionContainer] == self && [location insertionIndex] >= 0) index = MIN((NSUInteger)[location insertionIndex], [sheets count]);
    }

    id sheet = [[NSClassFromString(@"TNSheet") alloc] initWithContext:[root context]];
    if (name) [(id <TNSheet>)sheet setName:name];
    id table = [[root drawableFactory] tableInfoWithPrototypeIndex:0 stylePreset:[[root theme] presetOfKind:@"TSSTableStylePresetKind" index:0]];
    [[table tableModel] setTableNameEnabled:NO];
    // Where New Sheet puts it, on a sheet with nothing else: two points in
    // from the top left corner.
    id geometry = [[table geometry] mutableCopy];
    [geometry setPosition:CGPointMake(2, 2)];
    [table setGeometry:geometry];
    [sheet addChildInfo:table];

    __block id result = nil;
    IWSPerformGrouped(root, ^{
        IWSEnqueue(root, [[NSClassFromString(@"TNCommandPasteSheet") alloc] initWithDocumentRoot:root sheet:sheet sheetUIState:nil styleMapper:[[root pasteboardController] makeStyleMapper] atIndex:index]);
        NSUInteger position = [IWSSheets(self) indexOfObject:sheet];
        if (position == NSNotFound) {
            IWSFail(errAEEventFailed, @"The sheet can't be made.");
            return;
        }
        id proxy = [[self scriptAllSheets] objectAtIndex:position];
        for (NSString *key in properties) {
            if ([command scriptErrorNumber] != noErr) return;
            [proxy setValue:[proxy coerceValue:[properties objectForKey:key] forKey:key] forKey:key];
        }
        result = [proxy objectSpecifier];
    });
    return [command scriptErrorNumber] == noErr ? result : nil;
}

// duplicate sheet 1 [to end of sheets] [with properties {name:"Copy"}]
// Cocoa asks the document for the copy and then to insert it at an index.
// A sheet is copied as Duplicate in the tab's menu does it, through a
// pasteboard of its own and the command that pastes a sheet at an index, so
// the copy is among the sheets when Cocoa comes to insert it.
- (id)copyScriptingValue:(id)value forKey:(NSString *)key withProperties:(NSDictionary *)properties
{
    if (![key isEqualToString:@"scriptAllSheets"]) return ZKSuper(id, value, key, properties);
    id original = [([value isKindOfClass:[NSArray class]] ? [value lastObject] : value) sheet];
    id documentRoot = [self documentRoot];
    NSString *name = [properties objectForKey:@"scriptName"];
    if (name && (![name isKindOfClass:[NSString class]] || ![documentRoot validNameForNewSheet:name])) {
        return IWSFail(errAEEventFailed, @"The name “%@” can't be used for the sheet.", name);
    }
    NSUInteger index = [IWSSheets(self) indexOfObject:original] + 1;
    NSPositionalSpecifier *location = [[[NSScriptCommand currentCommand] evaluatedArguments] objectForKey:@"ToLocation"];
    if ([location isKindOfClass:[NSPositionalSpecifier class]] && [location insertionContainer] == self && [location insertionIndex] >= 0) {
        index = MIN((NSUInteger)[location insertionIndex], [IWSSheets(self) count]);
    }

    id pasteboards = [documentRoot pasteboardController];
    id pasteboard = [NSClassFromString(@"TSPPasteboard") pasteboardWithUniqueName];
    [pasteboards copySheet:original toPasteboard:pasteboard];
    id copy = [pasteboards hasSheetOnPasteboard:pasteboard] ? [pasteboards sheetFromPasteboard:pasteboard] : nil;
    if (!copy) return IWSFail(errAEEventFailed, @"The sheet can't be duplicated.");
    if (name) [(id <TNSheet>)copy setName:name];
    id state = [[[self p_scriptingDocumentWindowController] uiState] uiStateForSheet:original];
    IWSEnqueue(documentRoot, [[NSClassFromString(@"TNCommandPasteSheet") alloc] initWithDocumentRoot:documentRoot sheet:copy sheetUIState:[state copy] styleMapper:[pasteboards makeStyleMapper] atIndex:index]);
    NSUInteger position = [IWSSheets(self) indexOfObject:copy];
    if (position == NSNotFound) return IWSFail(errAEEventFailed, @"The sheet can't be duplicated.");
    id proxy = [[self scriptAllSheets] objectAtIndex:position];
    return [value isKindOfClass:[NSArray class]] ? @[proxy] : proxy;
}

// move sheet 3 to before sheet 1
// Cocoa removes the sheet and inserts it again. Removing it would delete it;
// it stays, and the insertion puts it in its place.
- (void)removeObjectFromScriptAllSheetsAtIndex:(NSUInteger)index
{
    if ([[NSScriptCommand currentCommand] isKindOfClass:[NSMoveCommand class]]) return;
    ZKOrig(void, index);
}

// The sheet is one of the document's, being moved or just duplicated; index
// counts the other sheets.
- (void)insertObject:(id)sheetProxy inScriptAllSheetsAtIndex:(NSUInteger)index
{
    id sheet = [sheetProxy respondsToSelector:@selector(sheet)] ? [sheetProxy sheet] : nil;
    NSUInteger source = sheet ? [IWSSheets(self) indexOfObject:sheet] : NSNotFound;
    if (source == NSNotFound) {
        IWSFail(errAEEventFailed, @"Only a sheet of the document can be put among its sheets.");
        return;
    }
    IWSMoveSheet(self, sheet, index >= source ? index + 1 : index);
}

#pragma mark Selection

// The window of a document has a stack of editors, each with a selection of
// its own kind: the canvas editor has the selected items of the sheet; with
// a table selected a table editor has its selected cells; with the text of
// a shape being edited a text editor has the selected characters. The
// selection of the document is that of the most specific of them.

// TSTTableSelectionType
enum { IWSSelectionCells = 0, IWSSelectionRows = 1, IWSSelectionColumns = 2, IWSSelectionEditingCell = 3 };

// The scripting object for a model object, with the most specific specifier
// ("shape 2 of sheet 1" rather than "iWork item 5 of sheet 1"); an item of a
// group is found in the group.
static id IWSSelectionProxy(id container, id info)
{
    for (NSString *key in @[@"scriptAllShapes", @"scriptAllTextItems", @"scriptAllLines", @"scriptAllImages", @"scriptAllGroups", @"scriptAllMovies", @"scriptAllAudioClips", @"scriptAllCharts", @"scriptAllTables", @"scriptAllItems"]) {
        for (id proxy in [container valueForKey:key]) {
            if ([proxy info] == info) return proxy;
        }
    }
    for (id group in [container scriptAllGroups]) {
        id proxy = IWSSelectionProxy(group, info);
        if (proxy) return proxy;
    }
    return nil;
}

// The rectangles that make up the selected cells of a table: one, unless
// cells that are apart are selected.
static NSArray *IWSSelectedRanges(id tableProxy, id region)
{
    Class wrapper = NSClassFromString(@"TMAScriptCellRangeWrapper");
    IWSCellRange bounds = [region boundingCellRange];
    if ([region equalsCellRange:bounds]) return @[[wrapper rangeWrapperWithTableInfoProxy:tableProxy cellRange:bounds]];
    // Runs of selected cells in each row, joined to the same run of the row above.
    NSMutableArray *ranges = [NSMutableArray array];
    for (unsigned row = bounds.origin.row; row < (unsigned)bounds.origin.row + bounds.size.rows; row++) {
        for (unsigned column = bounds.origin.column, end = bounds.origin.column + bounds.size.columns; column < end; column++) {
            if (![region containsCellID:(IWSCellID){ row, column, 0 }]) continue;
            unsigned first = column;
            while (column + 1 < end && [region containsCellID:(IWSCellID){ row, column + 1, 0 }]) column++;
            IWSCellRange run = { { row, first, 0 }, { column - first + 1, 1 } };
            NSUInteger above = [ranges indexOfObjectPassingTest:^BOOL(NSValue *value, NSUInteger index, BOOL *stop) {
                IWSCellRange other;
                [value getValue:&other];
                return other.origin.column == run.origin.column && other.size.columns == run.size.columns && (unsigned)other.origin.row + other.size.rows == row;
            }];
            if (above != NSNotFound) {
                [ranges[above] getValue:&run];
                run.size.rows++;
                [ranges replaceObjectAtIndex:above withObject:[NSValue valueWithBytes:&run objCType:@encode(IWSCellRange)]];
            } else {
                [ranges addObject:[NSValue valueWithBytes:&run objCType:@encode(IWSCellRange)]];
            }
        }
    }
    NSMutableArray *wrappers = [NSMutableArray array];
    for (NSValue *value in ranges) {
        IWSCellRange range;
        [value getValue:&range];
        [wrappers addObject:[wrapper rangeWrapperWithTableInfoProxy:tableProxy cellRange:range]];
    }
    return wrappers;
}

// "characters 7 thru 11 of object text of text item 1 of sheet 1": the
// selected text of a shape or text item. The model counts in UTF-16 units,
// scripts in characters.
static NSScriptObjectSpecifier *IWSSelectedTextSpecifier(id itemProxy, NSString *string, NSRange range)
{
    if (![itemProxy respondsToSelector:@selector(scriptObjectText)] || NSMaxRange(range) > [string length] || range.length == 0) return nil;
    __block NSInteger first = 0, count = 0;
    NSStringEnumerationOptions options = NSStringEnumerationByComposedCharacterSequences | NSStringEnumerationSubstringNotRequired;
    [string enumerateSubstringsInRange:NSMakeRange(0, NSMaxRange(range)) options:options usingBlock:^(NSString *substring, NSRange character, NSRange enclosing, BOOL *stop) {
        if (character.location < range.location) first++;
        else count++;
    }];
    if (count == 0) return nil;
    NSScriptClassDescription *itemClass = [NSScriptClassDescription classDescriptionForClass:[itemProxy class]];
    NSScriptClassDescription *textClass = [NSScriptClassDescription classDescriptionForClass:NSClassFromString(@"TMAScriptTextStorage")];
    NSScriptObjectSpecifier *text = [[NSPropertySpecifier alloc] initWithContainerClassDescription:itemClass containerSpecifier:[itemProxy objectSpecifier] key:@"scriptObjectText"];
    if (count == 1) return [[NSIndexSpecifier alloc] initWithContainerClassDescription:textClass containerSpecifier:text key:@"characters" index:first];
    // The ends are given in full ("character 7 of object text of shape 1"),
    // not relative to the text: AppleScript can't send back a range that it
    // was given with relative ends.
    NSIndexSpecifier *start = [[NSIndexSpecifier alloc] initWithContainerClassDescription:textClass containerSpecifier:text key:@"characters" index:first];
    NSIndexSpecifier *end = [[NSIndexSpecifier alloc] initWithContainerClassDescription:textClass containerSpecifier:text key:@"characters" index:first + count - 1];
    return [[NSRangeSpecifier alloc] initWithContainerClassDescription:textClass containerSpecifier:text key:@"characters" startSpecifier:start endSpecifier:end];
}

static NSAppleEventDescriptor *IWSSelectionDescriptor(NSArray *objects, BOOL asList)
{
    NSAppleEventDescriptor *list = [NSAppleEventDescriptor listDescriptor];
    for (id object in objects) {
        NSAppleEventDescriptor *descriptor = [[object isKindOfClass:[NSScriptObjectSpecifier class]] ? object : [object objectSpecifier] descriptor];
        if (descriptor) [list insertDescriptor:descriptor atIndex:0];
    }
    return !asList && [list numberOfItems] == 1 ? [list descriptorAtIndex:1] : list;
}

- (id)iws_activeSheetProxy
{
    id sheet = [[self p_scriptingDocumentWindowController] activeSheet];
    NSUInteger index = sheet ? [IWSSheets(self) indexOfObject:sheet] : NSNotFound;
    return index == NSNotFound ? nil : [[self scriptAllSheets] objectAtIndex:index];
}

// What is selected in the document's window: the selected cells of a table,
// as a range (a list of ranges, if they are apart); or the selected text of
// a shape or text item, or the place of the insertion point in it; or the
// comment whose words are being typed; or a list of the selected items,
// which is empty if nothing is selected. A cell that is being edited gives
// the cell: what is typed in it isn't the cell's until it is done.
- (id)scriptSelection
{
    id editors = [[self p_scriptingDocumentWindowController] editorController];
    id sheet = [self iws_activeSheetProxy];
    NSAppleEventDescriptor *comment = IWSEditedComment([[self p_scriptingDocumentWindowController] window], ^id(id model) {
        if (![model isKindOfClass:NSClassFromString(@"TSWPStorage")]) return IWSSelectionProxy(sheet, model);
        id item = IWSSelectionProxy(sheet, [model parentInfo]);
        return [item respondsToSelector:@selector(scriptObjectText)] ? [item scriptObjectText] : nil;
    });
    if (comment) return comment;
    NSSet *infos = [[[editors mostSpecificCurrentEditorOfClass:NSClassFromString(@"TSDCanvasEditor")] selection] infos];
    NSMutableArray *items = [NSMutableArray array];
    // In the order of the sheet's items, from the back.
    for (id info in [[sheet sheet] childInfos]) {
        if ([infos containsObject:info]) [items addObject:IWSSelectionProxy(sheet, info) ?: [NSNull null]];
    }
    for (id info in infos) {
        id proxy = [[[sheet sheet] childInfos] containsObject:info] ? nil : IWSSelectionProxy(sheet, info);
        if (proxy) [items addObject:proxy];
    }
    [items removeObject:[NSNull null]];
    if ([items count] != 1) return IWSSelectionDescriptor(items, YES);

    id item = items[0];
    id textEditor = [editors mostSpecificCurrentEditorOfClass:NSClassFromString(@"TSWPEditingController")];
    id storage = [textEditor storage];
    if (storage && [storage parentInfo] == [item info]) {
        NSRange range = [[textEditor selection] range];
        NSScriptObjectSpecifier *text = IWSSelectedTextSpecifier(item, [storage string], range);
        if (text) return [text descriptor];
        id whole = range.length == 0 && [item respondsToSelector:@selector(scriptObjectText)] ? [item scriptObjectText] : nil;
        if (IWSIsText(whole) && [whole storage] == storage) return IWSTextSelectionDescriptor(whole, range);
    }
    id tableSelection = [item isKindOfClass:NSClassFromString(@"TMAScriptTableInfoProxy")] ? [[editors mostSpecificCurrentEditorOfClass:NSClassFromString(@"TSTTableEditor")] selection] : nil;
    id region = [tableSelection cellRegion];
    if (region && [tableSelection selectionType] <= IWSSelectionEditingCell && ![region isEmpty]) {
        return IWSSelectionDescriptor(IWSSelectedRanges(item, region), NO);
    }
    return IWSSelectionDescriptor(items, YES);
}

// What a script gave as the selection, sorted into ranges of tables, text
// and items. NO if there is anything else in it.
static BOOL IWSCollectSelection(id value, NSMutableArray *ranges, NSMutableArray *texts, NSMutableArray *items)
{
    if ([value isKindOfClass:[NSAppleEventDescriptor class]]) {
        NSAppleEventDescriptor *descriptor = value;
        if ([descriptor descriptorType] == typeAEList) {
            for (NSInteger index = 1; index <= [descriptor numberOfItems]; index++) {
                if (!IWSCollectSelection([descriptor descriptorAtIndex:index], ranges, texts, items)) return NO;
            }
            return YES;
        }
        if ([descriptor descriptorType] != typeObjectSpecifier) return NO;
        value = [NSScriptObjectSpecifier objectSpecifierWithDescriptor:descriptor];
    }
    if ([value isKindOfClass:[NSScriptObjectSpecifier class]]) {
        value = [value objectsByEvaluatingSpecifier];
        if (!value) return NO;
    }
    if ([value isKindOfClass:[NSArray class]]) {
        for (id element in value) {
            if (!IWSCollectSelection(element, ranges, texts, items)) return NO;
        }
        return YES;
    }
    BOOL isSheet = [value isKindOfClass:NSClassFromString(@"TMAScriptDrawableContainerInfoProxy")] && ![value isKindOfClass:NSClassFromString(@"TMAScriptGroupInfoProxy")];
    if ([value isKindOfClass:NSClassFromString(@"TMAScriptCellRangeWrapper")]) [ranges addObject:value];
    else if ([value isKindOfClass:NSClassFromString(@"TMAScriptTextStorage")]) [texts addObject:value];
    else if ([value isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")] && !isSheet) [items addObject:value];
    else return NO;
    return YES;
}

- (BOOL)iws_selectItems:(NSArray *)items
{
    id controller = [self p_scriptingDocumentWindowController];
    if ([items count] == 0) {
        [controller setSelection:[NSClassFromString(@"TSDCanvasSelection") emptySelection] onModel:[controller activeSheet] withFlags:0];
        return YES;
    }
    id container = [items[0] container];
    for (id item in items) {
        if ([[item container] info] != [container info]) return NO;
    }
    // iWork's own way to select an item, which shows its sheet; then the others with it.
    [items[0] becomeSelected];
    if ([items count] == 1) return YES;
    id editor = [[container interactiveCanvasControllerForInfoProxy:items[0]] canvasEditor];
    id selection = [editor canvasSelectionWithInfos:[NSSet setWithArray:[items valueForKey:@"info"]]];
    [controller setSelection:selection onModel:[[items[0] drawableContainer] modelForSelection:items[0]] withFlags:0];
    return YES;
}

- (BOOL)iws_selectRanges:(NSArray *)ranges
{
    id table = [ranges[0] tableInfoProxy];
    for (id range in ranges) {
        if ([[range tableInfoProxy] tableInfo] != [table tableInfo]) return NO;
    }
    // iWork's own way to select a range, which shows its sheet.
    [ranges[0] select];
    if ([ranges count] == 1) return YES;
    id region = nil;
    for (id range in ranges) {
        region = region ? [NSClassFromString(@"TSTCellRegion") region:region addingRange:[range cellRange]] : [NSClassFromString(@"TSTCellRegion") regionFromRange:[range cellRange]];
    }
    id tableInfo = [table tableInfo];
    id selection = [[NSClassFromString(@"TSTTableSelection") alloc] initWithTableModel:[tableInfo tableModel] cellRegion:region];
    // The flags are those of iWork's own.
    [[self p_scriptingDocumentWindowController] setSelection:selection onModel:tableInfo withFlags:0x40];
    return YES;
}

// Text of a shape or text item is selected by editing the item's text.
// "characters 7 thru 11" arrives as its characters: the selection goes from
// the first to the last of them.
- (BOOL)iws_selectText:(NSArray *)texts
{
    id storage = [texts[0] storage];
    NSRange range = [texts[0] storageRange];
    for (id text in texts) {
        if ([text storage] != storage) return NO;
        range = NSUnionRange(range, [text storageRange]);
    }
    return [self iws_selectRange:range ofStorage:storage];
}

// A range with no length is the insertion point there.
- (BOOL)iws_selectRange:(NSRange)range ofStorage:(id)storage
{
    id info = [storage parentInfo];
    id controller = [self p_scriptingDocumentWindowController];
    id item = nil;
    for (id sheet in [self scriptAllSheets]) {
        if (!item && [info isKindOfClass:NSClassFromString(@"TSDShapeInfo")]) item = IWSSelectionProxy(sheet, info);
    }
    if (!item || [item isLocked]) return NO;
    [item becomeSelected];
    id canvas = [controller interactiveCanvasController];
    [canvas layoutIfNeeded];
    [canvas beginEditingRepForInfo:info];
    id editor = [[controller editorController] mostSpecificCurrentEditorOfClass:NSClassFromString(@"TSWPEditingController")];
    if ([editor storage] != storage) return NO;
    [(id)editor setSelection:[editor selectionWithRange:range]];
    return YES;
}

// set selection of document 1 to range "B2:C5" of table 1 of sheet 2 of document 1
// Selecting shows the sheet that the cells, items or text are on.
- (void)setScriptSelection:(id)value
{
    // "after word 2 of object text of shape 1 of sheet 1": the insertion point.
    id placeText = nil;
    NSUInteger place = 0;
    if (IWSSelectionPlace(value, &placeText, &place)) {
        if (IWSDocumentRootForScriptObject(placeText) != [self documentRoot]) IWSFail(errAEEventFailed, @"What is to be selected must be in this document.");
        else if (![self iws_selectRange:NSMakeRange(place, 0) ofStorage:[placeText storage]]) IWSFail(errAEEventFailed, @"Only text of one shape or text item, which isn’t locked, can be selected.");
        return;
    }
    NSMutableArray *ranges = [NSMutableArray array], *texts = [NSMutableArray array], *items = [NSMutableArray array];
    if (!IWSCollectSelection(value, ranges, texts, items)) {
        IWSFail(errAECoercionFail, @"The selection is a range of a table, text of a shape or text item, or a list of the items of a sheet.");
        return;
    }
    NSArray *all = [[ranges arrayByAddingObjectsFromArray:texts] arrayByAddingObjectsFromArray:items];
    for (id object in all) {
        if (IWSDocumentRootForScriptObject([object isKindOfClass:NSClassFromString(@"TMAScriptCellRangeWrapper")] ? [object tableInfoProxy] : object) != [self documentRoot]) {
            IWSFail(errAEEventFailed, @"What is to be selected must be in this document.");
            return;
        }
    }
    BOOL selected = NO;
    if ([ranges count] && [ranges count] == [all count]) selected = [self iws_selectRanges:ranges];
    else if ([texts count] && [texts count] == [all count]) selected = [self iws_selectText:texts];
    else if ([items count] == [all count]) selected = [self iws_selectItems:items];
    if (selected) return;
    if ([ranges count] > 1 && [ranges count] == [all count]) IWSFail(errAEEventFailed, @"The ranges to select must be in one table.");
    else if ([items count] > 1 && [items count] == [all count]) IWSFail(errAEEventFailed, @"The items to select must be on one sheet, or in one group.");
    else if ([texts count] && [texts count] == [all count]) IWSFail(errAEEventFailed, @"Only text of one shape or text item, which isn't locked, can be selected.");
    else IWSFail(errAEEventFailed, @"Cells, text and items can't be selected together.");
}

#pragma mark Printer and paper

// Printer & Page Size, of the Print Setup inspector: the document is laid out
// for the pages of a paper of a printer, or of any printer. Both are chosen
// from the lists of the system's printing, which are what the menus show.

static BOOL IWSIsMissing(id value)
{
    if (!value || value == [NSNull null]) return YES;
    return [value isKindOfClass:[NSAppleEventDescriptor class]] && [value typeCodeValue] == 'msng';
}

// The printers of the Printer menu: name by ID.
static NSDictionary *IWSPrinters(void)
{
    NSMutableDictionary *printers = [NSMutableDictionary dictionary];
    CFArrayRef list = NULL;
    if (PMServerCreatePrinterList(kPMServerLocal, &list) != noErr || !list) return printers;
    for (CFIndex index = 0; index < CFArrayGetCount(list); index++) {
        PMPrinter printer = (PMPrinter)CFArrayGetValueAtIndex(list, index);
        NSString *identifier = (__bridge NSString *)PMPrinterGetID(printer), *name = (__bridge NSString *)PMPrinterGetName(printer);
        if (identifier && name) printers[identifier] = name;
    }
    CFRelease(list);
    return printers;
}

// Each paper of the Page Size menu for a printer (nil: any printer): its ID,
// its name as the menu shows it, and its size in points.
static void IWSEnumeratePapers(NSString *printerID, void (^block)(NSString *paperID, NSString *name, CGSize size, BOOL *stop))
{
    PMPrinter printer = printerID ? PMPrinterCreateFromPrinterID((__bridge CFStringRef)printerID) : NULL;
    if (!printer && PMCreateGenericPrinter(&printer) != noErr) return;
    CFArrayRef papers = NULL;
    if (PMPrinterGetPaperList(printer, &papers) == noErr && papers) {
        BOOL stop = NO;
        for (CFIndex index = 0; index < CFArrayGetCount(papers) && !stop; index++) {
            PMPaper paper = (PMPaper)CFArrayGetValueAtIndex(papers, index);
            CFStringRef identifier = NULL, name = NULL;
            double width = 0, height = 0;
            if (PMPaperGetID(paper, &identifier) != noErr || !identifier) continue;
            PMPaperGetWidth(paper, &width);
            PMPaperGetHeight(paper, &height);
            if (PMPaperCreateLocalizedName(paper, printer, &name) != noErr) name = NULL;
            block((__bridge NSString *)identifier, (__bridge NSString *)name ?: (__bridge NSString *)identifier, CGSizeMake(width, height), &stop);
            if (name) CFRelease(name);
        }
    }
    PMRelease(printer);
}

// The printer's name, or missing value for Any Printer (or a printer that
// this Mac doesn't have).
- (id)scriptTargetPrinter
{
    NSString *identifier = [[self documentRoot] printerID];
    return identifier ? IWSPrinters()[identifier] : nil;
}

- (void)setScriptTargetPrinter:(id)value
{
    NSString *identifier = nil;
    if (!IWSIsMissing(value)) {
        if (![value isKindOfClass:[NSString class]]) { IWSFail(errAECoercionFail, @"A printer is the name of a printer, or missing value for any printer."); return; }
        NSDictionary *printers = IWSPrinters();
        for (NSString *each in printers) {
            if ([printers[each] caseInsensitiveCompare:value] == NSOrderedSame || [each caseInsensitiveCompare:value] == NSOrderedSame) identifier = each;
        }
        if (!identifier) { IWSFail(errAEEventFailed, @"There is no printer named “%@”.", value); return; }
    }
    id root = [self documentRoot];
    NSString *paperID = [root paperID];
    CGSize size = [root pageSize];
    // The paper stays, if the printer has it.
    __block BOOL hasPaper = NO;
    IWSEnumeratePapers(identifier, ^(NSString *each, NSString *name, CGSize eachSize, BOOL *stop) {
        if ([each isEqualToString:paperID]) { hasPaper = *stop = YES; }
    });
    if (!hasPaper) paperID = [NSClassFromString(@"TSUMacPrintUtilities") paperIDForPageSize:size printerID:identifier] ?: paperID;
    IWSEnqueue(root, [[NSClassFromString(@"TNCommandSetDocumentPrinterOptions") alloc] initWithPrinterID:identifier paperID:paperID pageSize:size context:[root context]]);
}

- (id)scriptPaperName
{
    id root = [self documentRoot];
    NSString *paperID = [root paperID];
    __block NSString *found = nil;
    IWSEnumeratePapers([root printerID], ^(NSString *each, NSString *name, CGSize size, BOOL *stop) {
        if ([each isEqualToString:paperID]) { found = name; *stop = YES; }
    });
    return found ?: [NSClassFromString(@"TSUMacPrintUtilities") paperNameWithPrinterID:[root printerID] paperID:paperID];
}

- (void)setScriptPaperName:(id)value
{
    if (![value isKindOfClass:[NSString class]]) { IWSFail(errAECoercionFail, @"A paper name is text, as the Page Size menu shows it."); return; }
    id root = [self documentRoot];
    __block NSString *paperID = nil;
    __block CGSize size = CGSizeZero;
    IWSEnumeratePapers([root printerID], ^(NSString *each, NSString *name, CGSize eachSize, BOOL *stop) {
        if ([name caseInsensitiveCompare:value] == NSOrderedSame || [each caseInsensitiveCompare:value] == NSOrderedSame) {
            paperID = each;
            size = eachSize;
            *stop = YES;
        }
    });
    if (!paperID) { IWSFail(errAEEventFailed, @"The printer has no paper named “%@”.", value); return; }
    if ([paperID isEqualToString:[root paperID]]) return;
    IWSEnqueue(root, [[NSClassFromString(@"TNCommandSetDocumentPrinterOptions") alloc] initWithPrinterID:[root printerID] paperID:paperID pageSize:size context:[root context]]);
}

- (double)scriptPageWidth { return [[self documentRoot] pageSize].width; }
- (double)scriptPageHeight { return [[self documentRoot] pageSize].height; }

// Print: This Sheet / All Sheets, of Print Setup. It is set as the buttons
// set it, on the document and not as a command: Undo doesn't take it back.
- (BOOL)scriptPrintsAllSheets { return [[self documentRoot] isPrintingAllSheets]; }
- (void)setScriptPrintsAllSheets:(BOOL)flag { [[self documentRoot] setPrintingAllSheets:flag]; }

// set rotation of chart 1 of sheet 3 of document 1 to 30
// iWork sets the position, size, rotation and lock of an item on the item as
// the window lays it out: it shows the item's sheet and selects the item
// first. The plugin sets most of them in the model (Drawables.m); for those
// it leaves to iWork on another sheet than the one the window was showing,
// the sheet and the selection that the window had are put back once the
// item is changed. (That is outside any group of commands, or the change is
// lost: "set properties of" sets these after the others, outside its group.)
static id IWSSheetOfItem(id proxy)
{
    id info = [proxy respondsToSelector:@selector(info)] ? [proxy info] : nil;
    while (info && ![info isKindOfClass:NSClassFromString(@"TNSheet")]) {
        info = [info respondsToSelector:@selector(parentInfo)] ? [info parentInfo] : nil;
    }
    return info;
}

// Performs the command again (the handler that calls this answers NO the
// second time) if it is about an item of another sheet than the one the
// window shows, and then puts the window back. NO if it isn't.
static BOOL IWSPerformOffTheShownSheet(NSScriptCommand *command, id sheet)
{
    static BOOL performing;
    if (performing) return NO;
    id document = nil, documentRoot = sheet ? IWSDocumentRoot(sheet) : nil;
    for (NSDocument *each in [NSApp orderedDocuments]) {
        if ([each respondsToSelector:@selector(documentRoot)] && [(id)each documentRoot] == documentRoot) document = each;
    }
    id controller = [document p_scriptingDocumentWindowController];
    id shown = [controller activeSheet];
    if (!sheet || !shown || shown == sheet) return NO;
    id selection = [document scriptSelection];
    id result = nil;
    performing = YES;
    @try {
        result = [command performDefaultImplementation];
    }
    @finally {
        performing = NO;
    }
    IWSSetCommandResult(command, result);
    if ([controller activeSheet] != shown) {
        NSUInteger index = [IWSSheets(document) indexOfObject:shown];
        // Putting the window back isn't the script's business: it keeps the
        // command's own answer, or its error.
        NSInteger number = [command scriptErrorNumber];
        NSString *message = [command scriptErrorString];
        if (index != NSNotFound) {
            [document setScriptActiveSheet:[[document scriptAllSheets] objectAtIndex:index]];
            [document setScriptSelection:selection];
        }
        [command setScriptErrorNumber:number];
        [command setScriptErrorString:message];
    }
    return YES;
}

static BOOL IWSSetOffTheActiveSheet(NSSetCommand *command)
{
    if (!IWSSetsItemLayout(command)) return NO;
    id receivers = [command evaluatedReceivers];
    id item = [receivers isKindOfClass:[NSArray class]] ? [receivers firstObject] : receivers;
    return IWSPerformOffTheShownSheet(command, IWSSheetOfItem(item));
}

// update date fields document 1 [to date]
// Update All in the pop-over of a date: every date of the document, in any
// text, gets the date, in its own styles, in one step. (The pop-over gives
// them its own date; without one a script gives them now, as Set to Today.)
- (id)handleUpdateDateFieldsScriptCommand:(NSScriptCommand *)command
{
    id date = [[command evaluatedArguments] objectForKey:@"Date"] ?: [NSDate date];
    if (![date isKindOfClass:[NSDate class]]) return IWSFail(errAECoercionFail, @"Date fields are updated to a date.");
    id root = [self documentRoot];
    // The text of the document, and that of the headers and footers, which
    // isn't part of it for iWork's own Update All.
    NSMutableOrderedSet *texts = [NSMutableOrderedSet orderedSet];
    for (id storage in [root modelEnumeratorForObjectsOfClass:NSClassFromString(@"TSWPStorage")]) [texts addObject:storage];
    for (id sheet in [root sheets]) {
        [texts addObjectsFromArray:[sheet headerStorages]];
        [texts addObjectsFromArray:[sheet footerStorages]];
    }
    NSMutableArray *storages = [NSMutableArray array], *fields = [NSMutableArray array];
    for (id storage in texts) {
        if (![storage isKindOfClass:NSClassFromString(@"TSWPStorage")]) continue;
        for (id field in [storage smartFieldsWithAttributeKind:TSWPSmartFieldAttribute intersectingRange:NSMakeRange(0, [storage length])]) {
            if (![field isKindOfClass:NSClassFromString(@"TSWPDateTimeSmartField")]) continue;
            [storages addObject:storage];
            [fields addObject:field];
        }
    }
    if (![fields count]) return nil;
    IWSPerformGrouped(root, ^{
        // From the end of each text, so that a date whose text grows doesn't
        // move the ones still to come.
        for (NSUInteger index = [fields count]; index-- > 0;) {
            id field = fields[index], storage = storages[index];
            id selection = [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:[field range]];
            IWSEnqueueKeepingSelection(root, [[NSClassFromString(@"TSWPUpdateDateTimeFieldCommand") alloc] initWithStorage:storage selection:selection dateTimeField:field date:date dateStyle:[field dateStyle] timeStyle:[field timeStyle]]);
        }
    });
    return nil;
}

#pragma mark Export

// export document 1 to file "…" as PDF [with properties {sheet:…, paginated:true}]
// The Export panel makes a PDF of every sheet, each whole on a page of its
// own size. File ▸ Print prints the pages of the sheet shown (or of every
// sheet, with Print: All Sheets) as Print Setup lays them out, and Save as
// PDF of the Print panel saves them. A script makes either, of every sheet
// or of one, without the panels and without showing another sheet.
- (id)handleExportScriptCommand:(NSScriptCommand *)command
{
    NSDictionary *arguments = [command evaluatedArguments];
    NSDictionary *options = [arguments[@"ExportProperties"] isKindOfClass:[NSDictionary class]] ? arguments[@"ExportProperties"] : nil;
    id given = options[IWSExportSheetKey];
    BOOL paginated = [options[IWSExportPaginatedKey] boolValue];
    if (!given && !paginated) return ZKOrig(id, command);
    if (![arguments[@"ExportFormat"] isEqual:IWSExportPDF]) return IWSFail(errAEEventFailed, @"A sheet, and paginated, are for a PDF; the other formats have all the sheets.");
    id sheet = nil;
    if (given) {
        sheet = IWSExportedSheet(self, given);
        if (!sheet) return IWSFail(errAEEventFailed, @"The sheet to export is a sheet of the document, by name or as a reference.");
    }
    if (paginated) {
        if (options[@"TSKExportOptionsImageQuality"]) return IWSFail(errAEEventFailed, @"The image quality is for a PDF that isn’t paginated; a paginated PDF is printed, with the images as they are.");
        id destination = arguments[@"Destination"];
        NSURL *url = [destination isKindOfClass:[NSURL class]] ? destination : [NSURL fileURLWithPath:[destination description]];
        return IWSExportPrintedPages((NSDocument *)self, url, sheet, options[@"TSKExportOptionsPassphrase"]);
    }
    // The exporter is handed the sheet (and the panel's options) with the
    // options of the command.
    NSMutableDictionary *withSheet = [options mutableCopy];
    withSheet[IWSExportSheetKey] = sheet;
    NSMutableDictionary *changed = [[command arguments] mutableCopy];
    changed[@"ExportProperties"] = withSheet;
    [command setArguments:changed];
    return ZKOrig(id, command);
}

- (id)exportInfoForURL:(NSURL *)url scriptExportFormat:(NSString *)format options:(NSDictionary *)options
{
    id <TSUPair> info = ZKOrig(id, url, format, options);
    id sheet = options[IWSExportSheetKey];
    if (!sheet || ![[info second] isKindOfClass:[NSDictionary class]]) return info;
    NSMutableDictionary *exporterOptions = [[info second] mutableCopy];
    exporterOptions[IWSExportSheetKey] = sheet;
    return [NSClassFromString(@"TSUPair") pairWithFirst:[info first] second:exporterOptions];
}

+ (void)load
{
    if (!IWSIsNumbers()) return;
    IWSAddMethods("IWSNumbersDocument", "TNMacDocument");
    IWSAddMethods("IWSNumbersExporter", "TNRenderingExporter");
    IWSAddMethods("IWSNumbersPDFExporter", "TNPdfExporter");
    IWSAddMethods("IWSNumbersTabBar", "TNMacTabNavigatorViewController");
    IWSAddMethods("IWSNumbersWindow", "TNMacDocumentWindowController");
    IWSRegisterCommandHandler([NSSetCommand class], ^BOOL (id command) {
        return IWSSetOffTheActiveSheet(command);
    });
}

@end

// The command that changes the printer and paper finds the document through
// its command controller. In a group of commands that are performed as they
// come (as a script's are), it is committed before it has one: it changed
// nothing, and Undo then put in the paper that it was to replace. It finds
// the document through its context instead.
@interface IWSPrinterOptionsCommand : NSObject
@end

@implementation IWSPrinterOptionsCommand

- (id)documentRoot
{
    return ZKOrig(id) ?: [[(id)self context] documentRoot];
}

+ (void)load
{
    IWSAddMethods("IWSPrinterOptionsCommand", "TNCommandSetDocumentPrinterOptions");
}

@end

#pragma mark - Filters

// A table's filter is a set of rules, each a test of the values of one
// column. The model keeps the rules of a column together (as one "filter"
// of the set) and numbers them within it; scripts see them in one list, in
// that order.

enum { IWSFilterAllRules = 'NFal', IWSFilterAnyRule = 'NFan' };

static id IWSFilterSet(id tableProxy)
{
    return [[[tableProxy tableInfo] tableModel] filterSet];
}

static BOOL IWSCanChangeFilter(id tableProxy)
{
    if (![tableProxy isLocked]) return YES;
    IWSFail(errAEEventFailed, @"The table is locked.");
    return NO;
}

@interface IWSFilterRule : NSObject
{
    id _table;
    NSUInteger _index;
}
- (id)initWithTable:(id)tableProxy index:(NSUInteger)index;
- (void)iwsDelete;
- (void)iwsChange:(NSDictionary *)given;
@end

@implementation IWSFilterRule

- (id)initWithTable:(id)tableProxy index:(NSUInteger)index
{
    if ((self = [super init])) {
        _table = tableProxy;
        _index = index;
    }
    return self;
}

- (NSScriptObjectSpecifier *)objectSpecifier
{
    NSScriptObjectSpecifier *table = [_table objectSpecifier];
    return [[NSIndexSpecifier alloc] initWithContainerClassDescription:[table keyClassDescription] containerSpecifier:table key:@"scriptFilterRules" index:_index];
}

- (id)iwsDocumentRoot
{
    return IWSDocumentRoot([_table tableInfo]);
}

- (id)iwsRule
{
    id filterSet = IWSFilterSet(_table);
    return _index < [filterSet ruleCount] ? [filterSet ruleAtAbsoluteIndex:_index] : nil;
}

// Where the rule is in the model: which filter of the set, and which rule of it.
- (BOOL)iwsGetFilter:(NSUInteger *)filter rule:(NSUInteger *)rule
{
    id filterSet = IWSFilterSet(_table);
    NSUInteger first = 0, count = [filterSet filterCount];
    for (NSUInteger index = 0; index < count; index++) {
        NSUInteger rules = [filterSet numberOfRulesInFilter:index];
        if (_index < first + rules) {
            *filter = index;
            *rule = _index - first;
            return YES;
        }
        first += rules;
    }
    IWSFail(errAENoSuchObject, @"The table has no such filter rule.");
    return NO;
}

- (NSString *)scriptName
{
    return [[self iwsRule] localizedTextRepresentation];
}

- (id)scriptColumn
{
    id rule = [self iwsRule];
    NSUInteger column = rule ? [rule columnIndexForFilterRuleInTableModel:[[_table tableInfo] tableModel]] : NSNotFound;
    return column < [_table countOfScriptColumns] ? [_table objectInScriptColumnsAtIndex:column] : nil;
}

- (BOOL)scriptEnabled
{
    return [[self iwsRule] isEnabled];
}

// The cell that the condition of a rule tests, and the cell it is seen from,
// as the Sort & Filter pane makes them: the first cell of the rule's column,
// seen from the first cell of the second column.
static IWSCellID IWSFilterHost(void)
{
    return (IWSCellID){ 0, 1, 0 };
}

static IWSCellReference IWSFilterSubject(id tableProxy, unsigned char column)
{
    return (IWSCellReference){ { 0, column, 0 }, [[[tableProxy tableInfo] tableModel] tableID] };
}

- (NSDictionary *)iwsCondition
{
    id rule = [self iwsRule];
    return rule ? IWSConditionOfPredicate([rule predicate], IWSFilterHost(), _table) : nil;
}

- (id)scriptCondition { return [self iwsCondition][IWSConditionKey]; }
- (void)setScriptCondition:(id)value { [self iwsChange:@{IWSConditionKey: value ?: [NSNull null]}]; }

- (id)scriptValue { return IWSConditionDescriptor([self iwsCondition][IWSConditionValueKey]); }
- (void)setScriptValue:(id)value { [self iwsChange:@{IWSConditionValueKey: value ?: [NSNull null]}]; }

- (id)scriptSecondValue { return IWSConditionDescriptor([self iwsCondition][IWSConditionSecondValueKey]); }
- (void)setScriptSecondValue:(id)value { [self iwsChange:@{IWSConditionSecondValueKey: value ?: [NSNull null]}]; }

- (id)scriptUnit { return [self iwsCondition][IWSConditionUnitKey]; }
- (void)setScriptUnit:(id)value { [self iwsChange:@{IWSConditionUnitKey: value ?: [NSNull null]}]; }

- (BOOL)scriptAgo { return [[self iwsCondition][IWSConditionAgoKey] boolValue]; }
- (void)setScriptAgo:(BOOL)flag { [self iwsChange:@{IWSConditionAgoKey: [NSNumber numberWithBool:flag]}]; }

// Changes the condition of the rule, and whether it is in use: a new rule
// takes its place, as the Sort & Filter pane does it.
- (void)iwsChange:(NSDictionary *)given
{
    NSUInteger filter, index;
    if (!IWSCanChangeFilter(_table) || ![self iwsGetFilter:&filter rule:&index]) return;
    id rule = [self iwsRule], tableInfo = [_table tableInfo];
    unsigned char column = [rule columnIndexForFilterRuleInTableModel:[tableInfo tableModel]];
    NSMutableDictionary *condition = [NSMutableDictionary dictionary];
    for (NSString *key in given) if (IWSIsConditionKey(key)) condition[key] = given[key];
    id predicate = [rule predicate];
    if ([condition count]) predicate = IWSPredicateWithCondition(condition, [self iwsCondition], IWSFilterSubject(_table, column), IWSFilterHost(), _table, NO);
    if (!predicate) return;
    id changed = [[NSClassFromString(@"TSTTableFilterRule") alloc] initWithFormulaPredicate:predicate];
    [changed setEnabled:given[@"scriptEnabled"] ? [given[@"scriptEnabled"] boolValue] : [rule isEnabled]];
    IWSEnqueue(IWSDocumentRoot(tableInfo), [[NSClassFromString(@"TSTCommandModifyFilterRule") alloc] initWithTableInfo:tableInfo rule:changed atIndex:index inFilter:filter]);
}

// Read in one go; a unit the rule doesn't have is left out (Cocoa can't put
// missing value in a record for a property of that type).
- (NSDictionary *)scriptingProperties
{
    NSMutableDictionary *properties = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"classCode", @"scriptName", @"scriptColumn", @"scriptEnabled", IWSConditionKey, IWSConditionValueKey, IWSConditionSecondValueKey, IWSConditionUnitKey, IWSConditionAgoKey]) {
        id value = [self valueForKey:key];
        if (value) properties[key] = value;
    }
    return properties;
}

// Several properties at once change the rule in one step, so that a
// condition and its values can change together.
- (void)setScriptingProperties:(NSDictionary *)properties
{
    NSMutableDictionary *coerced = [NSMutableDictionary dictionary];
    for (NSString *key in properties) {
        id value = [self coerceValue:properties[key] forKey:key];
        if (value) coerced[key] = value;
    }
    [self iwsChange:coerced];
}

- (void)setScriptEnabled:(BOOL)flag
{
    NSUInteger filter, rule;
    if (!IWSCanChangeFilter(_table) || ![self iwsGetFilter:&filter rule:&rule]) return;
    id tableInfo = [_table tableInfo];
    IWSEnqueue(IWSDocumentRoot(tableInfo), [[NSClassFromString(@"TSTCommandSetFilterRuleEnabled") alloc] initWithTableInfo:tableInfo filterIndex:filter ruleIndex:rule enable:flag]);
}

- (NSUInteger)iwsIndex
{
    return _index;
}

- (void)iwsDelete
{
    NSUInteger filter, rule;
    if (!IWSCanChangeFilter(_table) || ![self iwsGetFilter:&filter rule:&rule]) return;
    id tableInfo = [_table tableInfo];
    IWSEnqueue(IWSDocumentRoot(tableInfo), [[NSClassFromString(@"TSTCommandDeleteFilterRules") alloc] initWithTableInfo:tableInfo ruleIndices:[NSIndexSet indexSetWithIndex:rule] inFilterIndex:filter]);
}

@end

@interface IWSNumbersTable : NSObject
@end

@implementation IWSNumbersTable

- (NSArray *)scriptFilterRules
{
    NSMutableArray *rules = [NSMutableArray array];
    NSUInteger count = [IWSFilterSet(self) ruleCount];
    for (NSUInteger index = 0; index < count; index++) [rules addObject:[[IWSFilterRule alloc] initWithTable:self index:index]];
    return rules;
}

// make new filter rule at end of filter rules of table 1 with properties {column: column 3 of table 1, condition: number greater than, value: 100}
// A rule with any condition that the Sort & Filter pane offers, on a column
// of the table. With data a cell of the table instead, the rule that the
// Quick Filter makes: it shows the rows that have, in the column of that
// cell, the value of that cell.
static id IWSEvaluated(id value)
{
    if ([value isKindOfClass:[NSAppleEventDescriptor class]] && [value descriptorType] == typeObjectSpecifier) value = [NSScriptObjectSpecifier objectSpecifierWithDescriptor:value];
    if ([value isKindOfClass:[NSScriptObjectSpecifier class]]) value = [value objectsByEvaluatingSpecifier];
    return value;
}

- (id)iwsMakeFilterRule:(NSCreateCommand *)command
{
    id data = IWSEvaluated([[command evaluatedArguments] objectForKey:@"ObjectData"]);
    NSDictionary *properties = [command resolvedKeyDictionary];
    IWSFilterRule *prototype = [[IWSFilterRule alloc] initWithTable:self index:0];
    NSMutableDictionary *given = [NSMutableDictionary dictionary];
    for (NSString *key in properties) given[key] = [prototype coerceValue:properties[key] forKey:key] ?: [NSNull null];
    if (!data && !given[@"scriptColumn"]) {
        return IWSFail(errAEParamMissed, @"A filter rule is made with properties that give its column and condition ({column: column 3 of table 1, condition: number greater than, value: 100}), or with data a cell of the table, for the rule that the Quick Filter makes.");
    }
    if (!IWSCanChangeFilter(self)) return nil;
    id tableInfo = [self tableInfo], model = [tableInfo tableModel], rule = nil;
    unsigned char column = 0;
    if (data) {
        if (![data isKindOfClass:NSClassFromString(@"TMAScriptCellWrapper")] || [[data tableInfoProxy] tableInfo] != tableInfo) {
            return IWSFail(errAEParamMissed, @"A filter rule is made with data a cell of the table: the rule shows the rows that have that cell's value in its column.");
        }
        id cell = nil;
        column = [data cellRange].origin.column;
        [data p_getCell:&cell];
        rule = cell ? [NSClassFromString(@"TSTTableFilterRule") ruleWhereValuesInTable:model inColumn:column matchCell:cell] : nil;
    } else {
        id columnObject = IWSEvaluated(given[@"scriptColumn"]);
        if (![columnObject isKindOfClass:NSClassFromString(@"TMAScriptColumnWrapper")] || [[columnObject tableInfoProxy] tableInfo] != tableInfo) {
            return IWSFail(errAECoercionFail, @"The column of a filter rule must be a column of its table.");
        }
        column = [columnObject cellRange].origin.column;
        id predicate = IWSPredicateWithCondition(given, nil, IWSFilterSubject(self, column), IWSFilterHost(), self, NO);
        if (!predicate) return nil;
        rule = [[NSClassFromString(@"TSTTableFilterRule") alloc] initWithFormulaPredicate:predicate];
    }
    if (!rule) return IWSFail(errAEEventFailed, @"The filter rule couldn't be made.");
    if (given[@"scriptEnabled"]) [rule setEnabled:[given[@"scriptEnabled"] boolValue]];
    id filterSet = [model filterSet];
    NSUInteger filter = [filterSet firstFilterIndexForColumn:column inTable:model];
    if (filter == NSNotFound || filter >= [filterSet filterCount]) filter = [filterSet newFilterIndex];
    IWSEnqueue(IWSDocumentRoot(tableInfo), [[NSClassFromString(@"TSTCommandAddQuickFilterRules") alloc] initWithTableInfo:tableInfo newRules:@[rule] filter:filter]);
    // The new rule is the last of its column's.
    filterSet = [model filterSet];
    NSUInteger index = 0;
    for (NSUInteger each = 0; each <= filter && each < [filterSet filterCount]; each++) index += [filterSet numberOfRulesInFilter:each];
    return index ? [[[IWSFilterRule alloc] initWithTable:self index:index - 1] objectSpecifier] : nil;
}

// The rules of one column are alternatives. A row is shown if it passes for
// every column that has rules (0 in the model), or for any of them (1).
- (id)scriptFilterMode
{
    return @([IWSFilterSet(self) filterSetType] == 1 ? IWSFilterAnyRule : IWSFilterAllRules);
}

- (void)setScriptFilterMode:(id)mode
{
    FourCharCode code = [mode unsignedIntValue];
    if (code != IWSFilterAllRules && code != IWSFilterAnyRule) {
        IWSFail(errAECoercionFail, @"Not a filter mode.");
        return;
    }
    if (!IWSCanChangeFilter(self) || [[self scriptFilterMode] unsignedIntValue] == code) return;
    id tableInfo = [self tableInfo];
    IWSEnqueue(IWSDocumentRoot(tableInfo), [[NSClassFromString(@"TSTCommandSetFilterSetType") alloc] initWithTableInfo:tableInfo filterSetType:code == IWSFilterAnyRule]);
}

// iWork's setters of these select the table, which shows its sheet, and then
// have the window's table editor make the change, to the table it has.
- (void)setScriptFiltered:(BOOL)flag
{
    id tableInfo = [self tableInfo];
    if (!IWSCanChangeFilter(self) || flag == [[tableInfo tableModel] hasActiveFilters]) return;
    IWSEnqueue(IWSDocumentRoot(tableInfo), [[NSClassFromString(@"TSTCommandSetFiltersEnabled") alloc] initWithTableInfo:tableInfo enableFilters:flag]);
}

enum { IWSFrozenRows = 0, IWSFrozenColumns = 1 };

- (void)iwsFreeze:(int)rowsOrColumns frozen:(BOOL)flag
{
    id tableInfo = [self tableInfo], model = [tableInfo tableModel];
    if (!IWSCanChangeFilter(self) || flag == (rowsOrColumns == IWSFrozenRows ? [model headerRowsFrozen] : [model headerColumnsFrozen])) return;
    IWSEnqueue(IWSDocumentRoot(tableInfo), [[NSClassFromString(@"TSTCommandChangeFreezeHeaderState") alloc] initWithTableInfo:tableInfo rowOrColumn:rowsOrColumns newFreezeState:flag]);
}

- (void)setScriptHeaderRowsFrozen:(BOOL)flag { [self iwsFreeze:IWSFrozenRows frozen:flag]; }
- (void)setScriptHeaderColumnsFrozen:(BOOL)flag { [self iwsFreeze:IWSFrozenColumns frozen:flag]; }

+ (void)load
{
    IWSAddMethods("IWSNumbersTable", "TMAScriptTableInfoProxy");
    // delete filter rule 2 of table 1, delete every filter rule of table 1
    IWSRegisterCommandHandler([NSDeleteCommand class], ^BOOL (id command) {
        // The command's receivers are the table, and its key specifier names the rules there.
        id tables = [command evaluatedReceivers];
        id objects = tables ? [[command keySpecifier] objectsByEvaluatingWithContainers:tables] : nil;
        NSArray *rules = [objects isKindOfClass:[NSArray class]] ? objects : objects ? @[objects] : @[];
        for (id rule in rules) if (![rule isKindOfClass:[IWSFilterRule class]]) return NO;
        // From the last, so that the others keep their places meanwhile.
        NSSortDescriptor *byIndex = [NSSortDescriptor sortDescriptorWithKey:@"iwsIndex" ascending:NO];
        for (IWSFilterRule *rule in [rules sortedArrayUsingDescriptors:@[byIndex]]) [rule iwsDelete];
        return [rules count] > 0;
    });
    IWSRegisterCreator('NFRu', ^id (NSCreateCommand *command, id container) {
        if (![container isKindOfClass:NSClassFromString(@"TMAScriptTableInfoProxy")]) return nil;
        return [container iwsMakeFilterRule:command];
    });
}

@end

@interface IWSNumbersRow : NSObject
@end

@implementation IWSNumbersRow

// A row can be hidden by hand (1 in its hiding state), by the filter (2), or
// both. The filter is worked out with the formulas, in the background, so
// this waits for that to be done with whatever the script has just changed.
- (BOOL)scriptFilteredOut
{
    id model = [[[self tableInfoProxy] tableInfo] tableModel];
    [[model calcEngine] blockUntilRecalcIsCompleteWithTimeout:5];
    return ([model hidingStateForRow:[self cellRange].origin.row] & 2) != 0;
}

+ (void)load
{
    IWSAddMethods("IWSNumbersRow", "TMAScriptRowWrapper");
}

@end
