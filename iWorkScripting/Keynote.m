//
//  Keynote.m
//  What is particular to Keynote: the order and outline of the slides, their
//  backgrounds, builds, comments and links, master slides, movies and sound,
//  the size of the slides and the variants of themes, the options of export,
//  and the selection.
//
//  A presentation (KNShow) keeps its slides in a tree of KNSlideNodes, the
//  outline that the navigator draws with indents; each node has a KNSlide,
//  and each KNSlide a master, a KNMasterSlide, which is a node of the theme.
//  Scripts see a node as a slide or master slide, through the proxies
//  KNMacScriptingSlide and KNMacScriptingMasterSlide.
//
//  A slide's animations are KNBuilds, one for each effect on an item. A
//  build is delivered in one or more steps, its KNBuildChunks, and the build
//  order of the Animate inspector is the order of the chunks of the slide.
//  The comments on a slide are items of the slide, of a class of their own
//  (TSWPCommentInfo).
//

#import "iWorkScripting.h"
#import "Text.h"

#define IWSBuildsKey        @"scriptBuilds"
#define IWSBuildStepsKey    @"scriptBuildSteps"
#define IWSSlideCommentsKey @"scriptSlideComments"

enum { IWSBuildIn = 1, IWSBuildOut = 2, IWSBuildAction = 4 };
// KNBuildChunk's event triggers.
enum { IWSTriggerWithPrevious = 0, IWSTriggerOnClick = 1, IWSTriggerAfterPrevious = 2 };
// The directions of a Rotate action.
enum { IWSDirectionClockwise = 31, IWSDirectionCounterclockwise = 32 };

// The attributes of a build for which the Animate inspector has controls.
#define IWSDirectionAttribute           @"KNBuildAttributesDirection"
#define IWSStartOffsetAttribute         @"KNBuildAttributesStartOffset"
#define IWSRotationDirectionAttribute   @"sfx-action-rotation-direction"
#define IWSRotationAngleAttribute       @"sfx-action-rotation-angle"
#define IWSOpacityAttribute             @"sfx-action-color-alpha"
#define IWSScaleAttribute               @"sfx-action-scale-size"
#define IWSMotionPathAttribute          @"sfx-action-motion-path"
#define IWSAccelerationAttribute        @"sfx-action-acceleration"
// The options that effects have of their own.
#define IWSTextDeliveryAttribute        @"KNBuildCustomAttributesTextDelivery"
#define IWSTextOrderAttribute           @"KNBuildCustomAttributesDeliveryOption"
#define IWSBounceAttribute              @"KNBuildCustomAttributesBounce"
#define IWSDecayAttribute               @"KNActionBuildCustomAttributesDecay"
#define IWSRepeatCountAttribute         @"KNActionBuildCustomAttributesRepeatCount"
#define IWSPulseScaleAttribute          @"KNActionBuildCustomAttributesScale"
#define IWSIntensityAttribute           @"KNActionBuildCustomAttributesJiggleIntensity"
#define IWSChartRotationAttribute       @"TSCH3DBuildAttributesRotation"
// The effect of the Move action.
#define IWSMoveEffect                   @"apple:action-motion-path"
// TSDImageFillTechnique: the image covers the slide, keeping its proportions.
enum { IWSImageFillScaleToFill = 3 };
// TSTTableSelection's type when the table is selected as an item, not its cells.
enum { IWSTableSelectionWholeTable = 5 };
// The export styles, as scripts give them; grid is this plugin's.
enum { IWSExportIndividualSlides = 0, IWSExportSlideWithNotes = 1, IWSExportOutline = 2, IWSExportHandouts = 3, IWSExportGrid = 4 };

#pragma mark Helpers

static id IWSNilForNull(id value)
{
    return value == [NSNull null] ? nil : value;
}

static BOOL IWSIsSlideProxy(id object)
{
    return [object isKindOfClass:NSClassFromString(@"KNMacScriptingSlide")];
}

static BOOL IWSIsMasterProxy(id object)
{
    return [object isKindOfClass:NSClassFromString(@"KNMacScriptingMasterSlide")];
}

static id IWSDocumentForRoot(id root)
{
    for (NSDocument *document in [[NSDocumentController sharedDocumentController] documents]) {
        if ([document respondsToSelector:@selector(documentRoot)] && [document documentRoot] == root) return document;
    }
    return nil;
}

static id IWSWindowController(id root)
{
    return [NSClassFromString(@"TMAScriptUtilities") scriptingDocumentWindowControllerForDocumentRoot:root];
}

static NSArray *IWSSlideNodes(id root)
{
    return [[[root show] slideTree] slideNodes];
}

// The scripting object for a node of the slide tree or of the theme.
static id IWSSlideProxy(id node)
{
    if (!node) return nil;
    BOOL isMaster = [[node slide] isKindOfClass:NSClassFromString(@"KNMasterSlide")];
    Class class = NSClassFromString(isMaster ? @"KNMacScriptingMasterSlide" : @"KNMacScriptingSlide");
    return [class scriptingSlideWithNode:node container:IWSDocumentForRoot(IWSDocumentRoot(node))];
}

// The model object, a KNSlide or KNMasterSlide, of a scripting slide.
static id IWSSlide(id proxy)
{
    return [[proxy slideNode] slide];
}

static char IWSItemProxyContainerKey;

// The scripting object for an item of a slide or of a group, with the most
// specific specifier ("shape 2 of slide 1" rather than "iWork item 5").
static id IWSItemProxy(id info)
{
    id parent = [info parentInfo], container = nil;
    if ([parent isKindOfClass:NSClassFromString(@"KNAbstractSlide")]) {
        container = IWSSlideProxy([parent slideNode]);
    } else if ([parent isKindOfClass:NSClassFromString(@"TSDGroupInfo")]) {
        container = IWSItemProxy(parent);
    }
    for (NSString *key in @[@"scriptAllShapes", @"scriptAllTextItems", @"scriptAllLines", @"scriptAllImages", @"scriptAllGroups", @"scriptAllMovies", @"scriptAllAudioClips", @"scriptAllCharts", @"scriptAllTables", @"scriptAllItems"]) {
        for (id proxy in [container valueForKey:key]) {
            if ([proxy info] != info) continue;
            // A proxy doesn't keep its container, and this one is new.
            objc_setAssociatedObject(proxy, &IWSItemProxyContainerKey, container, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return proxy;
        }
    }
    return nil;
}

// What a script gave where objects are wanted: specifiers, objects, or lists
// of either. An object that isn't there (an item deleted since the script
// got it, say) fails the command, which names it.
static void IWSCollectObjects(id value, NSMutableArray *objects)
{
    if ([value isKindOfClass:[NSAppleEventDescriptor class]]) {
        NSAppleEventDescriptor *descriptor = value;
        if ([descriptor descriptorType] == typeAEList) {
            for (NSInteger index = 1; index <= [descriptor numberOfItems]; index++) IWSCollectObjects([descriptor descriptorAtIndex:index], objects);
            return;
        }
        value = [NSScriptObjectSpecifier objectSpecifierWithDescriptor:descriptor];
    }
    if ([value isKindOfClass:[NSScriptObjectSpecifier class]]) {
        NSScriptObjectSpecifier *specifier = value;
        value = [specifier objectsByEvaluatingSpecifier];
        if (!value && [specifier evaluationErrorNumber] != NSNoSpecifierError) {
            // The object, or the first of its containers, that isn't there.
            NSAppleEventDescriptor *missing = [[specifier evaluationErrorSpecifier] ?: specifier descriptor];
            NSScriptCommand *command = [NSScriptCommand currentCommand];
            [command setScriptErrorNumber:[specifier evaluationErrorNumber] == NSInvalidIndexSpecifierError ? errAEIllegalIndex : errAENoSuchObject];
            [command setScriptErrorOffendingObjectDescriptor:missing];
            [command setScriptErrorString:nil];
            return;
        }
    }
    if ([value isKindOfClass:[NSArray class]]) {
        for (id element in value) IWSCollectObjects(element, objects);
    } else if (value && value != [NSNull null]) {
        [objects addObject:value];
    }
}

// Answers a command whose dictionary entry declares no result ("move",
// "duplicate") with references to the objects where they now are.
static void IWSReplyWithObjects(NSArray *objects)
{
    NSAppleEventDescriptor *list = [NSAppleEventDescriptor listDescriptor];
    for (id object in objects) {
        id specifier = [object isKindOfClass:[NSScriptObjectSpecifier class]] ? object : [object objectSpecifier];
        NSAppleEventDescriptor *descriptor = [specifier descriptor];
        if (descriptor) [list insertDescriptor:descriptor atIndex:0];
    }
    NSAppleEventDescriptor *reply = [[NSAppleEventManager sharedAppleEventManager] currentReplyAppleEvent];
    if ([list numberOfItems]) [reply setParamDescriptor:[list numberOfItems] == 1 ? [list descriptorAtIndex:1] : list forKeyword:keyDirectObject];
}

// A copy of a piece of data of the document (an image, say) in the app's
// temporary folder, under the name of the file it came from. It is written
// the first time it is asked for.
static NSURL *IWSFileForData(id data)
{
    static NSMutableDictionary *copies;
    if (!copies) copies = [NSMutableDictionary dictionary];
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

// The file a script named, as a file or as a path.
static NSURL *IWSFileURL(id value)
{
    if ([value isKindOfClass:[NSURL class]]) return value;
    if ([value isKindOfClass:[NSString class]] && [value hasPrefix:@"/"]) return [NSURL fileURLWithPath:value];
    return nil;
}

#pragma mark - The window

// Keynote edits master slides in a mode of the window, and the first time
// asks whether to. A script that changes an item of a master slide by one of
// iWork's own setters, which select the item first, would be left waiting for
// an answer to a sheet it can't see. For a script the window goes to the
// master slides without asking, and comes back when the command is done.
@interface IWSKeynoteWindowController : NSObject
@end

@implementation IWSKeynoteWindowController

- (void)p_showMasterSlidesWithAlert
{
    if (![NSScriptCommand currentCommand]) {
        ZKOrig(void);
        return;
    }
    [self p_setMasterSlidesVisible:YES];
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([[self uiLayout] isShowingMasterSlides]) [self p_setMasterSlidesVisible:NO];
    });
}

@end

#pragma mark - Slides

@interface IWSKeynoteSlide : NSObject
@end

@implementation IWSKeynoteSlide

// A slide names an item that is one of its placeholders as a property,
// whatever the item was reached by: "text item 1 of slide 1" came back as
// "every text item of slide 1". Only the two placeholder properties are.
- (id)objectSpecifierForInfoProxy:(id)proxy
{
    id identifier = [proxy containerIdentifier];
    if ([identifier isEqual:@"scriptingTitlePlaceholder"] || [identifier isEqual:@"scriptingBodyPlaceholder"]) return ZKOrig(id, proxy);
    IMP inherited = class_getMethodImplementation(NSClassFromString(@"TMAScriptDrawableContainerInfoProxy"), _cmd);
    return ((id (*)(id, SEL, id))inherited)(self, _cmd, proxy);
}

// The title and body of a slide are text items among its items, and iWork
// answered for them as shapes when they were reached as its default title
// item and default body item: one object, of two classes.
static id IWSPlaceholderProxy(id slideProxy, id proxy, NSString *identifier)
{
    Class textItemClass = NSClassFromString(@"TMAScriptTextInfoProxy");
    if (![proxy info] || [proxy isKindOfClass:textItemClass]) return proxy;
    return [[textItemClass alloc] initWithInfo:[proxy info] inContainer:slideProxy withContainerIdentifier:identifier];
}

- (id)scriptingTitlePlaceholder
{
    return IWSPlaceholderProxy(self, ZKOrig(id), @"scriptingTitlePlaceholder");
}

- (id)scriptingBodyPlaceholder
{
    return IWSPlaceholderProxy(self, ZKOrig(id), @"scriptingBodyPlaceholder");
}

// The comments of a slide are its "comment" elements, not shapes.
- (NSArray *)childInfos
{
    NSArray *infos = ZKOrig(NSArray *);
    Class commentClass = NSClassFromString(@"TSWPCommentInfo");
    NSIndexSet *comments = [infos indexesOfObjectsPassingTest:^BOOL(id info, NSUInteger index, BOOL *stop) {
        return [info isKindOfClass:commentClass];
    }];
    if ([comments count] == 0) return infos;
    NSMutableArray *others = [infos mutableCopy];
    [others removeObjectsAtIndexes:comments];
    return others;
}

#pragma mark Outline

- (NSInteger)scriptIndentLevel
{
    return IWSIsSlideProxy(self) ? [(id <KNSlideNode>)[self slideNode] depth] : 1;
}

// The navigator's Tab and Shift-Tab: the slide goes in or out with the
// slides indented under it. A slide can be one level deeper than the slide
// before it, no more.
- (void)setScriptIndentLevel:(NSInteger)level
{
    id node = [self slideNode], root = IWSDocumentRoot(node);
    NSArray *nodes = IWSSlideNodes(root);
    NSUInteger index = [nodes indexOfObjectIdenticalTo:node];
    id editor = [IWSWindowController(root) slideTreeEditor];
    if (index == NSNotFound || !editor) {
        IWSFail(errAEEventFailed, @"The indent level of this slide can’t be changed.");
        return;
    }
    NSInteger maximum = index == 0 ? 1 : [(id <KNSlideNode>)nodes[index - 1] depth] + 1;
    maximum = MIN(maximum, (NSInteger)[NSClassFromString(@"KNSlideTreeEditor") defaultMaxSlideDepth]);
    if (level < 1 || level > maximum) {
        IWSFail(errAECoercionFail, @"The indent level of this slide can be from 1 to %ld.", (long)maximum);
        return;
    }
    if (level == [self scriptIndentLevel]) return;
    id command = [editor commandToMoveSlideNodesAtIndexes:[NSIndexSet indexSetWithIndex:index] primaryIndex:index toIndex:index targetDepth:level ignoreCollapsedState:YES separateChildrenFromExpandedParents:NO commandSelectionBehavior:NULL];
    if (command) IWSEnqueue(root, command);
}

// The disclosure triangle of the navigator. A collapsed slide hides the
// slides indented under it there, and takes them with it when it is moved.
- (id)scriptCollapsed
{
    return IWSIsSlideProxy(self) ? @([[self slideNode] isCollapsed]) : nil;
}

- (void)setScriptCollapsed:(id)value
{
    id node = [self slideNode];
    id editor = [IWSWindowController(IWSDocumentRoot(node)) slideTreeEditor];
    if (![value isKindOfClass:[NSNumber class]]) {
        IWSFail(errAECoercionFail, @"Collapsed is true or false.");
        return;
    }
    BOOL flag = [value boolValue];
    if (!IWSIsSlideProxy(self) || ![node hasChildren]) {
        IWSFail(errAEEventFailed, @"Only a slide with slides indented under it can be collapsed.");
        return;
    }
    if (!editor) {
        IWSFail(errAEEventFailed, @"The slide can be collapsed in the window of its document.");
        return;
    }
    if (flag != [node isCollapsed]) [editor setCollapsedPropertyTo:flag onSlideNodes:@[node] includeDescendants:NO];
}

- (BOOL)scriptSlideNumberShowing
{
    return [IWSSlide(self) isSlideNumberVisible];
}

// As the Slide Number checkbox of the Format inspector does.
- (void)setScriptSlideNumberShowing:(BOOL)flag
{
    id slide = IWSSlide(self);
    if (flag == [slide isSlideNumberVisible]) return;
    id command = [slide commandToChangePlaceholderProperty:@"slideNumberVisible" oldValue:@(!flag) newValue:@(flag)];
    if (command) IWSEnqueue(IWSDocumentRoot(slide), command);
}

#pragma mark Guides

// The alignment guides of a slide or master slide, those dragged out of the
// rulers (Slide > Copy Guides and Paste Guides, View > Guides > Clear All
// Guides on Slide): a horizontal guide is some distance down from the top of
// the slide, a vertical one some distance from its left.
enum { IWSHorizontalGuide = 0, IWSVerticalGuide = 1 };

// What TSDGuideCommand does with the guides it is given.
enum { IWSGuideAdded = 1, IWSGuideRemoved = 3 };

static NSArray *IWSGuides(id slide, int type)
{
    NSMutableArray *guides = [NSMutableArray array];
    for (id guide in [[slide userDefinedGuideStorage] guides]) {
        if ([guide guideType] == type) [guides addObject:guide];
    }
    return guides;
}

static NSArray *IWSGuidePositions(id proxy, int type)
{
    NSMutableArray *positions = [NSMutableArray array];
    for (id guide in IWSGuides(IWSSlide(proxy), type)) [positions addObject:@([(id <TSDUserDefinedGuide>)guide position])];
    return [positions sortedArrayUsingSelector:@selector(compare:)];
}

// The guides of the other direction stay as they are. Those that are at the
// positions given stay too; the others go, and the missing ones are added,
// in one step for Undo.
static void IWSSetGuidePositions(id proxy, id value, int type)
{
    id slide = IWSSlide(proxy), storage = [slide userDefinedGuideStorage], root = IWSDocumentRoot(slide);
    NSMutableArray *wanted = [NSMutableArray array];
    for (id position in [value isKindOfClass:[NSArray class]] ? value : @[value ?: [NSNull null]]) {
        if (![position isKindOfClass:[NSNumber class]]) {
            IWSFail(errAECoercionFail, @"The %@ guides of a slide are a list of distances in points: {120, 453}.", type == IWSHorizontalGuide ? @"horizontal" : @"vertical");
            return;
        }
        [wanted addObject:position];
    }
    if (!storage) {
        IWSFail(errAEEventFailed, @"This slide can’t have guides.");
        return;
    }
    NSMutableArray *removed = [NSMutableArray array];
    for (id guide in IWSGuides(slide, type)) {
        NSUInteger index = [wanted indexOfObjectPassingTest:^BOOL(NSNumber *position, NSUInteger index, BOOL *stop) {
            return fabs([position doubleValue] - [(id <TSDUserDefinedGuide>)guide position]) < 0.001;
        }];
        if (index == NSNotFound) [removed addObject:guide];
        else [wanted removeObjectAtIndex:index];
    }
    Class commandClass = NSClassFromString(@"TSDGuideCommand"), guideClass = NSClassFromString(@"TSDUserDefinedGuide");
    NSMutableSet *added = [NSMutableSet set];
    IWSPerformGrouped(root, ^{
        for (id guide in removed) {
            IWSEnqueue(root, [[commandClass alloc] initWithGuideStorage:nil oldStorage:storage mode:IWSGuideRemoved oldGuide:guide newGuide:nil]);
        }
        for (NSNumber *position in wanted) {
            if ([added containsObject:position]) continue;
            [added addObject:position];
            id guide = [[guideClass alloc] initWithPosition:[position doubleValue] type:type];
            IWSEnqueue(root, [[commandClass alloc] initWithGuideStorage:storage oldStorage:storage mode:IWSGuideAdded oldGuide:nil newGuide:guide]);
        }
    });
}

- (NSArray *)scriptHorizontalGuides { return IWSGuidePositions(self, IWSHorizontalGuide); }
- (NSArray *)scriptVerticalGuides { return IWSGuidePositions(self, IWSVerticalGuide); }
- (void)setScriptHorizontalGuides:(id)positions { IWSSetGuidePositions(self, positions, IWSHorizontalGuide); }
- (void)setScriptVerticalGuides:(id)positions { IWSSetGuidePositions(self, positions, IWSVerticalGuide); }

- (id)handleReapplyMasterScriptCommand:(NSScriptCommand *)command
{
    return [command performDefaultImplementation];
}

#pragma mark Background

// The background of a slide is the fill of its style. A slide without one
// of its own has its master's.

static id IWSSlideFill(id proxy)
{
    return IWSNilForNull([IWSSlide(proxy) backgroundFill]);
}

// No fill, for a slide, is to have the background of its master again.
static void IWSSetSlideFill(id proxy, id fill)
{
    id slide = IWSSlide(proxy);
    if (!fill && [slide respondsToSelector:@selector(master)]) fill = [[slide master] backgroundFill];
    id command = [slide commandToChangeBackgroundFillTo:fill ?: [NSNull null]];
    if (command) IWSEnqueue(IWSDocumentRoot(slide), command);
}

static id IWSSlideGradient(id proxy)
{
    id fill = IWSSlideFill(proxy);
    return [fill isKindOfClass:NSClassFromString(@"TSDGradient")] ? fill : nil;
}

// The slide's gradient to change. A background that isn't a gradient becomes
// one that runs from top to bottom, from and to the colour it had (or white);
// a gradient with free end points becomes a linear one at the same angle.
static id IWSMutableSlideGradient(id proxy)
{
    id gradient = IWSSlideGradient(proxy);
    Class angleGradient = NSClassFromString(@"TSDAngleGradient");
    if ([gradient isKindOfClass:angleGradient]) return [gradient mutableCopy];
    if (gradient) {
        return [[angleGradient alloc] initWithGradientStops:[gradient gradientStops] type:[gradient gradientType] opacity:[(id <TSDGradient>)gradient opacity] angle:[gradient gradientAngleInDegrees] * M_PI / 180];
    }
    id fill = IWSSlideFill(proxy);
    id color = [fill isKindOfClass:NSClassFromString(@"TSDColorFill")] ? [fill color] : IWSModelColor([NSColor whiteColor]);
    return [[angleGradient alloc] initWithStartColor:color endColor:color type:0 angle:M_PI_2];
}

static id IWSOpaqueModelColor(NSColor *color)
{
    return IWSModelColor([color colorWithAlphaComponent:1.0]);
}

// The kinds of fill of iWork's own "background fill type" of shapes.
- (long long)scriptBackgroundFillType
{
    return [NSClassFromString(@"TMAFillInspectorUtilities") fillTypeForFill:IWSSlideFill(self)];
}

- (id)scriptFillColor
{
    id fill = IWSSlideFill(self);
    return [fill isKindOfClass:NSClassFromString(@"TSDColorFill")] ? [IWSColorFromModel([fill color]) colorWithAlphaComponent:1.0] : nil;
}

- (void)setScriptFillColor:(id)color
{
    if (!IWSNilForNull(color)) {
        IWSSetSlideFill(self, nil);
    } else if (![color isKindOfClass:[NSColor class]]) {
        IWSFail(errAECoercionFail, @"Fill color must be a color or missing value.");
    } else {
        IWSSetSlideFill(self, [NSClassFromString(@"TSDColorFill") colorWithColor:IWSOpaqueModelColor(color)]);
    }
}

- (id)scriptGradientStartColor { return [IWSColorFromModel([IWSSlideGradient(self) firstColor]) colorWithAlphaComponent:1.0]; }
- (id)scriptGradientEndColor { return [IWSColorFromModel([IWSSlideGradient(self) lastColor]) colorWithAlphaComponent:1.0]; }

- (id)scriptGradientAngle
{
    id gradient = IWSSlideGradient(self);
    if (!gradient) return nil;
    double degrees = fmod([gradient gradientAngleInDegrees], 360);
    return @(round((degrees < 0 ? degrees + 360 : degrees) * 100) / 100);
}

- (void)setScriptGradientStartColor:(id)color
{
    if (![color isKindOfClass:[NSColor class]]) { IWSFail(errAECoercionFail, @"Start color must be a color."); return; }
    id gradient = IWSMutableSlideGradient(self);
    [gradient setFirstColor:IWSOpaqueModelColor(color)];
    IWSSetSlideFill(self, gradient);
}

- (void)setScriptGradientEndColor:(id)color
{
    if (![color isKindOfClass:[NSColor class]]) { IWSFail(errAECoercionFail, @"End color must be a color."); return; }
    id gradient = IWSMutableSlideGradient(self);
    [gradient setLastColor:IWSOpaqueModelColor(color)];
    IWSSetSlideFill(self, gradient);
}

- (void)setScriptGradientAngle:(id)angle
{
    if (![angle isKindOfClass:[NSNumber class]] || [angle doubleValue] < 0 || [angle doubleValue] > 360) {
        IWSFail(errAEEventFailed, @"Color angle must be a number of degrees between 0 and 360.");
        return;
    }
    id gradient = IWSMutableSlideGradient(self);
    [gradient setGradientAngle:[angle doubleValue] * M_PI / 180];
    IWSSetSlideFill(self, gradient);
}

- (id)scriptFillImage
{
    id fill = IWSSlideFill(self);
    return [fill isKindOfClass:NSClassFromString(@"TSDImageFill")] ? IWSFileForData([fill imageData]) : nil;
}

- (void)setScriptFillImage:(id)file
{
    if (!IWSNilForNull(file)) {
        if ([IWSSlideFill(self) isKindOfClass:NSClassFromString(@"TSDImageFill")]) IWSSetSlideFill(self, nil);
        return;
    }
    NSURL *url = IWSFileURL(file);
    if (!url) { IWSFail(errAECoercionFail, @"Fill image must be a file or missing value."); return; }
    id data = [NSImageRep imageRepClassForType:[[NSWorkspace sharedWorkspace] typeOfFile:[url path] error:NULL] ?: @""] ? [NSClassFromString(@"TSPData") dataFromURL:url context:[IWSSlide(self) context]] : nil;
    if (!data) { IWSFail(errAEEventFailed, @"The file “%@” isn’t an image that can be read.", [url lastPathComponent]); return; }
    IWSSetSlideFill(self, [[NSClassFromString(@"TSDImageFill") alloc] initWithImageData:data technique:IWSImageFillScaleToFill tintColor:nil size:CGSizeZero originalImageData:nil]);
}

@end

// Whether a slide has presenter notes is kept in its node, for the slide
// navigator's mark and for the exporters and printing, which leave out the
// notes of a slide that hasn't any. Keynote sets it as the notes are typed,
// outside the undo history, and so is it set here.
static void IWSUpdateHasNote(id node)
{
    id slide = [node slide];
    if (![slide isKindOfClass:NSClassFromString(@"KNSlide")]) return;
    BOOL hasNote = [[[slide note] containedStorage] length] > 0;
    if (hasNote == [node hasNote]) return;
    id command = [[NSClassFromString(@"KNCommandSlideNodeSetProperty") alloc] initWithSlideNode:node property:@"KNSlideNodeHasNoteProperty" value:@(hasNote)];
    if ([command process]) [command commit];
}

// The notes of a slide changed a word or a paragraph at a time, by a script
// or by Undo, set the flag as typing in the notes pane does: Keynote's pane
// sets it as it sees the text change, and sees only the notes it shows.
@interface IWSKeynoteNoteStorage : NSObject
@end

@implementation IWSKeynoteNoteStorage

- (void)p_didChangeRange:(NSRange)range delta:(long long)delta broadcastKind:(int)kind
{
    ZKOrig(void, range, delta, kind);
    id note = [self parentInfo];
    if (![note isKindOfClass:NSClassFromString(@"KNNoteInfo")]) return;
    id slide = [note parentInfo];
    if ([slide respondsToSelector:@selector(slideNode)]) IWSUpdateHasNote([slide slideNode]);
}

@end

@interface IWSKeynoteScriptingSlide : NSObject
@end

@implementation IWSKeynoteScriptingSlide

// The dictionary has it as the index of the slide in the document, the n of
// "slide n". iWork answered with the number the slide shows: none (-1) for a
// skipped slide, and one less for each skipped slide before it.
- (NSUInteger)slideNumber
{
    id node = [self slideNode];
    NSUInteger index = [IWSSlideNodes(IWSDocumentRoot(node)) indexOfObjectIdenticalTo:node];
    return index == NSNotFound ? 0 : index + 1;
}

// Keynote sets the duration, delay and start of a transition when they differ
// from those of the transition the slide has, and then the new effect brings
// its own: a duration of 1 second given with Dissolve, the duration of a slide
// without a transition, gave Dissolve's 1.5. The effect is set first.
- (void)setTransitionProperties:(NSDictionary *)properties
{
    id effect = [properties isKindOfClass:[NSDictionary class]] ? properties[@"KNTransitionEffectName"] : nil;
    if (!effect || [properties count] == 1) {
        ZKOrig(void, properties);
        return;
    }
    ZKOrig(void, @{@"KNTransitionEffectName": effect});
    NSMutableDictionary *others = [properties mutableCopy];
    [others removeObjectForKey:@"KNTransitionEffectName"];
    if ([[NSScriptCommand currentCommand] scriptErrorNumber] == noErr) ZKOrig(void, others);
}

@end

// A master slide answers for the properties of a slide that it doesn't
// have, so that its "properties" can be read.
@interface IWSKeynoteMasterSlide : NSObject
@end

@implementation IWSKeynoteMasterSlide

- (BOOL)skipped { return NO; }
- (NSUInteger)slideNumber { return 0; }
- (id)transitionProperties { return nil; }
- (id)scriptTransitionDirection { return nil; }
- (id)scriptTransitionColor { return nil; }
- (id)scriptTransitionBounce { return nil; }
- (id)scriptTwistiness { return nil; }
- (id)scriptFadeUnmatchedObjects { return nil; }
- (id)scriptTextMatching { return nil; }
- (id)scriptTransitionAcceleration { return nil; }
- (id)presenterNotes { return nil; }
- (id)master { return nil; }

- (void)setName:(NSString *)name
{
    id master = IWSSlide(self), root = IWSDocumentRoot(master);
    if (![name isKindOfClass:[NSString class]] || [name length] == 0) {
        IWSFail(errAECoercionFail, @"The name of a master slide can’t be empty.");
    } else if ([name isEqualToString:[master name]]) {
        return;
    } else if ([[root theme] containsMasterWithName:name]) {
        IWSFail(errAEEventFailed, @"There is already a master slide named “%@”.", name);
    } else {
        IWSEnqueue(root, [[NSClassFromString(@"KNCommandMasterRename") alloc] initWithMasterSlide:master masterName:name]);
    }
}

// The Master Slide Layout inspector has, besides Title, Body and Slide
// Number, an Object Placeholder checkbox: the master's object placeholder,
// which its slides show for something to be put in. Its "Allow objects on
// slide to layer with master" lets the items of the slides go behind those
// of the master.
- (BOOL)scriptObjectPlaceholderShowing
{
    return [IWSSlide(self) isObjectVisible];
}

- (void)setScriptObjectPlaceholderShowing:(BOOL)flag
{
    id master = IWSSlide(self);
    if (flag == [master isObjectVisible]) return;
    id command = [master commandToChangePlaceholderProperty:@"objectVisible" oldValue:@(!flag) newValue:@(flag)];
    if (command) IWSEnqueue(IWSDocumentRoot(master), command);
}

- (BOOL)scriptLayeringAllowed
{
    return [IWSSlide(self) slideObjectsLayerWithMaster];
}

- (void)setScriptLayeringAllowed:(BOOL)flag
{
    id master = IWSSlide(self);
    if (flag == [master slideObjectsLayerWithMaster]) return;
    id command = [master commandToChangeSlideObjectsLayersWithMastersTo:@(flag)];
    if (command) IWSEnqueue(IWSDocumentRoot(master), command);
}

@end

#pragma mark - Reapply master

// reapply master slide 2: Format > Reapply Master to Slide, which puts the
// placeholders of a slide back where its master slide has them, with the
// master's look, as the slide had them when it was made. Given items of a
// slide, Reapply Master to Selection, for those items only. All the slides
// or items given are one step for Undo.
@interface IWSReapplyMasterCommand : NSScriptCommand
@end

@implementation IWSReapplyMasterCommand

// The slides and items are taken together, where Cocoa would send the
// command to each of them in turn.
- (id)executeCommand
{
    return [self performDefaultImplementation];
}

- (id)performDefaultImplementation
{
    NSMutableArray *objects = [NSMutableArray array];
    IWSCollectObjects([self evaluatedReceivers], objects);
    if (![objects count]) IWSCollectObjects([self directParameter], objects);
    if ([self scriptErrorNumber] != noErr) return nil;
    if (![objects count]) return IWSFail(errAEParamMissed, @"Give the slides, or the items of a slide, to reapply the master slide to: reapply master slide 2.");
    NSMutableSet *nodes = [NSMutableSet set], *infos = [NSMutableSet set];
    id root = nil, slideOfItems = nil;
    for (id object in objects) {
        if (IWSIsMasterProxy(object)) return IWSFail(errAEEventFailed, @"A master slide has no master slide to reapply.");
        id model = IWSIsSlideProxy(object) ? [object slideNode] : [object respondsToSelector:@selector(info)] ? [object info] : nil;
        if (!model) return IWSFail(errAEEventFailed, @"A master slide is reapplied to slides, or to items of a slide.");
        if (root && IWSDocumentRoot(model) != root) return IWSFail(errAEEventFailed, @"The slides must be in one document.");
        root = IWSDocumentRoot(model);
        if (IWSIsSlideProxy(object)) {
            [nodes addObject:model];
            continue;
        }
        id parent = [model parentInfo];
        if (![parent isKindOfClass:NSClassFromString(@"KNSlide")]) return IWSFail(errAEEventFailed, @"A master slide is reapplied to items of a slide that aren’t in a group (or to the slide).");
        if (slideOfItems && parent != slideOfItems) return IWSFail(errAEEventFailed, @"The items must be on one slide.");
        slideOfItems = parent;
        [infos addObject:model];
    }
    Class commandClass = NSClassFromString(@"KNCommandSlideReapplyMaster");
    IWSPerformGrouped(root, ^{
        if ([nodes count]) IWSEnqueue(root, [[commandClass alloc] initWithContext:[root context] slideNodes:nodes]);
        if ([infos count]) {
            id selection = [[NSClassFromString(@"KNCanvasSelection") alloc] initWithInfos:infos andContainer:slideOfItems];
            IWSEnqueue(root, [[commandClass alloc] initWithContext:[root context] selection:selection]);
        }
    });
    return nil;
}

@end

// The slides the navigator has rows for: all but those under a collapsed one.
static NSArray *IWSVisibleSlideNodes(NSArray *nodes)
{
    NSMutableArray *visible = [NSMutableArray array];
    NSUInteger hiddenBelow = NSUIntegerMax;
    for (id node in nodes) {
        NSUInteger depth = [(id <KNSlideNode>)node depth];
        if (depth > hiddenBelow) continue;
        hiddenBelow = [node isCollapsed] ? depth : NSUIntegerMax;
        [visible addObject:node];
    }
    return visible;
}

// Moves slides so that the first of them ends up before the slide that is
// now at an index (the count of the slides, for the end), at a level of the
// outline, as dragging them in the navigator does: a collapsed slide takes
// the slides indented under it along; the slides under one that isn't stay
// where they are. The navigator counts its rows, which collapsed
// slides hide; a slide that has no row, or that is put among slides that
// have none, goes alone.
static BOOL IWSMoveSlideNodes(id root, NSArray *moving, NSUInteger index, NSUInteger depth)
{
    NSArray *nodes = IWSSlideNodes(root), *rows = IWSVisibleSlideNodes(nodes);
    id editor = [IWSWindowController(root) slideTreeEditor];
    index = MIN(index, [nodes count]);
    NSUInteger row = index < [nodes count] ? [rows indexOfObjectIdenticalTo:nodes[index]] : [rows count];
    NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet], *rowIndexes = [NSMutableIndexSet indexSet];
    for (id node in moving) {
        NSUInteger each = [nodes indexOfObjectIdenticalTo:node];
        if (each != NSNotFound) [indexes addIndex:each];
        each = [rows indexOfObjectIdenticalTo:node];
        if (each != NSNotFound) [rowIndexes addIndex:each];
    }
    if (!editor || [indexes count] != [moving count]) return NO;
    BOOL byRows = row != NSNotFound && [rowIndexes count] == [moving count];
    id command = byRows ?
        [editor commandToMoveSlideNodesAtIndexes:rowIndexes primaryIndex:[rowIndexes firstIndex] toIndex:row targetDepth:MAX(depth, (NSUInteger)1) ignoreCollapsedState:NO separateChildrenFromExpandedParents:YES commandSelectionBehavior:NULL] :
        [editor commandToMoveSlideNodesAtIndexes:indexes primaryIndex:[indexes firstIndex] toIndex:index targetDepth:MAX(depth, (NSUInteger)1) ignoreCollapsedState:YES separateChildrenFromExpandedParents:YES commandSelectionBehavior:NULL];
    if (command) IWSEnqueue(root, command);
    return YES;
}

#pragma mark - Builds

@interface IWSBuild : NSObject
@property (strong) id slide;    // the scripting object of its slide
@property (strong) id build;    // KNBuild
@end

// The builds of a slide in the order they are delivered.
static NSArray *IWSOrderedBuilds(id slideProxy)
{
    // The slide's own list in that order isn't brought up to date when a
    // step is moved in the build order.
    id slide = IWSSlide(slideProxy);
    if (![slide respondsToSelector:@selector(buildChunks)]) return @[];
    NSMutableArray *builds = [NSMutableArray array];
    for (id chunk in [slide buildChunks]) {
        if ([builds indexOfObjectIdenticalTo:[chunk build]] == NSNotFound) [builds addObject:[chunk build]];
    }
    return builds;
}

static IWSBuild *IWSBuildObject(id slideProxy, id build)
{
    IWSBuild *object = [[IWSBuild alloc] init];
    object.slide = slideProxy;
    object.build = build;
    return object;
}

// The effects the Animate inspector offers for an item, by the names it
// gives them: Build In, Build Out and Action each have their own.
static NSDictionary *IWSEffectsByName(id info, int type)
{
    NSMutableDictionary *effects = [NSMutableDictionary dictionary];
    for (id effect in [NSClassFromString(@"KNBuild") menuAnimationInfosForDrawableInfo:info animationType:type]) {
        NSString *name = [effect localizedNameForType:type];
        if (name) effects[name] = [effect effectIdentifier];
    }
    return effects;
}

static NSString *IWSEffectIdentifier(id info, int type, NSString *name)
{
    NSDictionary *effects = IWSEffectsByName(info, type);
    for (NSString *each in effects) {
        if ([each caseInsensitiveCompare:name] == NSOrderedSame) return effects[each];
    }
    NSArray *names = [[effects allKeys] sortedArrayUsingSelector:@selector(caseInsensitiveCompare:)];
    return IWSFail(errAECoercionFail, @"This item has no such effect as “%@”. Its effects of that kind are: %@.", name, [names componentsJoinedByString:@", "]);
}

// The index of a name in a list of names, whatever its case; NSNotFound.
static NSUInteger IWSIndexOfName(NSArray *names, id name)
{
    if (![name isKindOfClass:[NSString class]]) return NSNotFound;
    return [names indexOfObjectPassingTest:^BOOL(NSString *each, NSUInteger index, BOOL *stop) {
        return [each caseInsensitiveCompare:name] == NSOrderedSame;
    }];
}

// An effect describes its own options (Bounce, Text Delivery, …): each has a
// key, and a kind of control: a pop-up menu, whose titles and values are
// under IWSCustomOptionMenu, a checkbox, or a slider or stepper from a
// minimum to a maximum, which are under the next two keys after the kind.
// Builds and transitions have them alike.
enum { IWSCustomOptionKey = 1, IWSCustomOptionKind = 3, IWSCustomOptionMenu = 401 };
enum { IWSCustomOptionSliderKind = 100, IWSCustomOptionAngleKind = 200, IWSCustomOptionMenuKind = 400, IWSCustomOptionCheckboxKind = 500 };

static NSDictionary *IWSCustomOption(id animation, NSString *key)
{
    for (NSDictionary *each in [[animation animationInfo] customAttributes]) {
        if ([each[@(IWSCustomOptionKey)] isEqual:key]) return each;
    }
    return nil;
}

static id IWSCustomOptionRawValue(id animation, NSString *key)
{
    return [[(id <KNBuild>)animation attributes] valueForAttributeKey:key] ?: [[animation animationInfo] customAttributeDefaults][key];
}

static BOOL IWSCustomOptionIsReal(NSDictionary *option)
{
    int kind = [option[@(IWSCustomOptionKind)] intValue];
    return kind == IWSCustomOptionSliderKind || kind == IWSCustomOptionAngleKind;
}

// The value as a script sees it: the title of a menu's choice, a boolean,
// a number; nil if the effect hasn't the option.
static id IWSCustomOptionValue(id animation, NSString *key)
{
    NSDictionary *option = IWSCustomOption(animation, key);
    id value = IWSCustomOptionRawValue(animation, key);
    if (!option || !value) return nil;
    switch ([option[@(IWSCustomOptionKind)] intValue]) {
        case IWSCustomOptionMenuKind:
            return [[option[@(IWSCustomOptionMenu)] allKeysForObject:value] firstObject];
        case IWSCustomOptionCheckboxKind:
            return @([value boolValue]);
        default:
            return IWSCustomOptionIsReal(option) ? @([value doubleValue]) : @([value integerValue]);
    }
}

// The value a script gave as the model has it; nil, with the command
// failed, if it isn't one the option takes.
static id IWSCustomOptionModelValue(id animation, NSString *key, id value, NSString *name)
{
    NSDictionary *option = IWSCustomOption(animation, key);
    int kind = [option[@(IWSCustomOptionKind)] intValue];
    if (kind == IWSCustomOptionMenuKind) {
        NSDictionary *menu = option[@(IWSCustomOptionMenu)];
        NSArray *titles = [[menu allKeys] sortedArrayUsingComparator:^NSComparisonResult(id one, id other) {
            return [menu[one] compare:menu[other]];
        }];
        NSUInteger index = IWSIndexOfName(titles, value);
        if (index != NSNotFound) return menu[titles[index]];
        return IWSFail(errAECoercionFail, @"The %@ must be one of: %@.", name, [titles componentsJoinedByString:@", "]);
    }
    if (![value isKindOfClass:[NSNumber class]]) return IWSFail(errAECoercionFail, @"The %@ must be a %@.", name, kind == IWSCustomOptionCheckboxKind ? @"boolean" : @"number");
    if (kind == IWSCustomOptionCheckboxKind) return @([value boolValue]);
    double minimum = [option[@(kind + 1)] doubleValue], maximum = [option[@(kind + 2)] doubleValue];
    if (maximum > minimum && ([value doubleValue] < minimum || [value doubleValue] > maximum)) {
        return IWSFail(errAECoercionFail, @"The %@ must be from %g to %g.", name, minimum, maximum);
    }
    return IWSCustomOptionIsReal(option) ? @([value doubleValue]) : @([value integerValue]);
}

#pragma mark Steps

// A build delivered by bullet, by series and so on is played in steps, its
// chunks. Those that "Build from … to …" leaves out aren't played, and aren't
// in the Build Order list.
static NSArray *IWSActiveChunks(id build)
{
    NSArray *chunks = [build chunks];
    return [chunks objectsAtIndexes:[chunks indexesOfObjectsPassingTest:^BOOL(id chunk, NSUInteger index, BOOL *stop) {
        return [chunk isActive];
    }]];
}

// A step belongs to its build, and has no document of its own.
static id IWSChunkDocumentRoot(id chunk)
{
    return IWSDocumentRoot([chunk build]);
}

static const unsigned int IWSTriggerCodes[] = { IWSTriggerOnClick, 'bTcl', IWSTriggerWithPrevious, 'bTwp', IWSTriggerAfterPrevious, 'bTap' };

static FourCharCode IWSChunkTrigger(id chunk)
{
    return IWSCodeForValue(IWSTriggerCodes, 6, (int)[chunk eventTrigger]);
}

// The first step of a slide has none before it to start with; started
// "after previous build", it starts by itself after the slide's transition.
// A step can't start with the step before it of the same item.
static void IWSSetChunkTrigger(id chunk, FourCharCode code)
{
    NSUInteger trigger = IWSValueForCode(IWSTriggerCodes, 6, code);
    if (!chunk || trigger == [chunk eventTrigger]) return;
    if (![[chunk availableEventTriggers] containsObject:@(trigger)]) {
        IWSFail(errAEEventFailed, @"This build can’t start that way.");
        return;
    }
    IWSEnqueue(IWSChunkDocumentRoot(chunk), [chunk commandToSetReferentAndAutomaticFromEventTrigger:trigger]);
}

static void IWSSetChunkDelay(id chunk, double seconds)
{
    if (seconds < 0 || seconds > 60) {
        IWSFail(errAECoercionFail, @"The delay of a build is from 0 to 60 seconds.");
    } else if (chunk && seconds != [(id <KNBuild>)chunk delay]) {
        IWSEnqueue(IWSChunkDocumentRoot(chunk), [chunk commandToSetDelay:seconds]);
    }
}

@interface IWSBuildStep : NSObject
@property (strong) IWSBuild *build;
@property (strong) id chunk;    // KNBuildChunk
@end

static IWSBuildStep *IWSBuildStepObject(IWSBuild *build, id chunk)
{
    IWSBuildStep *step = [[IWSBuildStep alloc] init];
    step.build = build;
    step.chunk = chunk;
    return step;
}

@implementation IWSBuild

- (id)iwsDocumentRoot
{
    return IWSDocumentRoot(_build);
}

- (NSUInteger)hash
{
    return [_build hash];
}

- (BOOL)isEqual:(id)other
{
    return [other isKindOfClass:[IWSBuild class]] && [(IWSBuild *)other build] == _build;
}

- (NSScriptObjectSpecifier *)objectSpecifier
{
    NSUInteger index = [IWSOrderedBuilds(_slide) indexOfObjectIdenticalTo:_build];
    if (index == NSNotFound) return nil;
    NSScriptClassDescription *description = [NSScriptClassDescription classDescriptionForClass:[_slide class]];
    return [[NSIndexSpecifier alloc] initWithContainerClassDescription:description containerSpecifier:[_slide objectSpecifier] key:IWSBuildsKey index:index];
}

- (void)iws_enqueue:(id)command
{
    if (command) IWSEnqueue(IWSDocumentRoot(_build), command);
}

- (NSInteger)scriptIndex
{
    NSUInteger index = [IWSOrderedBuilds(_slide) indexOfObjectIdenticalTo:_build];
    return index == NSNotFound ? 0 : index + 1;
}

- (id)scriptTarget
{
    return IWSItemProxy([_build drawable]);
}

- (FourCharCode)scriptKind
{
    int type = [_build animationType];
    return type == IWSBuildIn ? 'bKin' : type == IWSBuildOut ? 'bKou' : 'bKac';
}

- (NSString *)scriptEffect
{
    return [_build localizedEffect] ?: @"";
}

- (void)setScriptEffect:(NSString *)name
{
    if (![name isKindOfClass:[NSString class]]) { IWSFail(errAECoercionFail, @"The effect of a build is the name of an effect."); return; }
    if ([name caseInsensitiveCompare:[self scriptEffect]] == NSOrderedSame) return;
    NSString *identifier = IWSEffectIdentifier([_build drawable], [_build animationType], name);
    if (identifier) [self iws_enqueue:[_build commandToSetEffect:identifier]];
}

- (double)scriptBuildDuration
{
    return [(id <KNBuild>)_build duration];
}

- (void)setScriptBuildDuration:(double)seconds
{
    if (![_build supportsDuration]) {
        IWSFail(errAEEventFailed, @"The duration of this effect can’t be changed.");
    } else if (seconds < 0 || seconds > 60) {
        IWSFail(errAECoercionFail, @"The duration of a build is from 0 to 60 seconds.");
    } else {
        [self iws_enqueue:[_build commandToSetDuration:seconds]];
    }
}

// The start and delay of a build are those of its first step; the steps
// after it have their own.
- (id)iws_firstStep
{
    return [IWSActiveChunks(_build) firstObject] ?: [_build firstChunk];
}

- (double)scriptBuildDelay
{
    return [(id <KNBuild>)[self iws_firstStep] delay];
}

- (void)setScriptBuildDelay:(double)seconds
{
    IWSSetChunkDelay([self iws_firstStep], seconds);
}

- (FourCharCode)scriptTrigger
{
    return IWSChunkTrigger([self iws_firstStep]);
}

- (void)setScriptTrigger:(FourCharCode)code
{
    IWSSetChunkTrigger([self iws_firstStep], code);
}

// The ways a build can be delivered (All at Once, By Bullet, By Row, …)
// depend on the item. The model has names of its own for them, which are
// taken too.
- (NSString *)scriptDelivery
{
    NSArray *names = [_build deliveriesLocalized:NO], *localized = [_build deliveriesLocalized:YES];
    NSUInteger index = [names indexOfObject:[_build delivery] ?: @""];
    return index < [localized count] ? localized[index] : ([_build delivery] ?: @"");
}

- (void)setScriptDelivery:(NSString *)name
{
    NSArray *names = [_build deliveriesLocalized:NO], *localized = [_build deliveriesLocalized:YES];
    if (![name isKindOfClass:[NSString class]]) { IWSFail(errAECoercionFail, @"The delivery of a build is the name of one."); return; }
    for (NSUInteger index = 0; index < [names count]; index++) {
        BOOL matches = [name caseInsensitiveCompare:names[index]] == NSOrderedSame
            || (index < [localized count] && [name caseInsensitiveCompare:localized[index]] == NSOrderedSame);
        if (!matches) continue;
        if (![names[index] isEqualToString:[_build delivery]]) [self iws_enqueue:[_build commandToSetDelivery:names[index]]];
        return;
    }
    IWSFail(errAECoercionFail, @"This build can’t be delivered “%@”. It can be delivered: %@.", name, [localized componentsJoinedByString:@", "]);
}

#pragma mark Options of the effect

// The controls the Animate inspector shows for a build are those of the
// attributes the build calls inspectable; nothing else applies to its effect.
- (BOOL)iws_has:(NSString *)attribute
{
    return [[_build inspectableAttributes] containsObject:attribute];
}

- (id)iws_noSuchOption:(NSString *)option
{
    return IWSFail(errAEEventFailed, @"The effect “%@” has no %@.", [self scriptEffect], option);
}

// The effect's own options: Bounce, Text Delivery and the like.
- (id)iws_option:(NSString *)key
{
    return [self iws_has:key] ? IWSCustomOptionValue(_build, key) : nil;
}

- (id)scriptTextDelivery { return [self iws_option:IWSTextDeliveryAttribute]; }
- (id)scriptTextDeliveryOrder { return [self iws_option:IWSTextOrderAttribute]; }
- (id)scriptBounce { return [self iws_option:IWSBounceAttribute]; }
- (id)scriptDecay { return [self iws_option:IWSDecayAttribute]; }
- (id)scriptRepetitions { return [self iws_option:IWSRepeatCountAttribute]; }
- (id)scriptIntensity { return [self iws_option:IWSIntensityAttribute]; }

- (void)iws_setOption:(NSString *)key to:(id)value name:(NSString *)option
{
    if ([key isEqualToString:IWSTextOrderAttribute] && IWSCustomOption(_build, key) && ![self iws_has:key]) {
        IWSFail(errAEEventFailed, @"Only text delivered by word or by character has a text delivery order.");
        return;
    }
    if (![self iws_has:key] || !IWSCustomOption(_build, key)) { [self iws_noSuchOption:option]; return; }
    id modelValue = IWSCustomOptionModelValue(_build, key, value, option);
    if (modelValue && ![modelValue isEqual:IWSCustomOptionRawValue(_build, key)]) [self iws_enqueue:[_build commandToSetValue:modelValue forCustomAttributeKey:key]];
}

- (void)setScriptTextDelivery:(id)value { [self iws_setOption:IWSTextDeliveryAttribute to:value name:@"text delivery"]; }
- (void)setScriptTextDeliveryOrder:(id)value { [self iws_setOption:IWSTextOrderAttribute to:value name:@"text delivery order"]; }
- (void)setScriptBounce:(id)value { [self iws_setOption:IWSBounceAttribute to:value name:@"bounce"]; }
- (void)setScriptDecay:(id)value { [self iws_setOption:IWSDecayAttribute to:value name:@"decay"]; }
- (void)setScriptRepetitions:(id)value { [self iws_setOption:IWSRepeatCountAttribute to:value name:@"repetitions"]; }
- (void)setScriptIntensity:(id)value { [self iws_setOption:IWSIntensityAttribute to:value name:@"intensity"]; }

// The direction of an effect that comes from a side, or that a Rotate action
// turns in, by the name the inspector's menu gives it.
- (NSArray *)iws_directions:(NSArray **)names
{
    Class menuClass = NSClassFromString(@"KNAnimationPluginMenu");
    if ([self iws_has:IWSRotationDirectionAttribute]) {
        NSArray *directions = @[@(IWSDirectionClockwise), @(IWSDirectionCounterclockwise)];
        *names = @[[menuClass localizedStringForDirection:IWSDirectionClockwise shortVersion:NO], [menuClass localizedStringForDirection:IWSDirectionCounterclockwise shortVersion:NO]];
        return directions;
    }
    id menu = [self iws_has:IWSDirectionAttribute] ? [_build directionMenu] : nil;
    *names = [menu localizedDirections];
    return [menu directions];
}

- (NSString *)scriptDirection
{
    NSArray *names = nil, *directions = [self iws_directions:&names];
    NSUInteger direction = [self iws_has:IWSRotationDirectionAttribute] ? [_build actionRotationDirection] : [_build direction];
    NSUInteger index = [directions indexOfObject:@(direction)];
    return index < [names count] ? names[index] : nil;
}

- (void)setScriptDirection:(id)name
{
    NSArray *names = nil, *directions = [self iws_directions:&names];
    if (![directions count]) { [self iws_noSuchOption:@"direction"]; return; }
    NSUInteger index = IWSIndexOfName(names, name);
    if (index == NSNotFound) {
        IWSFail(errAECoercionFail, @"The effect “%@” has no direction “%@”. Its directions are: %@.", [self scriptEffect], name, [names componentsJoinedByString:@", "]);
        return;
    }
    if ([name isEqual:[self scriptDirection]]) return;
    NSUInteger direction = [directions[index] unsignedIntegerValue];
    [self iws_enqueue:[self iws_has:IWSRotationDirectionAttribute] ? [_build commandToSetActionRotationDirection:direction] : [_build commandToSetDirection:direction]];
}

// The Acceleration menu of the Move, Rotate, Scale and Opacity actions.
static NSArray *IWSAccelerationNames(void)
{
    return @[@"None", @"Ease In", @"Ease Out", @"Ease Both"];
}

- (id)scriptAcceleration
{
    NSUInteger acceleration = [_build actionAcceleration];
    return [self iws_has:IWSAccelerationAttribute] && acceleration < [IWSAccelerationNames() count] ? IWSAccelerationNames()[acceleration] : nil;
}

- (void)setScriptAcceleration:(id)name
{
    if (![self iws_has:IWSAccelerationAttribute]) { [self iws_noSuchOption:@"acceleration"]; return; }
    NSUInteger index = IWSIndexOfName(IWSAccelerationNames(), name);
    if (index == NSNotFound) {
        IWSFail(errAECoercionFail, @"The acceleration of an action is one of: %@.", [IWSAccelerationNames() componentsJoinedByString:@", "]);
    } else if (index != [_build actionAcceleration]) {
        [self iws_enqueue:[_build commandToSetActionAcceleration:index]];
    }
}

// The Scale action's size, and how far Pop and Pulse grow the item, both
// as percentages.
- (id)scriptBuildScale
{
    if ([self iws_has:IWSScaleAttribute]) return @(round([_build actionScale] * 1000) / 10);
    return [self iws_option:IWSPulseScaleAttribute];
}

- (void)setScriptBuildScale:(id)value
{
    if (![self iws_has:IWSScaleAttribute]) {
        [self iws_setOption:IWSPulseScaleAttribute to:value name:@"build scale"];
    } else if (![value isKindOfClass:[NSNumber class]] || [value doubleValue] < 1 || [value doubleValue] > 1000) {
        IWSFail(errAECoercionFail, @"The build scale of a Scale action is a percentage from 1 to 1000.");
    } else {
        [self iws_enqueue:[_build commandToSetActionScale:[value doubleValue] / 100]];
    }
}

- (id)scriptOpacity
{
    return [self iws_has:IWSOpacityAttribute] ? @([_build actionOpacity]) : nil;
}

- (void)setScriptOpacity:(id)value
{
    if (![self iws_has:IWSOpacityAttribute]) {
        [self iws_noSuchOption:@"opacity"];
    } else if (![value isKindOfClass:[NSNumber class]] || [value doubleValue] < 0 || [value doubleValue] > 100) {
        IWSFail(errAECoercionFail, @"Opacity must be a percentage between 0 and 100.");
    } else {
        [self iws_enqueue:[_build commandToSetActionOpacity:[value doubleValue]]];
    }
}

// How far a Rotate action turns the item, or a 3D chart turns as it builds.
- (id)scriptRotationAngle
{
    if (![self iws_has:IWSRotationAngleAttribute]) return [self iws_option:IWSChartRotationAttribute];
    return @([_build actionRotationAngle]);
}

// More than 360 degrees is more than one turn.
- (void)setScriptRotationAngle:(id)value
{
    if (![self iws_has:IWSRotationAngleAttribute]) {
        [self iws_setOption:IWSChartRotationAttribute to:value name:@"rotation angle"];
    } else if (![value isKindOfClass:[NSNumber class]] || [value doubleValue] < 0 || [value doubleValue] > 36000) {
        IWSFail(errAECoercionFail, @"The rotation angle of a Rotate action is a number of degrees from 0 to 36000.");
    } else {
        [self iws_enqueue:[_build commandToSetActionRotationAngle:[value doubleValue]]];
    }
}

// Where a Move action takes the item: the top left corner of the box around
// the item at the end of the move, which the canvas shows as a ghost of it.
- (BOOL)iws_getEndFrame:(CGRect *)frame
{
    id ghost = [self iws_has:IWSMotionPathAttribute] ? [_build ghostInfo] : nil;
    if (![ghost geometry]) return NO;
    *frame = [[[NSClassFromString(@"TSDLayoutGeometry") alloc] initWithInfoGeometry:[ghost geometry]] frame];
    return YES;
}

- (id)scriptEndPosition
{
    CGRect frame;
    return [self iws_getEndFrame:&frame] ? [NSClassFromString(@"TMAScriptUtilities") scriptValueForPoint:frame.origin] : nil;
}

- (void)setScriptEndPosition:(id)value
{
    CGRect frame;
    CGPoint position;
    if (![self iws_getEndFrame:&frame]) {
        [self iws_noSuchOption:@"end position"];
    } else if (![NSClassFromString(@"TMAScriptUtilities") getPoint:&position forScriptValue:value]) {
        IWSFail(errAECoercionFail, @"The end position of a Move action is a point.");
    } else {
        [self iws_enqueue:[_build commandToMoveActionMotionPathEndPointByDelta:CGPointMake(position.x - frame.origin.x, position.y - frame.origin.y)]];
    }
}

// The path of a Move action, which the canvas draws from the centre of the
// item to that of its ghost. The action keeps it starting at zero, from
// wherever the item is when the action starts.

// The points a path goes through: where each of its lines and curves ends.
static NSArray *IWSPathPoints(id path)
{
    NSMutableArray *points = [NSMutableArray array];
    for (NSInteger index = 0; index < [path elementCount]; index++) {
        NSPoint associated[3];
        NSBezierPathElement element = [path elementAtIndex:index associatedPoints:associated];
        if (element == NSClosePathBezierPathElement) continue;
        [points addObject:[NSValue valueWithPoint:associated[element == NSCurveToBezierPathElement ? 2 : 0]]];
    }
    return points;
}

// The path a shape or line draws, in slide coordinates, as Make Motion Path
// from Shape takes it.
static id IWSShapeMotionPath(id info)
{
    id path = [[NSClassFromString(@"TSDEditableBezierPathSource") editableBezierPathSourceWithPathSource:[info pathSource]] copy];
    [(id <TSDBezierPath>)path transformUsingAffineTransform:[info transformInRoot]];
    return path;
}

// A shape or line that a script gave for a path, or nil (and the command
// fails) if it gave something else.
static id IWSMotionPathShape(id value, id target)
{
    NSMutableArray *objects = [NSMutableArray array];
    IWSCollectObjects(value, objects);
    if ([[NSScriptCommand currentCommand] scriptErrorNumber] != noErr) return nil;
    id info = [objects count] == 1 && [objects[0] respondsToSelector:@selector(info)] ? [objects[0] info] : nil;
    id geometry = [info geometry], slide = info;
    while (slide && ![slide isKindOfClass:NSClassFromString(@"KNAbstractSlide")]) slide = [slide parentInfo];
    if (![info isKindOfClass:NSClassFromString(@"TSDShapeInfo")] || ![geometry widthValid] || ![geometry heightValid] || info == target || slide != [target parentInfo]) {
        return IWSFail(errAECoercionFail, @"The motion path of a Move action is a list of points, or a shape or line of its slide to take the path from.");
    }
    return info;
}

- (id)scriptMotionPath
{
    CGRect end;
    id path = [self iws_has:IWSMotionPathAttribute] ? [[_build actionMotionPathSource] bezierPath] : nil;
    if (!path || ![self iws_getEndFrame:&end]) return nil;
    NSArray *points = IWSPathPoints(path);
    if (![points count]) return nil;
    NSPoint last = [[points lastObject] pointValue];
    CGPoint start = CGPointMake(CGRectGetMidX(end) - last.x, CGRectGetMidY(end) - last.y);
    NSMutableArray *values = [NSMutableArray array];
    for (NSValue *point in points) {
        CGPoint each = CGPointMake(start.x + [point pointValue].x, start.y + [point pointValue].y);
        [values addObject:[NSClassFromString(@"TMAScriptUtilities") scriptValueForPoint:each]];
    }
    return values;
}

// Set to a list of points, the item moves along straight lines through
// them; set to a shape or line, along the path it draws, as Make Motion Path
// from Shape does. Either way the path is moved to start where the item is
// when the action starts, as the canvas does when the path is dragged.
- (void)setScriptMotionPath:(id)value
{
    if (![self iws_has:IWSMotionPathAttribute]) {
        [self iws_noSuchOption:@"motion path"];
        return;
    }
    NSMutableArray *points = [NSMutableArray array];
    for (id each in [value isKindOfClass:[NSArray class]] ? value : @[]) {
        CGPoint point;
        if (![NSClassFromString(@"TMAScriptUtilities") getPoint:&point forScriptValue:each]) {
            [points removeAllObjects];
            break;
        }
        [points addObject:[NSValue valueWithPoint:point]];
    }
    id source = nil;
    if ([points count] >= 2) {
        id path = [NSClassFromString(@"TSDBezierPath") bezierPath];
        NSPoint first = [points[0] pointValue];
        for (NSValue *point in points) {
            NSPoint relative = NSMakePoint([point pointValue].x - first.x, [point pointValue].y - first.y);
            if (point == points[0]) [path moveToPoint:relative];
            else [path lineToPoint:relative];
        }
        source = [NSClassFromString(@"TSDEditableBezierPathSource") editableBezierPathSourceWithPathSource:[NSClassFromString(@"TSDBezierPathSource") pathSourceWithBezierPath:path]];
    } else if ([value isKindOfClass:[NSArray class]] && [value count] && ![value[0] respondsToSelector:@selector(info)] && ![value[0] isKindOfClass:[NSScriptObjectSpecifier class]]) {
        IWSFail(errAECoercionFail, @"The motion path of a Move action goes through two or more points: {{100, 100}, {400, 300}}.");
        return;
    } else {
        id shape = IWSMotionPathShape(value, [_build drawable]);
        if (!shape) return;
        source = IWSShapeMotionPath(shape);
    }
    [self iws_enqueue:[_build commandToSetMotionPathSource:[source editableBezierPathStartingAtZero]]];
}

// "Build from … to …": the steps of a build delivered in several that are
// built, counted from the first; the others are on the slide from the start
// (those before) or to the end (those after).
- (id)scriptDeliveryStart
{
    return [self iws_has:IWSStartOffsetAttribute] ? @([_build startOffset] + 1) : nil;
}

- (id)scriptDeliveryEnd
{
    return [self iws_has:IWSStartOffsetAttribute] ? @([_build chunkCount] - [_build endOffset]) : nil;
}

- (void)setScriptDeliveryStart:(id)value
{
    NSInteger end = [[self scriptDeliveryEnd] integerValue];
    if (![self iws_has:IWSStartOffsetAttribute]) {
        IWSFail(errAEEventFailed, @"Only a build delivered in several steps has a delivery start.");
    } else if (![value isKindOfClass:[NSNumber class]] || [value integerValue] < 1 || [value integerValue] > end) {
        IWSFail(errAECoercionFail, @"The delivery start of this build is a step from 1 to %ld.", (long)end);
    } else if ([value integerValue] != [[self scriptDeliveryStart] integerValue]) {
        [self iws_enqueue:[_build commandToSetStartOffset:[value integerValue] - 1]];
    }
}

- (void)setScriptDeliveryEnd:(id)value
{
    NSInteger start = [[self scriptDeliveryStart] integerValue], count = [_build chunkCount];
    if (![self iws_has:IWSStartOffsetAttribute]) {
        IWSFail(errAEEventFailed, @"Only a build delivered in several steps has a delivery end.");
    } else if (![value isKindOfClass:[NSNumber class]] || [value integerValue] < start || [value integerValue] > count) {
        IWSFail(errAECoercionFail, @"The delivery end of this build is a step from %ld to %ld.", (long)start, (long)count);
    } else if ([value integerValue] != [[self scriptDeliveryEnd] integerValue]) {
        [self iws_enqueue:[_build commandToSetEndOffset:count - [value integerValue]]];
    }
}

#pragma mark Steps

- (NSArray *)scriptBuildSteps
{
    NSMutableArray *steps = [NSMutableArray array];
    for (id chunk in IWSActiveChunks(_build)) [steps addObject:IWSBuildStepObject(self, chunk)];
    return steps;
}

@end

@implementation IWSBuildStep

- (id)iwsDocumentRoot
{
    return IWSChunkDocumentRoot(_chunk);
}

- (NSUInteger)hash
{
    return [_chunk hash];
}

- (BOOL)isEqual:(id)other
{
    return [other isKindOfClass:[IWSBuildStep class]] && [(IWSBuildStep *)other chunk] == _chunk;
}

- (NSScriptObjectSpecifier *)objectSpecifier
{
    NSUInteger index = [IWSActiveChunks([_build build]) indexOfObjectIdenticalTo:_chunk];
    if (index == NSNotFound) return nil;
    NSScriptClassDescription *description = [NSScriptClassDescription classDescriptionForClass:[IWSBuild class]];
    return [[NSIndexSpecifier alloc] initWithContainerClassDescription:description containerSpecifier:[_build objectSpecifier] key:IWSBuildStepsKey index:index];
}

- (NSInteger)scriptIndex
{
    NSUInteger index = [IWSActiveChunks([_build build]) indexOfObjectIdenticalTo:_chunk];
    return index == NSNotFound ? 0 : index + 1;
}

- (FourCharCode)scriptTrigger
{
    return IWSChunkTrigger(_chunk);
}

- (void)setScriptTrigger:(FourCharCode)code
{
    IWSSetChunkTrigger(_chunk, code);
}

- (double)scriptBuildDelay
{
    return [(id <KNBuild>)_chunk delay];
}

- (void)setScriptBuildDelay:(double)seconds
{
    IWSSetChunkDelay(_chunk, seconds);
}

// The Order menu of the Animate inspector: the place of the step in the
// build order of the slide, which the Build Order list numbers.
- (NSInteger)scriptOrder
{
    NSUInteger index = [[[_chunk slide] activeBuildChunks] indexOfObjectIdenticalTo:_chunk];
    return index == NSNotFound ? 0 : index + 1;
}

- (void)setScriptOrder:(NSInteger)order
{
    id slide = [_chunk slide];
    NSArray *active = [slide activeBuildChunks];
    if (order < 1 || order > (NSInteger)[active count]) {
        IWSFail(errAECoercionFail, @"The order of a step is from 1 to %lu, the number of steps of its slide.", (unsigned long)[active count]);
        return;
    }
    if (order == [self scriptOrder]) return;
    // The step takes the place of the one that has the order now. Zero from
    // the check is a move that can be made; the others are a move to where
    // the step is, across another step of its build, or of a locked item.
    NSUInteger index = [[slide buildChunks] indexOfObjectIdenticalTo:active[order - 1]];
    id command = [slide canMoveBuildChunk:_chunk toIndex:index] == 0 ? [slide commandToMoveBuildChunk:_chunk toIndex:index] : nil;
    if (!command) {
        IWSFail(errAEEventFailed, @"The step can’t be moved there: the steps of a build keep their order, and an item’s build in comes before its actions and its build out.");
        return;
    }
    IWSEnqueue(IWSDocumentRoot(slide), command);
}

@end

@interface IWSKeynoteSlideBuilds : NSObject
@end

@implementation IWSKeynoteSlideBuilds

- (NSArray *)scriptBuilds
{
    NSMutableArray *builds = [NSMutableArray array];
    for (id build in IWSOrderedBuilds(self)) [builds addObject:IWSBuildObject(self, build)];
    return builds;
}

@end

// Moves a build, with all its steps, so that it is the one at an index of
// the build order. Keynote keeps some builds in order (an item builds in
// before it builds out) and refuses the moves that would break it.
static BOOL IWSMoveBuild(IWSBuild *build, NSUInteger index)
{
    id slide = IWSSlide(build.slide);
    NSArray *ordered = IWSOrderedBuilds(build.slide);
    NSUInteger from = [ordered indexOfObjectIdenticalTo:build.build];
    if (from == NSNotFound) return NO;
    index = MIN(index, [ordered count] - 1);
    if (index == from) return YES;
    // The place among the steps of the slide once the build's own are out:
    // before the first step of the build that is to come after it. Steps of
    // builds before that one may come later, moved there by their order.
    NSArray *chunks = [build.build chunks];
    NSMutableArray *others = [[slide buildChunks] mutableCopy], *otherBuilds = [ordered mutableCopy];
    [others removeObjectsInArray:chunks];
    [otherBuilds removeObjectAtIndex:from];
    NSUInteger chunkIndex = index < [otherBuilds count] ? [others indexOfObjectIdenticalTo:[otherBuilds[index] chunks][0]] : [others count];
    // Zero from the validation is a move that can be made.
    id command = [slide validateMoveBuildChunks:chunks toIndex:chunkIndex] == 0 ? [slide commandToMoveBuildChunksFromIndexes:[slide indexesOfBuildChunks:chunks] toBuildChunkIndex:chunkIndex reverseEnumerate:NO] : nil;
    if (!command) {
        IWSFail(errAEEventFailed, @"The build can’t be moved there.");
        return NO;
    }
    IWSEnqueue(IWSDocumentRoot(slide), command);
    return YES;
}

// make new build at slide 1 with properties {target:shape 1 of slide 1, effect:"Dissolve"}
static id IWSMakeBuild(NSCreateCommand *command, id container)
{
    if (!IWSIsSlideProxy(container)) return IWSFail(errAEEventFailed, @"A build is made at a slide.");
    NSMutableDictionary *properties = [[command resolvedKeyDictionary] mutableCopy];
    NSMutableArray *targets = [NSMutableArray array];
    IWSCollectObjects(properties[@"scriptTarget"], targets);
    id target = [targets count] == 1 ? targets[0] : nil, slide = IWSSlide(container);
    if (![target isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")] || [[target info] parentInfo] != slide) {
        return IWSFail(errAEEventFailed, @"A build needs a target, an iWork item of its slide that isn’t in a group.");
    }
    id info = [target info];
    FourCharCode kind = [properties[@"scriptKind"] unsignedIntValue];
    int type = kind == 'bKou' ? IWSBuildOut : kind == 'bKac' ? IWSBuildAction : IWSBuildIn;
    NSString *name = properties[@"scriptEffect"];
    // A Move action with the path of a shape is made as Format > Shapes and
    // Lines > Make Motion Path from Shape makes it: the item is moved to the
    // start of the path, and the action takes it along the path.
    id pathShape = nil, path = properties[@"scriptMotionPath"];
    NSString *move = [[NSClassFromString(@"KNBuild") buildWithEffect:IWSMoveEffect animationType:IWSBuildAction drawable:info] localizedEffect];
    if (path && type == IWSBuildAction && (!name || [name isEqual:move])) {
        BOOL isPoints = [path isKindOfClass:[NSArray class]] && [path count] && [path[0] isKindOfClass:[NSArray class]];
        if (!isPoints) {
            pathShape = IWSMotionPathShape(path, info);
            if (!pathShape) return nil;
            [properties removeObjectForKey:@"scriptMotionPath"];
        }
        name = move;
    }
    if (!name && type == IWSBuildAction) return IWSFail(errAEParamMissed, @"An action build needs an effect.");
    if (!name) name = [[NSClassFromString(@"KNBuild") buildWithEffect:@"apple:appear" animationType:type drawable:info] localizedEffect];
    if (![name isKindOfClass:[NSString class]]) return IWSFail(errAECoercionFail, @"The effect of a build is the name of an effect.");
    NSString *identifier = IWSEffectIdentifier(info, type, name);
    if (!identifier) return nil;
    // As in the Animate inspector, an item has one build in and one build
    // out, and any number of actions.
    id existing = type == IWSBuildIn ? [slide inBuildForDrawable:info] : type == IWSBuildOut ? [slide outBuildForDrawable:info] : nil;
    if (existing) {
        return IWSFail(errAEEventFailed, @"The item already has a build %@ (“%@”); change that build’s effect instead.", type == IWSBuildIn ? @"in" : @"out", [existing localizedEffect]);
    }

    id root = IWSDocumentRoot(slide);
    NSArray *before = [[slide builds] copy];
    id insert = pathShape ? [slide commandToAddMotionPathBasedOnShape:pathShape toInfo:info] : [slide commandToAddBuildWithEffect:identifier buildType:type drawable:info isExpandedActionSequence:NO];
    if (insert) IWSEnqueue(root, insert);
    IWSBuild *made = nil;
    for (id build in [slide builds]) {
        if (![before containsObject:build] && [build drawable] == info) made = IWSBuildObject(container, build);
    }
    [properties removeObjectsForKeys:@[@"scriptTarget", @"scriptKind", @"scriptEffect"]];
    // The delivery first: it decides the steps that the delivery start and
    // end count, and the options that text delivered by bullet has.
    NSArray *keys = @[@"scriptDelivery", @"scriptDeliveryStart", @"scriptDeliveryEnd", @"scriptBuildDuration", @"scriptBuildDelay", @"scriptTrigger", @"scriptDirection", @"scriptTextDelivery", @"scriptTextDeliveryOrder", @"scriptBounce", @"scriptDecay", @"scriptRepetitions", @"scriptIntensity", @"scriptBuildScale", @"scriptOpacity", @"scriptRotationAngle", @"scriptAcceleration", @"scriptMotionPath", @"scriptEndPosition"];
    for (NSString *key in keys) {
        if (!made || [command scriptErrorNumber] != noErr) break;
        if (properties[key]) [made setValue:properties[key] forKey:key];
    }
    NSPositionalSpecifier *location = [[command arguments] objectForKey:@"Location"];
    if (made && [location isKindOfClass:[NSPositionalSpecifier class]] && [[location insertionKey] isEqualToString:IWSBuildsKey] && [command scriptErrorNumber] == noErr) {
        NSInteger index = [location insertionIndex];
        if (index >= 0 && index < (NSInteger)[IWSOrderedBuilds(container) count] - 1) IWSMoveBuild(made, index);
    }
    if (!made) return IWSFail(errAEEventFailed, @"This item can’t have that build.");
    // A build whose other properties couldn't be set is taken out again (in
    // the same step for Undo).
    if ([command scriptErrorNumber] != noErr) {
        id remove = [slide commandToRemoveBuild:made.build];
        if (remove) IWSEnqueue(root, remove);
        return nil;
    }
    return [made objectSpecifier];
}

static BOOL IWSDeleteBuilds(NSDeleteCommand *command)
{
    if (![[[command keySpecifier] key] isEqualToString:IWSBuildsKey]) return NO;
    id slide = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
    id builds = [[command keySpecifier] objectsByEvaluatingWithContainers:slide];
    if (builds && ![builds isKindOfClass:[NSArray class]]) builds = @[builds];
    for (IWSBuild *build in [builds reverseObjectEnumerator]) {
        id remove = [IWSSlide(build.slide) commandToRemoveBuild:build.build];
        if (remove) IWSEnqueue(IWSDocumentRoot(build.build), remove);
    }
    return YES;
}

#pragma mark - Transitions

// What the Animate inspector shows for the transition of a slide beyond its
// effect, duration, start and delay, which are in its transition properties:
// the direction, the color of Fade Through Color, and the options effects
// have of their own. Each is missing value for an effect without it.
#define IWSTransitionDirectionAttribute @"KNTransitionAttributesDirection"
#define IWSTransitionColorAttribute     @"KNTransitionAttributesColor"
#define IWSTransitionBounceAttribute    @"KNTransitionCustomAttributesBounce"
#define IWSTransitionTwistAttribute     @"com.apple.iWork.Keynote.BUKTwist.twist"
#define IWSTransitionFadeAttribute      @"KNTransitionCustomAttributesMagicMoveFadeUnmatchedObjects"
#define IWSTransitionMatchAttribute     @"KNTransitionCustomAttributesTextDelivery"
#define IWSTransitionTimingAttribute    @"KNTransitionCustomAttributesTimingCurve"

@interface IWSKeynoteSlideTransition : NSObject
@end

@implementation IWSKeynoteSlideTransition

- (id)iws_transition
{
    return [[[self slideNode] slide] transition];
}

- (BOOL)iws_transitionHas:(NSString *)attribute
{
    return [[[self iws_transition] inspectableAttributes] containsObject:attribute];
}

- (id)iws_transitionCommands
{
    return [[NSClassFromString(@"KNTransitionCommandProvider") alloc] initWithSlideNode:[self slideNode]];
}

- (void)iws_enqueueTransitionCommand:(id)command
{
    IWSEnqueue(IWSDocumentRoot([self slideNode]), command);
}

- (id)iws_noTransitionOption:(NSString *)option
{
    id effect = [[[self iws_transition] animationInfo] localizedTransitionName];
    if (!effect) return IWSFail(errAEEventFailed, @"The slide has no transition, and no %@.", option);
    return IWSFail(errAEEventFailed, @"The transition “%@” has no %@.", effect, option);
}

- (NSString *)scriptTransitionDirection
{
    id transition = [self iws_transition], menu = [transition directionMenu];
    if (![self iws_transitionHas:IWSTransitionDirectionAttribute]) return nil;
    NSUInteger index = [[menu directions] indexOfObject:@([transition direction])];
    return index < [[menu localizedDirections] count] ? [menu localizedDirections][index] : nil;
}

- (void)setScriptTransitionDirection:(id)name
{
    if (![self iws_transitionHas:IWSTransitionDirectionAttribute]) { [self iws_noTransitionOption:@"direction"]; return; }
    id menu = [[self iws_transition] directionMenu];
    NSUInteger index = IWSIndexOfName([menu localizedDirections], name);
    if (index == NSNotFound || index >= [[menu directions] count]) {
        IWSFail(errAECoercionFail, @"The transition has no direction “%@”. Its directions are: %@.", name, [[menu localizedDirections] componentsJoinedByString:@", "]);
    } else if (![name isEqual:[self scriptTransitionDirection]]) {
        [self iws_enqueueTransitionCommand:[[self iws_transitionCommands] commandToSetTransitionDirection:[menu directions][index]]];
    }
}

- (id)scriptTransitionColor
{
    if (![self iws_transitionHas:IWSTransitionColorAttribute]) return nil;
    return [IWSColorFromModel([[self iws_transition] color]) colorWithAlphaComponent:1.0];
}

- (void)setScriptTransitionColor:(id)color
{
    if (![self iws_transitionHas:IWSTransitionColorAttribute]) {
        [self iws_noTransitionOption:@"color"];
    } else if (![color isKindOfClass:[NSColor class]]) {
        IWSFail(errAECoercionFail, @"The transition color must be a color.");
    } else {
        [self iws_enqueueTransitionCommand:[[self iws_transitionCommands] commandToSetTransitionColor:IWSOpaqueModelColor(color)]];
    }
}

- (id)iws_transitionOption:(NSString *)key
{
    return [self iws_transitionHas:key] ? IWSCustomOptionValue([self iws_transition], key) : nil;
}

- (void)iws_setTransitionOption:(NSString *)key to:(id)value name:(NSString *)option
{
    id transition = [self iws_transition];
    if (![self iws_transitionHas:key] || !IWSCustomOption(transition, key)) { [self iws_noTransitionOption:option]; return; }
    id modelValue = IWSCustomOptionModelValue(transition, key, value, option);
    if (!modelValue || [modelValue isEqual:IWSCustomOptionRawValue(transition, key)]) return;
    [self iws_enqueueTransitionCommand:[[self iws_transitionCommands] commandToSetValue:modelValue forCustomAttributeKey:key]];
}

- (id)scriptTransitionBounce { return [self iws_transitionOption:IWSTransitionBounceAttribute]; }
- (id)scriptTwistiness { return [self iws_transitionOption:IWSTransitionTwistAttribute]; }
- (id)scriptFadeUnmatchedObjects { return [self iws_transitionOption:IWSTransitionFadeAttribute]; }
- (id)scriptTextMatching { return [self iws_transitionOption:IWSTransitionMatchAttribute]; }
- (id)scriptTransitionAcceleration { return [self iws_transitionOption:IWSTransitionTimingAttribute]; }
- (void)setScriptTransitionBounce:(id)value { [self iws_setTransitionOption:IWSTransitionBounceAttribute to:value name:@"bounce"]; }
- (void)setScriptTwistiness:(id)value { [self iws_setTransitionOption:IWSTransitionTwistAttribute to:value name:@"twistiness"]; }
- (void)setScriptFadeUnmatchedObjects:(id)value { [self iws_setTransitionOption:IWSTransitionFadeAttribute to:value name:@"fade unmatched objects"]; }
- (void)setScriptTextMatching:(id)value { [self iws_setTransitionOption:IWSTransitionMatchAttribute to:value name:@"text matching"]; }
- (void)setScriptTransitionAcceleration:(id)value { [self iws_setTransitionOption:IWSTransitionTimingAttribute to:value name:@"acceleration"]; }

@end

#pragma mark - Comments

// The author of new comments: the name in the app's preferences, which iWork
// asks for the first time a comment is made by hand, or failing that the name
// of the user's account.
static id IWSCommentAuthor(id root, NSString *name)
{
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if (![name length]) name = [defaults stringForKey:@"TSDAnnotationAuthorName"];
    if (![name length]) {
        name = [NSFullUserName() length] ? NSFullUserName() : NSUserName();
        [defaults setObject:name forKey:@"TSDAnnotationAuthorName"];
    }
    id authors = [root annotationAuthorStorage];
    id author = [authors authorWithName:name];
    if (!author) {
        author = [[NSClassFromString(@"TSKAnnotationAuthor") alloc] initWithContext:[root context] name:name color:[authors nextAuthorColor]];
        IWSEnqueue(root, [[NSClassFromString(@"TSKAddAnnotationAuthorCommand") alloc] initWithDocumentRoot:root annotationAuthor:author]);
    }
    return author;
}

// A comment on a slide. It has the terms of a comment on text (IWSComment,
// in Annotations.m; a subclass of that, because Cocoa finds the scripting
// class of an object by its class) and, being a note stuck on the slide, a
// place and a size.
// Annotations.m: a comment made or changed by a script isn't opened in its
// popover.
extern void IWSNoteScriptAnnotation(id annotation);

@interface IWSComment : NSObject
@end

@interface IWSSlideComment : IWSComment
@property (strong) id slide;    // the scripting object of its slide
@property (strong) id info;     // TSWPCommentInfo
@end

static NSArray *IWSCommentInfos(id slideProxy)
{
    Class commentClass = NSClassFromString(@"TSWPCommentInfo");
    NSArray *infos = [IWSSlide(slideProxy) childInfos];
    return [infos objectsAtIndexes:[infos indexesOfObjectsPassingTest:^BOOL(id info, NSUInteger index, BOOL *stop) {
        return [info isKindOfClass:commentClass];
    }]];
}

static IWSSlideComment *IWSSlideCommentObject(id slideProxy, id info)
{
    IWSSlideComment *comment = [[IWSSlideComment alloc] init];
    comment.slide = slideProxy;
    comment.info = info;
    return comment;
}

@implementation IWSSlideComment

- (id)iwsDocumentRoot
{
    return IWSDocumentRoot(_info);
}

- (NSScriptObjectSpecifier *)objectSpecifier
{
    NSUInteger index = [IWSCommentInfos(_slide) indexOfObjectIdenticalTo:_info];
    if (index == NSNotFound) return nil;
    NSScriptClassDescription *description = [NSScriptClassDescription classDescriptionForClass:[_slide class]];
    return [[NSIndexSpecifier alloc] initWithContainerClassDescription:description containerSpecifier:[_slide objectSpecifier] key:IWSSlideCommentsKey index:index];
}

- (NSString *)scriptText
{
    return [(id <TSDCommentStorage>)[_info commentStorage] text] ?: @"";
}

- (void)setScriptText:(NSString *)string
{
    id root = [self iwsDocumentRoot];
    if (![string isKindOfClass:[NSString class]]) { IWSFail(errAECoercionFail, @"The text of a comment is text."); return; }
    IWSNoteScriptAnnotation([_info commentStorage]);
    IWSEnqueue(root, [[NSClassFromString(@"TSDCommentStorageApplyCommand") alloc] initWithContext:[root context] commentStorage:[_info commentStorage] commentString:string]);
}

- (NSString *)scriptAuthor { return [[[_info commentStorage] author] name] ?: @""; }
- (void)setScriptAuthor:(NSString *)name { IWSFail(errAEEventFailed, @"The author of a comment can’t be changed."); }
- (NSDate *)scriptDate { return [[_info commentStorage] creationDate]; }
- (id)scriptHighlightedText { return nil; }

- (id)scriptPosition
{
    return [NSClassFromString(@"TMAScriptUtilities") scriptValueForPoint:[(id <TSDInfoGeometry>)[_info geometry] position]];
}

- (id)scriptWidth { return @((long long)round([[_info geometry] size].width)); }
- (id)scriptHeight { return @((long long)round([[_info geometry] size].height)); }

- (void)iws_setGeometry:(id)geometry
{
    IWSEnqueue([self iwsDocumentRoot], [[NSClassFromString(@"TSDInfoGeometryCommand") alloc] initWithInfo:_info newGeometry:geometry context:[_info context]]);
}

- (void)setScriptPosition:(id)value
{
    CGPoint position;
    if (![NSClassFromString(@"TMAScriptUtilities") getPoint:&position forScriptValue:value]) {
        IWSFail(errAECoercionFail, @"The position of a comment is a point.");
        return;
    }
    id <TSDInfoGeometry> geometry = [[_info geometry] mutableCopy];
    [geometry setPosition:position];
    [self iws_setGeometry:geometry];
}

- (void)iws_setSize:(id)value width:(BOOL)isWidth
{
    if (![value isKindOfClass:[NSNumber class]] || [value doubleValue] < 20 || [value doubleValue] > 4000) {
        IWSFail(errAECoercionFail, @"The width and height of a comment are from 20 to 4000 points.");
        return;
    }
    id geometry = [[_info geometry] mutableCopy];
    CGSize size = [geometry size];
    if (isWidth) size.width = [value doubleValue]; else size.height = [value doubleValue];
    [geometry setSize:size];
    [self iws_setGeometry:geometry];
}

- (void)setScriptWidth:(id)value { [self iws_setSize:value width:YES]; }
- (void)setScriptHeight:(id)value { [self iws_setSize:value width:NO]; }

@end

// A comment on text has no place of its own.
@interface IWSTextCommentGeometry : NSObject
@end

@implementation IWSTextCommentGeometry

- (id)scriptPosition { return nil; }
- (id)scriptWidth { return nil; }
- (id)scriptHeight { return nil; }
- (void)setScriptPosition:(id)value { IWSFail(errAEEventFailed, @"A comment on text has no position of its own."); }
- (void)setScriptWidth:(id)value { IWSFail(errAEEventFailed, @"A comment on text has no size of its own."); }
- (void)setScriptHeight:(id)value { IWSFail(errAEEventFailed, @"A comment on text has no size of its own."); }

@end

@interface IWSKeynoteSlideComments : NSObject
@end

@implementation IWSKeynoteSlideComments

- (NSArray *)scriptSlideComments
{
    NSMutableArray *comments = [NSMutableArray array];
    for (id info in IWSCommentInfos(self)) [comments addObject:IWSSlideCommentObject(self, info)];
    return comments;
}

@end

// make new comment at slide 1 with properties {text:"…", position:{40, 40}}
// The Comment button puts the note on the slide that the window shows, with
// its canvas; this puts it on any slide.
static id IWSMakeSlideComment(NSCreateCommand *command, id slideProxy)
{
    NSDictionary *properties = [command resolvedKeyDictionary];
    id slide = IWSSlide(slideProxy), root = IWSDocumentRoot(slide);
    NSString *text = properties[@"scriptText"], *name = properties[@"scriptAuthor"];
    if (text && ![text isKindOfClass:[NSString class]]) return IWSFail(errAECoercionFail, @"The text of a comment is text.");
    id author = IWSCommentAuthor(root, [name isKindOfClass:[NSString class]] ? name : nil);
    id storage = [[NSClassFromString(@"TSDCommentStorage") alloc] initWithContext:[root context] text:text ?: @"" creationDate:[NSDate date] author:author];
    IWSNoteScriptAnnotation(storage);
    id info = [NSClassFromString(@"TSWPCommentInfo") commentInfoWithContext:[root context] size:CGSizeMake(200, 120) storage:storage];
    // Clear of the corner, and of the comments that are there already.
    CGFloat offset = 40 + 20 * [IWSCommentInfos(slideProxy) count];
    id <TSDInfoGeometry> geometry = [[info geometry] mutableCopy];
    [geometry setPosition:CGPointMake(offset, offset)];
    [info setGeometry:geometry];
    IWSEnqueue(root, [[NSClassFromString(@"KNCommandSlideInsertDrawables") alloc] initWithSlideNode:[slideProxy slideNode] drawable:info]);
    if (![IWSCommentInfos(slideProxy) containsObject:info]) return IWSFail(errAEEventFailed, @"The comment couldn’t be made.");
    IWSSlideComment *comment = IWSSlideCommentObject(slideProxy, info);
    for (NSString *key in @[@"scriptWidth", @"scriptHeight", @"scriptPosition"]) {
        if (properties[key] && [command scriptErrorNumber] == noErr) [comment setValue:properties[key] forKey:key];
    }
    return [comment objectSpecifier];
}

static id IWSShownCanvasController(id root);

static BOOL IWSDeleteSlideComments(NSDeleteCommand *command)
{
    if (![[[command keySpecifier] key] isEqualToString:IWSSlideCommentsKey]) return NO;
    id slide = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
    id comments = [[command keySpecifier] objectsByEvaluatingWithContainers:slide];
    if (comments && ![comments isKindOfClass:[NSArray class]]) comments = @[comments];
    for (IWSSlideComment *comment in comments) {
        id node = [comment.slide slideNode], root = IWSDocumentRoot(node);
        // A comment open in its popover is closed first, as its Delete
        // button does.
        id canvas = IWSShownCanvasController(root), shown = [canvas displayedAnnotation];
        if (shown && (shown == comment.info || shown == [comment.info commentStorage])) [canvas hideDisplayedAnnotation];
        IWSEnqueue(root, [[NSClassFromString(@"KNCommandSlideRemoveDrawables") alloc] initWithDrawables:@[comment.info] onSlideNode:node]);
    }
    return YES;
}

#pragma mark - Links

// Keynote's links to slides are URLs without a scheme: "?slide=next",
// "?slide=previous", "?slide=first", "?slide=last", "?action=retreat" (the
// last slide viewed), "?action=exitpresentation", and for one slide
// "?slideid=" and an identifier of the slide that only the document knows.
// Scripts read and write the last as "?slide=3", with the number of the
// slide among the slides of the document.

static NSString *IWSScriptLinkForURL(NSURL *url, id root)
{
    NSString *link = [url absoluteString];
    if (![link hasPrefix:@"?slideid="]) return link;
    id node = [[[root show] slideTree] slideNodeWithUniqueIdentifier:[link substringFromIndex:9]];
    NSUInteger index = node ? [IWSSlideNodes(root) indexOfObjectIdenticalTo:node] : NSNotFound;
    return index == NSNotFound ? link : [NSString stringWithFormat:@"?slide=%lu", (unsigned long)index + 1];
}

// nil, with the command failed, for a link to a slide that isn't there.
static NSString *IWSLinkForScriptLink(NSString *link, id root)
{
    if (![link hasPrefix:@"?slide="]) return link;
    NSString *number = [link substringFromIndex:7];
    if ([number length] == 0 || [number rangeOfCharacterFromSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]].location != NSNotFound) return link;
    NSArray *nodes = IWSSlideNodes(root);
    NSInteger index = [number integerValue];
    if (index < 1 || index > (NSInteger)[nodes count]) return IWSFail(errAEEventFailed, @"There is no slide %ld to link to.", (long)index);
    return [@"?slideid=" stringByAppendingString:[nodes[index - 1] uniqueIdentifier]];
}

@interface IWSKeynoteTextLinks : NSObject
@end

@implementation IWSKeynoteTextLinks

- (id)scriptLink
{
    id link = ZKOrig(id);
    if (![link isKindOfClass:[NSString class]]) return link;
    return IWSScriptLinkForURL([NSURL URLWithString:link], IWSDocumentRoot([self storage]));
}

- (void)setScriptLink:(id)link
{
    if ([link isKindOfClass:[NSString class]]) {
        link = IWSLinkForScriptLink(link, IWSDocumentRoot([self storage]));
        if (!link) return;
    }
    ZKOrig(void, link);
}

@end

// The link of a shape, image or other item: what the item does when it is
// clicked as the slideshow plays.
@interface IWSKeynoteItemLink : NSObject
@end

@implementation IWSKeynoteItemLink

- (id)scriptLink
{
    id info = [self info];
    NSURL *url = [info respondsToSelector:@selector(hyperlinkURL)] ? [info hyperlinkURL] : nil;
    return [[url absoluteString] length] ? IWSScriptLinkForURL(url, IWSDocumentRoot(info)) : nil;
}

// An item that has had its link removed is left with an empty URL: that is
// how the Link popover removes one.
- (void)setScriptLink:(id)link
{
    id info = [self info], root = IWSDocumentRoot(info);
    NSURL *url = [NSURL URLWithString:@""];
    if ([link isKindOfClass:[NSString class]] && [link length]) {
        link = IWSLinkForScriptLink(link, root);
        if (!link) return;
        url = [NSURL URLWithString:link];
        if (!url) { IWSFail(errAECoercionFail, @"“%@” is not a URL.", link); return; }
    } else if (IWSNilForNull(link) && ![link isKindOfClass:[NSString class]]) {
        IWSFail(errAECoercionFail, @"A link is the text of a URL, or missing value.");
        return;
    }
    BOOL removes = [[url absoluteString] length] == 0;
    if (![info respondsToSelector:@selector(supportsHyperlinks)] || ![info supportsHyperlinks]) {
        if (!removes) IWSFail(errAEEventFailed, @"This item can’t be a link.");
        return;
    }
    if (removes && ![self scriptLink]) return;
    IWSEnqueue(root, [[NSClassFromString(@"TSDDrawableHyperlinkCommand") alloc] initWithInfo:info newHyperlinkURL:url]);
}

@end

#pragma mark - Making items

// The node of the master slide that "make" is putting items on. iWork's
// "make", and this plugin's, insert by way of the canvas editor of the window,
// which edits what the window shows: a master slide only once the window has
// gone to it (View ▸ Edit Master Slides), and back again. While this is set
// the window stays as it is, and the canvas editor puts what it is given on
// the master slide with the same command, without selecting it.
static id IWSMasterForNewItems;

// Keynote puts what is inserted without a place of its own around the middle
// of what the window shows of the slide, or of the slide when the window
// shows all of it; the middle of a window scrolled or zoomed in can be off
// the slide. An item a script makes goes in the middle of the slide, as the
// Insert menu puts it in a window that shows the whole slide.
@interface IWSKeynoteCanvasEditor : NSObject
@end

@implementation IWSKeynoteCanvasEditor

- (CGPoint)p_centerOfSlide
{
    if (![NSScriptCommand currentCommand]) return ZKOrig(CGPoint);
    CGSize size = [[[[self interactiveCanvasController] documentRoot] show] size];
    return CGPointMake(size.width / 2, size.height / 2);
}

- (void)prepareGeometryForInsertingDrawables:(NSArray *)drawables withInsertionContext:(id)context
{
    if (!IWSMasterForNewItems) {
        ZKOrig(void, drawables, context);
        return;
    }
    // In the middle of the slide, a picture or a movie scaled down to fit
    // on it as Keynote scales them.
    CGSize size = [[IWSDocumentRoot(IWSMasterForNewItems) show] size];
    for (id info in drawables) {
        id geometry = [[info geometry] mutableCopy];
        CGSize itemSize = [(NSObject *)geometry size];
        if ([info isKindOfClass:NSClassFromString(@"TSDMediaInfo")]) {
            itemSize = [self sizeForInsertingMediaOfSize:itemSize];
            [geometry setSize:itemSize];
        }
        [(id <TSDInfoGeometry>)geometry setPosition:CGPointMake(round((size.width - itemSize.width) / 2), round((size.height - itemSize.height) / 2))];
        [info setGeometry:geometry];
    }
}

- (void)insertDrawables:(NSArray *)drawables withInsertionContext:(id)context
{
    if (!IWSMasterForNewItems) {
        ZKOrig(void, drawables, context);
        return;
    }
    // A table gets a name no other table of the master slide has, as it
    // does on a slide.
    for (id info in drawables) {
        if ([info isKindOfClass:NSClassFromString(@"TSTTableInfo")]) [[info tableModel] chooseUniqueNameInContainer:IWSMasterForNewItems forPaste:NO];
    }
    // -1: after the items the master slide has.
    IWSEnqueue(IWSDocumentRoot(IWSMasterForNewItems), [[NSClassFromString(@"KNCommandSlideInsertDrawables") alloc] initWithSlideNode:IWSMasterForNewItems drawables:drawables atIndex:-1 forDrag:NO]);
}

- (void)setSelection:(id)selection withFlags:(NSUInteger)flags
{
    if (!IWSMasterForNewItems) ZKOrig(void, selection, flags);
}

@end

// Nor does the window go to the master slide, or to the item, to select it.
@interface IWSKeynoteMasterTarget : NSObject
@end

@implementation IWSKeynoteMasterTarget

- (void)becomeSelected
{
    if (!IWSMasterForNewItems) ZKOrig(void);
}

@end

// The importer of a movie or sound file loads it on a queue of its own.
static id IWSImportMedia(NSURL *url, id root, NSError **error)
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

// make new movie at slide 1 with properties {file:POSIX file "…"}
// iWork's "make" has movies and audio clips in its dictionary and no code to
// make them. They are made from a file, like an image: given as their "file",
// or as their "file name" as iWork's dictionary has it.
static id IWSMakeMedia(id container, NSCreateCommand *command, BOOL isAudio)
{
    NSMutableDictionary *properties = [[command resolvedKeyDictionary] mutableCopy];
    NSURL *url = IWSFileURL(properties[@"sourceURL"] ?: properties[@"scriptFileName"]);
    NSString *kind = isAudio ? @"An audio clip" : @"A movie";
    if (!url) return IWSFail(errAEParamMissed, @"%@ is made from a file: with properties {file:…}.", kind);
    [properties removeObjectsForKeys:@[@"sourceURL", @"scriptFileName"]];
    id root = IWSDocumentRoot([container info]);
    NSError *error = nil;
    id movie = IWSImportMedia(url, root, &error);
    if (![movie isKindOfClass:NSClassFromString(@"TSDMovieInfo")] || [movie isAudioOnly] != isAudio) {
        if (error && !movie) return IWSFail(errAEEventFailed, @"%@", [error localizedDescription]);
        return IWSFail(errAEEventFailed, @"The file “%@” isn’t %@.", [url lastPathComponent], isAudio ? @"sound" : @"a movie");
    }

    id editor = [[container interactiveCanvasControllerForInfoProxy:container] canvasEditor];
    id context = [NSClassFromString(@"TSDInsertionContext") nonInteractiveFloatingInsertionContext];
    IWSOpenGroup(root);
    [container becomeSelected];
    [editor setSelection:[NSClassFromString(@"TSDCanvasSelection") emptySelection]];
    [editor prepareGeometryForInsertingDrawables:@[movie] withInsertionContext:context];
    [editor insertDrawables:@[movie] withInsertionContext:context];
    // The properties that iWork sets on the item as it is laid out wait
    // until the item is: until the group of commands that put it in is closed.
    NSArray *layoutKeys = @[@"scriptWidth", @"scriptHeight", @"scriptRotation", @"scriptPosition", @"scriptLocked"];
    NSMutableDictionary *layout = [NSMutableDictionary dictionary];
    for (NSString *key in layoutKeys) {
        if (properties[key]) layout[key] = properties[key];
    }
    [properties removeObjectsForKeys:layoutKeys];
    id proxy = IWSItemProxy(movie);
    if ([properties count]) [proxy setScriptingProperties:properties];
    IWSCloseGroup(root);
    if (!proxy) return IWSFail(errAEEventFailed, @"%@ couldn’t be put there.", kind);
    if ([layout count]) [proxy setScriptingProperties:layout];
    return [proxy objectSpecifier];
}

// The file of a movie or a sound, as an image has it: a copy of its data.
@interface IWSKeynoteMediaItem : NSObject
@end

@implementation IWSKeynoteMediaItem

- (id)sourceURL
{
    id info = [self info];
    return [info respondsToSelector:@selector(movieData)] ? IWSFileForData([info movieData]) : nil;
}

- (id)handleOptimizeMoviesScriptCommand:(NSScriptCommand *)command
{
    return [command performDefaultImplementation];
}

@end

// The window edits master slides for as long as a block takes, if it isn't
// editing them already, without drawing on the screen meanwhile. Leaving
// master slides frees the canvas the window had for them, and what refers to
// it without keeping it (the editors of what the block selects there, and
// the inspector's views of them) must go first: the block has a pool of its
// own, and what it selected is let go of before the canvas goes.
static void IWSWhileEditingMasters(id root, void (^block)(void))
{
    id controller = IWSWindowController(root);
    BOOL showsMasters = controller && ![[controller uiLayout] isShowingMasterSlides];
    if (showsMasters) {
        NSDisableScreenUpdates();
        [controller p_setMasterSlidesVisible:YES];
    }
    @try {
        @autoreleasepool {
            block();
            if (showsMasters) {
                id canvas = [controller interactiveCanvasControllerForModel:nil];
                id editor = [canvas canvasEditor];
                [canvas endEditing];
                if ([[[editor selection] infos] count]) [editor setSelection:[editor canvasSelectionWithInfos:[NSSet set]] withFlags:0];
            }
        }
    }
    @finally {
        if (showsMasters) {
            [controller p_setMasterSlidesVisible:NO];
            NSEnableScreenUpdates();
        }
    }
}

static BOOL IWSSelectSlides(id root, NSArray *slides);

// iWork's "make" has the window show the slide it makes an item on, and
// puts the item on the slide the window shows. Just after notes have been
// changed the window may stay where it is, and the item would land on the
// slide shown; the slide is shown here first, by the navigator if need be.
static void IWSShowSlideForMaking(id container)
{
    id slide = IWSIsSlideProxy(container) ? IWSSlide(container) : [container info];
    while ([slide isKindOfClass:NSClassFromString(@"TSDDrawableInfo")]) slide = [slide parentInfo];
    if (![slide isKindOfClass:NSClassFromString(@"KNSlide")]) return;
    id node = [slide slideNode], root = IWSDocumentRoot(node);
    id editor = [IWSWindowController(root) slideTreeEditor];
    if (!editor || [editor slideNodeToEdit] == node) return;
    [IWSSlideProxy(node) becomeSelected];
    if ([editor slideNodeToEdit] != node) IWSSelectSlides(root, @[IWSSlideProxy(node)]);
}

static BOOL IWSIsOnMaster(id info)
{
    while ([info isKindOfClass:NSClassFromString(@"TSDDrawableInfo")]) info = [info parentInfo];
    return [info isKindOfClass:NSClassFromString(@"KNMasterSlide")];
}

@interface IWSKeynoteItemContainer : NSObject
@end

@implementation IWSKeynoteItemContainer

// iWork's "make" puts the new item on the canvas of the window. For a master
// slide that is the canvas the window has when it is editing master slides;
// otherwise the item lands on the slide the window is showing.
- (id)scriptHandleCreateCommand:(NSScriptCommand *)command
{
    NSString *className = [[(NSCreateCommand *)command createClassDescription] implementationClassName];
    BOOL isAudio = [className isEqualToString:@"TMAScriptAudioInfoProxy"];
    BOOL isMedia = isAudio || [className isEqualToString:@"TMAScriptMovieInfoProxy"];
    NSDictionary *properties = [(NSCreateCommand *)command resolvedKeyDictionary];
    BOOL placesLine = [className isEqualToString:@"TMAScriptLineInfoProxy"] && !properties[@"scriptStartPoint"] && !properties[@"scriptEndPoint"];
    id root = IWSDocumentRoot([self info]);
    __block id result = nil;
    void (^make)(void) = ^{
        result = isMedia ? IWSMakeMedia(self, (NSCreateCommand *)command, isAudio) : ZKOrig(id, command);
    };
    if (placesLine) IWSOpenGroup(root);
    if (IWSIsMasterProxy(self)) {
        IWSMasterForNewItems = [self slideNode];
        @try {
            make();
        }
        @finally {
            IWSMasterForNewItems = nil;
        }
    } else if (IWSIsOnMaster([self info])) {
        // A group of a master slide is filled on the canvas.
        IWSWhileEditingMasters(root, ^{
            [self becomeSelected];
            make();
        });
    } else {
        IWSShowSlideForMaking(self);
        make();
    }
    if (placesLine) {
        // A line given no ends goes in the middle of the slide, where
        // Insert ▸ Line puts one.
        id line = [[result objectsByEvaluatingSpecifier] info];
        id geometry = [[line geometry] mutableCopy];
        if (geometry) {
            CGSize size = [[root show] size], lineSize = [(NSObject *)geometry size];
            [(id <TSDInfoGeometry>)geometry setPosition:CGPointMake(round((size.width - lineSize.width) / 2), round((size.height - lineSize.height) / 2))];
            IWSEnqueue(root, [[NSClassFromString(@"TSDInfoGeometryCommand") alloc] initWithInfo:line newGeometry:geometry context:[line context]]);
        }
        IWSCloseGroup(root);
    }
    return result;
}

@end

// iWork's setters of the size and the lock of an item select it and work on
// the canvas, as "make" does. The items of a master slide are changed in the
// model instead, by the commands the canvas would make, where the model has
// all there is to change: the box of a shape, a text item, a line, an image
// or a movie (a text item that grows with its text keeps the height its text
// gives it, as it does in the Arrange inspector). Charts, tables, groups and
// masked images are resized on the canvas of the master slide.
static BOOL IWSResizeInModel(id info, long long value, BOOL isWidth)
{
    BOOL isShape = [info isKindOfClass:NSClassFromString(@"TSDShapeInfo")] && ![info isKindOfClass:NSClassFromString(@"TSDConnectionLineInfo")];
    BOOL isMedia = ([info isKindOfClass:NSClassFromString(@"TSDImageInfo")] && ![info isMasked]) || [info isKindOfClass:NSClassFromString(@"TSDMovieInfo")];
    if ((!isShape && !isMedia) || ![[info parentInfo] isKindOfClass:NSClassFromString(@"KNAbstractSlide")]) return NO;
    if (value < 1) {
        IWSFail(errAECoercionFail, @"The width and height of an item are at least 1 point.");
        return YES;
    }
    id geometry = [[info geometry] mutableCopy];
    if (!isWidth && ![geometry heightValid]) return YES;
    CGSize size = [(NSObject *)geometry size], resized = size;
    if (isWidth) resized.width = value; else resized.height = value;
    if ([info aspectRatioLocked] && size.width > 0 && size.height > 0) {
        if (isWidth) resized.height = size.height * value / size.width;
        else resized.width = size.width * value / size.height;
    }
    if (CGSizeEqualToSize(resized, size)) return YES;
    [geometry setSize:resized];
    IWSEnqueue(IWSDocumentRoot(info), [[NSClassFromString(@"TSDInfoGeometryCommand") alloc] initWithInfo:info newGeometry:geometry context:[info context]]);
    return YES;
}

@interface IWSKeynoteMasterItem : NSObject
@end

@implementation IWSKeynoteMasterItem

- (void)setScriptWidth:(long long)width
{
    if (!IWSIsOnMaster([self info])) { ZKOrig(void, width); return; }
    if (IWSResizeInModel([self info], width, YES)) return;
    IWSWhileEditingMasters(IWSDocumentRoot([self info]), ^{ ZKOrig(void, width); });
}

- (void)setScriptHeight:(long long)height
{
    if (!IWSIsOnMaster([self info])) { ZKOrig(void, height); return; }
    if (IWSResizeInModel([self info], height, NO)) return;
    IWSWhileEditingMasters(IWSDocumentRoot([self info]), ^{ ZKOrig(void, height); });
}

// An item of a group isn't locked by itself; iWork says so.
- (void)setScriptLocked:(BOOL)flag
{
    id info = [self info];
    if (!IWSIsOnMaster(info) || ![[info parentInfo] isKindOfClass:NSClassFromString(@"KNAbstractSlide")]) { ZKOrig(void, flag); return; }
    if (flag != [info isLocked]) IWSEnqueue(IWSDocumentRoot(info), [[NSClassFromString(@"TSDDrawableLockCommand") alloc] initWithDrawableInfo:info lock:flag]);
}

@end

// "delete" likewise; the items of a master slide are taken off it directly.
static BOOL IWSDeleteMasterItems(NSDeleteCommand *command)
{
    if (![[[command keySpecifier] key] hasPrefix:@"scriptAll"]) return NO;
    id master = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
    if (!IWSIsMasterProxy(master)) return NO;
    NSMutableArray *items = [NSMutableArray array];
    IWSCollectObjects([[command keySpecifier] objectsByEvaluatingWithContainers:master], items);
    NSMutableArray *infos = [NSMutableArray array];
    for (id item in items) {
        if (![item isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")]) return NO;
        if (![item canExecuteCommand:command]) return YES;
        if ([[item info] isKindOfClass:NSClassFromString(@"KNPlaceholderInfo")]) {
            IWSFail(errAEEventFailed, @"A placeholder of a master slide can’t be deleted; hide it with title showing or body showing.");
            return YES;
        }
        [infos addObject:[item info]];
    }
    id node = [master slideNode];
    if ([infos count]) IWSEnqueue(IWSDocumentRoot(node), [[NSClassFromString(@"KNCommandSlideRemoveDrawables") alloc] initWithDrawables:infos onSlideNode:node]);
    return YES;
}

// "delete default body item of slide 2": Cocoa would set the property to
// nothing, which it can't, and say just that.
// The title, body and slide number of a slide are hidden, not deleted.
// iWork hid them when they were deleted as items of the slide, and refused
// them as its default title item and default body item: they are refused
// either way, with what does hide them.
static NSString *IWSPlaceholderDeletion(id info)
{
    id slide = [info parentInfo];
    if (![slide isKindOfClass:NSClassFromString(@"KNSlide")]) return nil;
    if (info == [slide titlePlaceholder]) return @"The default title item of a slide can’t be deleted; set the slide’s title showing to false to hide it.";
    if (info == [slide bodyPlaceholder]) return @"The default body item of a slide can’t be deleted; set the slide’s body showing to false to hide it.";
    if (info == [slide slideNumberPlaceholder]) return @"The slide number of a slide can’t be deleted; set the slide’s slide number showing to false to hide it.";
    return nil;
}

static BOOL IWSDeletePlaceholder(NSDeleteCommand *command)
{
    NSString *key = [[command keySpecifier] key];
    BOOL isTitle = [key isEqualToString:@"scriptingTitlePlaceholder"];
    if (isTitle || [key isEqualToString:@"scriptingBodyPlaceholder"]) {
        IWSFail(errAEEventFailed, isTitle ? @"The default title item of a slide can’t be deleted; set the slide’s title showing to false to hide it." : @"The default body item of a slide can’t be deleted; set the slide’s body showing to false to hide it.");
        return YES;
    }
    if (![key hasPrefix:@"scriptAll"]) return NO;
    id slide = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
    if (!IWSIsSlideProxy(slide)) return NO;
    NSMutableArray *items = [NSMutableArray array];
    IWSCollectObjects([[command keySpecifier] objectsByEvaluatingWithContainers:slide], items);
    for (id item in items) {
        NSString *message = [item respondsToSelector:@selector(info)] ? IWSPlaceholderDeletion([item info]) : nil;
        if (!message) continue;
        IWSFail(errAEEventFailed, @"%@", message);
        return YES;
    }
    return NO;
}

// The title or body placeholder of a slide that doesn't show it, which an
// item or text belongs to; nil for any other.
static id IWSHiddenPlaceholder(id object)
{
    id info = [object isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")] ? [object info] : IWSIsText(object) ? [[object storage] parentInfo] : nil;
    id slide = [info parentInfo];
    if (![info isKindOfClass:NSClassFromString(@"KNPlaceholderInfo")] || ![slide isKindOfClass:NSClassFromString(@"KNSlide")]) return nil;
    if (info == [slide titlePlaceholder] && ![slide isTitleVisible]) return info;
    if (info == [slide bodyPlaceholder] && ![slide isBodyVisible]) return info;
    return nil;
}

// What a script puts in a placeholder that its slide doesn't show would never
// be seen.
static BOOL IWSSetHiddenPlaceholder(NSSetCommand *command)
{
    id receivers = [command evaluatedReceivers];
    for (id receiver in [receivers isKindOfClass:[NSArray class]] ? receivers : @[receivers ?: [NSNull null]]) {
        id placeholder = IWSHiddenPlaceholder(receiver);
        if (!placeholder) continue;
        BOOL isTitle = placeholder == [[placeholder parentInfo] titlePlaceholder];
        IWSFail(errAEEventFailed, isTitle ? @"The slide doesn’t show its title; set its title showing to true first." : @"The slide doesn’t show its body; set its body showing to true first.");
        return YES;
    }
    return NO;
}

#pragma mark - Placeholders

// On a master slide, Format > Advanced > Define as Text Placeholder and
// Define as Media Placeholder make a text item, shape, image or movie a
// placeholder: each slide of the master gets an item like it, whose text or
// picture is the slide's own, and which Reapply Master puts back in its
// place. The Tag section of the Format inspector names it; the item of a
// slide that came from it has the same tag. On a slide, Define as Media
// Placeholder makes an image or movie one that shows a button for choosing
// another, as a master's media placeholder does on its slides.

static BOOL IWSCanBeTextPlaceholder(id info)
{
    return [info isKindOfClass:NSClassFromString(@"TSWPShapeInfo")] && ![info isKindOfClass:NSClassFromString(@"KNPlaceholderInfo")];
}

static BOOL IWSCanBeMediaPlaceholder(id info)
{
    return [info isKindOfClass:NSClassFromString(@"TSDMediaInfo")] && !([info isKindOfClass:NSClassFromString(@"TSDMovieInfo")] && [info isAudioOnly]);
}

// The slide or master slide an item is on, not in a group; else nil.
static id IWSOwningSlide(id info)
{
    id parent = [info parentInfo];
    return [parent isKindOfClass:NSClassFromString(@"KNAbstractSlide")] ? parent : nil;
}

static BOOL IWSIsMaster(id slide)
{
    return [slide isKindOfClass:NSClassFromString(@"KNMasterSlide")];
}

// Gives an item of a master slide a tag, defining it as a placeholder, or
// takes its tag away (nil), as the Tag section does, in one step for Undo.
// A tag that is renamed is renamed on the slides of the master too.
static void IWSSetPlaceholderTag(id master, id info, NSString *tag)
{
    id root = IWSDocumentRoot(master);
    NSString *old = [master tagForInfo:info];
    Class commandClass = NSClassFromString(@"KNCommandSlideSetPlaceholdersForTags");
    IWSPerformGrouped(root, ^{
        if (old && tag) {
            NSMutableArray *slides = [NSMutableArray arrayWithObject:master];
            for (id node in IWSSlideNodes(root)) {
                if ([[node slide] master] == master) [slides addObject:[node slide]];
            }
            for (id slide in slides) {
                NSMutableDictionary *tags = [[slide placeholdersForTags] mutableCopy];
                id item = tags[old];
                if (!item) continue;
                [tags removeObjectForKey:old];
                tags[tag] = item;
                id command = [[commandClass alloc] initWithAbstractSlide:slide placeholdersForTags:tags];
                [command setShouldBePropagated:NO];
                IWSEnqueue(root, command);
            }
            return;
        }
        NSMutableDictionary *tags = [[master placeholdersForTags] mutableCopy];
        if (tag) tags[tag] = info;
        else if (old) [tags removeObjectForKey:old];
        if ([info isKindOfClass:NSClassFromString(@"TSDMediaInfo")]) {
            IWSEnqueue(root, [[NSClassFromString(@"TSDMediaFlagsCommand") alloc] initWithInfo:info wasMediaReplaced:NO isPlaceholder:tag != nil]);
        }
        IWSEnqueue(root, [[commandClass alloc] initWithAbstractSlide:master placeholdersForTags:tags]);
    });
}

// Whether an item of a master slide can be given a tag; if not, the command
// fails, saying why.
static BOOL IWSCanTag(id proxy)
{
    id info = [proxy info], slide = IWSOwningSlide(info);
    if (!IWSIsMaster(slide)) {
        IWSFail(errAEEventFailed, @"Only the items of a master slide are defined as placeholders and tagged; the items of a slide have the tags of their master slide’s.");
    } else if (!IWSCanBeTextPlaceholder(info) && !IWSCanBeMediaPlaceholder(info)) {
        IWSFail(errAEEventFailed, @"Only a text item, a shape, an image or a movie can be a placeholder.");
    } else if ([proxy isLocked]) {
        IWSFail(errAEEventFailed, @"A locked item can’t be made a placeholder.");
    } else {
        return YES;
    }
    return NO;
}

@interface IWSKeynotePlaceholderItem : NSObject
@end

@implementation IWSKeynotePlaceholderItem

- (id)scriptPlaceholderTag
{
    id info = [self info];
    return [IWSOwningSlide(info) tagForInfo:info];
}

- (void)setScriptPlaceholderTag:(id)tag
{
    id info = [self info], slide = IWSOwningSlide(info);
    tag = IWSNilForNull(tag);
    if (tag && ![tag isKindOfClass:[NSString class]]) {
        IWSFail(errAECoercionFail, @"A placeholder tag is some text, or missing value for none.");
        return;
    }
    if (!IWSCanTag(self)) return;
    NSString *old = [slide tagForInfo:info];
    if ((!tag && !old) || [tag isEqual:old]) return;
    if (tag && ![tag length]) {
        IWSFail(errAECoercionFail, @"A placeholder tag can’t be empty; set it to missing value to make the item an ordinary one.");
    } else if (tag && [slide infoForTag:tag]) {
        IWSFail(errAEEventFailed, @"The “%@” tag is in use. This tag can only be used once per master slide.", tag);
    } else {
        IWSSetPlaceholderTag(slide, info, tag);
    }
}

- (BOOL)scriptIsPlaceholder
{
    id info = [self info], slide = IWSOwningSlide(info);
    if (!IWSIsMaster(slide) && IWSCanBeMediaPlaceholder(info)) return [info isPlaceholder];
    return [slide tagForInfo:info] != nil;
}

- (void)setScriptIsPlaceholder:(BOOL)flag
{
    id info = [self info], slide = IWSOwningSlide(info);
    if (flag == [self scriptIsPlaceholder]) return;
    if (!IWSIsMaster(slide) && IWSCanBeMediaPlaceholder(info)) {
        IWSEnqueue(IWSDocumentRoot(info), [[NSClassFromString(@"TSDMediaFlagsCommand") alloc] initWithInfo:info wasMediaReplaced:NO isPlaceholder:flag]);
    } else if (!IWSIsMaster(slide) && slide) {
        IWSFail(errAEEventFailed, @"On a slide only an image or a movie can be made a placeholder; text placeholders are defined on master slides.");
    } else if (IWSCanTag(self)) {
        IWSSetPlaceholderTag(slide, info, flag ? [slide tagforNewPlaceholderInfo:info] : nil);
    }
}

- (id)handleReapplyMasterScriptCommand:(NSScriptCommand *)command
{
    return [command performDefaultImplementation];
}

@end

#pragma mark - Slide size and themes

// Each of Keynote's themes comes in two variants, each a template of its own:
// Standard, with slides of 1024 by 768 points, and Wide, 1920 by 1080. The
// themes of the application are the standard ones. A document is made from,
// or given, the variant whose proportions are nearer to those of its slides;
// iWork would take the standard one, and a wide document would get the
// standard masters shrunk to fit in the middle of its slides.
static id IWSThemeVariant(id templateInfo, CGSize size)
{
    if (![templateInfo isKindOfClass:NSClassFromString(@"TSAApplicationTemplateInfo")] || size.width <= 0 || size.height <= 0) return templateInfo;
    // Halfway between 4:3 and 16:9.
    NSUInteger variant = size.width / size.height > (4.0 / 3 + 16.0 / 9) / 2 ? 1 : 0;
    return [[NSClassFromString(@"TSATemplateManager") sharedManager] applicationTemplateWithName:[templateInfo name] variantIndex:variant] ?: templateInfo;
}

// The sizes Keynote's own setters of width and height take.
static BOOL IWSIsSlideDimension(id value)
{
    return [value isKindOfClass:[NSNumber class]] && [value doubleValue] >= 200 && [value doubleValue] <= 4000;
}

@interface IWSKeynoteApplication : NSObject
@end

@implementation IWSKeynoteApplication

// A document made from a wide variant has it for its theme, which isn't
// among the application's themes: theme id "Application/White/Wide".
- (id)valueInOrderedThemeDescriptionsWithUniqueID:(id)identifier
{
    id info = [identifier isKindOfClass:[NSString class]] ? [[NSClassFromString(@"TSATemplateManager") sharedManager] templateInfoForIdentifier:identifier] : nil;
    if (!info) return nil;
    return [[NSClassFromString(@"KNMacThemeDescription") alloc] initWithIdentifier:[info identifier] name:[info displayName]];
}

// export … with properties {export style:Outline}: Outline is also the name
// of a text property, and AppleScript asks for it; the answer is the style.
- (id)scriptOutlineExportStyle
{
    return @(IWSExportOutline);
}

// Keynote > Preferences > Slideshow, "Require password to exit slideshows":
// for every presentation played on this Mac. Keynote keeps a hash of the
// password in its preferences, so a script can change the password but not
// read it.
#define IWSRequireExitPasswordKey @"KNPlaybackPresentationRequirePasswordToExitUserDefaultsKey"

- (BOOL)scriptExitPasswordRequired
{
    return [NSClassFromString(@"KNMacPlaybackExitPasswordController") requiresPasswordToExit];
}

- (void)setScriptExitPasswordRequired:(BOOL)flag
{
    if (flag && ![NSClassFromString(@"KNMacPlaybackExitPasswordController") passwordExists]) {
        IWSFail(errAEEventFailed, @"Slideshows have no exit password yet; give them one first: change exit password to \"…\".");
        return;
    }
    [[NSUserDefaults standardUserDefaults] setBool:flag forKey:IWSRequireExitPasswordKey];
}

// change exit password to "…": the Change Password button of the Slideshow
// preferences, or the sheet that asks for a password when the checkbox is
// first checked. It doesn't check the checkbox.
- (id)handleChangeExitPasswordScriptCommand:(NSScriptCommand *)command
{
    id password = [command evaluatedArguments][@"To"];
    if (![password isKindOfClass:[NSString class]] || ![password length]) return IWSFail(errAECoercionFail, @"The exit password is some text, and can’t be empty.");
    [NSClassFromString(@"KNMacPlaybackExitPasswordController") setPassword:password];
    [[NSUserDefaults standardUserDefaults] synchronize];
    return nil;
}

@end

@interface IWSKeynoteDocumentController : NSObject
@end

@implementation IWSKeynoteDocumentController

// make new document with properties {document theme:theme "White", width:1920, height:1080}
- (id)makeDocumentForScriptingFromTemplateInfo:(id)info error:(NSError **)error
{
    NSScriptCommand *command = [NSScriptCommand currentCommand];
    if ([command isKindOfClass:[NSCreateCommand class]]) {
        NSDictionary *properties = [(NSCreateCommand *)command resolvedKeyDictionary];
        id width = properties[@"widthInPoints"], height = properties[@"heightInPoints"];
        if (IWSIsSlideDimension(width) && IWSIsSlideDimension(height)) info = IWSThemeVariant(info, CGSizeMake([width doubleValue], [height doubleValue]));
    }
    return ZKOrig(id, info, error);
}

@end

#pragma mark - Export

#define IWSExportPDF    @"com.apple.iWork.Keynote.exportPDF"
#define IWSExportImages @"com.apple.iWork.Keynote.exportIMG"
#define IWSExportMovie  @"com.apple.iWork.Keynote.exportQT"

// The options of export that this plugin's dictionary adds, by their keys.
#define IWSExportNotesKey           @"IWSExportPresenterNotes"
#define IWSExportSlidesPerPageKey   @"IWSExportSlidesPerPage"
#define IWSExportBackgroundsKey     @"IWSExportBackgrounds"
#define IWSExportSlideRangeKey      @"IWSExportSlideRange"
#define IWSExportMovieWidthKey      @"IWSExportMovieWidth"
#define IWSExportMovieHeightKey     @"IWSExportMovieHeight"
#define IWSExportMovieCodecKey      @"IWSExportMovieCodec"
#define IWSExportPlaybackKey        @"IWSExportPlayback"
#define IWSExportTransitionDelayKey @"IWSExportTransitionDelay"
#define IWSExportBuildDelayKey      @"IWSExportBuildDelay"
// The slides of a slide range, handed to the exporter with its options.
#define IWSExportSlideNodesKey      @"IWSExportSlideNodes"

// The layouts of the Print panel, its KNPrintWhatTag.
enum { IWSPrintSlides = 0, IWSPrintGrid = 1, IWSPrintHandouts = 2, IWSPrintOutline = 3 };
// The movie format native size; the others are KNMovieExportPreset's
// identifiers.
enum { IWSMovieNativeSize = -1 };
// KNQTExporter's playback types.
enum { IWSPlaybackSelfPlaying = 0, IWSPlaybackRecording = 1 };
#define IWSCodecH264 @"avc1"

static NSInteger IWSExportStyle(NSDictionary *options)
{
    return options[@"KNPrintWhatTag"] ? [options[@"KNPrintWhatTag"] integerValue] : IWSExportIndividualSlides;
}

static BOOL IWSExportHasNotes(NSDictionary *options)
{
    return IWSExportStyle(options) == IWSExportSlideWithNotes || [options[IWSExportNotesKey] boolValue];
}

// A PDF laid out other than as slides, or with what only printing draws
// (slide numbers, the name and date, page margins, no backgrounds), is
// printed to the file, as File ▸ Print does: the exporters of PDF have none
// of those.
static BOOL IWSExportIsPrinted(NSDictionary *options)
{
    NSInteger style = IWSExportStyle(options);
    if (style == IWSExportGrid || style == IWSExportHandouts || style == IWSExportOutline) return YES;
    if ([options[@"KNPrintSlideBorders"] boolValue] || [options[@"KNPrintSlideNumbers"] boolValue] || [options[@"KNPrintDate"] boolValue]) return YES;
    return options[IWSExportBackgroundsKey] && ![options[IWSExportBackgroundsKey] boolValue];
}

// The slides from the first to the last of the slide range, or nil for all
// of them, or if the range isn't two slide numbers in order.
static NSSet *IWSExportSlideNodes(id root, NSDictionary *options)
{
    NSArray *range = options[IWSExportSlideRangeKey];
    if (![range isKindOfClass:[NSArray class]] || [range count] != 2) return nil;
    NSArray *nodes = IWSSlideNodes(root);
    NSInteger first = [range[0] integerValue], last = [range[1] integerValue];
    if (first < 1 || last < first || last > (NSInteger)[nodes count]) return nil;
    return [NSSet setWithArray:[nodes subarrayWithRange:NSMakeRange(first - 1, last - first + 1)]];
}

// The size of the slides in pixels, made smaller if need be to fit in 3840
// by 2160 (or 2160 by 3840), the largest movie the Export panel makes.
static CGSize IWSFitMovieSize(CGSize size)
{
    CGFloat scale = MIN(1, MIN(3840 / MAX(size.width, size.height), 2160 / MIN(size.width, size.height)));
    return CGSizeMake(round(size.width * scale), round(size.height * scale));
}

// The format of a movie, as the Export panel's Format menu makes it; nil for
// the exporter's own choice, or if the size given is out of the bounds of
// the panel's Custom format.
static id IWSMoviePreset(id root, NSDictionary *options)
{
    Class preset = NSClassFromString(@"KNMovieExportPreset");
    CGSize slides = [[root show] size];
    id width = options[IWSExportMovieWidthKey], height = options[IWSExportMovieHeightKey], codec = options[IWSExportMovieCodecKey];
    if (width || height || codec) {
        CGSize size = IWSFitMovieSize(slides);
        if (width && height) size = CGSizeMake([width doubleValue], [height doubleValue]);
        else if (width) size = CGSizeMake([width doubleValue], round([width doubleValue] * slides.height / slides.width));
        else if (height) size = CGSizeMake(round([height doubleValue] * slides.width / slides.height), [height doubleValue]);
        if (MIN(size.width, size.height) < 100 || MAX(size.width, size.height) > 3840 || MIN(size.width, size.height) > 2160) return nil;
        return [[preset alloc] initWithVideoCodec:codec ?: IWSCodecH264 maxVideoSize:size];
    }
    id format = options[@"ExportMoviePreset"];
    if (!format) return nil;
    if ([format integerValue] == IWSMovieNativeSize) return [[preset alloc] initWithVideoCodec:IWSCodecH264 maxVideoSize:IWSFitMovieSize(slides)];
    return [[preset alloc] initWithPresetIdentifier:[format intValue]];
}

// What is wrong with the options of an export, or nil. Each format leaves
// aside the options that aren't its own, as iWork did.
static NSString *IWSExportProblem(id root, NSString *format, NSDictionary *options)
{
    if ([format isEqualToString:IWSExportPDF]) {
        NSInteger style = IWSExportStyle(options);
        id perPage = options[IWSExportSlidesPerPageKey];
        if (perPage && style == IWSExportGrid && ![@[@2, @4, @6, @9, @16] containsObject:@([perPage integerValue])]) return @"A grid has 2, 4, 6, 9 or 16 slides per page.";
        if (perPage && style == IWSExportHandouts && ([perPage integerValue] < 1 || [perPage integerValue] > 4)) return @"Handouts have 1 to 4 slides per page.";
        if (perPage && style != IWSExportGrid && style != IWSExportHandouts) return @"Slides per page is for export style grid or Handouts.";
        if ([options[IWSExportNotesKey] boolValue] && (style == IWSExportGrid || style == IWSExportOutline)) return @"A grid or an outline has no presenter notes; slides and handouts can have them.";
        if (options[IWSExportNotesKey] && ![options[IWSExportNotesKey] boolValue] && style == IWSExportSlideWithNotes) return @"Export style SlideWithNotes has the presenter notes.";
        if (options[@"TSKExportOptionsImageQuality"] && IWSExportIsPrinted(options)) return @"The PDF image quality is for a PDF of slides, without slide numbers, date, borders or hidden backgrounds. The other PDFs are printed, with the images as they are or at draft quality.";
    }
    // A range of slides is what the Print panel and the Images tab of the
    // Export panel offer; the other formats have all the slides.
    BOOL ranged = [format isEqualToString:IWSExportPDF] || [format isEqualToString:IWSExportImages];
    if (options[IWSExportSlideRangeKey] && !ranged) return @"A slide range is for a PDF or for slide images; the other formats have all the slides.";
    if (ranged && options[IWSExportSlideRangeKey] && !IWSExportSlideNodes(root, options)) {
        return [NSString stringWithFormat:@"The slide range is the numbers of the first and the last slide to export, from 1 to %lu: {2, 5} for slides 2 to 5.", (unsigned long)[IWSSlideNodes(root) count]];
    }
    if ([format isEqualToString:IWSExportMovie]) {
        BOOL custom = options[IWSExportMovieWidthKey] || options[IWSExportMovieHeightKey] || options[IWSExportMovieCodecKey];
        if (custom && options[@"ExportMoviePreset"]) return @"A movie has a movie format, or a size and compression type of its own, not both.";
        if (custom && !IWSMoviePreset(root, options)) return @"A movie is from 100 to 3840 pixels wide and high, and at most 2160 pixels in its smaller dimension.";
        if ([options[IWSExportPlaybackKey] integerValue] == IWSPlaybackRecording && ![[root show] recording]) return @"The slideshow hasn’t been recorded (Play ▸ Record Slideshow).";
        for (NSString *key in @[IWSExportTransitionDelayKey, IWSExportBuildDelayKey]) {
            if (options[key] && [options[key] doubleValue] < 0) return @"A delay is 0 seconds or more.";
        }
    }
    return nil;
}

// Puts the printed PDF where it was asked for. Printing has no password: with
// one, the pages are written anew to an encrypted PDF.
static BOOL IWSSavePrintedPDF(NSURL *printed, NSURL *url, NSString *password, NSError **error)
{
    NSFileManager *files = [NSFileManager defaultManager];
    if (![password length]) {
        [files removeItemAtURL:url error:NULL];
        return [files copyItemAtURL:printed toURL:url error:error];
    }
    CGPDFDocumentRef pdf = CGPDFDocumentCreateWithURL((__bridge CFURLRef)printed);
    NSDictionary *info = @{(__bridge id)kCGPDFContextUserPassword: password, (__bridge id)kCGPDFContextOwnerPassword: password};
    CGContextRef context = pdf ? CGPDFContextCreateWithURL((__bridge CFURLRef)url, NULL, (__bridge CFDictionaryRef)info) : NULL;
    if (!context) {
        CGPDFDocumentRelease(pdf);
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError userInfo:@{NSURLErrorKey: url}];
        return NO;
    }
    for (size_t index = 1; index <= CGPDFDocumentGetNumberOfPages(pdf); index++) {
        CGPDFPageRef page = CGPDFDocumentGetPage(pdf, index);
        CGRect box = CGPDFPageGetBoxRect(page, kCGPDFMediaBox);
        CGContextBeginPage(context, &box);
        CGContextDrawPDFPage(context, page);
        CGContextEndPage(context);
    }
    CGPDFContextClose(context);
    CGContextRelease(context);
    CGPDFDocumentRelease(pdf);
    return YES;
}

// A PDF made as File ▸ Print makes one with the Keynote settings of the
// Print panel (KNMacPrintView and the exporters of grids, handouts and
// outlines), printed to a file.
static id IWSPrintPDF(NSDocument *document, NSURL *url, NSDictionary *options)
{
    NSInteger style = IWSExportStyle(options), perPage = [options[IWSExportSlidesPerPageKey] integerValue];
    NSInteger layout = style == IWSExportGrid ? IWSPrintGrid : style == IWSExportHandouts ? IWSPrintHandouts : style == IWSExportOutline ? IWSPrintOutline : IWSPrintSlides;
    BOOL notes = IWSExportHasNotes(options);
    NSString *name = [[[NSProcessInfo processInfo] globallyUniqueString] stringByAppendingPathExtension:@"pdf"];
    NSURL *printed = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:name]];
    NSMutableDictionary *settings = [NSMutableDictionary dictionary];
    settings[@"KNPrintInittedV2"] = @YES;
    settings[@"KNPrintWhatTag"] = @(layout);
    settings[@"KNPrintSlidesWithNotes"] = @(layout == IWSPrintSlides && notes);
    settings[@"KNPrintAddNotesToHandout"] = @(layout == IWSPrintHandouts && notes);
    settings[@"KNPrintHandoutDivider"] = @YES;
    // The Print panel counts the slides of handouts from 0.
    settings[@"KNPrintSlidesPerHandoutPage"] = @(layout == IWSPrintHandouts && perPage ? perPage - 1 : 2);
    settings[@"KNPrintSlidesPerGridPage"] = @(layout == IWSPrintGrid && perPage ? perPage : 4);
    settings[@"KNPrintUsePageMargins"] = @([options[@"KNPrintSlideBorders"] boolValue]);
    settings[@"KNPrintSlideNumbers"] = @([options[@"KNPrintSlideNumbers"] boolValue]);
    settings[@"KNPrintDate"] = @([options[@"KNPrintDate"] boolValue]);
    settings[@"KNPrintBackgrounds"] = @(options[IWSExportBackgroundsKey] ? [options[IWSExportBackgroundsKey] boolValue] : YES);
    settings[@"KNPrintEachBuild"] = @([options[@"KNPrintEachBuild"] boolValue]);
    settings[@"KNPrintHiddenSlides"] = @([options[@"KNPrintHiddenSlides"] boolValue]);
    settings[@"KNPrintDraftQuality"] = @([options[@"KNPrintDraftQuality"] boolValue]);
    NSSet *nodes = IWSExportSlideNodes([document documentRoot], options);
    settings[NSPrintSelectionOnly] = @(nodes != nil);
    if (nodes) settings[IWSExportSlideNodesKey] = nodes;
    settings[NSPrintJobDisposition] = NSPrintSaveJob;
    settings[NSPrintJobSavingURL] = printed;
    // The settings go into the document's print info, where the Print panel
    // would find them next time; what was there is put back.
    NSMutableDictionary *printInfo = [[document printInfo] dictionary];
    NSMutableDictionary *before = [NSMutableDictionary dictionary];
    for (id key in settings) {
        if (printInfo[key]) before[key] = printInfo[key];
    }
    NSError *error = nil;
    NSPrintOperation *operation = [document printOperationWithSettings:settings error:&error];
    [operation setShowsPrintPanel:NO];
    [operation setShowsProgressPanel:NO];
    BOOL done = [operation runOperation];
    for (id key in settings) {
        if (before[key]) printInfo[key] = before[key];
        else [printInfo removeObjectForKey:key];
    }
    if (done) done = IWSSavePrintedPDF(printed, url, options[@"TSKExportOptionsPassphrase"], &error);
    [[NSFileManager defaultManager] removeItemAtURL:printed error:NULL];
    if (!done) return IWSFail(errAEEventFailed, @"The PDF couldn’t be made%@", error ? [@": " stringByAppendingString:[error localizedDescription]] : @".");
    return nil;
}

// The options of export are a record type of Keynote's dictionary, which
// Cocoa reads a record with because the command names it. This plugin's
// dictionary has the record type again, with more options and enumerations
// with more values (grid, extra large and so on): the app's takes its fields
// from it.
@interface IWSKeynoteExportOptions : NSObject
@end

@implementation IWSKeynoteExportOptions

- (id)fieldDescriptionForAppleEventCode:(FourCharCode)code
{
    static id additions;
    if (!additions) {
        BOOL valid = NO;
        additions = [[NSScriptSuiteRegistry sharedScriptSuiteRegistry] _typeDescriptionForName:@"export options" suiteName:@"Keynote Additions" isValid:&valid];
    }
    if (additions && self != additions && [[(id)self name] isEqualToString:@"export options"]) {
        // Two of the options compile as other terms: date as AppleScript's
        // class date, borders as the plural of border (a record of tables).
        if (code == 'ldt ') code = 'Kxpd';
        if (code == 'TbBd') code = 'Kxpb';
        id field = [additions fieldDescriptionForAppleEventCode:code];
        if (field) return field;
    }
    return ZKOrig(id, code);
}

@end

// The slides of a slide range, for the exporters (export … with properties
// {slide range:{2, 5}}) and for printing, as the Print panel's Selection
// prints the slides selected.
@interface IWSKeynoteExporter : NSObject
@end

@implementation IWSKeynoteExporter

- (void)setOptions:(NSDictionary *)options
{
    ZKOrig(void, options);
    NSSet *nodes = options[IWSExportSlideNodesKey];
    if (!nodes) return;
    [self setPrintingSelectedSlides:YES];
    [self setSelectedSlideNodes:nodes];
}

@end

@interface IWSKeynotePrintView : NSObject
@end

@implementation IWSKeynotePrintView

- (void)p_setupExporter:(id)exporter
{
    ZKOrig(void, exporter);
    NSSet *nodes = [[(id)self printInfo] dictionary][IWSExportSlideNodesKey];
    if (nodes) [exporter setSelectedSlideNodes:nodes];
}

@end

#pragma mark - The document

@interface IWSKeynoteDocument : NSObject
@end

@implementation IWSKeynoteDocument

#pragma mark Slide size and theme

// Keynote changes the size of the slides as the Document inspector does: the
// slides and the masters are scaled to fit the new size, keeping their
// proportions, and centred in it. A width and a height given together are one
// change, not two that would each scale the slides.
- (void)setScriptingProperties:(NSDictionary *)properties
{
    id width = properties[@"widthInPoints"], height = properties[@"heightInPoints"];
    if (IWSIsSlideDimension(width) && IWSIsSlideDimension(height)) {
        id root = [self documentRoot];
        CGSize size = CGSizeMake([width integerValue], [height integerValue]);
        if (!CGSizeEqualToSize(size, [[root show] size])) [root changeShowSizeTo:size];
        NSMutableDictionary *others = [properties mutableCopy];
        [others removeObjectsForKeys:@[@"widthInPoints", @"heightInPoints"]];
        properties = others;
    }
    ZKOrig(void, properties);
}

// A theme is applied in the variant that suits the slides, which keep their
// size. (iWork would give them the size of the theme's standard variant.)
- (void)setThemeDescription:(id)description
{
    if ([description isKindOfClass:[NSScriptObjectSpecifier class]]) description = [description objectsByEvaluatingSpecifier];
    id root = [self documentRoot];
    CGSize size = [[root show] size];
    id info = [description isKindOfClass:NSClassFromString(@"KNMacThemeDescription")] ? [[NSClassFromString(@"TSATemplateManager") sharedManager] templateInfoForIdentifier:[description identifier]] : nil;
    id variant = IWSThemeVariant(info, size);
    if (variant && ![[variant identifier] isEqualToString:[info identifier]]) {
        description = [[NSClassFromString(@"KNMacThemeDescription") alloc] initWithIdentifier:[variant identifier] name:[description name]];
    }
    ZKOrig(void, description);
    if ([[NSScriptCommand currentCommand] scriptErrorNumber] == noErr && !CGSizeEqualToSize([[root show] size], size)) [root changeShowSizeTo:size];
}

#pragma mark Presentation type

// The Presentation Type of the Document inspector, and the delays of a
// self-playing slideshow, changed by the commands the inspector makes.
enum { IWSPresentationNormal = 0, IWSPresentationSelfPlaying = 1, IWSPresentationLinksOnly = 2 };
enum { IWSSoundtrackPlayOnce = 0, IWSSoundtrackLoop = 1, IWSSoundtrackOff = 2 };

static id IWSShowCommands(id root)
{
    return [[NSClassFromString(@"KNShowCommandProvider") alloc] initWithShow:[root show]];
}

- (NSInteger)scriptPresentationType
{
    return [(id <KNShow>)[[self documentRoot] show] mode];
}

- (void)setScriptPresentationType:(NSInteger)type
{
    if (type != IWSPresentationNormal && type != IWSPresentationSelfPlaying && type != IWSPresentationLinksOnly) {
        IWSFail(errAECoercionFail, @"The presentation type is normal, links only or self playing.");
        return;
    }
    id root = [self documentRoot];
    if (type != [(id <KNShow>)[root show] mode]) IWSEnqueue(root, [IWSShowCommands(root) commandToSetShowMode:@(type)]);
}

- (double)scriptTransitionDelay
{
    return [[[self documentRoot] show] autoplayTransitionDelay];
}

- (void)setScriptTransitionDelay:(double)delay
{
    if (delay < 0) {
        IWSFail(errAECoercionFail, @"A delay is 0 seconds or more.");
        return;
    }
    id root = [self documentRoot];
    if (delay != [[root show] autoplayTransitionDelay]) IWSEnqueue(root, [IWSShowCommands(root) commandToSetShowTransitionDelay:@(delay)]);
}

- (double)scriptBuildDelay
{
    return [[[self documentRoot] show] autoplayBuildDelay];
}

- (void)setScriptBuildDelay:(double)delay
{
    if (delay < 0) {
        IWSFail(errAECoercionFail, @"A delay is 0 seconds or more.");
        return;
    }
    id root = [self documentRoot];
    if (delay != [[root show] autoplayBuildDelay]) IWSEnqueue(root, [IWSShowCommands(root) commandToSetShowBuildDelay:@(delay)]);
}

#pragma mark Soundtrack

// The Soundtrack of the Document inspector's Audio pane: sound files played
// one after the other through the slideshow. Each change gives the show a
// changed copy of its soundtrack, as the pane does when files are added.
static void IWSChangeSoundtrack(id root, void (^change)(id soundtrack))
{
    id show = [root show];
    id soundtrack = [[show soundtrack] copy] ?: [[NSClassFromString(@"KNSoundtrack") alloc] initWithContext:[root context]];
    change(soundtrack);
    IWSEnqueue(root, [IWSShowCommands(root) commandToSetSoundtrack:soundtrack]);
}

- (NSArray *)scriptSoundtrackFiles
{
    NSMutableArray *files = [NSMutableArray array];
    for (id data in [[[[self documentRoot] show] soundtrack] media]) {
        NSURL *file = IWSFileForData(data);
        if (file) [files addObject:file];
    }
    return files;
}

- (void)setScriptSoundtrackFiles:(id)files
{
    if (![files isKindOfClass:[NSArray class]]) files = files ? @[files] : @[];
    id root = [self documentRoot];
    NSMutableArray *media = [NSMutableArray array];
    for (id file in files) {
        NSURL *url = IWSFileURL(file);
        if (!url) {
            IWSFail(errAECoercionFail, @"A soundtrack is a list of sound files.");
            return;
        }
        NSError *error = nil;
        id sound = IWSImportMedia(url, root, &error);
        if (![sound isKindOfClass:NSClassFromString(@"TSDMovieInfo")] || ![sound isAudioOnly]) {
            if (error && !sound) IWSFail(errAEEventFailed, @"%@", [error localizedDescription]);
            else IWSFail(errAEEventFailed, @"The file “%@” isn’t sound.", [url lastPathComponent]);
            return;
        }
        [media addObject:[sound movieData]];
    }
    IWSChangeSoundtrack(root, ^(id soundtrack) { [soundtrack setMedia:media]; });
}

- (NSInteger)scriptSoundtrackPlayback
{
    id soundtrack = [[[self documentRoot] show] soundtrack];
    return soundtrack ? [(id <KNShow>)soundtrack mode] : IWSSoundtrackOff;
}

- (void)setScriptSoundtrackPlayback:(NSInteger)playback
{
    if (playback != IWSSoundtrackPlayOnce && playback != IWSSoundtrackLoop && playback != IWSSoundtrackOff) {
        IWSFail(errAECoercionFail, @"The soundtrack playback is play once, loop or off.");
        return;
    }
    if (playback == [self scriptSoundtrackPlayback]) return;
    IWSChangeSoundtrack([self documentRoot], ^(id soundtrack) { [(id <KNShow>)soundtrack setMode:(int)playback]; });
}

// In percent, as the pane's slider goes from none to full.
- (NSInteger)scriptSoundtrackVolume
{
    id soundtrack = [[[self documentRoot] show] soundtrack];
    return soundtrack ? lround([soundtrack volume] * 100) : 100;
}

- (void)setScriptSoundtrackVolume:(NSInteger)volume
{
    if (volume < 0 || volume > 100) {
        IWSFail(errAECoercionFail, @"The volume of the soundtrack is from 0 to 100 percent.");
        return;
    }
    if (volume == [self scriptSoundtrackVolume]) return;
    IWSChangeSoundtrack([self documentRoot], ^(id soundtrack) { [soundtrack setVolume:volume / 100.0f]; });
}

#pragma mark Recording

// Play > Record Slideshow keeps a narration with the presentation, and when
// each slide and build was shown; Play > Clear Recording takes it away.
- (BOOL)scriptRecorded
{
    return [[[self documentRoot] show] recording] != nil;
}

- (void)setScriptRecorded:(BOOL)flag
{
    id root = [self documentRoot], show = [root show];
    if (flag == ([show recording] != nil)) return;
    if (flag) {
        IWSFail(errAEEventFailed, @"A slideshow is recorded as it is played, with Play > Record Slideshow.");
        return;
    }
    IWSEnqueue(root, [[NSClassFromString(@"KNCommandShowRemoveRecording") alloc] initWithShow:show]);
}

- (id)handleOptimizeMoviesScriptCommand:(NSScriptCommand *)command
{
    return [command performDefaultImplementation];
}

#pragma mark Export

- (id)handleExportScriptCommand:(NSScriptCommand *)command
{
    NSDictionary *arguments = [command evaluatedArguments];
    NSString *format = arguments[@"ExportFormat"];
    NSMutableDictionary *options = [arguments[@"ExportProperties"] isKindOfClass:[NSDictionary class]] ? [arguments[@"ExportProperties"] mutableCopy] : [NSMutableDictionary dictionary];
    // Written out in the command, {export style:Outline} holds the property
    // that Outline is also the name of, unasked; asked, it is the style.
    BOOL asked = NO;
    for (id key in [options allKeys]) {
        if (![options[key] isKindOfClass:[NSScriptObjectSpecifier class]]) continue;
        id value = [options[key] objectsByEvaluatingSpecifier];
        if (!value) return IWSFail(errAECoercionFail, @"An export option is a value, not a reference.");
        options[key] = value;
        asked = YES;
    }
    if (asked) {
        NSMutableDictionary *given = [[command arguments] mutableCopy];
        given[@"ExportProperties"] = options;
        [command setArguments:given];
    }
    id root = [self documentRoot];
    NSString *problem = IWSExportProblem(root, format, options);
    if (problem) return IWSFail(errAEEventFailed, @"%@", problem);
    // The notes of a document that was edited without this plugin may
    // have been left unmarked.
    for (id node in IWSSlideNodes(root)) IWSUpdateHasNote(node);
    if ([format isEqual:IWSExportPDF] && IWSExportIsPrinted(options)) {
        id destination = arguments[@"Destination"];
        NSURL *url = [destination isKindOfClass:[NSURL class]] ? destination : [NSURL fileURLWithPath:[destination description]];
        return IWSPrintPDF((NSDocument *)self, url, options);
    }
    return ZKOrig(id, command);
}

// The options in the terms of the exporters. iWork passed on to slide images
// the options of images alone, and gave movies the size of the format before
// the one asked for (small was 128 by 96 pixels). A movie could only be
// exported to a file named .m4v, though the Export panel saves an Apple ProRes
// movie as a QuickTime movie, named .mov; the exporter writes the file at the
// destination of the command whatever name iWork was shown here.
- (id)exportInfoForURL:(NSURL *)url scriptExportFormat:(NSString *)format options:(NSDictionary *)options
{
    NSMutableDictionary *given = [options mutableCopy] ?: [NSMutableDictionary dictionary];
    if ([format isEqualToString:IWSExportPDF]) {
        given[@"KNPrintSlidesWithNotes"] = @(IWSExportHasNotes(options));
        given[@"KNPrintWhatTag"] = @0;
    }
    [given removeObjectForKey:@"ExportMoviePreset"];
    if ([format isEqualToString:IWSExportMovie] && [[url pathExtension] caseInsensitiveCompare:@"mov"] == NSOrderedSame) {
        url = [[url URLByDeletingPathExtension] URLByAppendingPathExtension:@"m4v"];
    }
    id <TSUPair> info = ZKOrig(id, url, format, given);
    if (![[info second] isKindOfClass:[NSDictionary class]]) return info;
    NSMutableDictionary *exporterOptions = [[info second] mutableCopy];
    id root = [self documentRoot];
    if ([format isEqualToString:IWSExportImages] && options[@"KNPrintHiddenSlides"]) exporterOptions[@"KNPrintHiddenSlides"] = options[@"KNPrintHiddenSlides"];
    if ([format isEqualToString:IWSExportMovie]) {
        id preset = IWSMoviePreset(root, options);
        if (preset) exporterOptions[@"KNQTExporterExportPresetKey"] = preset;
        if (options[IWSExportPlaybackKey]) exporterOptions[@"KNQTExporterExportPlaybackTypeKey"] = options[IWSExportPlaybackKey];
        if (options[IWSExportTransitionDelayKey]) exporterOptions[@"KNQTExporterExportAutoplayTransitionDelayKey"] = options[IWSExportTransitionDelayKey];
        if (options[IWSExportBuildDelayKey]) exporterOptions[@"KNQTExporterExportAutoplayBuildDelayKey"] = options[IWSExportBuildDelayKey];
    }
    NSSet *nodes = IWSExportSlideNodes(root, options);
    if (nodes) exporterOptions[IWSExportSlideNodesKey] = nodes;
    return [NSClassFromString(@"TSUPair") pairWithFirst:[info first] second:exporterOptions];
}

#pragma mark Slides

// iWork answered for a master slide that isn't there with an object for no
// slide at all, and a script that set a slide's base slide to it was told
// that the slide couldn't be set to it, rather than that there is no such
// master slide.
- (id)valueInOrderedMastersWithName:(NSString *)name
{
    id master = ZKOrig(id, name);
    return [master slideNode] ? master : nil;
}

// iWork answers with the slide that the document was last saved showing,
// which isn't the slide in the window after the selection has changed. While
// the slideshow plays, the current slide is the one it shows.
- (id)scriptingCurrentSlide
{
    id controller = IWSWindowController([self documentRoot]);
    id node = [controller isPlayingShow] ? [[[controller playbackPresentationController] playbackController] currentSlideNode] : nil;
    if (!node) node = [[controller slideTreeEditor] slideNodeToEdit];
    if (node && [[node slide] isKindOfClass:NSClassFromString(@"KNSlide")]) return IWSSlideProxy(node);
    return ZKOrig(id);
}

static void IWSSelect(id root, id selection, id model)
{
    [IWSWindowController(root) setSelection:selection onModel:model withFlags:0];
}

// Master slides, and what is on them, are selected as the window has them
// when it edits master slides (View ▸ Edit Master Slides); slides and their
// items, as it has them otherwise.
static void IWSShowMasterSlides(id root, BOOL masters)
{
    id controller = IWSWindowController(root);
    if ([[controller uiLayout] isShowingMasterSlides] != masters) [controller p_setMasterSlidesVisible:masters];
}

// The canvas the window shows: of the slide, or of the master slide, it edits.
static id IWSShownCanvasController(id root)
{
    return [IWSWindowController(root) interactiveCanvasControllerForModel:nil];
}

static BOOL IWSSelectSlides(id root, NSArray *slides)
{
    NSMutableSet *nodes = [NSMutableSet set];
    BOOL masters = IWSIsMasterProxy([slides firstObject]);
    for (id slide in slides) {
        if ((masters ? !IWSIsMasterProxy(slide) : !IWSIsSlideProxy(slide)) || IWSDocumentRoot([slide slideNode]) != root) return NO;
        [nodes addObject:[slide slideNode]];
    }
    id node = [[slides lastObject] slideNode];
    id selection = [[NSClassFromString(@"KNSlideCollectionSelection") alloc] initWithSlideNodes:nodes slideNodeToEdit:node];
    IWSShowMasterSlides(root, masters);
    IWSSelect(root, selection, node);
    if (masters) return YES;
    // The window, when it is already showing the slide and has just had
    // text of its notes changed, selects that slide alone. The navigator's
    // own editor takes the selection as it is.
    id editor = [IWSWindowController(root) slideTreeEditor];
    if (![[(id <KNSlideCollectionSelection>)[editor selection] slideNodes] isEqualToSet:nodes]) [editor setSelection:selection withFlags:0];
    return YES;
}

// Selects items of the slide of a node: by way of the window, which shows
// the slide, and if the window won't (it doesn't always, just after text has
// been changed elsewhere) with the editors of the navigator and the canvas.
static BOOL IWSSelectItems(id root, id item, NSSet *infos, id node)
{
    id controller = IWSWindowController(root);
    if ([[node slide] isKindOfClass:NSClassFromString(@"KNMasterSlide")]) {
        IWSSelectSlides(root, @[IWSSlideProxy(node)]);
        id canvas = IWSShownCanvasController(root);
        [canvas layoutIfNeeded];
        id editor = [canvas canvasEditor];
        [editor setSelection:[editor canvasSelectionWithInfos:infos]];
        return [[[editor selection] infos] isEqualToSet:infos];
    }
    IWSShowMasterSlides(root, NO);
    id canvas = [[item container] interactiveCanvasControllerForInfoProxy:item];
    IWSSelect(root, [[canvas canvasEditor] canvasSelectionWithInfos:infos], node);
    canvas = [[item container] interactiveCanvasControllerForInfoProxy:item];
    if ([[[[canvas canvasEditor] selection] infos] isEqualToSet:infos]) return YES;
    if ([[controller slideTreeEditor] slideNodeToEdit] != node) {
        [[controller slideTreeEditor] setSelection:[[NSClassFromString(@"KNSlideCollectionSelection") alloc] initWithSlideNodes:[NSSet setWithObject:node] slideNodeToEdit:node] withFlags:0];
    }
    canvas = [[item container] interactiveCanvasControllerForInfoProxy:item];
    [canvas layoutIfNeeded];
    id editor = [canvas canvasEditor];
    [editor setSelection:[editor canvasSelectionWithInfos:infos]];
    return [[[editor selection] infos] isEqualToSet:infos];
}

- (void)setScriptingCurrentSlide:(id)slide
{
    NSMutableArray *slides = [NSMutableArray array];
    IWSCollectObjects(slide, slides);
    if ([slides count] != 1 || !IWSIsSlideProxy(slides[0]) || !IWSSelectSlides([self documentRoot], slides)) {
        IWSFail(errAECoercionFail, @"The current slide is one of the slides of the document.");
    }
}

#pragma mark Selection

// What is selected, from the editors of the window: the one for text that is
// being edited, the one for the canvas, the one for the navigator. Each has
// its selection, and the most particular one that has something counts.

static id IWSSelectedText(id editor)
{
    id storage = [editor storage];
    NSRange range = [(id <TSWPSelection>)[editor selection] range];
    id parent = [storage parentInfo], text = nil, item = nil;
    if ([parent isKindOfClass:NSClassFromString(@"KNNoteInfo")]) {
        item = IWSSlideProxy([[parent parentInfo] slideNode]);
        text = [item presenterNotes];
    } else if ([parent isKindOfClass:NSClassFromString(@"TSWPShapeInfo")]) {
        item = IWSItemProxy(parent);
        text = [item respondsToSelector:@selector(scriptObjectText)] ? [item scriptObjectText] : nil;
    }
    if (!IWSIsText(text) || [text storage] != storage) return nil;
    NSRange whole = [text storageRange];
    if (range.length == 0 || range.location < whole.location || NSMaxRange(range) > NSMaxRange(whole)) return item;
    // Text doesn't keep its container either, and these are new.
    objc_setAssociatedObject(text, &IWSItemProxyContainerKey, item, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (NSEqualRanges(range, whole)) return text;
    id stretch = IWSTextRange(text, range);
    objc_setAssociatedObject(stretch, &IWSItemProxyContainerKey, text, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return stretch;
}

static NSArray *IWSSelectedSlides(id root, id selection)
{
    NSArray *nodes = IWSSlideNodes(root);
    NSArray *selected = [[[(id <KNSlideCollectionSelection>)selection slideNodes] allObjects] sortedArrayUsingComparator:^NSComparisonResult(id one, id other) {
        return [@([nodes indexOfObjectIdenticalTo:one]) compare:@([nodes indexOfObjectIdenticalTo:other])];
    }];
    NSMutableArray *slides = [NSMutableArray array];
    for (id node in selected) {
        id slide = IWSSlideProxy(node);
        if (slide) [slides addObject:slide];
    }
    return slides;
}

// A property of type "any" is answered with a descriptor: Cocoa makes one
// of a single object for it, but not of a list of objects.
static NSAppleEventDescriptor *IWSDescriptorForObjects(NSArray *objects)
{
    NSAppleEventDescriptor *list = [NSAppleEventDescriptor listDescriptor];
    for (id object in objects) {
        NSAppleEventDescriptor *descriptor = [[object objectSpecifier] descriptor];
        if (descriptor) [list insertDescriptor:descriptor atIndex:0];
    }
    return list;
}

// The notes of the slide the window shows are edited on a canvas of their
// own, with editors of their own; text selected in them is the selection
// while they have the keyboard.
static id IWSNotesCanvasController(id root)
{
    id controller = IWSWindowController(root), storage = [[[[[controller slideTreeEditor] slideNodeToEdit] slide] note] containedStorage];
    id canvas = storage ? [controller interactiveCanvasControllerForModel:storage] : nil;
    return [canvas isKindOfClass:NSClassFromString(@"KNNoteInteractiveCanvasController")] ? canvas : nil;
}

static id IWSSelection(id root)
{
    id controller = IWSWindowController(root);
    BOOL notesHaveKeyboard = [[[controller window] firstResponder] isKindOfClass:NSClassFromString(@"KNNoteCanvasView")];
    if (notesHaveKeyboard) {
        controller = IWSNotesCanvasController(root);
    } else if ([[controller uiLayout] isShowingMasterSlides]) {
        controller = IWSShownCanvasController(root);
    }
    NSArray *editors = [[controller editorController] currentEditors];
    BOOL hasCells = NO;
    for (id editor in [editors reverseObjectEnumerator]) {
        id selection = [editor respondsToSelector:@selector(selection)] ? [editor selection] : nil;
        if ([editor isKindOfClass:NSClassFromString(@"TSWPEditingController")] && [selection isKindOfClass:NSClassFromString(@"TSWPSelection")]) {
            id text = IWSSelectedText(editor);
            if (text) return text;
        } else if ([selection isKindOfClass:NSClassFromString(@"TSTTableSelection")]) {
            hasCells = [selection selectionType] != IWSTableSelectionWholeTable;
        } else if ([selection isKindOfClass:NSClassFromString(@"TSDCanvasSelection")]) {
            NSMutableArray *items = [NSMutableArray array];
            for (id info in [selection infos]) {
                id item = IWSItemProxy(info);
                if (item) [items addObject:item];
            }
            // A table with cells selected is the cells.
            if (hasCells && [items count] == 1 && [items[0] respondsToSelector:@selector(scriptSelection)]) {
                id range = [items[0] scriptSelection];
                if (range) return range;
            }
            if ([items count]) {
                NSArray *siblings = [[items[0] container] valueForKey:@"scriptAllItems"];
                return [items sortedArrayUsingComparator:^NSComparisonResult(id one, id other) {
                    return [@([siblings indexOfObject:one]) compare:@([siblings indexOfObject:other])];
                }];
            }
        } else if ([selection isKindOfClass:NSClassFromString(@"KNSlideCollectionSelection")]) {
            return IWSSelectedSlides(root, selection);
        }
    }
    return @[];
}

- (id)scriptSelection
{
    id selection = IWSSelection([self documentRoot]);
    if ([selection isKindOfClass:[NSArray class]]) return IWSDescriptorForObjects(selection);
    return [[selection objectSpecifier] descriptor] ?: [NSAppleEventDescriptor listDescriptor];
}

- (void)setScriptSelection:(id)value
{
    id root = [self documentRoot];
    NSMutableArray *objects = [NSMutableArray array];
    IWSCollectObjects(value, objects);
    id first = [objects firstObject];
    Class itemClass = NSClassFromString(@"TMAScriptInfoProxy");

    if ([objects count] == 0) {
        id node = [IWSShownCanvasController(root) slideNode];
        if (node) IWSSelect(root, [NSClassFromString(@"TSDCanvasSelection") emptySelection], node);
    } else if (IWSIsSlideProxy(first) || IWSIsMasterProxy(first)) {
        if (!IWSSelectSlides(root, objects)) IWSFail(errAEEventFailed, @"The selection can be slides of the document, master slides, or items of one of them.");
    } else if (IWSIsText(first) && IWSDocumentRoot([first storage]) == root) {
        // "words 2 thru 4 of …" is several objects, and one stretch of text.
        NSRange range = [first storageRange];
        for (id object in objects) {
            if (!IWSIsText(object) || [object storage] != [first storage]) {
                IWSFail(errAEEventFailed, @"The text to select must be in one piece.");
                return;
            }
            range = NSUnionRange(range, [object storageRange]);
        }
        // Notes are selected in the notes pane, which is shown for them first
        // as View ▸ Show Presenter Notes shows it.
        id controller = IWSWindowController(root), slide = [[first storage] parentInfo];
        BOOL isNote = [slide isKindOfClass:NSClassFromString(@"KNNoteInfo")];
        while ([slide isKindOfClass:NSClassFromString(@"TSDDrawableInfo")] || [slide isKindOfClass:NSClassFromString(@"KNNoteInfo")]) slide = [slide parentInfo];
        BOOL onMaster = [slide isKindOfClass:NSClassFromString(@"KNMasterSlide")];
        if (onMaster) {
            IWSSelectSlides(root, @[IWSSlideProxy([slide slideNode])]);
        } else {
            IWSShowMasterSlides(root, NO);
        }
        if (isNote && ![[controller uiLayout] isShowingPresenterNotes]) [controller showOrHidePresenterNotes:nil];
        IWSSelect(root, [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:range], [first storage]);
        // Text is selected in an editor, which the window makes if it can.
        id canvas = isNote ? [controller interactiveCanvasControllerForModel:[first storage]] : onMaster ? IWSShownCanvasController(root) : controller;
        for (id editor in [[canvas editorController] currentEditors]) {
            if ([editor isKindOfClass:NSClassFromString(@"TSWPEditingController")] && [editor storage] == [first storage]) return;
        }
        IWSFail(errAEEventFailed, @"That text can’t be selected in the window as it is.");
    } else if ([first isKindOfClass:NSClassFromString(@"TMAScriptCellRangeWrapper")] && [objects count] == 1) {
        [[first tableInfoProxy] setScriptSelection:first];
    } else if ([first isKindOfClass:itemClass]) {
        id parent = [[first info] parentInfo];
        NSMutableSet *infos = [NSMutableSet set];
        for (id object in objects) {
            if (![object isKindOfClass:itemClass] || IWSIsSlideProxy(object) || IWSIsMasterProxy(object) || [[object info] parentInfo] != parent || IWSDocumentRoot(parent) != root) {
                IWSFail(errAEEventFailed, @"The selection can be slides of the document, master slides, or items of one of them.");
                return;
            }
            [infos addObject:[object info]];
        }
        id slide = parent;
        while ([slide isKindOfClass:NSClassFromString(@"TSDGroupInfo")]) slide = [slide parentInfo];
        if (![slide isKindOfClass:NSClassFromString(@"KNAbstractSlide")] || !IWSSelectItems(root, first, infos, [slide slideNode])) {
            IWSFail(errAEEventFailed, @"The items couldn’t be selected.");
        }
    } else {
        IWSFail(errAECoercionFail, @"The selection can be slides of the document, items of one slide, text, or cells of a table.");
    }
}

@end

#pragma mark - Optimizing movies

// optimize movies document 1, or optimize movies {movie 1 of slide 2}: File
// > Optimize Movies for iOS, or Format > Movie > Optimize Movie for iOS,
// without the alert that asks first: the movies that iOS devices can't play
// are converted to a format they can, in one step for Undo. Keynote shows
// the progress in a sheet; the command waits for it to finish, for up to
// ten minutes.
@interface IWSOptimizeMoviesCommand : NSScriptCommand
@end

@implementation IWSOptimizeMoviesCommand

// What the menu items ask for: movies that play on all devices.
enum { IWSMovieCompatibleWithAllDevices = 4 };

- (id)executeCommand
{
    return [self performDefaultImplementation];
}

- (id)performDefaultImplementation
{
    NSMutableArray *objects = [NSMutableArray array];
    IWSCollectObjects([self evaluatedReceivers], objects);
    if (![objects count]) IWSCollectObjects([self directParameter], objects);
    if ([self scriptErrorNumber] != noErr) return nil;
    id document = nil;
    BOOL all = NO;
    NSMutableArray *movies = [NSMutableArray array];
    for (id object in objects) {
        id each = nil;
        if ([object isKindOfClass:NSClassFromString(@"KNMacDocument")]) {
            each = object;
            all = YES;
        } else if ([object isKindOfClass:NSClassFromString(@"TMAScriptMovieInfoProxy")] && ![[object info] isAudioOnly]) {
            each = IWSDocumentForRoot(IWSDocumentRoot([object info]));
            [movies addObject:[object info]];
        } else {
            return IWSFail(errAEEventFailed, @"Movies are optimized for a document, or one by one: optimize movies document 1, or optimize movies {movie 1 of slide 2}.");
        }
        if (document && each != document) return IWSFail(errAEEventFailed, @"The movies must be in one document.");
        document = each;
    }
    if (!document) return IWSFail(errAEParamMissed, @"Give the document, or its movies, to optimize.");
    if (![document windowForSheet]) return IWSFail(errAEEventFailed, @"The document’s movies are optimized in its window, and it has none.");
    id root = [document documentRoot];
    NSEnumerator *enumerator = all ? [root modelEnumeratorForObjectsOfClass:NSClassFromString(@"TSDMovieInfo")] : [movies objectEnumerator];
    __block BOOL finished = NO;
    [document p_upgradeIncompatibleMovieInfosFromEnumerator:enumerator fromEntireDocument:all requiredCompatibilityLevel:IWSMovieCompatibleWithAllDevices askToProceed:NO shouldAllowUndo:YES warnIfNone:NO withSynchronousWaiting:NO completionHandler:^(BOOL upgraded) { finished = YES; }];
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:600];
    while (!finished && [limit timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    if (!finished) return IWSFail(errAEEventFailed, @"Optimizing the movies is taking more than ten minutes; Keynote goes on with it in the document’s window.");
    return nil;
}

@end

#pragma mark - Standard commands

// "move slide 2 of document 1 to after slide 5 of document 1" and the like.
// Cocoa's move would take the slide out and put a slide in, in two steps
// for Undo; Keynote has a command for moving slides. A slide takes the level
// in the outline of the slide it is put before or after. Builds are moved in
// the build order of their slide.
@interface IWSKeynoteMoveCommand : NSObject
@end

@implementation IWSKeynoteMoveCommand

- (id)performDefaultImplementation
{
    NSScriptCommand *command = (NSScriptCommand *)self;
    id containers = [command evaluatedReceivers];
    NSScriptObjectSpecifier *key = [(NSMoveCommand *)command keySpecifier];
    NSMutableArray *objects = [NSMutableArray array];
    if (containers && key) IWSCollectObjects([key objectsByEvaluatingWithContainers:containers], objects);
    id first = [objects firstObject];
    BOOL isBuild = [first isKindOfClass:[IWSBuild class]];
    if (!isBuild && !IWSIsSlideProxy(first)) return ZKOrig(id);

    NSPositionalSpecifier *location = [command evaluatedArguments][@"ToLocation"];
    if (![location isKindOfClass:[NSPositionalSpecifier class]]) return IWSFail(errAEParamMissed, @"Where to move to is missing.");
    [location setInsertionClassDescription:[NSScriptClassDescription classDescriptionForClass:[first class]]];
    [location evaluate];
    id container = [location insertionContainer];
    NSInteger index = [location insertionIndex];
    if (!container || index < 0) return IWSFail(errAENoSuchObject, @"The place to move to doesn’t exist.");

    if (isBuild) {
        IWSBuild *build = first;
        if ([objects count] != 1) return IWSFail(errAEEventFailed, @"Builds are moved one at a time.");
        if (!IWSIsSlideProxy(container) || [container slideNode] != [build.slide slideNode]) return IWSFail(errAEEventFailed, @"A build can be moved in the build order of its slide.");
        // The index is a place among the builds as they are, this one included.
        NSUInteger from = [IWSOrderedBuilds(container) indexOfObjectIdenticalTo:build.build];
        if (IWSMoveBuild(build, (NSUInteger)index > from ? index - 1 : index)) IWSReplyWithObjects(@[IWSBuildObject(container, build.build)]);
        return nil;
    }

    id root = [container respondsToSelector:@selector(documentRoot)] ? [container documentRoot] : nil;
    NSArray *nodes = IWSSlideNodes(root);
    NSMutableArray *moving = [NSMutableArray array];
    for (id slide in objects) {
        if (!IWSIsSlideProxy(slide) || ![nodes containsObject:[slide slideNode]]) return IWSFail(errAEEventFailed, @"Slides can be moved among the slides of their document.");
        [moving addObject:[slide slideNode]];
    }
    NSInsertionPosition position = [location position];
    NSUInteger depth = 1;
    if (position == NSPositionAfter && index > 0 && index <= (NSInteger)[nodes count]) depth = [(id <KNSlideNode>)nodes[index - 1] depth];
    if (position == NSPositionBefore && index < (NSInteger)[nodes count]) depth = [(id <KNSlideNode>)nodes[index] depth];
    __block BOOL moved = NO;
    IWSPerformGrouped(root, ^{
        moved = IWSMoveSlideNodes(root, moving, index, depth);
    });
    if (!moved) return IWSFail(errAEEventFailed, @"The slides couldn’t be moved.");
    NSMutableArray *slides = [NSMutableArray array];
    for (id node in moving) [slides addObject:IWSSlideProxy(node)];
    IWSReplyWithObjects(slides);
    return nil;
}

@end

// Keynote's "duplicate" of slides makes references to the copies and the
// dictionary has nowhere to put them: it declares no result.
@interface IWSKeynoteCloneCommand : NSObject
@end

@implementation IWSKeynoteCloneCommand

- (id)performDefaultImplementation
{
    id result = ZKOrig(id);
    NSMutableArray *specifiers = [NSMutableArray array];
    for (id specifier in [result isKindOfClass:[NSArray class]] ? result : @[]) {
        if ([specifier isKindOfClass:[NSScriptObjectSpecifier class]]) [specifiers addObject:specifier];
    }
    IWSReplyWithObjects(specifiers);
    return result;
}

@end

@interface IWSKeynote : NSObject
@end

@implementation IWSKeynote

+ (void)load
{
    if (!IWSIsKeynote()) return;
    IWSAddMethods("IWSKeynoteWindowController", "KNMacDocumentWindowController");
    IWSAddMethods("IWSKeynoteSlide", "KNMacAbstractScriptingSlide");
    IWSCopyMethods("IWSKeynoteSlideBuilds", "KNMacAbstractScriptingSlide");
    IWSCopyMethods("IWSKeynoteSlideComments", "KNMacAbstractScriptingSlide");
    IWSAddMethods("IWSKeynoteScriptingSlide", "KNMacScriptingSlide");
    IWSAddMethods("IWSKeynoteNoteStorage", "TSWPStorage");
    IWSCopyMethods("IWSKeynoteSlideTransition", "KNMacScriptingSlide");
    IWSCopyMethods("IWSKeynoteMasterSlide", "KNMacScriptingMasterSlide");
    IWSCopyMethods("IWSTextCommentGeometry", "IWSComment");
    IWSCopyMethods("IWSKeynoteItemLink", "TMAScriptInfoProxy");
    IWSAddMethods("IWSKeynoteItemContainer", "TMAScriptDrawableContainerInfoProxy");
    IWSAddMethods("IWSKeynoteCanvasEditor", "KNCanvasEditor");
    IWSAddMethods("IWSKeynoteMasterTarget", "TMAScriptInfoProxy");
    IWSAddMethods("IWSKeynoteDocument", "KNMacDocument");
    IWSAddMethods("IWSKeynoteApplication", "KNMacApplication");
    IWSAddMethods("IWSKeynoteDocumentController", "TMADocumentController");
    IWSAddMethods("IWSKeynoteMoveCommand", "NSMoveCommand");
    IWSAddMethods("IWSKeynoteCloneCommand", "KNMacCloneCommand");
    IWSAddMethods("IWSKeynoteExportOptions", "NSScriptDeclaredRecordTypeDescription");
    IWSAddMethods("IWSKeynoteExporter", "KNRenderingExporter");
    IWSAddMethods("IWSKeynotePrintView", "KNMacPrintView");
    IWSRegisterCreator('KnBd', ^id(NSCreateCommand *command, id container) { return IWSMakeBuild(command, container); });
    // Comments are made in text too (Annotations.m).
    IWSRegisterCreator('comt', ^id(NSCreateCommand *command, id container) {
        return IWSIsSlideProxy(container) || IWSIsMasterProxy(container) ? IWSMakeSlideComment(command, container) : nil;
    });
    IWSAddMethods("IWSKeynoteMasterItem", "TMAScriptInfoProxy");
    IWSCopyMethods("IWSKeynotePlaceholderItem", "TMAScriptInfoProxy");
    IWSCopyMethods("IWSKeynoteMediaItem", "TMAScriptMovieInfoProxy");
    IWSRegisterCommandHandler([NSDeleteCommand class], ^BOOL(id command) { return IWSDeleteBuilds(command) || IWSDeleteSlideComments(command) || IWSDeleteMasterItems(command) || IWSDeletePlaceholder(command); });
    IWSRegisterCommandHandler([NSSetCommand class], ^BOOL(id command) { return IWSSetHiddenPlaceholder(command); });
    // After Text.m has put its "link" on text, whichever of the two files
    // is loaded first.
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applicationWillFinishLaunching:) name:NSApplicationWillFinishLaunchingNotification object:nil];
}

+ (void)applicationWillFinishLaunching:(NSNotification *)notification
{
    IWSAddMethods("IWSKeynoteTextLinks", "TMAScriptTextStorage");
}

@end
