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
//  here without selecting it, and its position and rotation set with one
//  command each; several of them given together (to "make", say) are set in
//  an order that makes the item end up where the position says. In Pages
//  they are read from the layout of the item's page, which any page has
//  when asked, whether the window is showing it or not.
//

#import "iWorkScripting.h"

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

// The canvas editor that edits the container of an item, after making the
// item the selection: an editor works on what its window shows (in Keynote,
// the current slide), and iWork's own scripting of position, size and delete
// selects the item for the same reason.
static id IWSCanvasEditorBySelecting(id proxy)
{
    [proxy becomeSelected];
    return [[[proxy container] interactiveCanvasControllerForInfoProxy:proxy] canvasEditor];
}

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
static BOOL IWSGetTableFrame(id layout, CGRect *frame)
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
// group it is in) in Numbers, where nothing on a sheet depends on what else
// is there.
static BOOL IWSWithTemporaryLayout(id info, BOOL (^block)(id layout))
{
    id outermost = info, slide = [info parentInfo];
    while ([slide isKindOfClass:NSClassFromString(@"TSDDrawableInfo")]) {
        outermost = slide;
        slide = [slide parentInfo];
    }
    NSArray *infos = nil;
    if ([slide isKindOfClass:NSClassFromString(@"KNAbstractSlide")]) infos = [slide infosToDisplay];
    else if ([slide isKindOfClass:NSClassFromString(@"TNSheet")]) infos = @[outermost];
    else return NO;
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

// The same from the model, for the shapes, images, groups and tables of a
// sheet or slide and of the groups there. (In Pages the layout alone knows
// where on its page an item is.) The size of a text item that grows with
// its text and that of a chart with its legend are not in the model.
static BOOL IWSGetModelGeometry(id proxy, BOOL forRotation, IWSItemGeometry *geometry)
{
    id info = [proxy info];
    CGAffineTransform transform = CGAffineTransformIdentity;
    id parent = [info parentInfo];
    for (; [parent isKindOfClass:NSClassFromString(@"TSDGroupInfo")]; parent = [parent parentInfo]) {
        id <TSDLayoutGeometry> group = [[NSClassFromString(@"TSDLayoutGeometry") alloc] initWithInfoGeometry:[parent geometry]];
        transform = CGAffineTransformConcat(transform, [group transform]);
    }
    if (![parent isKindOfClass:NSClassFromString(@"TNSheet")] && ![parent isKindOfClass:NSClassFromString(@"KNAbstractSlide")]) return NO;
    geometry->containerTransform = transform;
    id infoGeometry = [info geometry];
    if ([info isKindOfClass:NSClassFromString(@"TSTTableInfo")]) {
        CGPoint origin = [(id <TSDInfoGeometry>)infoGeometry position];
        if ([[info tableModel] tableNameEnabled]) origin.y += [[info masterLayout] tableNameHeight];
        CGSize size = IWSTableSize(proxy);
        geometry->frame = CGRectApplyAffineTransform(CGRectMake(origin.x, origin.y, size.width, size.height), transform);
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

static id IWSLayoutOfInfo(id layout, id info)
{
    if ([layout respondsToSelector:@selector(info)] && [layout info] == info) return layout;
    for (id child in [layout children]) {
        id found = IWSLayoutOfInfo(child, info);
        if (found) return found;
    }
    return nil;
}

// Hands a block the layout of an item of a Pages document, and where on the
// canvas the item's page begins. NO if the item has no layout on a page.
BOOL IWSWithPageLayout(id info, void (^block)(id layout, CGPoint pageOrigin))
{
    id root = IWSDocumentRoot(info);
    if (![root respondsToSelector:@selector(paginatedPageController)]) return NO;
    id pages = [root paginatedPageController];
    NSUInteger index = IWSPageIndexOfInfo(root, info);
    if (index == NSNotFound) return NO;
    [pages layoutThroughPageIndex:index];
    if (index >= [pages pageCount]) return NO;
    __block BOOL found = NO;
    [pages withPageLayoutAtIndex:index executeBlock:^(id pageLayout) {
        id layout = IWSLayoutOfInfo(pageLayout, info);
        if (!layout) return;
        CGAffineTransform page = [pageLayout transformInRoot];
        block(layout, CGPointMake(page.tx, page.ty));
        found = YES;
    }];
    return found;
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

// iWork's setter of rotation selects the item and turns it as the Arrange
// inspector does, which takes the item's view in the window: an item that
// was just made may not have one yet, and then nothing happens. An item is
// turned about its middle, which changes the angle in its geometry and
// nothing else. NO if that isn't so and the setter is iWork's to do: for text
// that grows (the layout knows where its middle is), an item of a group (its
// rotation is counted with the group's), an item anchored in text.
static BOOL IWSRotateItem(id proxy, long long degrees)
{
    id info = [proxy info];
    if (!IWSHasGeometryInModel(info) || [[info parentInfo] isKindOfClass:NSClassFromString(@"TSDGroupInfo")] || [info owningAttachmentNoRecurse]) return NO;
    if ([info isKindOfClass:NSClassFromString(@"TSDGroupInfo")] && !IWSGroupFitsChildren(info)) return NO;
    id geometry = [[info geometry] mutableCopy];
    [geometry setAngle:((degrees % 360) + 360) % 360];
    IWSSetItemGeometry(info, geometry);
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
    if (!IWSIsColor(color)) { IWSFail(errAECoercionFail, @"Stroke color must be a color."); return; }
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

- (void)setScriptShadow:(BOOL)flag
{
    id shadow = IWSMutableShadow(self);
    [shadow setEnabled:flag];
    IWSSetStyleValue(self, shadow, TSDShadow);
}

- (double)scriptShadowAngle { return [(id)IWSMutableShadow(self) angle]; }
- (double)scriptShadowOffset { return [(id)IWSMutableShadow(self) offset]; }
- (double)scriptShadowBlur { return [(id)IWSMutableShadow(self) radius]; }
- (double)scriptShadowOpacity { return round([IWSMutableShadow(self) opacity] * 100); }
- (NSColor *)scriptShadowColor { return [IWSColorFromModel([(id)IWSMutableShadow(self) TSUColor]) colorWithAlphaComponent:1.0]; }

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
    [self iws_setShadowValue:value from:0 to:360 name:@"Shadow angle" with:^(id shadow, double number) { [shadow setAngle:number]; }];
}

- (void)setScriptShadowOffset:(id)value
{
    [self iws_setShadowValue:value from:0 to:1000 name:@"Shadow offset" with:^(id shadow, double number) { [shadow setOffset:number]; }];
}

- (void)setScriptShadowBlur:(id)value
{
    [self iws_setShadowValue:value from:0 to:1000 name:@"Shadow blur" with:^(id shadow, double number) { [shadow setRadius:number]; }];
}

- (void)setScriptShadowOpacity:(id)value
{
    [self iws_setShadowValue:value from:0 to:100 name:@"Shadow opacity" with:^(id shadow, double number) { [(id <TSDShadow>)shadow setOpacity:number / 100]; }];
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

- (id)iws_gradient
{
    id fill = IWSStyleObject(self, TSDFill);
    return [fill isKindOfClass:NSClassFromString(@"TSDGradient")] ? fill : nil;
}

// The item's gradient to change. A fill that isn't a gradient becomes one
// that runs from top to bottom, from and to the colour it had (or white);
// a gradient of the advanced kind, with free end points, becomes a linear
// one at the same angle, the only kind that has an angle to set.
- (id)iws_mutableGradient
{
    id gradient = [self iws_gradient];
    Class angleGradient = NSClassFromString(@"TSDAngleGradient");
    if ([gradient isKindOfClass:angleGradient]) return [gradient mutableCopy];
    if (gradient) {
        return [[angleGradient alloc] initWithGradientStops:[gradient gradientStops] type:[gradient gradientType] opacity:[(id <TSDGradient>)gradient opacity] angle:[gradient gradientAngleInDegrees] * M_PI / 180];
    }
    id color = IWSModelColor([self scriptFillColor] ?: [NSColor whiteColor]);
    return [[angleGradient alloc] initWithStartColor:color endColor:color type:0 angle:M_PI_2];
}

- (id)scriptGradientStartColor { return [IWSColorFromModel([[self iws_gradient] firstColor]) colorWithAlphaComponent:1.0]; }
- (id)scriptGradientEndColor { return [IWSColorFromModel([[self iws_gradient] lastColor]) colorWithAlphaComponent:1.0]; }

- (id)scriptGradientAngle
{
    id gradient = [self iws_gradient];
    if (!gradient) return nil;
    double degrees = fmod([gradient gradientAngleInDegrees], 360);
    return @(round((degrees < 0 ? degrees + 360 : degrees) * 100) / 100);
}

- (void)setScriptGradientStartColor:(id)color
{
    if (!IWSIsColor(color)) { IWSFail(errAECoercionFail, @"Start color must be a color."); return; }
    id gradient = [self iws_mutableGradient];
    [gradient setFirstColor:IWSOpaqueModelColor(color)];
    IWSSetStyleValue(self, gradient, TSDFill);
}

- (void)setScriptGradientEndColor:(id)color
{
    if (!IWSIsColor(color)) { IWSFail(errAECoercionFail, @"End color must be a color."); return; }
    id gradient = [self iws_mutableGradient];
    [gradient setLastColor:IWSOpaqueModelColor(color)];
    IWSSetStyleValue(self, gradient, TSDFill);
}

- (void)setScriptGradientAngle:(id)angle
{
    if (!IWSNumberInRange(angle, 0, 360)) { IWSFail(errAEEventFailed, @"Color angle must be a number of degrees between 0 and 360."); return; }
    id gradient = [self iws_mutableGradient];
    [gradient setGradientAngle:[angle doubleValue] * M_PI / 180];
    IWSSetStyleValue(self, gradient, TSDFill);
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
    id source = IWSPathSource(type, [current naturalSize]);
    if (!source) { IWSFail(errAEEventFailed, @"A shape can't be made custom; choose one of the other shape types."); return; }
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

+ (void)load
{
    IWSAddMethods("IWSShapeItem", "TMAScriptShapeInfoProxy");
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
// nothing says so; in Numbers, one on another sheet fails. In Pages, and
// on a sheet of Numbers, the line is given a new place outright instead.
- (BOOL)iws_setStart:(id)startValue end:(id)endValue
{
    id info = [self info], root = IWSDocumentRoot(info);
    BOOL onPage = [root respondsToSelector:@selector(floatingDrawables)] && [[root floatingDrawables] pageIndexForDrawable:info] != NSNotFound;
    if (!onPage && ![[info parentInfo] isKindOfClass:NSClassFromString(@"TNSheet")]) return NO;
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
// image came from; it is written the first time it is asked for.
- (id)sourceURL
{
    static NSMutableDictionary *copies;
    if (!copies) copies = [NSMutableDictionary dictionary];
    id data = [[self info] imageData];
    if (!data) return nil;
    NSString *key = [NSString stringWithFormat:@"%p-%p", [data context], data];
    NSURL *url = copies[key];
    if (url && [url checkResourceIsReachableAndReturnError:NULL]) return url;
    NSString *folder = [NSString stringWithFormat:@"%@iWork Scripting %d/%@", NSTemporaryDirectory(), getpid(), key];
    [[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
    url = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:[data filename] ?: @"Image"]];
    if (![data writeToURL:url error:NULL]) return nil;
    copies[key] = url;
    return url;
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
    if (!url) {
        IWSFail(errAECoercionFail, @"The file name of an image is set to a file, whose image replaces it.");
        return;
    }
    if (![url checkResourceIsReachableAndReturnError:NULL]) {
        IWSFail(fnfErr, @"The file “%@” doesn’t exist.", [url path]);
        return;
    }
    id info = [self info], root = IWSDocumentRoot(info);
    id importer = [[NSClassFromString(@"TSDInfoImporter") alloc] initWithContext:[info context] URL:url theme:[root theme]];
    __block BOOL finished = NO;
    [importer importInfoWithCompletionHandler:^{ finished = YES; }];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:60];
    while (!finished && [limit timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    if (!finished) [importer cancel];
    id imported = finished ? [importer info] : nil;
    id data = [imported isKindOfClass:NSClassFromString(@"TSDImageInfo")] ? [imported imageData] : nil;
    if (!data) {
        IWSFail(errAEEventFailed, @"The file “%@” couldn’t be read as an image.", [url path]);
        return;
    }
    IWSEnqueue(root, [[NSClassFromString(@"TSDImageReplaceCommand") alloc] initWithImageInfo:info imageData:data originalImageData:nil instantAlphaPath:nil naturalSizeForIAPath:CGSizeZero]);
}

+ (void)load
{
    IWSAddMethods("IWSImageItem", "TMAScriptImageInfoProxy");
}

@end

#pragma mark - Every item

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
// the command that is made here. Items that are anchored in text are placed
// by other means, and stay with iWork's setter.
- (void)setScriptPosition:(id)value
{
    CGPoint position;
    id info = [self info];
    if ([info isInlineWithText]) {
        IWSFail(errAEEventFailed, @"An inline item is where its place in the text puts it.");
        return;
    }
    if (![NSClassFromString(@"TMAScriptUtilities") getPoint:&position forScriptValue:value] || [info owningAttachmentNoRecurse]) {
        ZKOrig(void, value);
        return;
    }
    IWSItemGeometry geometry;
    if (!IWSGetItemGeometry(self, NO, &geometry)) {
        // Not in the window: show it, as iWork's setter does.
        [self becomeSelected];
        if (!IWSGetItemGeometry(self, NO, &geometry)) {
            ZKOrig(void, value);
            return;
        }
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

// "make" and "set properties" give several properties at once, in no order;
// those of the layout are set in theirs, after the others. The others are
// set in a group of commands; "set properties" that gives a position, size,
// rotation or lock calls this outside any group (Commands.m), and those are
// then set as a script that sets one alone has them set.
- (void)setScriptingProperties:(NSDictionary *)properties
{
    NSMutableDictionary *others = [properties mutableCopy];
    [others removeObjectsForKeys:IWSLayoutKeys()];
    if ([others count]) IWSPerformGrouped(IWSDocumentRootForScriptObject(self), ^{ ZKOrig(void, others); });
    for (NSString *key in IWSLayoutKeys()) {
        if ([[NSScriptCommand currentCommand] scriptErrorNumber] != noErr) break;
        if (properties[key]) ZKOrig(void, @{key: properties[key]});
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
    } else {
        // Pages orders the objects of the whole document; the arranger of
        // its canvas editor turns indexes among siblings into that.
        id editor = IWSCanvasEditorBySelecting(IWSProxyForInfo(container, moving[0]));
        command = [[editor arrangeInspectorDelegate] commandToSetZOrderOfInfos:moving toIndexes:indexes coalesceable:NO];
    }
    if (!command) { IWSFail(errAEEventFailed, @"The items can't be rearranged."); return NO; }
    IWSEnqueue(IWSDocumentRoot(moving[0]), command);
    return YES;
}

// Grouping takes the items out of their container and puts a group in, and
// ungrouping the reverse, with commands that the canvas editor of the
// container provides.
static id IWSGroupItems(id container, NSArray *items)
{
    if ([container isKindOfClass:NSClassFromString(@"TMAScriptGroupInfoProxy")]) return IWSFail(errAEEventFailed, @"A group can't be made inside a group; group the group.");
    if ([items count] < 2) return IWSFail(errAEEventFailed, @"A group is made of two or more iWork items: make new group with data {item, item}.");
    id parent = [[items[0] info] parentInfo];
    id editor = IWSCanvasEditorBySelecting(items[0]);
    NSMutableArray *infos = [NSMutableArray array];
    for (id item in items) {
        if (!IWSSameContainer([item container], container)) return IWSFail(errAEEventFailed, @"The items of the new group must be items of the slide, sheet or page it is made at.");
        if ([item isLocked]) return IWSFail(errAEEventFailed, @"A locked iWork item can't be put in a group.");
        if (![editor canGroupDrawable:[item info]]) return IWSFail(errAEEventFailed, @"One of the items can't be part of a group.");
        [infos addObject:[item info]];
    }
    // (The items of a page of a Pages document have no parent; see IWSMoveInfos.)
    NSArray *siblings = parent ? [parent childInfos] : [container childInfos];
    id command = [[NSClassFromString(@"TSDGroupDrawablesCommand") alloc] initWithDrawables:IWSSortedInfos(infos, siblings) subcommandProvider:editor objectContext:[infos[0] context]];
    [editor setSelection:[NSClassFromString(@"TSDCanvasSelection") emptySelection]];
    IWSEnqueue(IWSDocumentRoot(infos[0]), command);
    return IWSProxyForInfo(container, [command group]);
}

static void IWSUngroup(id groupProxy)
{
    id group = [groupProxy info];
    id editor = IWSCanvasEditorBySelecting(groupProxy);
    [editor setSelection:[NSClassFromString(@"TSDCanvasSelection") emptySelection]];
    IWSEnqueue(IWSDocumentRoot(group), [[NSClassFromString(@"TSDUngroupGroupCommand") alloc] initWithGroup:group subcommandProvider:editor objectContext:[group context]]);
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
        IWSOpenGroup(root);
        IWSUngroup(from);
    }
    BOOL moved = IWSMoveInfos(container, infos, ^NSUInteger(NSArray *others, NSArray *siblings, NSArray *moving) {
        // The item to go before or after may be one of those moved.
        NSUInteger position = [siblings indexOfObject:before ?: after ?: [siblings lastObject]];
        if (position == NSNotFound) return [others count];
        if (!before) position++;
        NSUInteger skipped = 0;
        for (id info in moving) if ([siblings indexOfObject:info] < position) skipped++;
        return position - skipped;
    });
    if (ungroups) IWSCloseGroup(root);
    if (moved) IWSReplyWithInfos(container, infos);
    return nil;
}

+ (void)load
{
    IWSAddMethods("IWSItemMoveCommand", "NSMoveCommand");
}

@end

#pragma mark - Making and duplicating

// The properties given to "make" or "duplicate" for a new item. An item
// isn't laid out while the command group it was inserted in is open: the
// properties that need that are set after the group, the others inside it,
// so that they undo with the insertion.
static void IWSSetProperties(id proxy, NSDictionary *properties, BOOL layout)
{
    if (![properties isKindOfClass:[NSDictionary class]]) return;
    NSMutableDictionary *chosen = [NSMutableDictionary dictionary];
    for (NSString *key in properties) {
        if ([IWSLayoutKeys() containsObject:key] == layout) chosen[key] = properties[key];
    }
    if ([chosen count]) [proxy setScriptingProperties:chosen];
}

// Puts new model objects into a container as iWork's own "make" does: by
// its canvas editor, with nothing selected.
static void IWSInsertInfos(id container, NSArray *infos)
{
    // The canvas is the one the window has once it shows the container: for
    // a master slide of Keynote, not the one it had for the slides.
    [container becomeSelected];
    id editor = [[container interactiveCanvasControllerForInfoProxy:container] canvasEditor];
    // The pages of a Pages document are laid out down one canvas, and an
    // item put on the canvas goes to the page that is there: a place on a
    // page is that far from where the page begins.
    id page = [container info];
    if ([page respondsToSelector:@selector(pageFrame)]) {
        CGPoint origin = [page pageFrame].origin;
        for (id info in infos) {
            id geometry = [[info geometry] mutableCopy];
            CGPoint position = [(NSObject *)geometry position];
            [geometry setPosition:CGPointMake(position.x + origin.x, position.y + origin.y)];
            [info setGeometry:geometry];
        }
    }
    [editor setSelection:[NSClassFromString(@"TSDCanvasSelection") emptySelection]];
    [editor insertDrawables:infos withInsertionContext:[NSClassFromString(@"TSDInsertionContext") nonInteractiveFloatingInsertionContext]];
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

// The items of a page, to tell a new one from them; nil for a slide, a sheet
// or a group, where iWork's answer is right.
static NSArray *IWSItemsOfPage(id container)
{
    if (![[container info] respondsToSelector:@selector(pageFrame)]) return nil;
    IWSLayOutPage(container);
    return [container childInfos];
}

// A reference to the one item of a page that isn't among those it had.
static id IWSSpecifierOfNewItem(id container, NSArray *before)
{
    id made = nil;
    for (id info in IWSItemsOfPage(container)) {
        if ([before containsObject:info]) continue;
        if (made) return nil;
        made = info;
    }
    return made ? [IWSProxyForInfo(container, made) objectSpecifier] : nil;
}

// iWork answers nothing, and reports nothing, when it can't make the item:
// an image from a file that isn't one, for a start.
static id IWSMadeOrError(NSScriptCommand *command, NSURL *file, id made)
{
    if (made || [command scriptErrorNumber] != noErr) return made;
    if ([file isKindOfClass:[NSURL class]]) return IWSFail(errAEEventFailed, @"The file “%@” couldn’t be read as an image.", [file path]);
    return IWSFail(errAEEventFailed, @"The item couldn’t be made.");
}

@interface IWSItemContainer : NSObject
@end

@implementation IWSItemContainer

// "make new group at slide 1 with data {shape 1 of slide 1, image 1 of slide 1}"
- (id)iws_makeGroup:(NSScriptCommand *)command
{
    NSMutableArray *items = [NSMutableArray array];
    IWSCollectItems([command arguments][@"ObjectData"], items);
    id root = IWSDocumentRootForScriptObject(self);
    IWSOpenGroup(root);
    id group = IWSGroupItems(self, items);
    NSDictionary *properties = [(NSCreateCommand *)command resolvedKeyDictionary];
    IWSSetProperties(group, properties, NO);
    IWSCloseGroup(root);
    IWSSetProperties(group, properties, YES);
    IWSLayOutPage(self);
    return [group objectSpecifier];
}

// make new image with properties {file name:POSIX file "…"}: the file name,
// which puts another picture in an image, is taken for the file to make one
// from. iWork made nothing of it, and said nothing.
- (NSURL *)iws_useFileNameAsFile:(NSScriptCommand *)command
{
    NSMutableDictionary *arguments = [[command arguments] mutableCopy];
    NSMutableDictionary *properties = [arguments[@"KeyDictionary"] mutableCopy];
    id name = properties[@"scriptFileName"];
    NSURL *file = [name isKindOfClass:[NSURL class]] ? name : [name isKindOfClass:[NSString class]] && [name isAbsolutePath] ? [NSURL fileURLWithPath:name] : nil;
    if (!file) return nil;
    [properties removeObjectForKey:@"scriptFileName"];
    properties[@"sourceURL"] = file;
    arguments[@"KeyDictionary"] = properties;
    [command setArguments:arguments];
    return [(NSCreateCommand *)command resolvedKeyDictionary][@"sourceURL"];
}

// iWork's "make" has a line in its dictionary but never gets to the code
// that makes one (it looks for the shape class twice), and answers nothing.
- (id)scriptHandleCreateCommand:(NSScriptCommand *)command
{
    NSString *className = [[(NSCreateCommand *)command createClassDescription] implementationClassName];
    if ([className isEqualToString:@"TMAScriptGroupInfoProxy"]) return [self iws_makeGroup:command];
    if (![className isEqualToString:@"TMAScriptLineInfoProxy"]) {
        NSURL *file = [(NSCreateCommand *)command resolvedKeyDictionary][@"sourceURL"];
        if (!file && [className isEqualToString:@"TMAScriptImageInfoProxy"]) file = [self iws_useFileNameAsFile:command];
        if (!file && [className isEqualToString:@"TMAScriptImageInfoProxy"]) {
            return IWSFail(errAEParamMissed, @"An image is made from a file: make new image with properties {file:…}.");
        }
        if ([file isKindOfClass:[NSURL class]] && ![file checkResourceIsReachableAndReturnError:NULL]) {
            return IWSFail(fnfErr, @"The file “%@” doesn’t exist.", [file path]);
        }
        NSArray *before = IWSItemsOfPage(self);
        id made = ZKOrig(id, command);
        if (made && before) made = IWSSpecifierOfNewItem(self, before) ?: made;
        return IWSMadeOrError(command, file, made);
    }

    NSDictionary *properties = [(NSCreateCommand *)command resolvedKeyDictionary];
    id root = IWSDocumentRootForScriptObject(self);
    id controller = [self interactiveCanvasControllerForInfoProxy:self];
    // 1 is a straight line among the kinds of shape of the drawable factory.
    id preset = [[root theme] presetOfKind:@"TSSLineStylePresetKind" index:0];
    id line = [[root drawableFactory] shapeInfoWithType:1 preset:preset targetInteractiveCanvasController:controller];
    if (!line) return IWSFail(errAEEventFailed, @"The line couldn't be made.");
    // iWork's own setters of the end points drag the ends of a line that is
    // on the canvas, which a line being made isn't yet, so the points asked
    // for are put into its geometry here.
    CGPoint start = CGPointMake(100, 100), end = CGPointMake(200, 100);
    BOOL hasStart = [NSClassFromString(@"TMAScriptUtilities") getPoint:&start forScriptValue:properties[@"scriptStartPoint"]];
    BOOL hasEnd = [NSClassFromString(@"TMAScriptUtilities") getPoint:&end forScriptValue:properties[@"scriptEndPoint"]];
    if ((properties[@"scriptStartPoint"] && !hasStart) || (properties[@"scriptEndPoint"] && !hasEnd)) return IWSFail(errAECoercionFail, @"The start point and end point of a line are points.");
    if (hasStart && !hasEnd) end = CGPointMake(start.x + 100, start.y);
    if (hasEnd && !hasStart) start = CGPointMake(end.x - 100, end.y);
    [[line pathSource] setNaturalSize:CGSizeMake(hypot(end.x - start.x, end.y - start.y), 0)];
    [line setGeometry:IWSLineGeometry(start, end, NO)];
    NSMutableDictionary *others = [properties mutableCopy];
    [others removeObjectsForKeys:@[@"scriptStartPoint", @"scriptEndPoint"]];

    IWSOpenGroup(root);
    IWSInsertInfos(self, @[line]);
    id proxy = IWSProxyForInfo(self, line);
    IWSSetProperties(proxy, others, NO);
    IWSCloseGroup(root);
    IWSSetProperties(proxy, others, YES);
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
    }
    if (![container isKindOfClass:NSClassFromString(@"TMAScriptDrawableContainerInfoProxy")]) return ZKOrig(id);
    if ([container isLocked]) return IWSFail(errAEEventFailed, @"You can't make a new item in a locked iWork item.");
    return [container scriptHandleCreateCommand:command];
}

+ (void)load
{
    IWSAddMethods("IWSItemCreateCommand", "TMAScriptCreateCommand");
}

@end

// "duplicate" for items: "duplicate shape 1 of slide 1", with an optional
// "to" another slide, sheet or page, and "with properties".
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
    // A new position is given to the copies before they go in, so that it
    // undoes with them: a copy somewhere else is the usual thing to ask for.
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
    id root = IWSDocumentRoot([items[0] info]);
    IWSOpenGroup(root);
    IWSInsertInfos(container, copies);
    for (id copy in copies) IWSSetProperties(IWSProxyForInfo(container, copy), properties, NO);
    IWSCloseGroup(root);
    for (id copy in copies) IWSSetProperties(IWSProxyForInfo(container, copy), properties, YES);
    IWSReplyWithInfos(container, copies);
    return nil;
}

+ (void)load
{
    IWSAddMethods("IWSItemCloneCommand", "NSCloneCommand");
}

@end
