//
//  Drawables.m
//  The look and arrangement of the objects on a page, slide or sheet.
//
//  Adds to shapes, text items, images, lines and movies their fill, stroke
//  and shadow; to shapes their kind (rectangle, star, …); to lines their
//  arrowheads; to shapes and text items the layout of the text inside them.
//  Makes "make new line" work, and the standard "duplicate" and "move" apply
//  to items: "move" changes the stacking order, "make new group" groups items
//  and moving the items of a group out of it ungroups them.
//
//  Fill, stroke and shadow are values of an item's style. They are changed
//  the way the Format inspector changes them, with the command that the
//  item's model object (a TSDShapeInfo or TSDMediaInfo) makes for a style
//  property. Nothing here selects the item, except where it is said.
//
//  iWork's own position, width, height and rotation of an item are read
//  here without selecting it, and set in the model with the commands that
//  the Arrange inspector makes; several of them given together (to "make",
//  say) are set in an order that makes the item end up where the position
//  says. In Pages they are read from the layout of the item's page, which
//  any page has when asked, whether the window is showing it or not.
//
//  New items are made as Insert makes them, and put on their slide, sheet
//  or page with its own command, without selecting them or going to them:
//  what the window shows and selects stays as it was, and a "make" with its
//  properties is one step for Undo.
//

#import "iWorkScripting.h"
#import "Tables.h"

#pragma mark Helpers

static id IWSNilForNull(id value)
{
    return value == [NSNull null] ? nil : value;
}

static id IWSItemStyle(id proxy)
{
    id <TSDStyledInfo> info = [proxy info];
    return [(id)info respondsToSelector:@selector(style)] ? [info style] : nil;
}

// The fill, stroke or shadow of an item, or nil if it has none.
static id IWSStyleObject(id proxy, int property)
{
    return IWSNilForNull([(id <TSSStyle>)IWSItemStyle(proxy) valueForProperty:property]);
}

static void IWSSetStyleValue(id proxy, id value, int property)
{
    id info = [proxy info];
    IWSEnqueue(IWSDocumentRoot(info), [info commandForSettingBoxedValue:value ?: [NSNull null] forProperty:property]);
}

static id IWSOpaqueModelColor(NSColor *color)
{
    return IWSModelColor([color colorWithAlphaComponent:1.0]);
}

static BOOL IWSIsColor(id value)
{
    return [value isKindOfClass:[NSColor class]];
}

static BOOL IWSNumberInRange(id value, double minimum, double maximum)
{
    return [value isKindOfClass:[NSNumber class]] && [value doubleValue] >= minimum && [value doubleValue] <= maximum;
}

// The scripting object for a model object, with the most specific specifier
// ("shape 2 of slide 1" rather than "iWork item 5 of slide 1").
static id IWSProxyForInfo(id container, id info)
{
    for (NSString *key in @[@"scriptAllShapes", @"scriptAllTextItems", @"scriptAllLines", @"scriptAllImages", @"scriptAllGroups", @"scriptAllMovies", @"scriptAllAudioClips", @"scriptAllCharts", @"scriptAllTables", @"scriptAllItems"]) {
        for (id proxy in [container valueForKey:key]) {
            if ([proxy info] == info) return proxy;
        }
    }
    return nil;
}

// Two scripting objects for the same slide, sheet, page or group.
static BOOL IWSSameContainer(id one, id other)
{
    if (one == other) return YES;
    if (![one respondsToSelector:@selector(info)] || ![other respondsToSelector:@selector(info)]) return NO;
    id info = [one info], otherInfo = [other info];
    // Pages makes the model object of a page when it is asked for one, and
    // not always the same; a page is known by its number.
    if ([info respondsToSelector:@selector(pageIndex)] && [otherInfo respondsToSelector:@selector(pageIndex)]) {
        return [info pageIndex] == [otherInfo pageIndex] && [one container] == [other container];
    }
    return info == otherInfo;
}

// The items named by a parameter of a command: a specifier, a list of
// specifiers, or objects already evaluated.
static void IWSCollectItems(id parameter, NSMutableArray *items)
{
    // "with data", of any type, arrives as it was sent.
    if ([parameter isKindOfClass:[NSAppleEventDescriptor class]]) {
        NSAppleEventDescriptor *descriptor = parameter;
        if ([descriptor descriptorType] == typeAEList) {
            for (NSInteger index = 1; index <= [descriptor numberOfItems]; index++) IWSCollectItems([descriptor descriptorAtIndex:index], items);
            return;
        }
        parameter = [NSScriptObjectSpecifier objectSpecifierWithDescriptor:descriptor];
    }
    if ([parameter isKindOfClass:[NSScriptObjectSpecifier class]]) parameter = [parameter objectsByEvaluatingSpecifier];
    if ([parameter isKindOfClass:[NSArray class]]) {
        for (id element in parameter) IWSCollectItems(element, items);
    } else if ([parameter isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")]) {
        if (![items containsObject:parameter]) [items addObject:parameter];
    }
}

// The items that a move or duplicate command is about. The standard commands
// split the reference to them in two: the receivers are their container, and
// a key specifier names them in it.
static NSArray *IWSItemsOfStandardCommand(id command)
{
    NSMutableArray *items = [NSMutableArray array];
    id containers = [command evaluatedReceivers];
    NSScriptObjectSpecifier *key = [command keySpecifier];
    if (containers && key) IWSCollectItems([key objectsByEvaluatingWithContainers:containers], items);
    // Slides, sheets and pages are of the same family of classes as items,
    // and have moving and duplicating of their own.
    for (id item in items) {
        if ([item isKindOfClass:NSClassFromString(@"TMAScriptDrawableContainerInfoProxy")] && ![item isKindOfClass:NSClassFromString(@"TMAScriptGroupInfoProxy")]) return @[];
    }
    return items;
}

// The properties of an item that iWork's own setters set on the item as it
// is laid out in the window, in the order to set several in: the position is
// that of the box around the item, which a new size or rotation changes. (In
// Pages an item goes into the text, if that is its placement, from where it
// has been put on the page.)
static NSArray *IWSLayoutKeys(void)
{
    return @[@"scriptWidth", @"scriptHeight", @"scriptRotation", @"scriptStartPoint", @"scriptEndPoint", @"scriptPosition", @"scriptPlacement", @"scriptLocked"];
}

// A container that has ways of its own to take new items and to order its
// items, where the canvas has none: a section master of Pages (Pages.m).
@interface NSObject (IWSItemContainers)
- (void)iwsInsertInfos:(NSArray *)infos;
- (id)iwsZOrderArranger;
// Below: making a connection line.
- (id)iws_makeConnectionLine:(NSScriptCommand *)command;
@end

#pragma mark - Position, size and rotation

// iWork's getters of position, width, height and rotation make the item the
// selection and read what the Arrange inspector then shows, which is the
// geometry of the item's layout in the window. The getters here go to that
// layout themselves, and select nothing. An item that has no layout in the
// window (it is on a sheet or slide that the window isn't showing) has the
// same geometry in the model, unless its size is for the layout to work out:
// only then is it left to iWork's getter, which brings it into the window.

typedef struct {
    CGRect frame;
    CGSize size;
    CGFloat angle;
    // What turns the coordinates of the item's container into the sheet's,
    // slide's or page's: the identity, but for an item of a group.
    CGAffineTransform containerTransform;
} IWSItemGeometry;

// The frame of a table is that of its cells, without its name. The layout
// keeps it in its coordinate space, which has no method for it.
BOOL IWSGetTableFrame(id layout, CGRect *frame)
{
    id space = [[layout spaceBundle] space];
    Ivar ivar = class_getInstanceVariable([space class], "mCachedFrame");
    if (!ivar) return NO;
    CGRect cached = *(CGRect *)((char *)(__bridge void *)space + ivar_getOffset(ivar));
    if (CGRectIsEmpty(cached)) return NO;
    *frame = CGRectApplyAffineTransform(cached, [space transformToCanvas]);
    return YES;
}

static void IWSSetGeometry(IWSItemGeometry *geometry, id layoutGeometry)
{
    geometry->frame = [layoutGeometry frame];
    geometry->size = [layoutGeometry size];
    geometry->angle = [[layoutGeometry infoGeometry] angle];
}

static BOOL IWSGetGeometryOfLayout(id layout, BOOL forRotation, IWSItemGeometry *geometry)
{
    // The inspector has nothing to show for some items (those in a line of text).
    if (!(forRotation ? [layout supportsRotation] : [layout supportsInspectorPositioning])) return NO;
    id parent = [layout parent];
    geometry->containerTransform = parent ? [parent transformInRoot] : CGAffineTransformIdentity;
    if ([layout isKindOfClass:NSClassFromString(@"TSTLayout")]) {
        if (!IWSGetTableFrame(layout, &geometry->frame)) return NO;
        geometry->size = geometry->frame.size;
        geometry->angle = 0;
        return YES;
    }
    id layoutGeometry = [layout inspectorGeometry];
    if (layoutGeometry) IWSSetGeometry(geometry, layoutGeometry);
    return layoutGeometry != nil;
}

static BOOL IWSGetLayoutGeometry(id proxy, BOOL forRotation, IWSItemGeometry *geometry)
{
    id canvas = [[proxy container] interactiveCanvasControllerForInfoProxy:proxy];
    [canvas layoutIfNeeded];
    return IWSGetGeometryOfLayout([canvas layoutForInfo:[proxy info]], forRotation, geometry);
}

// In Keynote the window lays out one slide, and in Numbers one sheet. An
// item of another slide or sheet, or of a master slide, whose geometry the
// model doesn't have is laid out on a canvas made for the purpose, which
// shows nothing: with its slide in Keynote, and by itself (or with the
// group it is in) in Numbers, where little on a sheet depends on what else
// is there; a connection line goes from one item to another, and is laid
// out with them.
static id IWSOutermostInfo(id info)
{
    while ([[info parentInfo] isKindOfClass:NSClassFromString(@"TSDDrawableInfo")]) info = [info parentInfo];
    return info;
}

static BOOL IWSWithTemporaryLayout(id info, BOOL (^block)(id layout))
{
    id outermost = IWSOutermostInfo(info), slide = [outermost parentInfo];
    NSArray *infos = nil;
    if ([slide isKindOfClass:NSClassFromString(@"KNAbstractSlide")]) {
        infos = [slide infosToDisplay];
    } else if ([slide isKindOfClass:NSClassFromString(@"TNSheet")]) {
        NSMutableArray *laidOut = [NSMutableArray arrayWithObject:outermost];
        if ([info isKindOfClass:NSClassFromString(@"TSDConnectionLineInfo")]) {
            for (id end in @[[info connectedFrom] ?: [NSNull null], [info connectedTo] ?: [NSNull null]]) {
                id item = end == [NSNull null] ? nil : IWSOutermostInfo(end);
                if (item && [item parentInfo] == slide && ![laidOut containsObject:item]) [laidOut insertObject:item atIndex:0];
            }
        }
        infos = laidOut;
    } else {
        return NO;
    }
    id canvas = [[NSClassFromString(@"TSDCanvas") alloc] initForTemporaryLayout];
    BOOL found = NO;
    // A canvas has to be torn down before it goes, whatever happens.
    @try {
        [canvas setInfosToDisplay:infos];
        [canvas layoutIfNeeded];
        id layout = [[canvas layoutController] layoutForInfo:info];
        found = layout && block(layout);
    }
    @catch (NSException *exception) {
        found = NO;
    }
    @finally {
        [canvas teardown];
    }
    return found;
}

static BOOL IWSGetTemporaryLayoutGeometry(id proxy, BOOL forRotation, IWSItemGeometry *geometry)
{
    return IWSWithTemporaryLayout([proxy info], ^BOOL(id layout) {
        return IWSGetGeometryOfLayout(layout, forRotation, geometry);
    });
}

// A table is as large as its rows and columns that aren't hidden.
static CGSize IWSTableSize(id tableProxy)
{
    id model = [[tableProxy tableInfo] tableModel];
    CGSize size = CGSizeZero;
    // The table's own layout hears of changes at the end of the event; make it catch up.
    [[[tableProxy tableInfo] masterLayout] validate];
    NSUInteger rows = [tableProxy countOfScriptRows], columns = [tableProxy countOfScriptColumns];
    for (NSUInteger row = 0; row < rows; row++) {
        if (![model hidingStateForRow:row]) size.height += [[[tableProxy objectInScriptRowsAtIndex:row] valueForKey:@"scriptHeight"] doubleValue];
    }
    for (NSUInteger column = 0; column < columns; column++) {
        if (![model hidingStateForColumn:column]) size.width += [[[tableProxy objectInScriptColumnsAtIndex:column] valueForKey:@"scriptWidth"] doubleValue];
    }
    return size;
}

static BOOL IWSHasGeometryInModel(id info)
{
    BOOL isShape = [info isKindOfClass:NSClassFromString(@"TSDShapeInfo")] && ![info isKindOfClass:NSClassFromString(@"TSDConnectionLineInfo")];
    if (!isShape && ![info isKindOfClass:NSClassFromString(@"TSDImageInfo")] && ![info isKindOfClass:NSClassFromString(@"TSDGroupInfo")]) return NO;
    return [[info geometry] widthValid] && [[info geometry] heightValid];
}

// A group's layout is the box around its items. The geometry of the group in
// the model is the same box until an item of the group is moved or resized,
// and then it is out of date.
static BOOL IWSGroupFitsChildren(id group)
{
    CGRect box = CGRectNull;
    for (id child in [group childInfos]) {
        if (!IWSHasGeometryInModel(child)) return NO;
        if ([child isKindOfClass:NSClassFromString(@"TSDGroupInfo")] && !IWSGroupFitsChildren(child)) return NO;
        box = CGRectUnion(box, [[[NSClassFromString(@"TSDLayoutGeometry") alloc] initWithInfoGeometry:[child geometry]] frame]);
    }
    CGSize size = [[group geometry] size];
    return !CGRectIsNull(box) && fabs(box.origin.x) < 0.01 && fabs(box.origin.y) < 0.01 && fabs(box.size.width - size.width) < 0.01 && fabs(box.size.height - size.height) < 0.01;
}

// Whether an item is fixed to a page of a Pages document, where the model
// has its place on the page (unlike one that moves with the text).
static BOOL IWSIsOnPage(id info)
{
    if ([info parentInfo] || [info owningAttachmentNoRecurse]) return NO;
    id root = IWSDocumentRoot(info);
    return [root respondsToSelector:@selector(floatingDrawables)] && [[root floatingDrawables] pageIndexForDrawable:info] != NSNotFound;
}

// The same from the model, for the shapes, images, groups, tables and
// charts of a sheet, slide or page and of the groups there. (Only the layout
// knows where on its page an item that moves with the text is.) The size of
// a text item that grows with its text is not in the model; a chart's frame
// with its legend is worked out from it.
static BOOL IWSGetModelGeometry(id proxy, BOOL forRotation, IWSItemGeometry *geometry)
{
    id info = [proxy info], outermost = info;
    CGAffineTransform transform = CGAffineTransformIdentity;
    id parent = [info parentInfo];
    for (; [parent isKindOfClass:NSClassFromString(@"TSDGroupInfo")]; parent = [parent parentInfo]) {
        id <TSDLayoutGeometry> group = [[NSClassFromString(@"TSDLayoutGeometry") alloc] initWithInfoGeometry:[parent geometry]];
        transform = CGAffineTransformConcat(transform, [group transform]);
        outermost = parent;
    }
    if (![parent isKindOfClass:NSClassFromString(@"TNSheet")] && ![parent isKindOfClass:NSClassFromString(@"KNAbstractSlide")] && !IWSIsOnPage(outermost)) return NO;
    geometry->containerTransform = transform;
    id infoGeometry = [info geometry];
    if ([info isKindOfClass:NSClassFromString(@"TSTTableInfo")]) {
        // The size first: getting it brings the table's own layout up to
        // date, and with it the height of the name (of a table just copied,
        // say).
        CGSize size = IWSTableSize(proxy);
        CGPoint origin = [(id <TSDInfoGeometry>)infoGeometry position];
        if ([[info tableModel] tableNameEnabled]) origin.y += [[info masterLayout] tableNameHeight];
        geometry->frame = CGRectApplyAffineTransform(CGRectMake(origin.x, origin.y, size.width, size.height), transform);
        geometry->size = geometry->frame.size;
        geometry->angle = 0;
        return !forRotation;
    }
    if ([info isKindOfClass:NSClassFromString(@"TSCHChartDrawableInfo")]) {
        // A chart works out its frame, title, labels and legend and all, as
        // the inspector shows it, from the model; the window's layout of it
        // can be behind, and there is none on another sheet.
        CGRect bounds = [info visibleBoundsForPositioning];
        if (CGRectIsEmpty(bounds)) return NO;
        geometry->frame = CGRectApplyAffineTransform(bounds, transform);
        geometry->size = geometry->frame.size;
        geometry->angle = 0;
        return !forRotation;
    }
    if (!IWSHasGeometryInModel(info)) return NO;
    if ([info isKindOfClass:NSClassFromString(@"TSDGroupInfo")] && !IWSGroupFitsChildren(info)) return NO;
    // What shows of a masked image (a photo placeholder's, for one) is the
    // part inside its mask, and that is what the inspector gives.
    if ([info isKindOfClass:NSClassFromString(@"TSDImageInfo")] && [info isMasked]) infoGeometry = [info geometryWithMask];
    IWSSetGeometry(geometry, [[[NSClassFromString(@"TSDLayoutGeometry") alloc] initWithInfoGeometry:infoGeometry] geometryByTransformingBy:transform]);
    return YES;
}

// In Pages the window has layouts for the pages it shows and no others, and
// the pages follow one another down its canvas, while the position of an
// item is a place on its page. The page controller lays out any page on
// request, in the window or not, and the item's layout is looked for there.
// An item is on the page that the model says it is fixed to, or on the one
// where the text it is anchored in has got to.
static NSUInteger IWSPageIndexOfInfo(id root, id info)
{
    while ([[info parentInfo] isKindOfClass:NSClassFromString(@"TSDGroupInfo")]) info = [info parentInfo];
    id pages = [root paginatedPageController];
    id attachment = [info owningAttachmentNoRecurse];
    if (!attachment) return [[root floatingDrawables] pageIndexForDrawable:info];
    NSUInteger index = [attachment findCharIndex];
    if (index == NSNotFound || [attachment parentStorage] != [root bodyStorage]) return NSNotFound;
    return [attachment isAnchored] ? [pages pageIndexForAnchoredCharIndex:index forceLayout:YES] : [pages pageIndexForCharIndex:index forceLayout:YES];
}

// Whether two items are in one place, as items to combine or to connect
// must be: in one group, or else on one slide, sheet or page, however a
// script names them (shape 3 of document 1, or shape 1 of page 2). Items on
// the pages of a Pages document have no parent, and their page is looked up.
static BOOL IWSInSamePlace(id info, id otherInfo)
{
    if ([info parentInfo] != [otherInfo parentInfo]) return NO;
    if ([info parentInfo]) return YES;
    id root = IWSDocumentRoot(info);
    if (![root respondsToSelector:@selector(floatingDrawables)]) return YES;
    return IWSPageIndexOfInfo(root, info) == IWSPageIndexOfInfo(root, otherInfo);
}

static id IWSLayoutOfInfo(id layout, id info)
{
    if ([layout respondsToSelector:@selector(info)] && [layout info] == info) return layout;
    for (id child in [layout children]) {
        id found = IWSLayoutOfInfo(child, info);
        if (found) return found;
    }
    return nil;
}

// Hands a block the layout of an item of a Pages document on each page that
// the item is on (a table can run on from one page to the next), with the
// index of the page and where on the canvas it begins, until the block
// answers YES. NO if it never does.
BOOL IWSWithPageLayouts(id info, BOOL (^block)(id layout, NSUInteger pageIndex, CGPoint pageOrigin))
{
    id root = IWSDocumentRoot(info);
    if (![root respondsToSelector:@selector(paginatedPageController)]) return NO;
    id pages = [root paginatedPageController];
    NSUInteger index = IWSPageIndexOfInfo(root, info);
    if (index == NSNotFound) return NO;
    __block BOOL found = NO, onPage = YES;
    for (; !found && onPage; index++) {
        [pages layoutThroughPageIndex:index];
        if (index >= [pages pageCount]) break;
        onPage = NO;
        NSUInteger pageIndex = index;
        [pages withPageLayoutAtIndex:pageIndex executeBlock:^(id pageLayout) {
            id layout = IWSLayoutOfInfo(pageLayout, info);
            if (!layout) return;
            onPage = YES;
            CGAffineTransform page = [pageLayout transformInRoot];
            found = block(layout, pageIndex, CGPointMake(page.tx, page.ty));
        }];
    }
    return found;
}

// The same for the first page the item is on.
BOOL IWSWithPageLayout(id info, void (^block)(id layout, CGPoint pageOrigin))
{
    return IWSWithPageLayouts(info, ^BOOL(id layout, NSUInteger pageIndex, CGPoint pageOrigin) {
        block(layout, pageOrigin);
        return YES;
    });
}

static BOOL IWSGetPageGeometry(id proxy, BOOL forRotation, IWSItemGeometry *geometry)
{
    __block BOOL found = NO;
    IWSWithPageLayout([proxy info], ^(id layout, CGPoint pageOrigin) {
        if (forRotation && ![layout supportsRotation]) return;
        id parent = [layout parent];
        geometry->containerTransform = parent ? [parent transformInRoot] : CGAffineTransformIdentity;
        if ([layout isKindOfClass:NSClassFromString(@"TSTLayout")]) {
            // The frame of the cells is known on the canvas.
            if (!IWSGetTableFrame(layout, &geometry->frame)) return;
            geometry->frame = CGRectOffset(geometry->frame, -pageOrigin.x, -pageOrigin.y);
            geometry->size = geometry->frame.size;
            geometry->angle = 0;
            found = YES;
            return;
        }
        // The inspector's geometry is on the page, for an item in a line of
        // text too, though the inspector doesn't show it.
        id layoutGeometry = [layout inspectorGeometry];
        if (layoutGeometry) IWSSetGeometry(geometry, layoutGeometry);
        found = layoutGeometry != nil;
    });
    return found;
}

static BOOL IWSGetItemGeometry(id proxy, BOOL forRotation, IWSItemGeometry *geometry)
{
    if (IWSGetPageGeometry(proxy, forRotation, geometry)) return YES;
    if ([[proxy info] isKindOfClass:NSClassFromString(@"TSCHChartDrawableInfo")] && IWSGetModelGeometry(proxy, forRotation, geometry)) return YES;
    return IWSGetLayoutGeometry(proxy, forRotation, geometry) || IWSGetModelGeometry(proxy, forRotation, geometry) || IWSGetTemporaryLayoutGeometry(proxy, forRotation, geometry);
}

static long long IWSRotationForAngle(CGFloat angle)
{
    return (long long)fmod(round(angle), 360);
}

static void IWSSetItemGeometry(id info, id geometry)
{
    IWSEnqueue(IWSDocumentRoot(info), [[NSClassFromString(@"TSDInfoGeometryCommand") alloc] initWithInfo:info newGeometry:geometry context:[info context]]);
}

// The geometry of an item to change, with where it is now on its slide,
// sheet or page: from the model where the model has it all (it is what the
// layout shows), else from the layout. An item that has just been made, in
// the group of commands still open, may not be laid out yet.
static BOOL IWSGetGeometryToChange(id proxy, BOOL forRotation, IWSItemGeometry *geometry)
{
    return IWSGetModelGeometry(proxy, forRotation, geometry) || IWSGetItemGeometry(proxy, forRotation, geometry);
}

// iWork's setter of rotation selects the item and turns it as the Arrange
// inspector does, which takes the item's view in the window: an item that
// was just made may not have one yet, and then nothing happens. An item is
// turned about its middle, which changes the angle in its geometry and
// nothing else (the middle of a text item that grows with its text is that
// of the text as laid out). An item of a group is turned within the group,
// whose own angle counts towards the item's. NO if the setter is iWork's to
// do: for an item anchored in text, a connection line (which its ends
// place), an item of a flipped group.
static BOOL IWSRotatesInModel(id info)
{
    if (![info geometry] || [info owningAttachmentNoRecurse] || [info isKindOfClass:NSClassFromString(@"TSDConnectionLineInfo")]) return NO;
    if ([info isKindOfClass:NSClassFromString(@"TSDGroupInfo")] && !IWSGroupFitsChildren(info)) return NO;
    for (id parent = [info parentInfo]; [parent isKindOfClass:NSClassFromString(@"TSDGroupInfo")]; parent = [parent parentInfo]) {
        if ([[parent geometry] horizontalFlip]) return NO;
    }
    return YES;
}

static BOOL IWSRotateItem(id proxy, long long degrees)
{
    id info = [proxy info];
    // One that moves with the text is turned off it.
    BOOL moving = IWSChangeMovingItem(proxy, ^{
        if (!IWSRotateItem(proxy, degrees)) IWSFail(errAEEventFailed, @"This item can’t be rotated.");
    });
    if (moving) return YES;
    if (!IWSRotatesInModel(info)) return NO;
    double angle = degrees;
    for (id parent = [info parentInfo]; [parent isKindOfClass:NSClassFromString(@"TSDGroupInfo")]; parent = [parent parentInfo]) angle -= [[parent geometry] angle];
    id old = [info geometry];
    CGPoint position = [(id <TSDInfoGeometry>)old position];
    CGSize size = [old size];
    IWSItemGeometry laidOut;
    BOOL inGroup = [[info parentInfo] isKindOfClass:NSClassFromString(@"TSDGroupInfo")];
    if (!IWSHasGeometryInModel(info) && !inGroup && IWSGetItemGeometry(proxy, YES, &laidOut)) {
        size = laidOut.size;
        position = CGPointMake(CGRectGetMidX(laidOut.frame) - size.width / 2, CGRectGetMidY(laidOut.frame) - size.height / 2);
    }
    angle = fmod(fmod(angle, 360) + 360, 360);
    IWSSetItemGeometry(info, [[NSClassFromString(@"TSDInfoGeometry") alloc] initWithPosition:position size:size widthValid:[old widthValid] heightValid:[old heightValid] horizontalFlip:[old horizontalFlip] verticalFlip:NO angle:angle]);
    return YES;
}

@interface IWSGroupItem : NSObject
@end

@implementation IWSGroupItem

- (long long)scriptRotation
{
    IWSItemGeometry geometry;
    if (!IWSGetItemGeometry(self, YES, &geometry)) return ZKOrig(long long);
    return IWSRotationForAngle(geometry.angle);
}

- (void)setScriptRotation:(long long)degrees
{
    if (!IWSRotateItem(self, degrees)) ZKOrig(void, degrees);
}

+ (void)load
{
    IWSAddMethods("IWSGroupItem", "TMAScriptGroupInfoProxy");
}

@end

#pragma mark - Fill, stroke and shadow

enum {
    IWSStrokeNone = 'noST', IWSStrokeSolid = 'sold', IWSStrokeShortDash = 'dshs', IWSStrokeMediumDash = 'dshm',
    IWSStrokeLongDash = 'dshl', IWSStrokeRoundDash = 'IWrd', IWSStrokeCalligraphy = 'IWsC', IWSStrokeChalk = 'IWsK',
    IWSStrokeDryBrush = 'IWsD', IWSStrokeFeatheredBrush = 'IWsF', IWSStrokePen = 'IWsP', IWSStrokePictureFrame = 'IWsI',
};

// The brush strokes ("smart strokes") are named in the model.
static NSDictionary *IWSBrushStrokeNames(void)
{
    return @{@(IWSStrokeCalligraphy): @"Calligraphy", @(IWSStrokeChalk): @"Chalk2", @(IWSStrokeDryBrush): @"Dry Brush",
             @(IWSStrokeFeatheredBrush): @"Feathered Brush", @(IWSStrokePen): @"Pen"};
}

static id IWSStrokePatternForType(FourCharCode type)
{
    Class pattern = NSClassFromString(@"TSDStrokePattern");
    switch (type) {
        case IWSStrokeNone: return [pattern emptyPattern];
        case IWSStrokeSolid: return [pattern solidPattern];
        case IWSStrokeShortDash: return [pattern shortDashPattern];
        case IWSStrokeMediumDash: return [pattern mediumDashPattern];
        case IWSStrokeLongDash: return [pattern longDashPattern];
        case IWSStrokeRoundDash: return [pattern roundDashPattern];
    }
    return nil;
}

// A stroke drawn with a pattern (not a brush stroke or a picture frame).
static BOOL IWSIsPlainStroke(id stroke)
{
    return [stroke isMemberOfClass:NSClassFromString(@"TSDStroke")] || [stroke isMemberOfClass:NSClassFromString(@"TSDMutableStroke")];
}

static BOOL IWSHasStroke(id stroke)
{
    return stroke && ![stroke isNullStroke];
}

static FourCharCode IWSStrokeType(id stroke)
{
    if (!IWSHasStroke(stroke)) return IWSStrokeNone;
    if ([stroke isFrame]) return IWSStrokePictureFrame;
    if ([stroke respondsToSelector:@selector(strokeName)]) {
        NSNumber *type = [[IWSBrushStrokeNames() allKeysForObject:[stroke strokeName]] lastObject];
        return type ? [type unsignedIntValue] : IWSStrokeSolid;
    }
    id pattern = [stroke pattern];
    for (NSNumber *type in @[@(IWSStrokeSolid), @(IWSStrokeShortDash), @(IWSStrokeMediumDash), @(IWSStrokeLongDash), @(IWSStrokeRoundDash)]) {
        if ([pattern isEqual:IWSStrokePatternForType([type unsignedIntValue])]) return [type unsignedIntValue];
    }
    // A dash pattern of another document or app: name it after the nearest of ours.
    if ([pattern isRoundDash]) return IWSStrokeRoundDash;
    if ([(id <TSDStrokePattern>)pattern count] == 0) return IWSStrokeSolid;
    double dash = [(id <TSDStrokePattern>)pattern pattern][0];
    return dash < 1.5 ? IWSStrokeShortDash : dash < 4 ? IWSStrokeMediumDash : IWSStrokeLongDash;
}

// A copy of an item's stroke to change, or a new 1 pt black line if it has
// none (or has a picture frame, which has neither colour nor pattern).
static id IWSMutableStroke(id proxy, BOOL visible)
{
    id stroke = IWSStyleObject(proxy, TSDStroke);
    if (!stroke || [stroke isFrame]) {
        stroke = [NSClassFromString(@"TSDStroke") strokeWithColor:IWSModelColor([NSColor blackColor]) width:1];
    }
    stroke = [stroke mutableCopy];
    if (visible && [stroke isNullStroke]) [stroke setPattern:IWSStrokePatternForType(IWSStrokeSolid)];
    return stroke;
}

static id <TSDShadow> IWSMutableShadow(id proxy)
{
    id shadow = IWSStyleObject(proxy, TSDShadow) ?: [NSClassFromString(@"TSDShadow") defaultDisabledShadow];
    return [shadow mutableCopy];
}

@interface IWSStyledItem : NSObject
@end

@implementation IWSStyledItem

- (id)scriptStrokeType
{
    return @(IWSStrokeType(IWSStyleObject(self, TSDStroke)));
}

- (void)setScriptStrokeType:(id)value
{
    FourCharCode type = [value unsignedIntValue];
    id current = IWSStyleObject(self, TSDStroke);
    id stroke = nil;
    NSString *brush = IWSBrushStrokeNames()[@(type)];
    if (brush) {
        id color = IWSHasStroke(current) && ![current isFrame] ? [current color] : IWSModelColor([NSColor blackColor]);
        CGFloat width = IWSHasStroke(current) && ![current isFrame] ? [current width] : 1;
        // The calligraphy stroke is a class of its own, the others are brush strokes with a name.
        Class strokeClass = [NSClassFromString(@"TSDSmartStroke") classForName:brush];
        if ([strokeClass isSubclassOfClass:NSClassFromString(@"TSDBrushStroke")]) stroke = [strokeClass strokeWithName:brush color:color width:width];
        else stroke = [strokeClass strokeWithColor:color width:width];
    } else if (IWSStrokePatternForType(type)) {
        if (IWSIsPlainStroke(current)) {
            stroke = [current mutableCopy];
        } else {
            // Take the colour and width of a brush stroke along.
            stroke = [IWSMutableStroke(self, NO) copy];
            stroke = [[NSClassFromString(@"TSDStroke") strokeWithColor:[stroke color] width:[stroke width]] mutableCopy];
        }
        [stroke setPattern:IWSStrokePatternForType(type)];
    } else {
        IWSFail(errAEEventFailed, @"A picture frame can only be chosen in the Format inspector.");
        return;
    }
    if (!stroke) { IWSFail(errAEEventFailed, @"The stroke couldn't be made."); return; }
    IWSSetStyleValue(self, stroke, TSDStroke);
}

- (id)scriptStrokeColor
{
    id stroke = IWSStyleObject(self, TSDStroke);
    return IWSHasStroke(stroke) && ![stroke isFrame] ? IWSColorFromModel([stroke color]) : nil;
}

- (void)setScriptStrokeColor:(id)color
{
    // missing value, as the color of no stroke reads, takes the stroke away
    // (a picture frame, which reads so too, stays).
    if (!color || color == [NSNull null]) {
        id stroke = IWSStyleObject(self, TSDStroke);
        if (IWSHasStroke(stroke) && ![stroke isFrame]) [self setScriptStrokeType:@(IWSStrokeNone)];
        return;
    }
    if (!IWSIsColor(color)) { IWSFail(errAECoercionFail, @"Stroke color must be a color, or missing value for none."); return; }
    id stroke = IWSMutableStroke(self, YES);
    [stroke setColor:IWSOpaqueModelColor(color)];
    IWSSetStyleValue(self, stroke, TSDStroke);
}

- (double)scriptStrokeWidth
{
    id stroke = IWSStyleObject(self, TSDStroke);
    return IWSHasStroke(stroke) ? [stroke width] : 0;
}

- (void)setScriptStrokeWidth:(id)width
{
    if (!IWSNumberInRange(width, 0, 1000)) { IWSFail(errAEEventFailed, @"Stroke width must be a number of points between 0 and 1000."); return; }
    if ([IWSStyleObject(self, TSDStroke) isFrame]) { IWSFail(errAEEventFailed, @"A picture frame has no stroke width."); return; }
    id stroke = IWSMutableStroke(self, [width doubleValue] > 0);
    // A stroke of no width is no stroke.
    if ([width doubleValue] > 0) [stroke setWidth:[width doubleValue]];
    else [stroke setPattern:IWSStrokePatternForType(IWSStrokeNone)];
    IWSSetStyleValue(self, stroke, TSDStroke);
}

- (BOOL)scriptShadow
{
    return [IWSStyleObject(self, TSDShadow) isEnabled];
}

// Contact and curved shadows can't be turned on or off as they are: they
// are made again, on or off.
static id IWSShadowEnabled(id shadow, BOOL flag)
{
    if ([shadow respondsToSelector:@selector(setEnabled:)]) {
        [shadow setEnabled:flag];
        return shadow;
    }
    Class shadowClass = NSClassFromString(@"TSDShadow");
    CGColorRef color = [[shadow TSUColor] CGColor];
    if ([shadow isContactShadow]) {
        return [shadowClass contactShadowWithAngle:0 offset:[shadow offset] radius:[shadow radius] height:[shadow height] opacity:[(id <TSDShadow>)shadow opacity] color:color enabled:flag];
    }
    return [shadowClass curvedShadowWithOffset:[shadow offset] angle:[shadow angle] radius:[shadow radius] curve:[shadow curve] opacity:[(id <TSDShadow>)shadow opacity] color:color enabled:flag];
}

- (void)setScriptShadow:(BOOL)flag
{
    IWSSetStyleValue(self, IWSShadowEnabled(IWSMutableShadow(self), flag), TSDShadow);
}

// The shadow kinds of the Shadow popup. A contact shadow lies under the
// item, seen in perspective, and has no angle; a curved shadow bends under
// it (inward for a negative curve) and has no blur in the inspector.
enum { IWSDropShadow = 'IWhd', IWSContactShadow = 'IWhc', IWSCurvedShadow = 'IWhv' };

static FourCharCode IWSShadowKind(id shadow)
{
    if ([shadow isContactShadow]) return IWSContactShadow;
    if ([shadow isCurvedShadow]) return IWSCurvedShadow;
    return IWSDropShadow;
}

- (FourCharCode)scriptShadowKind { return IWSShadowKind(IWSMutableShadow(self)); }

// As the popup does: the first of the theme's shadows of that kind.
- (void)setScriptShadowKind:(FourCharCode)kind
{
    id current = IWSMutableShadow(self);
    if (IWSShadowKind(current) == kind && [current isEnabled]) return;
    id shadow = nil;
    id root = IWSDocumentRoot([self info]);
    for (id swatch in [NSClassFromString(@"TSDDefaultRenderingObjects") defaultShadowsForTheme:[root theme]]) {
        id preset = [swatch respondsToSelector:@selector(shadow)] ? [swatch shadow] : swatch;
        if (IWSShadowKind(preset) == kind) { shadow = preset; break; }
    }
    if (!shadow) {
        Class shadowClass = NSClassFromString(@"TSDShadow");
        CGColorRef black = [[NSClassFromString(@"TSUColor") blackColor] CGColor];
        if (kind == IWSContactShadow) shadow = [shadowClass contactShadowWithAngle:0 offset:0 radius:28 height:0.17 opacity:0.75 color:black enabled:YES];
        else if (kind == IWSCurvedShadow) shadow = [shadowClass curvedShadowWithOffset:1 angle:90 radius:15 curve:0.16 opacity:0.75 color:black enabled:YES];
        else shadow = [shadowClass defaultShadow];
    }
    IWSSetStyleValue(self, IWSShadowEnabled([shadow mutableCopy], YES), TSDShadow);
}

- (double)scriptShadowAngle { return [(id)IWSMutableShadow(self) angle]; }
- (double)scriptShadowOffset { return [(id)IWSMutableShadow(self) offset]; }
- (double)scriptShadowBlur { return [(id)IWSMutableShadow(self) radius]; }
- (double)scriptShadowOpacity { return round([IWSMutableShadow(self) opacity] * 100); }
- (NSColor *)scriptShadowColor { return [IWSColorFromModel([(id)IWSMutableShadow(self) TSUColor]) colorWithAlphaComponent:1.0]; }

- (id)scriptShadowCurve
{
    id shadow = IWSMutableShadow(self);
    return [shadow isCurvedShadow] ? @(round([shadow curve] * 10000) / 100) : nil;
}

- (id)scriptShadowPerspective
{
    id shadow = IWSMutableShadow(self);
    return [shadow isContactShadow] ? @(round([shadow perspective] * 100) / 100) : nil;
}

- (void)iws_setShadowValue:(id)value from:(double)minimum to:(double)maximum name:(NSString *)name with:(void (^)(id shadow, double number))change
{
    if (!IWSNumberInRange(value, minimum, maximum)) {
        IWSFail(errAEEventFailed, @"%@ must be a number between %g and %g.", name, minimum, maximum);
        return;
    }
    id shadow = IWSMutableShadow(self);
    change(shadow, [value doubleValue]);
    IWSSetStyleValue(self, shadow, TSDShadow);
}

- (void)setScriptShadowAngle:(id)value
{
    if ([(id)IWSMutableShadow(self) isContactShadow]) { IWSFail(errAEEventFailed, @"A contact shadow has no angle."); return; }
    [self iws_setShadowValue:value from:0 to:360 name:@"Shadow angle" with:^(id shadow, double number) { [shadow setAngle:number]; }];
}

// The ranges of the inspector, which the model keeps a drop shadow to.
- (void)setScriptShadowOffset:(id)value
{
    FourCharCode kind = IWSShadowKind(IWSMutableShadow(self));
    double limit = kind == IWSContactShadow ? 75 : 50;
    [self iws_setShadowValue:value from:kind == IWSDropShadow ? 0 : -limit to:limit name:@"Shadow offset" with:^(id shadow, double number) { [shadow setOffset:number]; }];
}

- (void)setScriptShadowBlur:(id)value
{
    BOOL contact = [(id)IWSMutableShadow(self) isContactShadow];
    [self iws_setShadowValue:value from:contact ? 10 : 0 to:100 name:@"Shadow blur" with:^(id shadow, double number) { [shadow setRadius:number]; }];
}

- (void)setScriptShadowOpacity:(id)value
{
    [self iws_setShadowValue:value from:0 to:100 name:@"Shadow opacity" with:^(id shadow, double number) { [(id <TSDShadow>)shadow setOpacity:number / 100]; }];
}

- (void)setScriptShadowCurve:(id)value
{
    if (![(id)IWSMutableShadow(self) isCurvedShadow]) { IWSFail(errAEEventFailed, @"Only a curved shadow has a curve."); return; }
    [self iws_setShadowValue:value from:-100 to:100 name:@"Shadow curve" with:^(id shadow, double number) { [shadow setCurve:number / 100]; }];
}

- (void)setScriptShadowPerspective:(id)value
{
    if (![(id)IWSMutableShadow(self) isContactShadow]) { IWSFail(errAEEventFailed, @"Only a contact shadow has a perspective."); return; }
    [self iws_setShadowValue:value from:5 to:35 name:@"Shadow perspective" with:^(id shadow, double number) { [shadow setPerspective:number]; }];
}

- (void)setScriptShadowColor:(id)color
{
    if (!IWSIsColor(color)) { IWSFail(errAECoercionFail, @"Shadow color must be a color."); return; }
    id <TSDShadow> shadow = IWSMutableShadow(self);
    // The shadow's colour carries its opacity too.
    CGFloat opacity = [shadow opacity];
    [(id)shadow setTSUColor:IWSOpaqueModelColor(color)];
    [shadow setOpacity:opacity];
    IWSSetStyleValue(self, shadow, TSDShadow);
}

// See "Position, size and rotation".
- (long long)scriptRotation
{
    IWSItemGeometry geometry;
    if (!IWSGetItemGeometry(self, YES, &geometry)) return ZKOrig(long long);
    return IWSRotationForAngle(geometry.angle);
}

- (void)setScriptRotation:(long long)degrees
{
    if (!IWSRotateItem(self, degrees)) ZKOrig(void, degrees);
}

+ (void)load
{
    IWSAddMethods("IWSStyledItem", "TMAScriptStyledInfoProxy");
}

@end

#pragma mark - Shapes and text items

enum {
    IWSShapeRectangle = 'rect', IWSShapeRoundedRectangle = 'rrct', IWSShapeOval = 'oval', IWSShapeDiamond = 'dmnd',
    IWSShapeTriangle = 'trng', IWSShapeRightTriangle = 'rtrg', IWSShapeArrow = 'arow', IWSShapeDoubleArrow = 'darw',
    IWSShapeStar = 'star', IWSShapePolygon = 'poly', IWSShapeQuote = 'qwot', IWSShapeCallout = 'IWco', IWSShapeCustom = 'IWcu',
};

// What TSDPathSource calls the kinds of shape of the Shape menu.
static int IWSPathSourceTypeForShapeType(FourCharCode type)
{
    switch (type) {
        case IWSShapeRectangle: return 3;
        case IWSShapeRoundedRectangle: return 4;
        case IWSShapeOval: return 5;
        case IWSShapeTriangle: return 6;
        case IWSShapeRightTriangle: return 7;
        case IWSShapeArrow: return 8;
        case IWSShapeDoubleArrow: return 9;
        case IWSShapeDiamond: return 10;
        case IWSShapeQuote: return 11;
        case IWSShapeCallout: return 12;
        case IWSShapePolygon: return 13;
        case IWSShapeStar: return 14;
    }
    return -1;
}

// A path source of that kind and size. The model makes them 100 points
// square and scales them, and so does this.
static id IWSPathSource(FourCharCode type, CGSize size)
{
    int sourceType = IWSPathSourceTypeForShapeType(type);
    if (sourceType < 0) return nil;
    id source = [NSClassFromString(@"TSDPathSource") pathSourceForShapeType:sourceType naturalSize:CGSizeMake(100, 100)];
    [source setNaturalSize:size];
    return source;
}

static BOOL IWSPathsMatch(id path, id other, CGFloat tolerance)
{
    NSInteger count = [path elementCount];
    if (count != [other elementCount]) return NO;
    for (NSInteger index = 0; index < count; index++) {
        NSPoint points[3] = {}, otherPoints[3] = {};
        if ([path elementAtIndex:index associatedPoints:points] != [other elementAtIndex:index associatedPoints:otherPoints]) return NO;
        for (int point = 0; point < 3; point++) {
            if (fabs(points[point].x - otherPoints[point].x) > tolerance || fabs(points[point].y - otherPoints[point].y) > tolerance) return NO;
        }
    }
    return YES;
}

// Rectangles, ovals, triangles and diamonds are plain paths in the model,
// which does not record what they were made as: compare the outlines.
static FourCharCode IWSShapeTypeOfPath(id source)
{
    if ([source isRectangular]) return IWSShapeRectangle;
    CGSize size = [source naturalSize];
    id path = [source bezierPathWithoutFlips];
    CGFloat tolerance = MAX(MAX(size.width, size.height) / 1000, 0.01);
    for (NSNumber *type in @[@(IWSShapeOval), @(IWSShapeTriangle), @(IWSShapeRightTriangle), @(IWSShapeDiamond)]) {
        if (IWSPathsMatch(path, [IWSPathSource([type unsignedIntValue], size) bezierPathWithoutFlips], tolerance)) return [type unsignedIntValue];
    }
    return IWSShapeCustom;
}

static FourCharCode IWSShapeType(id source)
{
    if ([source isKindOfClass:NSClassFromString(@"TSDScalarPathSource")]) {
        return [(id <TSDPathSource>)source type] == 0 ? IWSShapeRoundedRectangle : [(id <TSDPathSource>)source type] == 1 ? IWSShapePolygon : IWSShapeCustom;
    }
    if ([source isKindOfClass:NSClassFromString(@"TSDPointPathSource")]) {
        switch ([(id <TSDPathSource>)source type]) {
            case 0: case 1: return IWSShapeArrow;
            case 10: return IWSShapeDoubleArrow;
            case 100: return IWSShapeStar;
        }
        return IWSShapeCustom;
    }
    if ([source isKindOfClass:NSClassFromString(@"TSDCalloutPathSource")]) return [source isOval] ? IWSShapeQuote : IWSShapeCallout;
    if ([source isMemberOfClass:NSClassFromString(@"TSDBezierPathSource")]) return IWSShapeTypeOfPath(source);
    return IWSShapeCustom;
}

static void IWSSetPathSource(id proxy, id source)
{
    id info = [proxy info];
    id command = [[NSClassFromString(@"TSDDrawablePathSourceCommand") alloc] initWithInfo:info newPathSource:source];
    IWSEnqueue(IWSDocumentRoot(info), command);
}

enum { IWSAlignTop = 'avtp', IWSAlignCenter = 'actr', IWSAlignBottom = 'avbt' };

@interface IWSShapeItem : NSObject
@end

@implementation IWSShapeItem

#pragma mark Fill

- (id)scriptFillColor
{
    id fill = IWSStyleObject(self, TSDFill);
    return [fill isKindOfClass:NSClassFromString(@"TSDColorFill")] ? IWSColorFromModel([fill color]) : nil;
}

- (void)setScriptFillColor:(id)color
{
    if (!IWSNilForNull(color)) { IWSSetStyleValue(self, nil, TSDFill); return; }
    if (!IWSIsColor(color)) { IWSFail(errAECoercionFail, @"Fill color must be a color or missing value."); return; }
    IWSSetStyleValue(self, [NSClassFromString(@"TSDColorFill") colorWithColor:IWSOpaqueModelColor(color)], TSDFill);
}

// The fill, for the fill properties of Tables.m (IWSAddFillProperties):
// background fill type, start color, end color, color angle, gradient
// stops, gradient type, fill image and the rest, as cells and charts have
// them. Each change sets the fill of the item's style, as the Fill menu of
// the Style inspector does.
- (id)iwsFill
{
    return IWSStyleObject(self, TSDFill);
}

- (void)iwsSetFill:(id)fill
{
    IWSSetStyleValue(self, fill, TSDFill);
}

#pragma mark Kind of shape

- (id)scriptShapeType
{
    return @(IWSShapeType([[self info] pathSource]));
}

- (void)setScriptShapeType:(id)value
{
    id current = [[self info] pathSource];
    FourCharCode type = [value unsignedIntValue];
    if (type == IWSShapeType(current)) return;
    // Custom is Make Editable: the outline becomes points to edit, and the
    // shape loses what made it a star, an arrow and so on.
    if (type == IWSShapeCustom) {
        IWSSetPathSource(self, [NSClassFromString(@"TSDEditableBezierPathSource") editableBezierPathSourceWithPathSource:current]);
        return;
    }
    id source = IWSPathSource(type, [current naturalSize]);
    if (!source) { IWSFail(errAEEventFailed, @"That shape type can't be set."); return; }
    [source setHasHorizontalFlip:[current hasHorizontalFlip]];
    [source setHasVerticalFlip:[current hasVerticalFlip]];
    IWSSetPathSource(self, source);
}

- (id)scriptCornerRadius
{
    id source = [[self info] pathSource];
    FourCharCode type = IWSShapeType(source);
    if (type == IWSShapeRoundedRectangle) return @([source scalar]);
    if (type == IWSShapeCallout) return @([source cornerRadius]);
    return nil;
}

- (void)setScriptCornerRadius:(id)radius
{
    id source = [[[self info] pathSource] copy];
    FourCharCode type = IWSShapeType(source);
    if (type != IWSShapeRoundedRectangle && type != IWSShapeCallout) { IWSFail(errAEEventFailed, @"Only a rounded rectangle or a callout has a corner radius."); return; }
    CGFloat maximum = type == IWSShapeCallout ? [source maxCornerRadius] : [source maxScalar];
    if (!IWSNumberInRange(radius, 0, maximum)) { IWSFail(errAEEventFailed, @"The corner radius of this shape must be a number between 0 and %g.", maximum); return; }
    if (type == IWSShapeCallout) [source setCornerRadius:[radius doubleValue]];
    else [source setScalar:[radius doubleValue]];
    IWSSetPathSource(self, source);
}

// The points of a star are the x of its path source's point, the sides of a
// polygon its scalar.
- (id)scriptPointCount
{
    id source = [[self info] pathSource];
    FourCharCode type = IWSShapeType(source);
    if (type == IWSShapeStar) return @((NSInteger)round([source point].x));
    if (type == IWSShapePolygon) return @((NSInteger)round([source scalar]));
    return nil;
}

- (void)setScriptPointCount:(id)count
{
    id source = [[[self info] pathSource] copy];
    FourCharCode type = IWSShapeType(source);
    if (type != IWSShapeStar && type != IWSShapePolygon) { IWSFail(errAEEventFailed, @"Only a star or a polygon has a point count."); return; }
    // The limits of the shapes' own handles.
    if (!IWSNumberInRange(count, 3, type == IWSShapeStar ? 20 : 11)) {
        IWSFail(errAEEventFailed, type == IWSShapeStar ? @"A star has between 3 and 20 points." : @"A polygon has between 3 and 11 sides.");
        return;
    }
    if (type == IWSShapeStar) [source setPoint:CGPointMake(round([count doubleValue]), [source point].y)];
    else [source setScalar:round([count doubleValue])];
    IWSSetPathSource(self, source);
}

#pragma mark Text layout

- (id)scriptTextVerticalAlignment
{
    switch ([IWSItemStyle(self) intValueForProperty:TSWPVerticalAlignment]) {
        case 0: return @(IWSAlignTop);
        case 2: return @(IWSAlignBottom);
    }
    return @(IWSAlignCenter);
}

- (void)setScriptTextVerticalAlignment:(id)value
{
    FourCharCode alignment = [value unsignedIntValue];
    IWSSetStyleValue(self, @(alignment == IWSAlignTop ? 0 : alignment == IWSAlignBottom ? 2 : 1), TSWPVerticalAlignment);
}

- (double)scriptTextInset
{
    return [IWSStyleObject(self, TSWPPadding) topInset];
}

- (void)setScriptTextInset:(id)inset
{
    if (!IWSNumberInRange(inset, 0, 1000)) { IWSFail(errAEEventFailed, @"Text inset must be a number of points between 0 and 1000."); return; }
    CGFloat points = [inset doubleValue];
    IWSSetStyleValue(self, [NSClassFromString(@"TSWPPadding") paddingWithTopInset:points leftInset:points bottomInset:points rightInset:points], TSWPPadding);
}

- (NSInteger)scriptTextColumnCount
{
    id columns = IWSStyleObject(self, TSWPColumns);
    return columns ? [columns columnCount] : 1;
}

- (void)setScriptTextColumnCount:(id)count
{
    if (!IWSNumberInRange(count, 1, 10)) { IWSFail(errAEEventFailed, @"Column count must be a number between 1 and 10."); return; }
    id columns = [IWSStyleObject(self, TSWPColumns) copy] ?: [NSClassFromString(@"TSWPColumns") new];
    [columns setColumnCount:[count integerValue]];
    IWSSetStyleValue(self, columns, TSWPColumns);
}

- (BOOL)scriptShrinkTextToFit
{
    return [IWSItemStyle(self) intValueForProperty:TSWPShrinkTextToFit] != 0;
}

- (void)setScriptShrinkTextToFit:(BOOL)flag
{
    IWSSetStyleValue(self, @(flag), TSWPShrinkTextToFit);
}

// The clipping indicator: there is more text than the item shows. The
// layout of the item's text (a TSWPLayout in the shape's layout) says so in
// the flags of its last column, where the item's rep reads it to draw the
// indicator. The window has layouts for the page, slide or sheet it shows;
// in Pages the page controller makes one for any page, and in Keynote and
// Numbers an item elsewhere is laid out on a canvas of its own.
- (BOOL)scriptTextOverflows
{
    id info = [self info];
    if (![[info containedStorage] length]) return NO;
    __block BOOL overflows = NO;
    BOOL (^read)(id) = ^BOOL(id layout) {
        if (![layout respondsToSelector:@selector(containedLayout)]) return NO;
        id column = [[(id <TSWPLayout>)[layout containedLayout] columns] lastObject];
        overflows = ([column layoutResultFlags] & 2) != 0;
        return YES;
    };
    if (IWSWithPageLayout(info, ^(id layout, CGPoint pageOrigin) { read(layout); })) return overflows;
    if (IWSIsPages()) return NO;
    id canvas = [[self container] interactiveCanvasControllerForInfoProxy:self];
    [canvas layoutIfNeeded];
    id layout = [canvas layoutForInfo:info];
    if (!layout || !read(layout)) IWSWithTemporaryLayout(info, read);
    return overflows;
}

+ (void)load
{
    IWSAddMethods("IWSShapeItem", "TMAScriptShapeInfoProxy");
    IWSAddFillProperties("TMAScriptShapeInfoProxy");
}

@end

#pragma mark - Lines

// The model's identifiers of line ends, by their scripting codes (those of
// iWork '09, which had the same eleven).
static NSDictionary *IWSLineEndIdentifiers(void)
{
    return @{@((FourCharCode)'noLE'): @"none", @((FourCharCode)'arsm'): @"simple arrow", @((FourCharCode)'arfl'): @"filled arrow", @((FourCharCode)'arop'): @"open arrow",
             @((FourCharCode)'arin'): @"inverted arrow", @((FourCharCode)'flcr'): @"filled circle", @((FourCharCode)'opcr'): @"open circle", @((FourCharCode)'flsq'): @"filled square",
             @((FourCharCode)'opsq'): @"open square", @((FourCharCode)'fldm'): @"filled diamond", @((FourCharCode)'lnLE'): @"line"};
}

// The place of a line is its geometry: a box as long as the line and of no
// height, turned about its middle.
static id IWSLineGeometry(CGPoint start, CGPoint end, BOOL reversed)
{
    CGFloat length = hypot(end.x - start.x, end.y - start.y);
    CGPoint origin = CGPointMake((start.x + end.x - length) / 2, (start.y + end.y) / 2);
    CGFloat angle = -atan2(end.y - start.y, end.x - start.x) * 180 / M_PI + (reversed ? 180 : 0);
    return [[NSClassFromString(@"TSDInfoGeometry") alloc] initWithPosition:origin size:CGSizeMake(length, 0) angle:angle < 0 ? angle + 360 : angle];
}

@interface IWSLineItem : NSObject
@end

@implementation IWSLineItem

- (id)iws_typeOfLineEnd:(id)lineEnd
{
    return [[IWSLineEndIdentifiers() allKeysForObject:[lineEnd identifier] ?: @"none"] lastObject] ?: @((FourCharCode)'noLE');
}

- (void)iws_setLineEndType:(id)type head:(BOOL)head
{
    NSString *identifier = IWSLineEndIdentifiers()[type];
    if (!identifier) { IWSFail(errAECoercionFail, @"That is not an endpoint type."); return; }
    id info = [self info];
    id lineEnd = [NSClassFromString(@"TSDLineEnd") lineEndWithIdentifier:identifier];
    IWSEnqueue(IWSDocumentRoot(info), [[NSClassFromString(@"TSDShapeSetLineEndCommand") alloc] initWithShape:info lineEnd:lineEnd isHeadLineEnd:head]);
}

// In Pages iWork gives the ends of a line as places on the canvas, on which
// the pages follow one another, though the position of every item is a
// place on its page. From the second page on the two disagree; the ends are
// made places on the page too.
- (CGPoint)iws_pageOrigin
{
    id info = [self info], root = IWSDocumentRoot(info);
    if (![root respondsToSelector:@selector(floatingDrawables)]) return CGPointZero;
    NSUInteger page = [[root floatingDrawables] pageIndexForDrawable:info];
    return page == NSNotFound ? CGPointZero : [[root paginatedPageController] pageOriginForPageIndex:page];
}

- (id)iws_point:(id)value movedBy:(CGFloat)direction
{
    CGPoint origin = [self iws_pageOrigin], point;
    if (CGPointEqualToPoint(origin, CGPointZero) || ![NSClassFromString(@"TMAScriptUtilities") getPoint:&point forScriptValue:value]) return value;
    return [NSClassFromString(@"TMAScriptUtilities") scriptValueForPoint:CGPointMake(point.x + direction * origin.x, point.y + direction * origin.y)];
}

// iWork also has the ends from the line's layout in the window, and {0, 0}
// for a line on a page that the window isn't showing. The layout that the
// page controller makes for any page has them.
- (id)iws_endOnPage:(BOOL)head
{
    __block id value = nil;
    IWSWithPageLayout([self info], ^(id layout, CGPoint pageOrigin) {
        if (![layout respondsToSelector:@selector(tailPoint)]) return;
        CGPoint point = CGPointApplyAffineTransform(head ? [layout headPoint] : [layout tailPoint], [layout pureTransformInRoot]);
        value = [NSClassFromString(@"TMAScriptUtilities") scriptValueForPoint:CGPointMake(point.x - pageOrigin.x, point.y - pageOrigin.y)];
    });
    return value;
}

// In Keynote the window has layouts for the slide it shows only, and in
// Numbers for the sheet it shows; iWork has {0, 0} for the ends of a line
// anywhere else. The line of another slide or sheet is laid out on a canvas
// of its own (with its slide, in Keynote).
- (id)iws_endOnSlide:(BOOL)head
{
    if (IWSIsPages()) return nil;
    __block id value = nil;
    BOOL (^read)(id) = ^BOOL(id layout) {
        if (![layout respondsToSelector:@selector(tailPoint)]) return NO;
        CGPoint point = CGPointApplyAffineTransform(head ? [layout headPoint] : [layout tailPoint], [layout pureTransformInRoot]);
        value = [NSClassFromString(@"TMAScriptUtilities") scriptValueForPoint:point];
        return YES;
    };
    id info = [self info];
    id layout = [[[self container] interactiveCanvasControllerForInfoProxy:self] layoutForInfo:info];
    if (!layout || !read(layout)) IWSWithTemporaryLayout(info, read);
    return value;
}

- (id)scriptStartPoint { return [self iws_endOnPage:NO] ?: [self iws_endOnSlide:NO] ?: [self iws_point:ZKOrig(id) movedBy:-1]; }
- (id)scriptEndPoint { return [self iws_endOnPage:YES] ?: [self iws_endOnSlide:YES] ?: [self iws_point:ZKOrig(id) movedBy:-1]; }

// iWork moves an end by dragging the line's handle, which is there to drag
// only when the line is on the screen and has been selected for a while. A
// line on another page than the one the window shows stays as it was, and
// nothing says so; in Numbers, one on another sheet fails; in Keynote, a
// line that isn't selected stays as it was. On a page, a sheet or a slide
// the line is given a new place outright instead.
static BOOL IWSLineEndsInModel(id info)
{
    id root = IWSDocumentRoot(info);
    BOOL onPage = [root respondsToSelector:@selector(floatingDrawables)] && [[root floatingDrawables] pageIndexForDrawable:info] != NSNotFound;
    return onPage || [[info parentInfo] isKindOfClass:NSClassFromString(@"TNSheet")] || [[info parentInfo] isKindOfClass:NSClassFromString(@"KNAbstractSlide")];
}

- (BOOL)iws_setStart:(id)startValue end:(id)endValue
{
    id info = [self info], root = IWSDocumentRoot(info);
    if (!IWSLineEndsInModel(info)) return NO;
    CGPoint start, end;
    Class utilities = NSClassFromString(@"TMAScriptUtilities");
    if (![utilities getPoint:&start forScriptValue:startValue ?: [self scriptStartPoint]] || ![utilities getPoint:&end forScriptValue:endValue ?: [self scriptEndPoint]]) {
        IWSFail(errAECoercionFail, @"The start point and end point of a line are points.");
        return YES;
    }
    IWSPerformGrouped(root, ^{
        IWSEnqueue(root, [[NSClassFromString(@"TSDInfoGeometryCommand") alloc] initWithInfo:info newGeometry:IWSLineGeometry(start, end, NO) context:[info context]]);
        // A line that was drawn from right to left is now the other way round.
        CGPoint now;
        if ([utilities getPoint:&now forScriptValue:[self scriptStartPoint]] && hypot(now.x - start.x, now.y - start.y) > hypot(now.x - end.x, now.y - end.y) + 0.5) {
            IWSEnqueue(root, [[NSClassFromString(@"TSDInfoGeometryCommand") alloc] initWithInfo:info newGeometry:IWSLineGeometry(start, end, YES) context:[info context]]);
        }
    });
    return YES;
}

- (void)setScriptStartPoint:(id)point
{
    if (![self iws_setStart:point end:nil]) ZKOrig(void, point);
}

- (void)setScriptEndPoint:(id)point
{
    if (![self iws_setStart:nil end:point]) ZKOrig(void, point);
}

- (id)scriptHeadEndpointType { return [self iws_typeOfLineEnd:[[self info] headLineEnd]]; }
- (id)scriptTailEndpointType { return [self iws_typeOfLineEnd:[[self info] tailLineEnd]]; }
- (void)setScriptHeadEndpointType:(id)type { [self iws_setLineEndType:type head:YES]; }
- (void)setScriptTailEndpointType:(id)type { [self iws_setLineEndType:type head:NO]; }

+ (void)load
{
    IWSAddMethods("IWSLineItem", "TMAScriptLineInfoProxy");
}

@end

#pragma mark - Images

@interface IWSImageItem : NSObject
@end

@implementation IWSImageItem

// The key of the dictionary's "file" property, which iWork left without a
// getter. An image's data is inside the document, so the file given is a
// copy of it in the app's temporary folder, under the name of the file the
// image came from.
- (id)sourceURL
{
    return IWSFileForData([[self info] imageData]);
}

- (id)scriptNaturalSize
{
    CGSize size = [[self info] naturalSize];
    return @[@(size.width), @(size.height)];
}

// The dictionary lets a script set the file name of an image, and iWork has
// no method for it: nothing happened, and nothing said so. Setting it to a
// file puts that file's image in the place of the old one, as dropping a
// file on an image does. (The importer reads the file on a queue of its own.)
- (void)setScriptFileName:(id)value
{
    NSURL *url = [value isKindOfClass:[NSURL class]] ? value : nil;
    if ([value isKindOfClass:[NSString class]] && [value isAbsolutePath]) url = [NSURL fileURLWithPath:value];
    // The name alone, as "properties" reads it, names no file: in a record
    // of properties it is passed over, as the image's class is.
    NSScriptCommand *command = [NSScriptCommand currentCommand];
    if (!url && [value isKindOfClass:[NSString class]] && [command isKindOfClass:[NSSetCommand class]] && [[[(NSSetCommand *)command keySpecifier] key] isEqualToString:@"scriptingProperties"]) return;
    if (!url) {
        IWSFail(errAECoercionFail, @"The file name of an image is set to a file, whose image replaces it.");
        return;
    }
    if (![url checkResourceIsReachableAndReturnError:NULL]) {
        IWSFail(fnfErr, @"The file “%@” doesn’t exist.", [url path]);
        return;
    }
    id info = [self info], root = IWSDocumentRoot(info);
    id imported = IWSImportMedia(url, root, NULL);
    id data = [imported isKindOfClass:NSClassFromString(@"TSDImageInfo")] ? [imported imageData] : nil;
    if (!data) {
        IWSFail(errAEEventFailed, @"The file “%@” couldn’t be read as an image.", [url path]);
        return;
    }
    IWSEnqueue(root, [[NSClassFromString(@"TSDImageReplaceCommand") alloc] initWithImageInfo:info imageData:data originalImageData:nil instantAlphaPath:nil naturalSizeForIAPath:CGSizeZero]);
}

#pragma mark Mask

// A masked (cropped) image shows the part of it inside its mask
// (TSDMaskInfo), whose geometry is in the space of the image: from its top
// left corner, at the size the image has on the page. The item's position
// and size are then those of the mask. Mask, Mask with Shape, Edit Mask,
// Reset Mask and Unmask all give the image a new mask, or none, in one
// command (TSDImageMaskCommand); so does a script.
static void IWSSetMask(id info, CGRect frame, CGFloat angle, id pathSource)
{
    id source = [pathSource copy];
    [source scaleToNaturalSize:frame.size];
    id geometry = [[NSClassFromString(@"TSDInfoGeometry") alloc] initWithPosition:frame.origin size:frame.size angle:angle];
    id mask = [[NSClassFromString(@"TSDMaskInfo") alloc] initWithContext:[info context] geometry:geometry pathSource:source];
    IWSEnqueue(IWSDocumentRoot(info), [[NSClassFromString(@"TSDImageMaskCommand") alloc] initWithImageInfo:info newMaskInfo:mask]);
}

- (id)scriptMaskFrame
{
    id mask = [[self info] maskInfo];
    if (!mask) return nil;
    id geometry = [mask geometry];
    CGPoint position = [(id <TSDInfoGeometry>)geometry position];
    CGSize size = [geometry size];
    return @[@(position.x), @(position.y), @(size.width), @(size.height)];
}

- (void)setScriptMaskFrame:(id)value
{
    id info = [self info];
    if (!IWSNilForNull(value)) {
        if ([info maskInfo]) IWSEnqueue(IWSDocumentRoot(info), [[NSClassFromString(@"TSDImageMaskCommand") alloc] initWithImageInfo:info newMaskInfo:nil]);
        return;
    }
    if (![value isKindOfClass:[NSArray class]] || [value count] != 4) {
        IWSFail(errAECoercionFail, @"The mask frame is a list of four numbers, {left, top, width, height}, or missing value.");
        return;
    }
    double numbers[4];
    for (NSUInteger index = 0; index < 4; index++) {
        id number = [value objectAtIndex:index];
        if (![number isKindOfClass:[NSNumber class]]) {
            IWSFail(errAECoercionFail, @"The mask frame is a list of four numbers, {left, top, width, height}, or missing value.");
            return;
        }
        numbers[index] = [number doubleValue];
    }
    CGRect frame = CGRectMake(numbers[0], numbers[1], numbers[2], numbers[3]);
    CGSize imageSize = [[info geometry] size];
    if (frame.size.width < 1 || frame.size.height < 1 || CGRectIsEmpty(CGRectIntersection(frame, CGRectMake(0, 0, imageSize.width, imageSize.height)))) {
        IWSFail(errAEEventFailed, @"The mask must be at least 1 point wide and high, and show some of the image (which is %g by %g points).", round(imageSize.width * 100) / 100, round(imageSize.height * 100) / 100);
        return;
    }
    id mask = [info maskInfo] ?: [info defaultMaskInfo];
    IWSSetMask(info, frame, [[mask geometry] angle], [mask pathSource]);
}

- (id)scriptMaskShape
{
    id mask = [[self info] maskInfo];
    return mask ? @(IWSShapeType([mask pathSource])) : nil;
}

- (void)setScriptMaskShape:(id)value
{
    id info = [self info];
    if (!IWSNilForNull(value)) {
        [self setScriptMaskFrame:nil];
        return;
    }
    id mask = [info maskInfo] ?: [info defaultMaskInfo];
    id geometry = [mask geometry];
    CGPoint position = [(id <TSDInfoGeometry>)geometry position];
    CGSize size = [geometry size];
    id source = IWSPathSource([value unsignedIntValue], size);
    if (!source) {
        IWSFail(errAEEventFailed, @"A mask can't be made custom; choose one of the other shape types.");
        return;
    }
    if ([info maskInfo] && [value unsignedIntValue] == IWSShapeType([mask pathSource])) return;
    IWSSetMask(info, CGRectMake(position.x, position.y, size.width, size.height), [geometry angle], source);
}

// While the mask of an image is edited, a rounded rectangle has a handle
// for the radius of its corners, as the shape has; dragging it changes the
// outline of the mask, which is all that changes here.
- (id)scriptMaskCornerRadius
{
    id source = [[[self info] maskInfo] pathSource];
    return IWSShapeType(source) == IWSShapeRoundedRectangle ? @([source scalar]) : nil;
}

- (void)setScriptMaskCornerRadius:(id)radius
{
    id mask = [[self info] maskInfo];
    id source = [[mask pathSource] copy];
    if (IWSShapeType(source) != IWSShapeRoundedRectangle) {
        IWSFail(errAEEventFailed, @"Only a mask that is a rounded rectangle has a corner radius.");
        return;
    }
    CGFloat maximum = [source maxScalar];
    if (!IWSNumberInRange(radius, 0, maximum)) {
        IWSFail(errAEEventFailed, @"The corner radius of this mask must be a number between 0 and %g.", maximum);
        return;
    }
    if ([radius doubleValue] == [source scalar]) return;
    [source setScalar:[radius doubleValue]];
    IWSEnqueue(IWSDocumentRoot(mask), [[NSClassFromString(@"TSDDrawablePathSourceCommand") alloc] initWithInfo:mask newPathSource:source]);
}

#pragma mark Instant Alpha

// Instant Alpha makes the parts of a picture it is dragged over
// transparent, keeping the outline of the rest as a path. It is applied by
// hand only; a script can read whether an image has it and take it away,
// as Format > Image > Remove Instant Alpha does: the path goes, and a mask
// that only cropped the image to what Instant Alpha left (the default one)
// becomes the default mask of the whole picture.
- (BOOL)scriptInstantAlpha
{
    return [[self info] instantAlphaPath] != nil;
}

- (void)setScriptInstantAlpha:(BOOL)flag
{
    id info = [self info];
    if (flag) {
        if (![info instantAlphaPath]) IWSFail(errAEEventFailed, @"Instant Alpha can only be applied by hand, with Format > Image > Instant Alpha.");
        return;
    }
    if (![info instantAlphaPath]) return;
    id root = IWSDocumentRoot(info);
    BOOL defaultMask = [[info maskInfo] isEqual:[info defaultMaskInfo]];
    IWSPerformGrouped(root, ^{
        IWSEnqueue(root, [[NSClassFromString(@"TSDInstantAlphaCommand") alloc] initWithInfo:info newPath:nil]);
        if (defaultMask) IWSEnqueue(root, [[NSClassFromString(@"TSDImageMaskCommand") alloc] initWithImageInfo:info newMaskInfo:[info defaultMaskInfo]]);
    });
}

#pragma mark Adjustments

// The Adjustments of the Image inspector and of the Adjust Image window
// (TSDImageAdjustments), from which iWork renders the picture it shows.
// The model has fractions, -1 to 1 (0 to 1 for noise reduction and the
// levels); the inspector, and these, percentages. Enhance is iWork's own
// correction of the picture, on top of the rest. Each change is one command,
// as each move of a slider is.
static id <TSDImageAdjustments> IWSImageAdjustments(id proxy)
{
    return [[proxy info] imageAdjustments] ?: [[NSClassFromString(@"TSDImageAdjustments") alloc] init];
}

static void IWSAdjustImage(id proxy, id value, double minimum, NSString *name, void (^change)(id <TSDImageAdjustments> adjustments, double fraction))
{
    if (value && !IWSNumberInRange(value, minimum, 100)) {
        IWSFail(errAECoercionFail, @"%@ is a percentage from %g to 100.", name, minimum);
        return;
    }
    id info = [proxy info];
    id adjustments = [(id)IWSImageAdjustments(proxy) mutableCopy];
    change(adjustments, [value doubleValue] / 100);
    IWSEnqueue(IWSDocumentRoot(info), [[NSClassFromString(@"TSDImageAdjustmentsCommand") alloc] initWithImage:info imageAdjustments:adjustments]);
}

#define IWS_ADJUSTMENT(Name, Getter, Setter, Minimum, Label) \
    - (double)script##Name { return round([IWSImageAdjustments(self) Getter] * 10000) / 100; } \
    - (void)setScript##Name:(id)value { \
        IWSAdjustImage(self, value, Minimum, Label, ^(id <TSDImageAdjustments> adjustments, double fraction) { [adjustments Setter:fraction]; }); \
    }

IWS_ADJUSTMENT(Exposure, exposure, setExposure, -100, @"Exposure")
IWS_ADJUSTMENT(Saturation, saturation, setSaturation, -100, @"Saturation")
IWS_ADJUSTMENT(Contrast, contrast, setContrast, -100, @"Contrast")
IWS_ADJUSTMENT(Highlights, highlights, setHighlights, -100, @"Highlights")
IWS_ADJUSTMENT(Shadows, shadows, setShadows, -100, @"Shadows")
IWS_ADJUSTMENT(Sharpness, sharpness, setSharpness, -100, @"Sharpness")
IWS_ADJUSTMENT(NoiseReduction, denoise, setDenoise, 0, @"Noise reduction")
IWS_ADJUSTMENT(Temperature, temperature, setTemperature, -100, @"Temperature")
IWS_ADJUSTMENT(Tint, tint, setTint, -100, @"Tint")

// The levels: the darkest and the lightest of the picture, which become
// black and white.
- (double)scriptBlackLevel { return round([IWSImageAdjustments(self) bottomLevel] * 10000) / 100; }
- (double)scriptWhiteLevel { return round([IWSImageAdjustments(self) topLevel] * 10000) / 100; }

- (void)setScriptBlackLevel:(id)value
{
    if (IWSNumberInRange(value, 0, 100) && [value doubleValue] >= [self scriptWhiteLevel]) {
        IWSFail(errAEEventFailed, @"The black level must be below the white level.");
        return;
    }
    IWSAdjustImage(self, value, 0, @"The black level", ^(id <TSDImageAdjustments> adjustments, double fraction) { [adjustments setBottomLevel:fraction]; });
}

- (void)setScriptWhiteLevel:(id)value
{
    if (IWSNumberInRange(value, 0, 100) && [value doubleValue] <= [self scriptBlackLevel]) {
        IWSFail(errAEEventFailed, @"The white level must be above the black level.");
        return;
    }
    IWSAdjustImage(self, value, 0, @"The white level", ^(id <TSDImageAdjustments> adjustments, double fraction) { [adjustments setTopLevel:fraction]; });
}

- (BOOL)scriptEnhanced { return [IWSImageAdjustments(self) enhance]; }

- (void)setScriptEnhanced:(BOOL)flag
{
    if ([self scriptEnhanced] == flag) return;
    IWSAdjustImage(self, nil, 0, nil, ^(id <TSDImageAdjustments> adjustments, double fraction) { [adjustments setEnhance:flag]; });
}

+ (void)load
{
    IWSAddMethods("IWSImageItem", "TMAScriptImageInfoProxy");
}

@end

#pragma mark - Size

// The Arrange inspector's Width and Height, without selecting the item: the
// commands that dragging the handle at the bottom right of the item makes,
// as the inspector's fields do. The top left corner of the item (before it
// is turned) stays where it is, and with Constrain Proportions the other
// side follows. A group grows or shrinks as a whole, with everything in it.
// The outline of a shape is fitted to its new size, keeping the rounded
// corners, the points of a star and the head of an arrow within it; an
// image shows the same part of itself through its mask, whose size is the
// size of the item. A text item that grows with its text keeps the height
// its text gives it.

// A geometry with another size and the same top left corner.
static id IWSResizedGeometry(id geometry, CGSize size)
{
    id resized = [geometry mutableCopy];
    CGPoint before = CGPointApplyAffineTransform(CGPointZero, [(id <TSDLayoutGeometry>)geometry transform]);
    [resized setSize:size];
    CGPoint after = CGPointApplyAffineTransform(CGPointZero, [(id <TSDLayoutGeometry>)resized transform]);
    CGPoint position = [(id <TSDInfoGeometry>)resized position];
    [(id <TSDInfoGeometry>)resized setPosition:CGPointMake(position.x + before.x - after.x, position.y + before.y - after.y)];
    return resized;
}

// What resizing the outline of a shape leaves within its bounds, as the
// shape's layout does when a handle is let go of: rounded corners no larger
// than the shape allows, the points of a star or an arrow inside it.
static void IWSFitPathSource(id info, CGSize size)
{
    if (![info isKindOfClass:NSClassFromString(@"TSDShapeInfo")] || [info isKindOfClass:NSClassFromString(@"TSDConnectionLineInfo")]) return;
    id source = [[info pathSource] copy];
    [source setNaturalSize:size];
    BOOL changed = NO;
    if ([source isKindOfClass:NSClassFromString(@"TSDScalarPathSource")] && [source scalar] > [source maxScalar]) {
        [source setScalar:[source maxScalar]];
        changed = YES;
    } else if ([source isKindOfClass:NSClassFromString(@"TSDPointPathSource")]) {
        CGPoint point = [source point], minimum = [source minPointValue], maximum = [source maxPointValue];
        CGPoint fitted = CGPointMake(MIN(MAX(point.x, minimum.x), maximum.x), MIN(MAX(point.y, minimum.y), maximum.y));
        changed = !CGPointEqualToPoint(fitted, point);
        [source setPoint:fitted];
    }
    if (changed) IWSEnqueue(IWSDocumentRoot(info), [[NSClassFromString(@"TSDDrawablePathSourceCommand") alloc] initWithInfo:info newPathSource:source]);
}

// The mask of an image, which is in the space of the image, scaled with it.
static void IWSScaleMask(id info, CGSize scale)
{
    id mask = [info respondsToSelector:@selector(maskInfo)] ? [info maskInfo] : nil;
    if (!mask) return;
    id geometry = [[mask geometry] mutableCopy];
    CGPoint position = [(id <TSDInfoGeometry>)geometry position];
    CGSize size = [(NSObject *)geometry size];
    size = CGSizeMake(size.width * scale.width, size.height * scale.height);
    [(id <TSDInfoGeometry>)geometry setPosition:CGPointMake(position.x * scale.width, position.y * scale.height)];
    [geometry setSize:size];
    id source = [[mask pathSource] copy];
    [source scaleToNaturalSize:size];
    id root = IWSDocumentRoot(info);
    IWSEnqueue(root, [[NSClassFromString(@"TSDInfoGeometryCommand") alloc] initWithInfo:mask newGeometry:geometry context:[mask context]]);
    IWSEnqueue(root, [[NSClassFromString(@"TSDDrawablePathSourceCommand") alloc] initWithInfo:mask newPathSource:source]);
}

// The items of a group, scaled from the group's top left corner, and those
// of the groups in it.
static void IWSScaleChildren(id group, CGFloat scale)
{
    for (id child in [group childInfos]) {
        id geometry = [[child geometry] mutableCopy];
        if (!geometry) continue;
        CGPoint position = [(id <TSDInfoGeometry>)geometry position];
        CGSize size = [(NSObject *)geometry size];
        size = CGSizeMake(size.width * scale, size.height * scale);
        [(id <TSDInfoGeometry>)geometry setPosition:CGPointMake(position.x * scale, position.y * scale)];
        [geometry setSize:size];
        IWSSetItemGeometry(child, geometry);
        IWSFitPathSource(child, size);
        IWSScaleMask(child, CGSizeMake(scale, scale));
        if ([child isKindOfClass:NSClassFromString(@"TSDGroupInfo")]) IWSScaleChildren(child, scale);
    }
}

// NO if the item is iWork's to resize: one whose size isn't its own (a
// connection line goes between its items).
static BOOL IWSResizesInModel(id info)
{
    return [info geometry] && ![info isKindOfClass:NSClassFromString(@"TSDConnectionLineInfo")];
}

// width or height is negative if it isn't to change.
static BOOL IWSResizeItem(id proxy, CGFloat width, CGFloat height)
{
    id info = [proxy info];
    if (!IWSResizesInModel(info)) return NO;
    if ((width >= 0 && width < 1) || (height >= 0 && height < 1)) {
        IWSFail(errAECoercionFail, @"The width and height of an item are 1 point or more.");
        return YES;
    }
    if ([info isKindOfClass:NSClassFromString(@"TSCHChartDrawableInfo")]) {
        IWSResizeChart(info, width, height);
        return YES;
    }
    IWSItemGeometry laidOut;
    if (!IWSGetGeometryToChange(proxy, NO, &laidOut)) return NO;
    // A line is as wide as it is long, and has no height.
    if ((width >= 0 && laidOut.size.width <= 0) || (height >= 0 && laidOut.size.height <= 0)) {
        IWSFail(errAEEventFailed, @"A line has no height to change; set its start point and end point.");
        return YES;
    }
    CGSize scale = CGSizeMake(width >= 0 ? width / laidOut.size.width : 1, height >= 0 ? height / laidOut.size.height : 1);
    BOOL isGroup = [info isKindOfClass:NSClassFromString(@"TSDGroupInfo")];
    if (isGroup || [info aspectRatioLocked]) {
        if (width < 0) scale.width = scale.height;
        else scale.height = scale.width;
    }
    if (fabs(scale.width - 1) < 1e-9 && fabs(scale.height - 1) < 1e-9) return YES;
    id geometry = [info geometry];
    CGSize size = [geometry size];
    // A text box that fits its text has no width or height of its own in
    // the model. Resized, it keeps the width it is given, or the one it has,
    // as with the Arrange inspector; its height still fits its text, and one
    // given is left to that, as the inspector leaves it.
    BOOL fitsWidth = ![geometry widthValid], fitsHeight = ![geometry heightValid];
    if (fitsWidth) size.width = laidOut.size.width;
    BOOL isMasked = [info isKindOfClass:NSClassFromString(@"TSDImageInfo")] && [info isMasked];
    if (isGroup || isMasked) {
        size = CGSizeMake(size.width * scale.width, size.height * scale.height);
    } else {
        // A text item or a chart is laid out larger or smaller than its
        // model says by what it adds itself; that stays the same.
        size = CGSizeMake(size.width + laidOut.size.width * (scale.width - 1), size.height + laidOut.size.height * (scale.height - 1));
    }
    if (fitsHeight) size.height = [(NSObject *)geometry size].height;
    id resized = IWSResizedGeometry(geometry, size);
    if (fitsWidth) [resized setWidthValid:YES];
    if (isMasked) {
        // The corner that stays is that of the mask: the image moves by as
        // much as the mask's corner would.
        id <TSDLayoutGeometry> mask = [[info maskInfo] geometry];
        CGPoint maskPosition = [(id <TSDInfoGeometry>)mask position];
        CGAffineTransform before = CGAffineTransformConcat([mask transform], [(id <TSDLayoutGeometry>)geometry transform]);
        id scaledMask = [(NSObject *)mask mutableCopy];
        [scaledMask setPosition:CGPointMake(maskPosition.x * scale.width, maskPosition.y * scale.height)];
        [scaledMask setSize:CGSizeMake([(NSObject *)mask size].width * scale.width, [(NSObject *)mask size].height * scale.height)];
        CGAffineTransform after = CGAffineTransformConcat([(id <TSDLayoutGeometry>)scaledMask transform], [(id <TSDLayoutGeometry>)resized transform]);
        CGPoint from = CGPointApplyAffineTransform(CGPointZero, before), to = CGPointApplyAffineTransform(CGPointZero, after);
        CGPoint position = [(id <TSDInfoGeometry>)resized position];
        [(id <TSDInfoGeometry>)resized setPosition:CGPointMake(position.x + from.x - to.x, position.y + from.y - to.y)];
    }
    IWSPerformGrouped(IWSDocumentRoot(info), ^{
        IWSSetItemGeometry(info, resized);
        IWSFitPathSource(info, size);
        if (isMasked) IWSScaleMask(info, scale);
        if (isGroup) IWSScaleChildren(info, scale.width);
    });
    return YES;
}

#pragma mark - Every item

// Whether a position, size, rotation or lock is set by iWork's own setter,
// which selects the item and changes it as the Arrange inspector does, with
// groups of commands of its own that close when the event is over: one
// can't be set in another group of commands (Commands.m sets it outside).
// The plugin sets them in the model, with the commands that the inspector
// makes, but for an item in the text, which is placed by the text; one that
// moves with the body text is moved and turned off it (IWSChangeMovingItem).
BOOL IWSSetsWithInspector(id proxy, NSString *key)
{
    if (![proxy isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")]) return NO;
    id info = [proxy info];
    if ([key isEqualToString:@"scriptPosition"]) return [info owningAttachmentNoRecurse] && ![info isInlineWithText] && !IWSMovesWithText(info);
    if ([key isEqualToString:@"scriptRotation"]) {
        BOOL rotatable = [proxy isKindOfClass:NSClassFromString(@"TMAScriptStyledInfoProxy")] || [proxy isKindOfClass:NSClassFromString(@"TMAScriptGroupInfoProxy")];
        return !rotatable || (!IWSRotatesInModel(info) && !IWSMovesWithText(info));
    }
    if ([key isEqualToString:@"scriptWidth"] || [key isEqualToString:@"scriptHeight"]) {
        return ![proxy isKindOfClass:NSClassFromString(@"TMAScriptChartInfoProxy")] && ![proxy isKindOfClass:NSClassFromString(@"TMAScriptTableInfoProxy")] && !IWSResizesInModel(info);
    }
    if ([key isEqualToString:@"scriptStartPoint"] || [key isEqualToString:@"scriptEndPoint"]) return !IWSLineEndsInModel(info);
    return NO;
}

@interface IWSItem : NSObject
@end

@implementation IWSItem

- (id)scriptPosition
{
    IWSItemGeometry geometry;
    if (!IWSGetItemGeometry(self, NO, &geometry)) return ZKOrig(id);
    return [NSClassFromString(@"TMAScriptUtilities") scriptValueForPoint:geometry.frame.origin];
}

// iWork's setter selects the item and then drags it, as the Arrange inspector
// does, first across and then down. Inside a group of commands, where every
// set is performed (Commands.m), the second drag starts from where the item
// was before the first, and the item ends up somewhere else. A drag ends in
// the command that is made here. An item that moves with the text is taken
// out of it to be moved, and anchored again where it ends up.
- (void)setScriptPosition:(id)value
{
    CGPoint position;
    id info = [self info];
    if ([info isInlineWithText]) {
        IWSFail(errAEEventFailed, @"An inline item is where its place in the text puts it.");
        return;
    }
    BOOL isPoint = [NSClassFromString(@"TMAScriptUtilities") getPoint:&position forScriptValue:value];
    if (isPoint && IWSChangeMovingItem(self, ^{ [self setScriptPosition:value]; })) return;
    if (!isPoint || [info owningAttachmentNoRecurse]) {
        ZKOrig(void, value);
        return;
    }
    IWSItemGeometry geometry;
    if (!IWSGetGeometryToChange(self, NO, &geometry)) {
        // An item whose size is for its layout to work out, and that isn't
        // laid out yet (it was just made): where it begins is in the model.
        id <TSDInfoGeometry> model = [info geometry];
        if (!model || [(id)model angle] != 0) {
            ZKOrig(void, value);
            return;
        }
        geometry.frame = (CGRect){ [model position], [(NSObject *)model size] };
        geometry.containerTransform = CGAffineTransformIdentity;
    }
    CGAffineTransform transform = geometry.containerTransform;
    transform.tx = transform.ty = 0;
    CGPoint offset = CGPointMake(position.x - geometry.frame.origin.x, position.y - geometry.frame.origin.y);
    offset = CGPointApplyAffineTransform(offset, CGAffineTransformInvert(transform));
    if (CGPointEqualToPoint(offset, CGPointZero)) return;
    id <TSDInfoGeometry> moved = [[info geometry] mutableCopy];
    CGPoint origin = [moved position];
    [moved setPosition:CGPointMake(origin.x + offset.x, origin.y + offset.y)];
    IWSSetItemGeometry(info, moved);
}

- (long long)scriptWidth
{
    IWSItemGeometry geometry;
    if (!IWSGetItemGeometry(self, NO, &geometry)) return ZKOrig(long long);
    return (long long)round(geometry.size.width);
}

- (long long)scriptHeight
{
    IWSItemGeometry geometry;
    if (!IWSGetItemGeometry(self, NO, &geometry)) return ZKOrig(long long);
    return (long long)round(geometry.size.height);
}

- (void)setScriptWidth:(long long)width
{
    if (!IWSResizeItem(self, width, -1)) ZKOrig(void, width);
}

- (void)setScriptHeight:(long long)height
{
    if (!IWSResizeItem(self, -1, height)) ZKOrig(void, height);
}

// Arrange ▸ Lock, without selecting the item. An item of a group, or of a
// locked group, isn't locked by itself; iWork's setter says so.
- (void)setScriptLocked:(BOOL)flag
{
    id info = [self info], container = [self container];
    if ([container isKindOfClass:NSClassFromString(@"TMAScriptGroupInfoProxy")]) {
        IWSFail(errAEEventFailed, flag ? @"You can't lock this iWork item because it is in a group." : @"You can't unlock this iWork item because it is in a group.");
        return;
    }
    if ([container isKindOfClass:NSClassFromString(@"TMAScriptDrawableContainerInfoProxy")] && [container isLocked]) {
        IWSFail(errAEEventFailed, flag ? @"You can't lock this iWork item because it is in a locked container." : @"You can't unlock this iWork item because it is in a locked container.");
        return;
    }
    if (![info isKindOfClass:NSClassFromString(@"TSDDrawableInfo")] || ![info isLockable] || [info isLocked] == flag) return;
    // A table whose cells are selected lets go of them, and selects the
    // whole table, when any item of its sheet is locked or unlocked; the
    // cells stay selected.
    NSMutableArray *tables = [NSMutableArray array], *selections = [NSMutableArray array];
    for (id selected in [[[[[self container] interactiveCanvasControllerForInfoProxy:self] canvasEditor] canvasSelection] infos]) {
        id selection = [selected respondsToSelector:@selector(editingState)] ? [[selected editingState] selection] : nil;
        if (!selection) continue;
        [tables addObject:selected];
        [selections addObject:selection];
    }
    IWSEnqueue(IWSDocumentRoot(info), [[NSClassFromString(@"TSDDrawableLockCommand") alloc] initWithDrawableInfo:info lock:flag]);
    for (NSUInteger i = 0; i < [tables count]; i++) {
        id editingState = [tables[i] editingState];
        if (![selections[i] isEqual:[editingState selection]]) [(id)editingState setSelection:selections[i]];
    }
}

// "make" and "set properties" give several properties at once, in no order;
// those of the layout are set in theirs, after the others: the position is
// that of the box around the item, which a new size or rotation changes, and
// the lock goes last. All in one group of commands, but those that iWork
// sets (IWSSetsWithInspector), which are set after it, as a script that sets
// one alone has them set (Commands.m calls this outside any group then).
- (void)setScriptingProperties:(NSDictionary *)properties
{
    // A line given its ends (as the properties of a line give them) has the
    // box around them and the angle between them: its width, height,
    // position and rotation go with the ends, and the 0 that a level line is
    // high is no height to set.
    if (properties[@"scriptStartPoint"] || properties[@"scriptEndPoint"]) {
        NSMutableDictionary *ends = [properties mutableCopy];
        [ends removeObjectsForKeys:@[@"scriptWidth", @"scriptHeight", @"scriptPosition", @"scriptRotation"]];
        properties = ends;
    }
    NSMutableDictionary *grouped = [properties mutableCopy];
    NSMutableArray *afterwards = [NSMutableArray array];
    for (NSString *key in IWSLayoutKeys()) {
        if (properties[key] && IWSSetsWithInspector(self, key)) [afterwards addObject:key];
    }
    [grouped removeObjectsForKeys:afterwards];
    IWSPerformGrouped(IWSDocumentRootForScriptObject(self), ^{
        NSMutableDictionary *others = [grouped mutableCopy];
        [others removeObjectsForKeys:IWSLayoutKeys()];
        if ([others count]) ZKOrig(void, others);
        // Both ends of a line at once: each alone is set from the other
        // as it was.
        BOOL bothEnds = grouped[@"scriptStartPoint"] && grouped[@"scriptEndPoint"] && [self respondsToSelector:@selector(iws_setStart:end:)];
        for (NSString *key in IWSLayoutKeys()) {
            if ([[NSScriptCommand currentCommand] scriptErrorNumber] != noErr) break;
            if (!grouped[key] || (bothEnds && [key isEqualToString:@"scriptEndPoint"])) continue;
            if (bothEnds && [key isEqualToString:@"scriptStartPoint"]) [(id)self iws_setStart:grouped[@"scriptStartPoint"] end:grouped[@"scriptEndPoint"]];
            else ZKOrig(void, @{key: grouped[key]});
        }
    });
    for (NSString *key in afterwards) {
        if ([[NSScriptCommand currentCommand] scriptErrorNumber] != noErr) break;
        ZKOrig(void, @{key: properties[key]});
    }
}

- (BOOL)scriptAspectRatioLocked
{
    return [[self info] aspectRatioLocked];
}

- (void)setScriptAspectRatioLocked:(BOOL)flag
{
    id info = [self info];
    // Groups and charts answer for themselves and keep no setting.
    SEL getter = @selector(aspectRatioLocked);
    if ([info methodForSelector:getter] != [NSClassFromString(@"TSDDrawableInfo") instanceMethodForSelector:getter]) {
        if (flag != [info aspectRatioLocked]) IWSFail(errAEEventFailed, @"The proportions of this kind of item can't be changed.");
        return;
    }
    IWSEnqueue(IWSDocumentRoot(info), [[NSClassFromString(@"TSDDrawableAspectRatioLockedCommand") alloc] initWithDrawableInfo:info aspectRatioLocked:flag]);
}

// The model keeps one flip, left to right, and the rotation: the Flip
// Vertically of the Arrange menu flips horizontally and turns the item
// upside down. So there is one property, and "rotation" is the other half.
- (BOOL)scriptFlippedHorizontally
{
    return [[[self info] geometry] horizontalFlip];
}

- (void)setScriptFlippedHorizontally:(BOOL)flag
{
    if (flag == [self scriptFlippedHorizontally]) return;
    id info = [self info];
    // TSDFlipOrientation: 0 flips left to right.
    id command = [info commandToFlipWithOrientation:0];
    if (!command) { IWSFail(errAEEventFailed, @"This item can't be flipped."); return; }
    IWSEnqueue(IWSDocumentRoot(info), command);
}

// A script that goes through the items of a slide, sheet or page reaches a
// group as "iWork item 3", and asks for the items of that: only a group has
// any.
- (NSArray *)scriptAllItems
{
    return @[];
}

+ (void)load
{
    IWSAddMethods("IWSItem", "TMAScriptInfoProxy");
}

@end

#pragma mark - Items reached as iWork items

// column count of iWork item 2 of document 1
// Cocoa reads a property, or elements, of "iWork item 2" as those of the
// class iWork item. When that class has no such property, it takes the term
// from the first of its subclasses that has one, which may be another
// property of the same code (a shape's column count is that of its text);
// and it then won't get a property of an object whose class, to it, hasn't
// got one. What "iWork item 2" is (a table) is seen here, as the event is
// read, and its class is the one the property is taken from, as it is for
// "table 1". Several objects ("every iWork item") are taken as their class
// when they all have the property under the same key.

// The container of a property or of elements, as Cocoa reads it from an
// event (a structure of Foundation's own): its specifier, its class, and
// whether it is the container of a range or the object a whose clause
// tests, which have no specifier.
typedef struct {
    __unsafe_unretained NSScriptObjectSpecifier *specifier;
    __unsafe_unretained NSScriptClassDescription *classDescription;
    BOOL isRangeContainer;
    BOOL isTestedObject;
} IWSSpecifierContainer;

// Evaluates a specifier with nothing left behind: errors that it, or the
// command being performed, ends up with are taken back.
static id IWSQuietlyEvaluate(NSScriptObjectSpecifier *specifier)
{
    NSScriptCommand *command = [NSScriptCommand currentCommand];
    NSInteger number = [command scriptErrorNumber];
    NSString *message = [command scriptErrorString];
    id objects = [specifier objectsByEvaluatingSpecifier];
    if ([command scriptErrorNumber] != number) {
        [command setScriptErrorNumber:(int)number];
        [command setScriptErrorString:message];
    }
    for (NSScriptObjectSpecifier *each = specifier; each; each = [each containerSpecifier]) {
        [each setEvaluationErrorNumber:NSNoSpecifierError];
    }
    return objects;
}

// The class that a property or elements of these objects are to be read
// from, if not the general class that the specifier gives them.
static NSScriptClassDescription *IWSParticularClass(id objects, NSScriptClassDescription *general, FourCharCode code)
{
    if (!objects) return nil;
    if (![objects isKindOfClass:[NSArray class]]) objects = @[objects];
    NSScriptClassDescription *particular = nil;
    NSString *key = nil;
    for (id object in objects) {
        NSScriptClassDescription *each = (NSScriptClassDescription *)[object classDescription];
        if (![each isKindOfClass:[NSScriptClassDescription class]]) return nil;
        id property = [each _propertyDescriptionForAppleEventCode:code checkSubclasses:NO];
        if (!property || (key && ![[property key] isEqualToString:key])) return nil;
        if (!particular) particular = each;
        key = [property key];
    }
    return particular == general ? nil : particular;
}

@interface IWSSubclassProperty : NSObject
@end

@implementation IWSSubclassProperty

+ (BOOL)_fromContainerInfo:(const IWSSpecifierContainer *)container andKeyCode:(FourCharCode)code getAdjustedContainerInfo:(IWSSpecifierContainer *)adjusted andKey:(__unsafe_unretained id *)key
{
    NSScriptClassDescription *general = container->classDescription;
    if (container->specifier && general && ![general _propertyDescriptionForAppleEventCode:code checkSubclasses:NO]) {
        NSScriptClassDescription *particular = IWSParticularClass(IWSQuietlyEvaluate(container->specifier), general, code);
        if (particular) {
            IWSSpecifierContainer narrowed = *container;
            narrowed.classDescription = particular;
            return ZKOrig(BOOL, &narrowed, code, adjusted, key);
        }
    }
    return ZKOrig(BOOL, container, code, adjusted, key);
}

+ (void)load
{
    IWSAddMethods("IWSSubclassProperty", "NSScriptObjectSpecifier");
}

@end

#pragma mark - Stacking order and groups

// Answers a move or duplicate command with references to the items where
// they now are. The standard dictionary declares no result for those
// commands, so Cocoa would drop a returned value; this writes the reply.
static void IWSReplyWithInfos(id container, NSArray *infos)
{
    // Which page of a Pages document the items anchored in its text are on
    // isn't known again until the text has been laid out, and the items of
    // a page are counted without them till then.
    id root = [infos count] ? IWSDocumentRoot(infos[0]) : nil;
    if ([root respondsToSelector:@selector(paginatedPageController)]) [[root paginatedPageController] layoutThroughPageIndex:NSIntegerMax];
    NSAppleEventDescriptor *list = [NSAppleEventDescriptor listDescriptor];
    for (id info in infos) {
        NSAppleEventDescriptor *descriptor = [[IWSProxyForInfo(container, info) objectSpecifier] descriptor];
        if (descriptor) [list insertDescriptor:descriptor atIndex:0];
    }
    NSAppleEventDescriptor *reply = [[NSAppleEventManager sharedAppleEventManager] currentReplyAppleEvent];
    if ([list numberOfItems]) [reply setParamDescriptor:[list numberOfItems] == 1 ? [list descriptorAtIndex:1] : list forKeyword:keyDirectObject];
}

static NSArray *IWSSortedInfos(NSArray *infos, NSArray *siblings)
{
    return [infos sortedArrayUsingComparator:^NSComparisonResult(id one, id other) {
        return [@([siblings indexOfObject:one]) compare:@([siblings indexOfObject:other])];
    }];
}

// The children of an item's container are in drawing order, the rearmost
// first, and so are the elements a script sees. Moves model objects (of one
// container) so that the first of them ends up at that index among the
// others. Slides, sheets and pages each have a command of their own for it.
static BOOL IWSMoveInfos(id container, NSArray *infos, NSUInteger (^destination)(NSArray *others, NSArray *siblings, NSArray *moving))
{
    id parent = [infos[0] parentInfo];
    BOOL grouped = [parent isKindOfClass:NSClassFromString(@"TSDGroupInfo")];
    // In Pages an item on a page isn't the child of a model object; what is
    // on a page, in order, is what its scripting object says.
    NSArray *siblings = IWSIsPages() && !grouped ? [container childInfos] : [parent childInfos];
    for (id info in infos) {
        if ((grouped && [info parentInfo] != parent) || ![siblings containsObject:info]) {
            IWSFail(errAEEventFailed, @"The items must be in the same slide, sheet, page or group.");
            return NO;
        }
    }
    NSArray *moving = IWSSortedInfos(infos, siblings);
    NSMutableArray *others = [siblings mutableCopy];
    [others removeObjectsInArray:moving];
    NSUInteger index = MIN(destination(others, siblings, moving), [others count]);
    NSIndexSet *indexes = [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(index, [moving count])];
    [others insertObjects:moving atIndexes:indexes];
    if ([others isEqualToArray:siblings]) return YES;

    id command = nil;
    if (grouped) {
        command = [[NSClassFromString(@"TSDContainerReorderChildrenCommand") alloc] initWithContainer:parent movingChildren:moving toIndexes:indexes coalesceable:NO objectContext:[parent context]];
    } else if (IWSIsKeynote()) {
        command = [[NSClassFromString(@"KNCommandSlideMoveDrawableZOrder") alloc] initWithSlideNode:[parent slideNode] infos:moving indexes:indexes coalesceable:NO];
    } else if (IWSIsNumbers()) {
        command = [[NSClassFromString(@"TNCommandSheetMoveDrawableZOrder") alloc] initWithSheet:parent drawableInfos:moving indexes:indexes coalesceable:NO];
    } else if ([container respondsToSelector:@selector(iwsZOrderArranger)]) {
        command = [[container iwsZOrderArranger] commandToSetZOrderOfInfos:moving toIndexes:indexes coalesceable:NO];
    } else {
        // Pages orders the objects of the whole document; the arranger of
        // its canvas editor turns indexes among siblings into that. (It
        // works on the infos it is given, whatever the window selects.)
        id editor = [[container interactiveCanvasControllerForInfoProxy:IWSProxyForInfo(container, moving[0])] canvasEditor];
        command = [[editor arrangeInspectorDelegate] commandToSetZOrderOfInfos:moving toIndexes:indexes coalesceable:NO];
    }
    if (!command) { IWSFail(errAEEventFailed, @"The items can't be rearranged."); return NO; }
    IWSEnqueue(IWSDocumentRoot(moving[0]), command);
    return YES;
}

// Grouping takes the items out of their container and puts a group in, and
// ungrouping the reverse, with commands that the canvas editor provides for
// what the window shows: in Pages any page, in Keynote the slide shown, in
// Numbers the sheet shown. For another slide or sheet the same commands come
// from here, and nothing has to be shown or selected.
@interface IWSContainerSubcommands : NSObject
@property (strong) id container;      // KNAbstractSlide or TNSheet
@end

@implementation IWSContainerSubcommands

- (id)modelForSelection
{
    return self.container;
}

- (id)commandForDeletingDrawables:(NSSet *)infos
{
    id container = self.container;
    if ([container respondsToSelector:@selector(slideNode)]) return [[NSClassFromString(@"KNCommandSlideRemoveDrawables") alloc] initWithDrawables:[infos allObjects] onSlideNode:[container slideNode]];
    return [[NSClassFromString(@"TNCommandSheetRemoveDrawables") alloc] initWithDrawables:infos onSheet:container inContext:[container context]];
}

- (id)commandForInsertingDrawables:(NSArray *)infos below:(id)below
{
    id container = self.container;
    NSUInteger index = below ? [[container childInfos] indexOfObject:below] : NSNotFound;
    if (index == NSNotFound) index = [[container childInfos] count];
    if ([container respondsToSelector:@selector(slideNode)]) return [[NSClassFromString(@"KNCommandSlideInsertDrawables") alloc] initWithSlideNode:[container slideNode] drawables:infos atIndex:index forDrag:NO];
    return [[NSClassFromString(@"TNCommandSheetInsertDrawables") alloc] initWithSheet:container drawables:infos atIndex:index context:[container context] insertionContext:nil];
}

@end

// The model object of a slide, sheet, page or group. (A scripting slide of
// Keynote has the node of the slide.)
static id IWSContainerModel(id container)
{
    if ([container respondsToSelector:@selector(slideNode)]) return [[container slideNode] slide];
    return [container respondsToSelector:@selector(info)] ? [container info] : nil;
}

// The canvas editor of the window, or what stands in for it, for the items
// of a container; and nothing is selected.
static id IWSSubcommandProvider(id container, id editor)
{
    id info = IWSContainerModel(container);
    while ([info isKindOfClass:NSClassFromString(@"TSDGroupInfo")]) info = [info parentInfo];
    BOOL isSlide = [info isKindOfClass:NSClassFromString(@"KNAbstractSlide")], isSheet = [info isKindOfClass:NSClassFromString(@"TNSheet")];
    if (isSlide && [editor respondsToSelector:@selector(p_slideNode)] && [editor p_slideNode] == [info slideNode]) return editor;
    if (isSheet && [editor respondsToSelector:@selector(activeSheet)] && [editor activeSheet] == info) return editor;
    if (!isSlide && !isSheet) return editor;
    IWSContainerSubcommands *provider = [IWSContainerSubcommands new];
    provider.container = info;
    return provider;
}

// What the window has selected loses the items that go into a group, or out
// of one, as when they are grouped by hand; what else is selected stays.
static void IWSDeselectInfos(id editor, NSArray *infos)
{
    NSSet *selected = [[editor canvasSelection] infos];
    if (![selected intersectsSet:[NSSet setWithArray:infos]]) return;
    NSMutableSet *kept = [selected mutableCopy];
    [kept minusSet:[NSSet setWithArray:infos]];
    [editor setSelection:[editor canvasSelectionWithInfos:kept]];
}

static id IWSGroupItems(id container, NSArray *items)
{
    if ([container isKindOfClass:NSClassFromString(@"TMAScriptGroupInfoProxy")]) return IWSFail(errAEEventFailed, @"A group can't be made inside a group; group the group.");
    if ([items count] < 2) return IWSFail(errAEEventFailed, @"A group is made of two or more iWork items: make new group with data {item, item}.");
    id parent = [[items[0] info] parentInfo];
    id editor = [[container interactiveCanvasControllerForInfoProxy:items[0]] canvasEditor];
    NSMutableArray *infos = [NSMutableArray array];
    for (id item in items) {
        if (!IWSSameContainer([item container], container)) return IWSFail(errAEEventFailed, @"The items of the new group must be items of the slide, sheet or page it is made at.");
        if ([item isLocked]) return IWSFail(errAEEventFailed, @"A locked iWork item can't be put in a group.");
        if (![editor canGroupDrawable:[item info]]) return IWSFail(errAEEventFailed, @"One of the items can't be part of a group.");
        [infos addObject:[item info]];
    }
    // (The items of a page of a Pages document have no parent; see IWSMoveInfos.)
    NSArray *siblings = parent ? [parent childInfos] : [container childInfos];
    id command = [[NSClassFromString(@"TSDGroupDrawablesCommand") alloc] initWithDrawables:IWSSortedInfos(infos, siblings) subcommandProvider:IWSSubcommandProvider(container, editor) objectContext:[infos[0] context]];
    IWSDeselectInfos(editor, infos);
    IWSEnqueue(IWSDocumentRoot(infos[0]), command);
    return IWSProxyForInfo(container, [command group]);
}

static void IWSUngroup(id groupProxy)
{
    id group = [groupProxy info];
    id editor = [[[groupProxy container] interactiveCanvasControllerForInfoProxy:groupProxy] canvasEditor];
    IWSDeselectInfos(editor, @[group]);
    IWSEnqueue(IWSDocumentRoot(group), [[NSClassFromString(@"TSDUngroupGroupCommand") alloc] initWithGroup:group subcommandProvider:IWSSubcommandProvider([groupProxy container], editor) objectContext:[group context]]);
}

// "move" for items: "move shape 1 of slide 1 to end of slide 1" (the front),
// "move image 1 of slide 1 to before shape 2 of slide 1". Moving every item
// of a group to the slide, sheet or page the group is on ungroups it.
// Foundation's NSMoveCommand would remove the item and insert it again,
// which these containers don't do.
@interface IWSItemMoveCommand : NSObject
@end

@implementation IWSItemMoveCommand

- (id)performDefaultImplementation
{
    // A move to a place in text is for Pages.m.
    if (IWSOfferCommand([NSMoveCommand class], self)) return nil;
    NSArray *items = IWSItemsOfStandardCommand(self);
    if ([items count] == 0) return ZKOrig(id);
    NSScriptCommand *command = (NSScriptCommand *)self;
    for (id item in items) {
        if (![item canExecuteCommand:command]) return nil;
    }
    NSPositionalSpecifier *location = [command evaluatedArguments][@"ToLocation"];
    if (![location isKindOfClass:[NSPositionalSpecifier class]]) return IWSFail(errAEParamMissed, @"Where to move the item to is missing.");
    // "beginning" and "end" are those of all the items, whatever kind is moved.
    [location setInsertionClassDescription:[NSScriptClassDescription classDescriptionForClass:NSClassFromString(@"TMAScriptInfoProxy")]];
    [location evaluate];
    id container = [location insertionContainer], from = [items[0] container];
    NSArray *infos = [items valueForKey:@"info"];
    if (!container) return IWSFail(errAENoSuchObject, @"The place to move the item to doesn't exist.");

    // The item to go before, or after.
    NSArray *elements = [container valueForKey:[location insertionKey]];
    NSInteger index = [location insertionIndex];
    id before = index >= 0 && index < (NSInteger)[elements count] ? [elements[index] info] : nil;
    id after = before || [elements count] == 0 ? nil : [[elements lastObject] info];

    id root = IWSDocumentRoot(infos[0]);
    BOOL ungroups = !IWSSameContainer(container, from);
    if (ungroups) {
        BOOL isWholeGroup = [from isKindOfClass:NSClassFromString(@"TMAScriptGroupInfoProxy")] && IWSSameContainer([from container], container)
            && [[NSSet setWithArray:infos] isEqualToSet:[NSSet setWithArray:[[from info] childInfos]]];
        if (!isWholeGroup) {
            return IWSFail(errAEEventFailed, @"An item can be moved in front of or behind the other items of its slide, sheet, page or group; to ungroup a group, move every iWork item of the group to the slide, sheet or page it is on.");
        }
        if (![from canExecuteCommand:command]) return nil;
        if (before == [from info] || after == [from info]) before = after = nil;
    }
    __block BOOL moved = NO;
    // Ungrouping and moving are one step.
    IWSPerformGrouped(ungroups ? root : nil, ^{
        if (ungroups) IWSUngroup(from);
        moved = IWSMoveInfos(container, infos, ^NSUInteger(NSArray *others, NSArray *siblings, NSArray *moving) {
            // The item to go before or after may be one of those moved.
            NSUInteger position = [siblings indexOfObject:before ?: after ?: [siblings lastObject]];
            if (position == NSNotFound) return [others count];
            if (!before) position++;
            NSUInteger skipped = 0;
            for (id info in moving) if ([siblings indexOfObject:info] < position) skipped++;
            return position - skipped;
        });
    });
    if (moved) IWSReplyWithInfos(container, infos);
    return nil;
}

+ (void)load
{
    IWSAddMethods("IWSItemMoveCommand", "NSMoveCommand");
}

@end

#pragma mark - Making and duplicating

// The properties given to "make" or "duplicate" for a new item, set in the
// group of commands that put it in, so that they undo with it.
static void IWSSetProperties(id proxy, NSDictionary *properties)
{
    if ([properties isKindOfClass:[NSDictionary class]] && [properties count]) [proxy setScriptingProperties:properties];
}

// Where Insert would put new model objects: the canvas editor of the window
// places them, as iWork's own "make" has it do, in the middle of what the
// window shows (of the slide, in Keynote), in a free spot of the sheet in
// Numbers, and makes a picture or movie no larger than the page or slide.
// In Pages the editor places them on the canvas, on which the pages follow
// one another; they go to the same place on the page they are made on.
void IWSPlaceNewItems(id container, NSArray *infos)
{
    id canvas = [container interactiveCanvasControllerForInfoProxy:container];
    id editor = [canvas canvasEditor];
    if (!editor) return;
    // Numbers looks for a free spot among the items of the sheet shown, by
    // their laid-out frames. One that is in the sheet but not laid out yet
    // (the table just made for a chart's data) has an empty frame at the
    // corner of the sheet, which the search never gets away from.
    [canvas layoutIfNeeded];
    // Pages puts what is inserted while the text has an insertion point at
    // the insertion point, fitted to the column. A new item of a page goes
    // where Insert puts one with nothing selected, around the middle of
    // what the window shows, as it would with the place given.
    id context = [NSClassFromString(@"TSDInsertionContext") nonInteractiveFloatingInsertionContext];
    if ([editor respondsToSelector:@selector(pDefaultInsertionPoint)]) {
        context = [NSClassFromString(@"TSDInsertionContext") dragInsertionContextWithPreferredCenter:[editor pDefaultInsertionPoint] required:NO fromDragToInsertController:nil insertFloating:YES];
    }
    [editor prepareGeometryForInsertingDrawables:infos withInsertionContext:context];
    if (![[container info] respondsToSelector:@selector(pageFrame)]) return;
    id pages = [IWSDocumentRootForScriptObject(container) paginatedPageController];
    for (id info in infos) {
        id geometry = [[info geometry] mutableCopy];
        CGPoint center = [(id <TSDInfoGeometry>)geometry center];
        NSUInteger page = [pages pageIndexFromCanvasPoint:center];
        CGPoint origin = page == NSNotFound ? CGPointZero : [pages pageOriginForPageIndex:page];
        [geometry setCenter:CGPointMake(center.x - origin.x, center.y - origin.y)];
        [info setGeometry:geometry];
    }
}

// Puts new model objects into a slide, sheet or page, in front of what is
// there, with the command that the canvas editor would put them there with.
// Not by the editor: it puts things on the slide or sheet that the window
// shows, ends the editing of text, selects what it puts in and scrolls to
// it. (Pages keeps the place of an item on a page in the model.)
void IWSInsertItems(id container, NSArray *infos)
{
    if ([container respondsToSelector:@selector(iwsInsertInfos:)]) {
        [container iwsInsertInfos:infos];
        return;
    }
    id root = IWSDocumentRootForScriptObject(container), info = IWSContainerModel(container);
    if ([info respondsToSelector:@selector(pageFrame)]) {
        IWSEnqueue(root, [[NSClassFromString(@"TPInsertDrawablesCommand") alloc] initWithDocumentRoot:root drawables:infos pageIndex:[info pageIndex] zOrder:NSNotFound]);
    } else if ([info isKindOfClass:NSClassFromString(@"TNSheet")]) {
        id context = [NSClassFromString(@"TSDInsertionContext") nonInteractiveFloatingInsertionContext];
        for (id each in infos) IWSEnqueue(root, [[NSClassFromString(@"TNCommandSheetInsertDrawables") alloc] initWithSheet:info drawable:each context:[root context] insertionContext:context]);
    } else if ([info isKindOfClass:NSClassFromString(@"KNAbstractSlide")]) {
        // A table gets a name that no other table of the slide has.
        for (id each in infos) {
            if ([each isKindOfClass:NSClassFromString(@"TSTTableInfo")]) [[each tableModel] chooseUniqueNameInContainer:[info slideNode] forPaste:NO];
        }
        // -1: after the items the slide has.
        IWSEnqueue(root, [[NSClassFromString(@"KNCommandSlideInsertDrawables") alloc] initWithSlideNode:[info slideNode] drawables:infos atIndex:-1 forDrag:NO]);
    } else {
        IWSFail(errAEEventFailed, @"iWork items are made on a slide, sheet or page.");
    }
}

// Pages leaves the items that move with the text out of the items of a page
// from a change to the page until the page is laid out again. A new item is
// counted without them, and its reference, once they are back, names another
// item: "image 1 of page 1" for the second image of the page.
static void IWSLayOutPage(id container)
{
    id page = [container info], root = IWSDocumentRootForScriptObject(container);
    if (![page respondsToSelector:@selector(pageFrame)] || ![root respondsToSelector:@selector(paginatedPageController)]) return;
    [[root paginatedPageController] layoutThroughPageIndex:[page pageIndex]];
}

// A new item: put in where Insert would put it (or, if the script gave a
// position, straight there), and given the properties the script asked for.
// Its reference names it where it ends up.
static id IWSPutNewItem(id container, id info, NSDictionary *properties, NSString *kind)
{
    IWSPlaceNewItems(container, @[info]);
    IWSInsertItems(container, @[info]);
    if ([[NSScriptCommand currentCommand] scriptErrorNumber] != noErr) return nil;
    id proxy = IWSProxyForInfo(container, info);
    if (!proxy) return IWSFail(errAEEventFailed, @"%@ couldn’t be put there.", kind);
    IWSSetProperties(proxy, properties);
    if ([[NSScriptCommand currentCommand] scriptErrorNumber] != noErr) return nil;
    IWSLayOutPage(container);
    return [IWSProxyForInfo(container, info) ?: proxy objectSpecifier];
}

// The file a script named, as a file or as a path.
NSURL *IWSFileURL(id value)
{
    if ([value isKindOfClass:[NSURL class]]) return value;
    if ([value isKindOfClass:[NSString class]] && [value isAbsolutePath]) return [NSURL fileURLWithPath:value];
    return nil;
}

// A copy of a piece of data of the document (an image, a movie) in the
// app's temporary folder, under the name of the file it came from. It is
// written the first time it is asked for, and found again by what is in it
// (the data's digest), not by where the data object is: once a document is
// closed, data of another can have the address that its data had.
NSURL *IWSFileForData(id data)
{
    static NSMutableDictionary *copies;
    if (!copies) copies = [NSMutableDictionary dictionary];
    if (![data respondsToSelector:@selector(writeToURL:error:)]) return nil;
    // TSPData's digest is the 20 bytes of a SHA-1, as a C++ std::array.
    Method method = class_getInstanceMethod([data class], @selector(digest));
    const char *types = method ? method_getTypeEncoding(method) : NULL;
    const unsigned char *digest = NULL;
    if (types && strstr(types, "[20C]") && types[0] == 'r' && types[1] == '^') {
        digest = ((const unsigned char *(*)(id, SEL))method_getImplementation(method))(data, @selector(digest));
    }
    NSMutableString *key = [NSMutableString string];
    if (digest) {
        for (NSUInteger i = 0; i < 20; i++) [key appendFormat:@"%02x", digest[i]];
    } else {
        // (Data that has no digest is written each time.)
        [key setString:[[NSProcessInfo processInfo] globallyUniqueString]];
    }
    // The name is the document's to give: only a name, never a path.
    NSString *name = [[data filename] lastPathComponent];
    if (![name length] || [name hasPrefix:@"."] || [name rangeOfString:@"/"].location != NSNotFound || [name rangeOfString:@":"].location != NSNotFound) name = @"Image";
    NSURL *url = copies[key][name];
    if (url && [url checkResourceIsReachableAndReturnError:NULL]) return url;
    NSString *folder = [NSString stringWithFormat:@"%@iWork Scripting %d/%@", NSTemporaryDirectory(), getpid(), key];
    [[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
    url = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:name]];
    if (![data writeToURL:url error:NULL]) return nil;
    if (!copies[key]) copies[key] = [NSMutableDictionary dictionary];
    copies[key][name] = url;
    return url;
}

// The model object for a picture, movie or sound file, as Insert ▸ Choose
// makes it: the importer reads the file on a queue of its own, and is given
// a minute.
id IWSImportMedia(NSURL *url, id root, NSError **error)
{
    id importer = [[NSClassFromString(@"TSDInfoImporter") alloc] initWithContext:[root context] URL:url theme:[root theme]];
    if (!importer) return nil;
    __block BOOL finished = NO;
    [importer importInfoWithCompletionHandler:^{ finished = YES; }];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:60];
    while (!finished && [limit timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    if (!finished) {
        [importer cancel];
        return nil;
    }
    if (error) *error = [importer error];
    return [importer info];
}

@interface IWSItemContainer : NSObject
@end

@implementation IWSItemContainer

// "make new group at slide 1 with data {shape 1 of slide 1, image 1 of slide 1}"
- (id)iws_makeGroup:(NSScriptCommand *)command
{
    NSMutableArray *items = [NSMutableArray array];
    IWSCollectItems([command arguments][@"ObjectData"], items);
    id group = IWSGroupItems(self, items);
    if (!group) return nil;
    IWSSetProperties(group, [(NSCreateCommand *)command resolvedKeyDictionary]);
    IWSLayOutPage(self);
    return [group objectSpecifier];
}

// make new movie with properties {file:POSIX file "…"}: iWork's "make" has
// movies and audio clips in its dictionary and no code to make them. They
// are made from a file, like an image: given as their "file", or as their
// "file name" as iWork's dictionary has it.
- (id)iws_makeMedia:(NSScriptCommand *)command audio:(BOOL)isAudio
{
    NSMutableDictionary *properties = [[(NSCreateCommand *)command resolvedKeyDictionary] mutableCopy] ?: [NSMutableDictionary dictionary];
    NSURL *file = IWSFileURL(properties[@"sourceURL"] ?: properties[@"scriptFileName"]);
    NSString *kind = isAudio ? @"An audio clip" : @"A movie";
    if (!file) return IWSFail(errAEParamMissed, @"%@ is made from a file: with properties {file:…}.", kind);
    if (![file checkResourceIsReachableAndReturnError:NULL]) return IWSFail(fnfErr, @"The file “%@” doesn’t exist.", [file path]);
    [properties removeObjectsForKeys:@[@"sourceURL", @"scriptFileName"]];
    NSError *error = nil;
    id movie = IWSImportMedia(file, IWSDocumentRootForScriptObject(self), &error);
    if (![movie isKindOfClass:NSClassFromString(@"TSDMovieInfo")] || [movie isAudioOnly] != isAudio) {
        if (error && !movie) return IWSFail(errAEEventFailed, @"%@", [error localizedDescription]);
        return IWSFail(errAEEventFailed, @"The file “%@” isn’t %@.", [file lastPathComponent], isAudio ? @"sound" : @"a movie");
    }
    return IWSPutNewItem(self, movie, properties, kind);
}

// A shape, text item, image or table, made as iWork's own "make" makes it:
// from the drawable factory with the first style of its kind in the theme,
// or from the file for an image. Unlike iWork's, it doesn't select it.
- (id)iws_makeItem:(NSScriptCommand *)command className:(NSString *)className
{
    NSMutableDictionary *properties = [[(NSCreateCommand *)command resolvedKeyDictionary] mutableCopy] ?: [NSMutableDictionary dictionary];
    id root = IWSDocumentRootForScriptObject(self), theme = [root theme];
    id controller = [self interactiveCanvasControllerForInfoProxy:self];
    id info = nil;
    NSString *kind = @"The item";
    if ([className isEqualToString:@"TMAScriptImageInfoProxy"]) {
        // make new image with properties {file name:POSIX file "…"}: the file
        // name, which puts another picture in an image, is taken for the file
        // to make one from. iWork made nothing of it, and said nothing.
        NSURL *file = IWSFileURL(properties[@"sourceURL"] ?: properties[@"scriptFileName"]);
        if (!file) return IWSFail(errAEParamMissed, @"An image is made from a file: make new image with properties {file:…}.");
        if (![file checkResourceIsReachableAndReturnError:NULL]) return IWSFail(fnfErr, @"The file “%@” doesn’t exist.", [file path]);
        [properties removeObjectsForKeys:@[@"sourceURL", @"scriptFileName"]];
        NSError *error = nil;
        info = [self p_imageInfoWithSourceURL:file context:[root context] theme:theme error:&error];
        if (!info) return IWSFail(errAEEventFailed, @"%@", [error localizedDescription] ?: [NSString stringWithFormat:@"The file “%@” couldn’t be read as an image.", [file path]]);
        kind = @"The image";
    } else if ([className isEqualToString:@"TMAScriptTableInfoProxy"]) {
        info = [[root drawableFactory] tableInfoWithPrototypeIndex:0 stylePreset:[theme presetOfKind:@"TSSTableStylePresetKind" index:0]];
        kind = @"The table";
    } else {
        // The kinds of shape of the drawable factory: 0 a text box, 3 a rectangle.
        BOOL isText = [className isEqualToString:@"TMAScriptTextInfoProxy"];
        info = [[root drawableFactory] shapeInfoWithType:isText ? 0 : 3 preset:[theme presetOfKind:isText ? @"TSSTextboxStylePresetKind" : @"TSSShapeStylePresetKind" index:0] targetInteractiveCanvasController:controller];
        kind = isText ? @"The text item" : @"The shape";
    }
    if (!info) return IWSFail(errAEEventFailed, @"%@ couldn’t be made.", kind);
    return IWSPutNewItem(self, info, properties, kind);
}

// iWork's "make" puts the item in by the canvas editor, which selects it and
// scrolls to it, and sets its properties one by one, each a step of Undo.
// It has a line in its dictionary but never gets to the code that makes one
// (it looks for the shape class twice), and answers nothing.
- (id)scriptHandleCreateCommand:(NSScriptCommand *)command
{
    NSString *className = [[(NSCreateCommand *)command createClassDescription] implementationClassName];
    if ([className isEqualToString:@"TMAScriptGroupInfoProxy"]) return [self iws_makeGroup:command];
    // Nothing is made in a group (iWork says so).
    if ([self isKindOfClass:NSClassFromString(@"TMAScriptGroupInfoProxy")]) return ZKOrig(id, command);
    BOOL isAudio = [className isEqualToString:@"TMAScriptAudioInfoProxy"];
    if (isAudio || [className isEqualToString:@"TMAScriptMovieInfoProxy"]) return [self iws_makeMedia:command audio:isAudio];
    if ([@[@"TMAScriptShapeInfoProxy", @"TMAScriptTextInfoProxy", @"TMAScriptImageInfoProxy", @"TMAScriptTableInfoProxy"] containsObject:className]) {
        return [self iws_makeItem:command className:className];
    }
    if (![className isEqualToString:@"TMAScriptLineInfoProxy"]) return ZKOrig(id, command);

    NSDictionary *properties = [(NSCreateCommand *)command resolvedKeyDictionary];
    if (properties[@"scriptConnectedFrom"] || properties[@"scriptConnectedTo"] || properties[@"scriptConnectionKind"]) return [self iws_makeConnectionLine:command];
    id root = IWSDocumentRootForScriptObject(self);
    id controller = [self interactiveCanvasControllerForInfoProxy:self];
    // 1 is a straight line among the kinds of shape of the drawable factory.
    id preset = [[root theme] presetOfKind:@"TSSLineStylePresetKind" index:0];
    id line = [[root drawableFactory] shapeInfoWithType:1 preset:preset targetInteractiveCanvasController:controller];
    if (!line) return IWSFail(errAEEventFailed, @"The line couldn't be made.");
    // iWork's own setters of the end points drag the ends of a line that is
    // on the canvas, which a line being made isn't yet, so the points asked
    // for are put into its geometry here. A line given neither goes where
    // Insert ▸ Line puts one.
    CGPoint start = CGPointMake(100, 100), end = CGPointMake(200, 100);
    BOOL hasStart = [NSClassFromString(@"TMAScriptUtilities") getPoint:&start forScriptValue:properties[@"scriptStartPoint"]];
    BOOL hasEnd = [NSClassFromString(@"TMAScriptUtilities") getPoint:&end forScriptValue:properties[@"scriptEndPoint"]];
    if ((properties[@"scriptStartPoint"] && !hasStart) || (properties[@"scriptEndPoint"] && !hasEnd)) return IWSFail(errAECoercionFail, @"The start point and end point of a line are points.");
    if (hasStart && !hasEnd) end = CGPointMake(start.x + 100, start.y);
    if (hasEnd && !hasStart) start = CGPointMake(end.x - 100, end.y);
    [[line pathSource] setNaturalSize:CGSizeMake(hypot(end.x - start.x, end.y - start.y), 0)];
    [line setGeometry:IWSLineGeometry(start, end, NO)];
    if (!hasStart && !hasEnd) IWSPlaceNewItems(self, @[line]);
    NSMutableDictionary *others = [properties mutableCopy];
    [others removeObjectsForKeys:@[@"scriptStartPoint", @"scriptEndPoint"]];
    IWSInsertItems(self, @[line]);
    id proxy = IWSProxyForInfo(self, line);
    if (!proxy) return IWSFail(errAEEventFailed, @"The line couldn't be put there.");
    IWSSetProperties(proxy, others);
    IWSLayOutPage(self);
    return [proxy objectSpecifier];
}

+ (void)load
{
    IWSAddMethods("IWSItemContainer", "TMAScriptDrawableContainerInfoProxy");
}

@end

// iWork's "make" makes items in the slide, sheet or page that the command is
// told to ("tell slide 1 to make new shape") and has no use for "at". This
// makes "make new shape at slide 1" and "at end of slide 1" mean the same.
// The item is made, and given its properties, in one step for Undo.
@interface IWSItemCreateCommand : NSObject
@end

@implementation IWSItemCreateCommand

- (id)performDefaultImplementation
{
    NSCreateCommand *command = (NSCreateCommand *)self;
    id location = [command arguments][@"Location"], container = nil;
    Class itemClass = NSClassFromString([[command createClassDescription] implementationClassName]);
    // Items only: slides, sheets and pages are of the same family of classes.
    BOOL isItem = [itemClass isSubclassOfClass:NSClassFromString(@"TMAScriptInfoProxy")]
        && (![itemClass isSubclassOfClass:NSClassFromString(@"TMAScriptDrawableContainerInfoProxy")] || itemClass == NSClassFromString(@"TMAScriptGroupInfoProxy"));
    if (!isItem) return ZKOrig(id);
    // An item for a place in text is made by Pages.m.
    if (IWSOfferCommand([NSCreateCommand class], self)) return IWSCommandResult(command);
    if ([location isKindOfClass:[NSPositionalSpecifier class]]) {
        [location setInsertionClassDescription:[NSScriptClassDescription classDescriptionForClass:NSClassFromString(@"TMAScriptInfoProxy")]];
        [location evaluate];
        container = [location insertionContainer];
    } else if ([location isKindOfClass:[NSScriptObjectSpecifier class]]) {
        container = [location objectsByEvaluatingSpecifier];
    } else if (!location) {
        container = IWSCommandSubject(command);
    }
    if (![container isKindOfClass:NSClassFromString(@"TMAScriptDrawableContainerInfoProxy")]) return ZKOrig(id);
    if ([container isLocked]) return IWSFail(errAEEventFailed, @"You can't make a new item in a locked iWork item.");
    __block id result = nil;
    IWSPerformGrouped(IWSDocumentRootForScriptObject(container), ^{
        result = [container scriptHandleCreateCommand:command];
    });
    return result;
}

+ (void)load
{
    IWSAddMethods("IWSItemCreateCommand", "TMAScriptCreateCommand");
}

@end

// "duplicate" for items: "duplicate shape 1 of slide 1", with an optional
// "to" another slide, sheet or page, and "with properties". One step for
// Undo; the copies aren't selected.
@interface IWSItemCloneCommand : NSObject
@end

@implementation IWSItemCloneCommand

- (id)performDefaultImplementation
{
    NSArray *items = IWSItemsOfStandardCommand(self);
    if ([items count] == 0) return ZKOrig(id);
    NSScriptCommand *command = (NSScriptCommand *)self;
    NSDictionary *arguments = [command evaluatedArguments];
    // A copy of an item of a group goes beside the group.
    id container = [items[0] container];
    while ([container isKindOfClass:NSClassFromString(@"TMAScriptGroupInfoProxy")]) container = [container container];
    // An item of a Pages document, or of a section of one, is on a page.
    if ([container respondsToSelector:@selector(scriptAllPages)]) {
        for (id page in [container scriptAllPages]) {
            if ([[page childInfos] containsObject:[items[0] info]]) container = page;
        }
    }
    NSPositionalSpecifier *location = arguments[@"ToLocation"];
    if ([location isKindOfClass:[NSPositionalSpecifier class]]) {
        [location setInsertionClassDescription:[NSScriptClassDescription classDescriptionForClass:NSClassFromString(@"TMAScriptInfoProxy")]];
        [location evaluate];
        container = [location insertionContainer];
    }
    if (![container isKindOfClass:NSClassFromString(@"TMAScriptDrawableContainerInfoProxy")] || [container isKindOfClass:NSClassFromString(@"TMAScriptGroupInfoProxy")]) {
        return IWSFail(errAEEventFailed, @"An item can be duplicated to a slide, sheet or page.");
    }
    if ([container isLocked]) return IWSFail(errAEEventFailed, @"You can't make a new item in a locked iWork item.");
    NSMutableArray *copies = [NSMutableArray array];
    for (id item in items) {
        id info = [item info];
        id copy = [info copyWithContext:[info context]];
        // An item in a group is placed relative to the group.
        if ([[info parentInfo] isKindOfClass:NSClassFromString(@"TSDGroupInfo")]) [copy setGeometry:[[info parentInfo] ungroupedGeometryForChildInfo:info]];
        [copies addObject:copy];
    }
    // A new position is given to the copies before they go in: a copy
    // somewhere else is the usual thing to ask for.
    NSMutableDictionary *properties = [arguments[@"WithProperties"] isKindOfClass:[NSDictionary class]] ? [arguments[@"WithProperties"] mutableCopy] : nil;
    CGPoint position;
    if ([NSClassFromString(@"TMAScriptUtilities") getPoint:&position forScriptValue:properties[@"scriptPosition"]]) {
        [copies enumerateObjectsUsingBlock:^(id copy, NSUInteger index, BOOL *stop) {
            // A position is that of the item as it is laid out (of a table
            // without its name, of a chart with its legend): the copy goes as
            // far from the original as the position asked for is from the original's.
            id <TSDInfoGeometry> geometry = [[copy geometry] mutableCopy];
            IWSItemGeometry original;
            if (IWSGetItemGeometry(items[index], NO, &original)) {
                CGPoint origin = [geometry position];
                [geometry setPosition:CGPointMake(origin.x + position.x - original.frame.origin.x, origin.y + position.y - original.frame.origin.y)];
            } else {
                [(id)geometry setTransformedBoundsOrigin:position];
            }
            [copy setGeometry:geometry];
        }];
        [properties removeObjectForKey:@"scriptPosition"];
    }
    IWSPerformGrouped(IWSDocumentRoot([items[0] info]), ^{
        IWSInsertItems(container, copies);
        for (id copy in copies) IWSSetProperties(IWSProxyForInfo(container, copy), properties);
    });
    IWSReplyWithInfos(container, copies);
    return nil;
}

+ (void)load
{
    IWSAddMethods("IWSItemCloneCommand", "NSCloneCommand");
}

@end

#pragma mark - Deleting

// "delete shape 1 of slide 3", "delete every image of page 2". iWork
// selected each item and deleted it as the Delete key does, which shows
// the item's slide or sheet and leaves nothing selected there. The items
// are taken out here with the commands that the Delete key ends up with,
// made for their own slide, sheet, page or group. The window keeps what it
// shows and what else is selected; a deleted item that was selected is
// just no longer part of the selection, as when the user deletes it.

// The canvas of a document's window: in Keynote, of the slide it shows; in
// Numbers, of the sheet.
static id IWSShownCanvas(id root)
{
    for (NSDocument *document in [[NSDocumentController sharedDocumentController] documents]) {
        if (![document respondsToSelector:@selector(documentRoot)] || [(id)document documentRoot] != root) continue;
        for (id controller in [document windowControllers]) {
            if ([controller respondsToSelector:@selector(interactiveCanvasController)] && [controller interactiveCanvasController]) return [controller interactiveCanvasController];
        }
    }
    return nil;
}

// YES if a model object is one of some others, or inside one of them.
static BOOL IWSIsOrIsInside(id info, NSSet *infos)
{
    for (id each = info; each; each = [each respondsToSelector:@selector(parentInfo)] ? [each parentInfo] : nil) {
        if ([infos containsObject:each]) return YES;
    }
    return NO;
}

// The command that takes some model objects, all with the same parent, out
// of it: a group, a slide, a sheet, or in Pages the page or the text they
// are on (an item anchored in text goes with its place in the text).
static id IWSCommandForDeletingInfos(id item, NSSet *infos)
{
    id parent = [[infos anyObject] parentInfo];
    if ([parent isKindOfClass:NSClassFromString(@"TSDGroupInfo")]) {
        return [[NSClassFromString(@"TSDContainerRemoveChildrenCommand") alloc] initWithContainer:parent removingChildren:[infos allObjects] objectContext:[parent context]];
    }
    if ([parent isKindOfClass:NSClassFromString(@"KNAbstractSlide")] || [parent isKindOfClass:NSClassFromString(@"TNSheet")]) {
        IWSContainerSubcommands *provider = [IWSContainerSubcommands new];
        provider.container = parent;
        return [provider commandForDeletingDrawables:infos];
    }
    // The Pages canvas editor makes the command for any page, and for the
    // text, without going by the selection.
    id editor = [[[item container] interactiveCanvasControllerForInfoProxy:item] canvasEditor];
    if (![editor respondsToSelector:@selector(commandForDeletingDrawables:withTextCommands:forSelectionRange:doNotSelect:selectionBehavior:)]) return nil;
    return [editor commandForDeletingDrawables:infos withTextCommands:[NSMutableArray array] forSelectionRange:NSMakeRange(NSNotFound, 0) doNotSelect:YES selectionBehavior:NULL];
}

void IWSDeleteItems(NSArray *items)
{
    if (![items count]) return;
    NSMutableSet *infos = [NSMutableSet setWithArray:[items valueForKey:@"info"]];
    // A group all of whose items are deleted is deleted, as in the window.
    Class groupClass = NSClassFromString(@"TSDGroupInfo");
    for (BOOL changed = YES; changed;) {
        changed = NO;
        for (id info in [infos allObjects]) {
            id group = [info parentInfo];
            NSSet *children = [group isKindOfClass:groupClass] ? [NSSet setWithArray:[group childInfos]] : nil;
            if (!children || [infos containsObject:group] || ![children isSubsetOfSet:infos]) continue;
            [infos minusSet:children];
            [infos addObject:group];
            changed = YES;
        }
    }
    // What is inside a group that goes, goes with it.
    for (id info in [infos allObjects]) {
        NSMutableSet *others = [infos mutableCopy];
        [others removeObject:info];
        if (IWSIsOrIsInside([info parentInfo], others)) [infos removeObject:info];
    }
    id root = IWSDocumentRoot([items[0] info]);
    id editor = [IWSShownCanvas(root) canvasEditor];
    NSSet *selected = [[editor canvasSelection] infos];
    NSMutableSet *kept = [NSMutableSet set];
    for (id info in selected) {
        if (!IWSIsOrIsInside(info, infos)) [kept addObject:info];
    }
    if ([kept count] != [selected count]) [editor setSelection:[editor canvasSelectionWithInfos:kept]];

    NSMapTable *byParent = [NSMapTable strongToStrongObjectsMapTable];
    for (id info in infos) {
        id parent = [info parentInfo] ?: [NSNull null];
        NSMutableSet *siblings = [byParent objectForKey:parent];
        if (!siblings) [byParent setObject:(siblings = [NSMutableSet set]) forKey:parent];
        [siblings addObject:info];
    }
    for (id parent in byParent) {
        id command = IWSCommandForDeletingInfos(items[0], [byParent objectForKey:parent]);
        if (!command) {
            IWSFail(errAEEventFailed, @"The iWork item can’t be deleted.");
            return;
        }
        IWSEnqueue(root, command);
    }
}

#pragma mark - Media placeholders

// Format > Advanced > Define as Media Placeholder (Pages and Numbers): an
// image or movie that shows a button for putting another in its place, as a
// template's pictures do; one dropped on it takes its place, size and mask.
@interface IWSMediaPlaceholder : NSObject
@end

@implementation IWSMediaPlaceholder

- (BOOL)scriptPlaceholder
{
    id info = [self info];
    return [info respondsToSelector:@selector(isPlaceholder)] && [info isPlaceholder];
}

- (void)setScriptPlaceholder:(BOOL)flag
{
    id info = [self info];
    if (![info respondsToSelector:@selector(isPlaceholder)] || [info isPlaceholder] == flag) return;
    IWSEnqueue(IWSDocumentRoot([self info]), [[NSClassFromString(@"TSDMediaFlagsCommand") alloc] initWithInfo:info wasMediaReplaced:NO isPlaceholder:flag]);
}

+ (void)load
{
    IWSAddMethods("IWSMediaPlaceholder", "TMAScriptMediaInfoProxy");
}

@end

#pragma mark - Styles of items

// The styles at the top of the Style tab of the Format inspector: those the
// document's theme has for shapes, for text boxes, for lines, for images and
// for movies. A style is applied, made from an item (Format > Advanced >
// Create Style), redefined from an item and deleted (the shortcut menu of a
// style) by the editor of the item, made here for the item alone as when it
// is the only selection, without selecting it.
@interface IWSItemStyles : NSObject
@end

@implementation IWSItemStyles

static id IWSStyleEditor(id proxy)
{
    id info = [proxy info];
    Class editorClass = [info respondsToSelector:@selector(editorClass)] ? [info editorClass] : Nil;
    if (![editorClass instancesRespondToSelector:@selector(stylePresetKindForInspector)]) return nil;
    id editor = [[editorClass alloc] initWithInteractiveCanvasController:[[proxy container] interactiveCanvasControllerForInfoProxy:proxy]];
    [editor setInfos:[NSSet setWithObject:info]];
    return editor;
}

static NSArray *IWSStylePresets(id proxy, id editor)
{
    return [[IWSDocumentRoot([proxy info]) theme] presetsOfKind:[editor stylePresetKindForInspector]];
}

// The style of the item is the preset itself, until something of its look
// is changed by hand: then it is a variation of the preset.
static NSUInteger IWSIndexOfStylePreset(id style, NSArray *presets)
{
    NSUInteger index = [presets indexOfObjectIdenticalTo:style];
    if (index == NSNotFound && [style isVariation] && [style parent]) index = [presets indexOfObjectIdenticalTo:[style parent]];
    return index;
}

static NSString *IWSStyleKindName(id editor)
{
    NSString *kind = [editor stylePresetKindForInspector];
    if ([kind isEqualToString:@"TSSLineStylePresetKind"]) return @"line";
    if ([kind isEqualToString:@"TSSImageStylePresetKind"]) return @"image";
    if ([kind isEqualToString:@"TSSMovieStylePresetKind"]) return @"movie";
    return @"shape";
}

- (id)scriptItemStyle
{
    id editor = IWSStyleEditor(self);
    if (!editor) return nil;
    NSUInteger index = IWSIndexOfStylePreset(IWSItemStyle(self), IWSStylePresets(self, editor));
    return index == NSNotFound ? nil : @(index + 1);
}

// As clicking the style: a shape also takes the style's text style.
- (void)setScriptItemStyle:(id)value
{
    id editor = IWSStyleEditor(self);
    if (!editor) {
        IWSFail(errAEEventFailed, @"This item has no styles.");
        return;
    }
    NSArray *presets = IWSStylePresets(self, editor);
    if (![value isKindOfClass:[NSNumber class]] || [value doubleValue] != [value integerValue] || [value integerValue] < 1 || [value integerValue] > (NSInteger)[presets count]) {
        IWSFail(errAEEventFailed, @"There are %lu %@ styles; give a number from 1 to %lu.", (unsigned long)[presets count], IWSStyleKindName(editor), (unsigned long)[presets count]);
        return;
    }
    id preset = presets[[value integerValue] - 1];
    IWSPerformGrouped(IWSDocumentRoot([self info]), ^{
        [editor stylePresetInspector:nil didSelectPreset:preset];
    });
}

- (id)handleCreateItemStyleCommand:(NSScriptCommand *)command
{
    id editor = IWSStyleEditor(self);
    if (!editor || ![editor canAddPresetFromSelection]) return IWSFail(errAEEventFailed, @"No style can be made from this item.");
    IWSPerformGrouped(IWSDocumentRoot([self info]), ^{
        [editor addPresetFromSelection:nil];
    });
    return [self scriptItemStyle];
}

// The style the item has, or is a variation of, takes the look of the item.
// Asked whether to, the Style tab offers to update the other items with the
// style or to leave them as they are, no longer with that style.
- (id)handleRedefineItemStyleCommand:(NSScriptCommand *)command
{
    id editor = IWSStyleEditor(self);
    if (!editor) return IWSFail(errAEEventFailed, @"This item has no styles.");
    id info = [self info], root = IWSDocumentRoot([self info]);
    NSArray *presets = IWSStylePresets(self, editor);
    NSUInteger index = IWSIndexOfStylePreset(IWSItemStyle(self), presets);
    if (index == NSNotFound) return IWSFail(errAEEventFailed, @"The item has none of the %@ styles; set its item style first.", IWSStyleKindName(editor));
    id updating = [command evaluatedArguments][@"Updating"];
    BOOL updateOthers = updating ? [updating boolValue] : YES;
    id preset = presets[index];
    id update = [[NSClassFromString(@"TSSStyleUpdatePropertyMapCommand") alloc] initWithContext:[[root theme] context] style:preset propertyMap:[info propertyMapForNewPreset]];
    IWSPerformGrouped(root, ^{
        IWSEnqueue(root, update);
        id propagation = [root commandForPropagatingPresetChangeCommand:update alwaysPreserveAppearance:!updateOthers];
        if (propagation) IWSEnqueue(root, propagation);
        [editor stylePresetInspector:nil applyPresetAfterRedefine:preset toObject:info];
    });
    return @(index + 1);
}

// The items with the style keep their look.
- (id)handleDeleteItemStyleCommand:(NSScriptCommand *)command
{
    id editor = IWSStyleEditor(self);
    if (!editor) return IWSFail(errAEEventFailed, @"This item has no styles.");
    NSArray *presets = IWSStylePresets(self, editor);
    NSUInteger index = IWSIndexOfStylePreset(IWSItemStyle(self), presets);
    if (index == NSNotFound) return IWSFail(errAEEventFailed, @"The item has none of the %@ styles; set its item style to the one to delete first.", IWSStyleKindName(editor));
    IWSPerformGrouped(IWSDocumentRoot([self info]), ^{
        [editor stylePresetInspector:nil removePreset:presets[index]];
    });
    return nil;
}

// Format > Advanced > Set as Default Text Box Appearance: new text boxes
// look like the item from then on; those already there keep their look. As
// the menu item, for a shape or text box with text, or an empty text box.
- (id)handleDefineDefaultTextBoxCommand:(NSScriptCommand *)command
{
    id editor = IWSStyleEditor(self), info = [self info];
    BOOL possible = [editor respondsToSelector:@selector(redefineTextBoxPresetFromSelection:)] && [info respondsToSelector:@selector(containedStorage)] && ([(NSObject *)[info containedStorage] length] > 0 || [info displaysInstructionalText]);
    if (!possible) return IWSFail(errAEEventFailed, @"Only a text item, or a shape with text, can be the default text box.");
    IWSPerformGrouped(IWSDocumentRoot([self info]), ^{
        [editor redefineTextBoxPresetFromSelection:nil];
    });
    return nil;
}

+ (void)load
{
    IWSAddMethods("IWSItemStyles", "TMAScriptStyledInfoProxy");
}

@end

#pragma mark - Combining shapes

// Format > Shapes and Lines > Unite, Intersect, Subtract and Exclude Shapes,
// as commands with the shapes for direct parameter. As the shape editor
// does, the outlines of the shapes as they are laid out are combined, the
// rearmost shape takes the result (keeping its style and text) and the
// others are deleted; Subtract takes the shapes in front out of the
// rearmost one. A result with nothing in it leaves no shape. One undo step.
@interface IWSShapeOperationCommand : NSScriptCommand
@end

@implementation IWSShapeOperationCommand

// Hands a block the layout of an item: on its page in Pages, in the window,
// or on a canvas of its own in Keynote and Numbers. NO if it has none.
static BOOL IWSWithItemLayout(id proxy, void (^block)(id layout))
{
    id info = [proxy info];
    if (IWSWithPageLayout(info, ^(id layout, CGPoint pageOrigin) { block(layout); })) return YES;
    id canvas = [[proxy container] interactiveCanvasControllerForInfoProxy:proxy];
    [canvas layoutIfNeeded];
    id layout = [canvas layoutForInfo:info];
    if (layout) {
        block(layout);
        return YES;
    }
    return IWSWithTemporaryLayout(info, ^BOOL(id temporary) { block(temporary); return YES; });
}

// The outline of a shape in the coordinates of its container, from its
// layout.
static id IWSLaidOutPath(id proxy)
{
    __block id path = nil;
    IWSWithItemLayout(proxy, ^(id layout) {
        if (path || ![layout respondsToSelector:@selector(path)] || ![layout respondsToSelector:@selector(pureGeometry)]) return;
        path = [[layout path] copy];
        [(id <TSDBezierPath>)path transformUsingAffineTransform:[(id <TSDLayoutGeometry>)[layout pureGeometry] transform]];
    });
    return path;
}

// The shapes are taken together, where Cocoa would send the command to
// each of them in turn (they declare it so that Cocoa lets it through).
- (id)executeCommand
{
    return [self performDefaultImplementation];
}

- (id)performDefaultImplementation
{
    NSMutableArray *items = [NSMutableArray array];
    IWSCollectItems([self evaluatedReceivers], items);
    if (![items count]) IWSCollectItems([self directParameter], items);
    if ([items count] < 2) return IWSFail(errAEEventFailed, @"Give two or more shapes, like {shape 1, shape 2} of a page, slide or sheet.");
    id container = [items[0] container];
    NSMutableArray *infos = [NSMutableArray array];
    for (id item in items) {
        id info = [item info];
        if (!IWSInSamePlace(info, [items[0] info])) return IWSFail(errAEEventFailed, @"The shapes must be on the same page, slide or sheet, or in the same group.");
        if (![info isKindOfClass:NSClassFromString(@"TSDShapeInfo")] || [item isKindOfClass:NSClassFromString(@"TMAScriptLineInfoProxy")] || [info isKindOfClass:NSClassFromString(@"TSDConnectionLineInfo")]) return IWSFail(errAEEventFailed, @"Only shapes and text items can be combined; lines can't.");
        if ([item isLocked]) return IWSFail(errAEEventFailed, @"A locked shape can't be combined.");
        if ([info respondsToSelector:@selector(isInlineWithText)] && [info isInlineWithText]) return IWSFail(errAEEventFailed, @"A shape in a line of text can't be combined; make it a moving item first.");
        [infos addObject:info];
    }
    id parent = [infos[0] parentInfo];
    NSArray *siblings = IWSIsPages() && ![parent isKindOfClass:NSClassFromString(@"TSDGroupInfo")] ? [container childInfos] : [parent childInfos];
    NSArray *sorted = IWSSortedInfos(infos, siblings);
    NSMutableArray *paths = [NSMutableArray array];
    for (id info in sorted) {
        id path = IWSLaidOutPath(IWSProxyForInfo(container, info));
        if (!path) return IWSFail(errAEEventFailed, @"The shapes aren't laid out, so they can't be combined.");
        [paths addObject:path];
    }
    Class pathClass = NSClassFromString(@"TSDBezierPath");
    id result = nil;
    switch ([[self commandDescription] appleEventCode]) {
        case 'Unit': result = [pathClass uniteBezierPaths:paths]; break;
        case 'Inte': result = [pathClass intersectBezierPaths:paths]; break;
        case 'Subt': result = [pathClass subtractBezierPaths:paths]; break;
        default: result = [pathClass excludeBezierPaths:paths]; break;
    }
    id target = sorted[0];
    id root = IWSDocumentRoot(target);
    BOOL kept = [result elementCount] >= 2;
    // The shapes that go are deleted where they are, as by "delete": on a
    // sheet or slide the window isn't showing too.
    NSMutableArray *deleted = [NSMutableArray array];
    for (id info in sorted) {
        if (!kept || info != target) [deleted addObject:IWSProxyForInfo(container, info)];
    }
    IWSPerformGrouped(root, ^{
        if (kept) {
            CGRect bounds = [result bounds];
            id source = [NSClassFromString(@"TSDBezierPathSource") pathSourceWithBezierPath:result];
            IWSEnqueue(root, [[NSClassFromString(@"TSDDrawablePathSourceCommand") alloc] initWithInfo:target newPathSource:source]);
            id geometry = [[NSClassFromString(@"TSDInfoGeometry") alloc] initWithPosition:bounds.origin size:bounds.size];
            IWSEnqueue(root, [[NSClassFromString(@"TSDInfoGeometryCommand") alloc] initWithInfo:target newGeometry:geometry context:[root context]]);
        }
        IWSDeleteItems(deleted);
    });
    return kept ? IWSProxyForInfo(container, target) : nil;
}

@end

@interface IWSShapeOperationReceiver : NSObject
@end

@implementation IWSShapeOperationReceiver

- (id)handleShapeOperationScriptCommand:(NSScriptCommand *)command
{
    return [command performDefaultImplementation];
}

+ (void)load
{
    IWSAddMethods("IWSShapeOperationReceiver", "TMAScriptInfoProxy");
}

@end

#pragma mark - Connection lines

// A connection line (Insert > Line > Straight, Curved or Right Angle
// Connection Line) runs between two items and follows them when they move.
// Its start is connected from one item and its end to the other; either end
// can be left free. The Connection section of the Format inspector sets its
// kind (Straight, Curve, Corner) and how far its ends stop short of the
// items (Offsets: Start and End).
@interface IWSConnectionLine : NSObject
@end

@implementation IWSConnectionLine

// The kinds, by the segments of the inspector's control (the type that
// TSDConnectionLineEditor takes).
static const struct { FourCharCode code; int type; } IWSConnectionKinds[] = {
    { 'ICl1', 0 }, { 'ICl2', 1 }, { 'IWcq', 2 },
};

// The kind of shape of Insert > Line > Connection Line, to the factory.
#define IWSStraightConnectionLineShapeType 19

// The knobs of the path of a connection line that are its ends.
#define IWSConnectionStartKnob 10
#define IWSConnectionEndKnob 11

static BOOL IWSIsConnectionLine(id info)
{
    return [info isKindOfClass:NSClassFromString(@"TSDConnectionLineInfo")];
}

static BOOL IWSConnectionKindForCode(id value, size_t *kind)
{
    FourCharCode code = [value isKindOfClass:[NSNumber class]] ? [value unsignedIntValue] : ([value isKindOfClass:[NSAppleEventDescriptor class]] ? [value enumCodeValue] : 0);
    for (size_t i = 0; i < sizeof(IWSConnectionKinds) / sizeof(IWSConnectionKinds[0]); i++) {
        if (IWSConnectionKinds[i].code == code) {
            *kind = i;
            return YES;
        }
    }
    IWSFail(errAECoercionFail, @"The connection kind is straight connection, curved connection or corner connection.");
    return NO;
}

// Whether an item is in the page, slide, sheet or group a new line is made
// at. In Pages an item may be named through the document (shape 3 of
// document 1) as well as through its page, so there it is the model that
// says which page it is on.
static BOOL IWSInContainer(id item, id info, id container)
{
    if (IWSSameContainer([item container], container)) return YES;
    id containerInfo = [container respondsToSelector:@selector(info)] ? [container info] : nil;
    if ([containerInfo respondsToSelector:@selector(pageIndex)]) {
        return ![info parentInfo] && IWSPageIndexOfInfo(IWSDocumentRoot(info), info) == (NSUInteger)[containerInfo pageIndex];
    }
    return containerInfo && [info parentInfo] == containerInfo;
}

// The item a script gave for an end, nil for missing value; NO, having
// said why, if it isn't one that the line can be connected to: as the canvas
// has it, one in the same place, not a line, nor an item in a line of text
// or that moves with the text. A line that is still to be made is to be made
// at the container.
static BOOL IWSConnectableItem(id value, id container, id line, id *result)
{
    *result = nil;
    if (!IWSNilForNull(value) || ([value isKindOfClass:[NSAppleEventDescriptor class]] && [value descriptorType] == typeNull)) return YES;
    NSMutableArray *items = [NSMutableArray array];
    IWSCollectItems(value, items);
    if ([items count] != 1) {
        IWSFail(errAEEventFailed, @"An end of a connection line is connected to one iWork item, or to missing value.");
        return NO;
    }
    id item = items[0], info = [item info];
    NSString *problem = nil;
    if (info == line) problem = @"A line can't be connected to itself.";
    else if (line ? !IWSInSamePlace(info, line) : !IWSInContainer(item, info, container)) problem = @"A connection line connects items of its own page, slide or sheet, or of its own group.";
    else if ([item isKindOfClass:NSClassFromString(@"TMAScriptLineInfoProxy")]) problem = @"A connection line can't be connected to a line.";
    else if (([info respondsToSelector:@selector(isInlineWithText)] && [info isInlineWithText]) || ([info respondsToSelector:@selector(isAnchoredToText)] && [info isAnchoredToText])) problem = @"An item in a line of text, or that moves with the text, can't be connected to.";
    else {
        __block BOOL allows = YES;
        IWSWithItemLayout(item, ^(id layout) {
            if ([layout respondsToSelector:@selector(allowsConnections)]) allows = [layout allowsConnections];
        });
        if (!allows) problem = @"That item can't be connected to.";
    }
    if (problem) {
        IWSFail(errAEEventFailed, @"%@", problem);
        return NO;
    }
    *result = info;
    return YES;
}

// The model keeps the geometry and outline of a connection line as they
// were when it was last laid out; they are brought up to date with it.
static void IWSCommitConnectionGeometry(id line, id root)
{
    id geometry = nil, source = nil;
    [line computeLayoutInfoGeometry:&geometry andPathSource:&source];
    if (source) IWSEnqueue(root, [[NSClassFromString(@"TSDDrawablePathSourceCommand") alloc] initWithInfo:line newPathSource:source]);
    if (geometry) IWSEnqueue(root, [[NSClassFromString(@"TSDInfoGeometryCommand") alloc] initWithInfo:line newGeometry:geometry context:[root context]]);
}

- (id)scriptConnectedFrom
{
    id info = [self info];
    return IWSIsConnectionLine(info) && [info connectedFrom] ? IWSProxyForInfo([self container], [info connectedFrom]) : nil;
}

- (id)scriptConnectedTo
{
    id info = [self info];
    return IWSIsConnectionLine(info) && [info connectedTo] ? IWSProxyForInfo([self container], [info connectedTo]) : nil;
}

- (BOOL)iws_checkConnectionLine
{
    if (IWSIsConnectionLine([self info])) return YES;
    IWSFail(errAEEventFailed, @"Only a connection line can be connected; make one with make new line with properties {connected from:…, connected to:…}.");
    return NO;
}

// As dragging an end onto an item, or off it.
- (void)iws_connect:(id)value atStart:(BOOL)atStart
{
    if (![self iws_checkConnectionLine]) return;
    id line = [self info], item = nil;
    if (!IWSConnectableItem(value, nil, line, &item)) return;
    id from = atStart ? item : [line connectedFrom], to = atStart ? [line connectedTo] : item;
    if (from == [line connectedFrom] && to == [line connectedTo]) return;
    // The model has a connected end in the middle of its item, and the line
    // is cut short at the item's edge as it is laid out. An end that is let
    // go of stays where it shows, at the edge. The path is drawn from where
    // the line is.
    id source = nil;
    CGPoint point;
    if (!item && [NSClassFromString(@"TMAScriptUtilities") getPoint:&point forScriptValue:atStart ? [(id)self scriptStartPoint] : [(id)self scriptEndPoint]]) {
        CGPoint origin = [(NSObject *)[line geometry] position];
        source = [[line pathSource] copy];
        [source setControlKnobPosition:atStart ? IWSConnectionStartKnob : IWSConnectionEndKnob toPoint:CGPointMake(point.x - origin.x, point.y - origin.y)];
    }
    id root = IWSDocumentRoot(line);
    IWSPerformGrouped(root, ^{
        IWSEnqueue(root, [[NSClassFromString(@"TSDConnectionLineConnectCommand") alloc] initWithConnectionLine:line connectingFrom:from to:to context:[root context]]);
        if (source) IWSEnqueue(root, [[NSClassFromString(@"TSDDrawablePathSourceCommand") alloc] initWithInfo:line newPathSource:source]);
        IWSCommitConnectionGeometry(line, root);
    });
}

- (void)setScriptConnectedFrom:(id)value { [self iws_connect:value atStart:YES]; }
- (void)setScriptConnectedTo:(id)value { [self iws_connect:value atStart:NO]; }

// The inspector's segment: Corner for a line of the orthogonal kind, else
// Straight if it runs straight between its ends, else Curve.
- (id)scriptConnectionKind
{
    if (!IWSIsConnectionLine([self info])) return nil;
    __block id kind = nil;
    IWSWithItemLayout(self, ^(id layout) {
        if (![layout respondsToSelector:@selector(isStraightLine)]) return;
        int type = [(id <TSDPathSource>)[layout pathSource] type];
        kind = @(type == 1 ? 'IWcq' : ([layout isStraightLine] ? 'ICl1' : 'ICl2'));
    });
    return kind;
}

- (void)setScriptConnectionKind:(id)value
{
    if (![self iws_checkConnectionLine]) return;
    size_t kind = 0;
    if (!IWSConnectionKindForCode(value, &kind)) return;
    if ([[self scriptConnectionKind] unsignedIntValue] == IWSConnectionKinds[kind].code) return;
    __block id command = nil;
    IWSWithItemLayout(self, ^(id layout) {
        command = [NSClassFromString(@"TSDConnectionLineEditor") commandForSettingConnectionLineLayout:layout toType:IWSConnectionKinds[kind].type];
    });
    if (!command) {
        IWSFail(errAEEventFailed, @"The line isn't laid out, so its kind can't be changed.");
        return;
    }
    IWSEnqueue(IWSDocumentRoot([self info]), command);
}

- (id)scriptStartOffset
{
    id info = [self info];
    return IWSIsConnectionLine(info) ? @([[info pathSource] outsetFrom]) : nil;
}

- (id)scriptEndOffset
{
    id info = [self info];
    return IWSIsConnectionLine(info) ? @([[info pathSource] outsetTo]) : nil;
}

- (void)iws_setOffset:(id)value atStart:(BOOL)atStart
{
    if (![self iws_checkConnectionLine]) return;
    if (!IWSNumberInRange(value, 0, 4000)) {
        IWSFail(errAEEventFailed, @"The offset of an end of a connection line is a number of points from 0 to 4000.");
        return;
    }
    id line = [self info], root = IWSDocumentRoot(line);
    id source = [[line pathSource] copy];
    if (atStart) [source setOutsetFrom:[value doubleValue]];
    else [source setOutsetTo:[value doubleValue]];
    IWSPerformGrouped(root, ^{
        IWSEnqueue(root, [[NSClassFromString(@"TSDDrawablePathSourceCommand") alloc] initWithInfo:line newPathSource:source]);
        IWSCommitConnectionGeometry(line, root);
    });
}

- (void)setScriptStartOffset:(id)value { [self iws_setOffset:value atStart:YES]; }
- (void)setScriptEndOffset:(id)value { [self iws_setOffset:value atStart:NO]; }

+ (void)load
{
    IWSAddMethods("IWSConnectionLine", "TMAScriptLineInfoProxy");
}

@end

// make new line with properties {connected from:shape 1, connected to:shape
// 2}: a connection line, made as Insert > Line makes one with the two items
// selected (but selecting nothing). Straight, unless its connection kind is
// given.
@interface IWSConnectionLineMaking : NSObject
@end

@implementation IWSConnectionLineMaking

- (id)iws_makeConnectionLine:(NSScriptCommand *)command
{
    NSMutableDictionary *properties = [[(NSCreateCommand *)command resolvedKeyDictionary] mutableCopy];
    size_t kind = 0;
    if (properties[@"scriptConnectionKind"] && !IWSConnectionKindForCode(properties[@"scriptConnectionKind"], &kind)) return nil;
    id from = nil, to = nil;
    if (!IWSConnectableItem(properties[@"scriptConnectedFrom"], self, nil, &from)) return nil;
    if (!IWSConnectableItem(properties[@"scriptConnectedTo"], self, nil, &to)) return nil;
    if (from && to && !IWSInSamePlace(from, to)) return IWSFail(errAEEventFailed, @"A connection line connects items of its own page, slide or sheet, or of its own group.");
    [properties removeObjectsForKeys:@[@"scriptConnectedFrom", @"scriptConnectedTo", @"scriptConnectionKind"]];
    id root = IWSDocumentRootForScriptObject(self);
    id controller = [self interactiveCanvasControllerForInfoProxy:self];
    id preset = [[root theme] presetOfKind:@"TSSLineStylePresetKind" index:0];
    // A line made curved or with corners keeps the bend the factory gives it
    // wherever its ends go. It is made straight, and once connected bent as
    // the Connection inspector bends it, which routes it between its ends.
    id line = [[root drawableFactory] shapeInfoWithType:IWSStraightConnectionLineShapeType preset:preset targetInteractiveCanvasController:controller];
    if (!IWSIsConnectionLine(line)) return IWSFail(errAEEventFailed, @"The line couldn't be made.");
    // The factory connects the line to the two items selected, if they are.
    [line setConnectedFrom:from];
    [line setConnectedTo:to];
    IWSInsertItems(self, @[line]);
    IWSCommitConnectionGeometry(line, root);
    id proxy = IWSProxyForInfo(self, line);
    if (!proxy) return IWSFail(errAEEventFailed, @"The line couldn't be put there.");
    if (kind) [proxy setScriptConnectionKind:@(IWSConnectionKinds[kind].code)];
    IWSSetProperties(proxy, properties);
    IWSLayOutPage(self);
    return [proxy objectSpecifier];
}

+ (void)load
{
    IWSAddMethods("IWSConnectionLineMaking", "TMAScriptDrawableContainerInfoProxy");
}

@end

#pragma mark - Text shrunk to fit

// Keynote's Shrink Text to Fit, of the Text inspector, is a setting of the
// style of a shape (TSWPShrinkTextToFit), which title and body placeholders
// have on. The text of a shape that has it is laid out smaller, in steps,
// until it fits; how much smaller is worked out at each layout and not kept
// in the document, and is read here from the layout of the shape's text.
// The inspector offers the setting for placeholders; it works the same for
// any shape or text box.

@interface IWSShrinkingText : NSObject
@end

@implementation IWSShrinkingText

- (id)scriptShrinkingTextToFit
{
    id info = [self info];
    return [info respondsToSelector:@selector(shrinkTextToFit)] ? @([info shrinkTextToFit]) : nil;
}

- (void)setScriptShrinkingTextToFit:(id)value
{
    id info = [self info];
    if (![info respondsToSelector:@selector(shrinkTextToFit)] || ![info containedStorage]) {
        IWSFail(errAEEventFailed, @"This item has no text to shrink.");
        return;
    }
    if (![value isKindOfClass:[NSNumber class]]) {
        IWSFail(errAECoercionFail, @"Shrinking text to fit is true or false.");
        return;
    }
    BOOL flag = [value boolValue];
    if (flag == [info shrinkTextToFit]) return;
    IWSEnqueue(IWSDocumentRoot(info), [[NSClassFromString(@"TSDShapeStyleSetValueCommand") alloc] initWithShape:info property:TSWPShrinkTextToFit boxedValue:@(flag)]);
}

- (id)scriptTextScale
{
    id info = [self info];
    if (![info respondsToSelector:@selector(containedStorage)] || ![info containedStorage]) return nil;
    __block id scale = nil;
    IWSWithItemLayout(self, ^(id layout) {
        id text = [layout respondsToSelector:@selector(containedLayout)] ? [layout containedLayout] : nil;
        id column = [[(id <TSWPLayout>)text columns] firstObject];
        if ([column respondsToSelector:@selector(scaleTextPercent)]) scale = @([column scaleTextPercent]);
    });
    // Text that isn't laid out yet, or not at all, is at its own size.
    return scale ?: @100;
}

+ (void)load
{
    IWSCopyMethods("IWSShrinkingText", "TMAScriptShapeInfoProxy");
}

@end
