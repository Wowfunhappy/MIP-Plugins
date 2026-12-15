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
#define IWSSlideCommentsKey @"scriptSlideComments"

enum { IWSBuildIn = 1, IWSBuildOut = 2, IWSBuildAction = 4 };
// KNBuildChunk's event triggers.
enum { IWSTriggerWithPrevious = 0, IWSTriggerOnClick = 1, IWSTriggerAfterPrevious = 2 };
// TSDImageFillTechnique: the image covers the slide, keeping its proportions.
enum { IWSImageFillScaleToFill = 3 };
// TSTTableSelection's type when the table is selected as an item, not its cells.
enum { IWSTableSelectionWholeTable = 5 };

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
// of either.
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
    if ([value isKindOfClass:[NSScriptObjectSpecifier class]]) value = [value objectsByEvaluatingSpecifier];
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
// notes of a slide that hasn't any. Keynote sets it as the notes are typed;
// notes given by a script left it unset. With undo the flag goes back with
// the notes; otherwise it is set as the app sets it, outside the undo history.
static void IWSUpdateHasNote(id node, BOOL undoable)
{
    id slide = [node slide];
    if (![slide isKindOfClass:NSClassFromString(@"KNSlide")]) return;
    BOOL hasNote = [[[slide note] containedStorage] length] > 0;
    if (hasNote == [node hasNote]) return;
    id command = [[NSClassFromString(@"KNCommandSlideNodeSetProperty") alloc] initWithSlideNode:node property:@"KNSlideNodeHasNoteProperty" value:@(hasNote)];
    if (undoable) {
        IWSEnqueue(IWSDocumentRoot(node), command);
    } else if ([command process]) {
        [command commit];
    }
}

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

- (void)setPresenterNotes:(id)notes
{
    ZKOrig(void, notes);
    IWSUpdateHasNote([self slideNode], YES);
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

@end

// Moves slides so that the first of them ends up before the slide that is
// now at an index (the count of the slides, for the end), at a level of the
// outline. Each goes alone: the slides indented under it stay where they
// are, a level up.
static BOOL IWSMoveSlideNodes(id root, NSArray *moving, NSUInteger index, NSUInteger depth)
{
    NSArray *nodes = IWSSlideNodes(root);
    id editor = [IWSWindowController(root) slideTreeEditor];
    NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
    for (id node in moving) {
        NSUInteger each = [nodes indexOfObjectIdenticalTo:node];
        if (each != NSNotFound) [indexes addIndex:each];
    }
    if (!editor || [indexes count] != [moving count]) return NO;
    id command = [editor commandToMoveSlideNodesAtIndexes:indexes primaryIndex:[indexes firstIndex] toIndex:MIN(index, [nodes count]) targetDepth:MAX(depth, (NSUInteger)1) ignoreCollapsedState:YES separateChildrenFromExpandedParents:YES commandSelectionBehavior:NULL];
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
    id slide = IWSSlide(slideProxy);
    return [slide respondsToSelector:@selector(buildsOrderedByFirstChunk)] ? [slide buildsOrderedByFirstChunk] : @[];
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

- (double)scriptBuildDelay
{
    return [(id <KNBuild>)_build delay];
}

- (void)setScriptBuildDelay:(double)seconds
{
    if (seconds < 0 || seconds > 60) {
        IWSFail(errAECoercionFail, @"The delay of a build is from 0 to 60 seconds.");
    } else {
        [self iws_enqueue:[[_build firstChunk] commandToSetDelay:seconds]];
    }
}

static const unsigned int IWSTriggerCodes[] = { IWSTriggerOnClick, 'bTcl', IWSTriggerWithPrevious, 'bTwp', IWSTriggerAfterPrevious, 'bTap' };

- (FourCharCode)scriptTrigger
{
    return IWSCodeForValue(IWSTriggerCodes, 6, (int)[_build eventTrigger]);
}

// The first build of a slide has none before it to start with; started
// "after previous build", it starts by itself after the slide's transition.
- (void)setScriptTrigger:(FourCharCode)code
{
    NSUInteger trigger = IWSValueForCode(IWSTriggerCodes, 6, code);
    id chunk = [_build firstChunk];
    if (trigger == [_build eventTrigger]) return;
    if (![[chunk availableEventTriggers] containsObject:@(trigger)]) {
        IWSFail(errAEEventFailed, @"This build can’t start that way.");
        return;
    }
    [self iws_enqueue:[chunk commandToSetReferentAndAutomaticFromEventTrigger:trigger]];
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
    // The place among the steps of the slide once the build's own are out.
    NSUInteger chunkIndex = 0;
    for (NSUInteger each = 0; each < [ordered count] && each <= index; each++) {
        if (each == from) continue;
        if (each < index || from < index) chunkIndex += [ordered[each] chunkCount];
    }
    NSArray *chunks = [build.build chunks];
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
    id insert = [slide commandToAddBuildWithEffect:identifier buildType:type drawable:info isExpandedActionSequence:NO];
    if (insert) IWSEnqueue(root, insert);
    IWSBuild *made = nil;
    for (id build in [slide builds]) {
        if (![before containsObject:build] && [build drawable] == info) made = IWSBuildObject(container, build);
    }
    [properties removeObjectsForKeys:@[@"scriptTarget", @"scriptKind", @"scriptEffect"]];
    for (NSString *key in @[@"scriptDelivery", @"scriptBuildDuration", @"scriptBuildDelay", @"scriptTrigger"]) {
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

static BOOL IWSDeleteSlideComments(NSDeleteCommand *command)
{
    if (![[[command keySpecifier] key] isEqualToString:IWSSlideCommentsKey]) return NO;
    id slide = [[command receiversSpecifier] objectsByEvaluatingSpecifier];
    id comments = [[command keySpecifier] objectsByEvaluatingWithContainers:slide];
    if (comments && ![comments isKindOfClass:[NSArray class]]) comments = @[comments];
    for (IWSSlideComment *comment in comments) {
        id node = [comment.slide slideNode];
        IWSEnqueue(IWSDocumentRoot(node), [[NSClassFromString(@"KNCommandSlideRemoveDrawables") alloc] initWithDrawables:@[comment.info] onSlideNode:node]);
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

// make new movie at slide 1 with properties {file name:POSIX file "…"}
// iWork's "make" has movies and audio clips in its dictionary and no code to
// make them. They are made from a file, like an image: an image is given as
// "file" and these, which have no such property, as their "file name".
static id IWSMakeMedia(id container, NSCreateCommand *command, BOOL isAudio)
{
    NSMutableDictionary *properties = [[command resolvedKeyDictionary] mutableCopy];
    NSURL *url = IWSFileURL(properties[@"scriptFileName"]);
    NSString *kind = isAudio ? @"An audio clip" : @"A movie";
    if (!url) return IWSFail(errAEParamMissed, @"%@ is made from a file: with properties {file name:…}.", kind);
    [properties removeObjectForKey:@"scriptFileName"];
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

// The window edits master slides for as long as a block takes, if it isn't
// editing them already.
static void IWSWhileEditingMasters(id root, void (^block)(void))
{
    id controller = IWSWindowController(root);
    BOOL showsMasters = controller && ![[controller uiLayout] isShowingMasterSlides];
    if (showsMasters) [controller p_setMasterSlidesVisible:YES];
    @try {
        block();
    }
    @finally {
        if (showsMasters) [controller p_setMasterSlidesVisible:NO];
    }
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
    __block id result = nil;
    void (^make)(void) = ^{
        result = isMedia ? IWSMakeMedia(self, (NSCreateCommand *)command, isAudio) : ZKOrig(id, command);
    };
    if (!IWSIsOnMaster([self info]) && !IWSIsMasterProxy(self)) {
        make();
    } else {
        IWSWhileEditingMasters(IWSDocumentRoot([self info]), ^{
            [self becomeSelected];
            make();
        });
    }
    return result;
}

@end

// iWork's setters of the size and the lock of an item select it and work on
// the canvas, as "make" does.
@interface IWSKeynoteMasterItem : NSObject
@end

@implementation IWSKeynoteMasterItem

- (void)setScriptWidth:(long long)width
{
    if (!IWSIsOnMaster([self info])) { ZKOrig(void, width); return; }
    IWSWhileEditingMasters(IWSDocumentRoot([self info]), ^{ ZKOrig(void, width); });
}

- (void)setScriptHeight:(long long)height
{
    if (!IWSIsOnMaster([self info])) { ZKOrig(void, height); return; }
    IWSWhileEditingMasters(IWSDocumentRoot([self info]), ^{ ZKOrig(void, height); });
}

- (void)setScriptLocked:(BOOL)flag
{
    if (!IWSIsOnMaster([self info])) { ZKOrig(void, flag); return; }
    IWSWhileEditingMasters(IWSDocumentRoot([self info]), ^{ ZKOrig(void, flag); });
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
static BOOL IWSDeletePlaceholder(NSDeleteCommand *command)
{
    NSString *key = [[command keySpecifier] key];
    BOOL isTitle = [key isEqualToString:@"scriptingTitlePlaceholder"];
    if (!isTitle && ![key isEqualToString:@"scriptingBodyPlaceholder"]) return NO;
    IWSFail(errAEEventFailed, isTitle ? @"The default title item of a slide can’t be deleted; set the slide’s title showing to false to hide it." : @"The default body item of a slide can’t be deleted; set the slide’s body showing to false to hide it.");
    return YES;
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

#pragma mark Export

// The options of "export" are those of the Export panel, where a PDF has the
// slides, with or without their presenter notes. iWork took the export style
// for the layouts of printing, which the PDF exporter doesn't have: every
// style gave the slides alone.
enum { IWSExportIndividualSlides = 0, IWSExportSlideWithNotes = 1, IWSExportOutline = 2, IWSExportHandouts = 3 };

#define IWSExportPDF    @"com.apple.iWork.Keynote.exportPDF"
#define IWSExportImages @"com.apple.iWork.Keynote.exportIMG"

- (id)handleExportScriptCommand:(NSScriptCommand *)command
{
    NSDictionary *arguments = [command evaluatedArguments];
    NSDictionary *options = arguments[@"ExportProperties"];
    NSInteger style = [options isKindOfClass:[NSDictionary class]] ? [options[@"KNPrintWhatTag"] integerValue] : IWSExportIndividualSlides;
    if ([arguments[@"ExportFormat"] isEqual:IWSExportPDF] && (style == IWSExportOutline || style == IWSExportHandouts)) {
        return IWSFail(errAEEventFailed, @"A PDF has the slides, with or without their presenter notes: export style IndividualSlides or SlideWithNotes. Keynote prints outlines and handouts, but doesn’t export them.");
    }
    // Notes changed a paragraph or a word at a time are seen to here.
    for (id node in IWSSlideNodes([self documentRoot])) IWSUpdateHasNote(node, NO);
    return ZKOrig(id, command);
}

// The export style in the terms of the exporters; and slide images, for
// which iWork passed on the options of images alone, include the skipped
// slides if the script asks for them, as a PDF does.
- (id)exportInfoForURL:(NSURL *)url scriptExportFormat:(NSString *)format options:(NSDictionary *)options
{
    if ([format isEqualToString:IWSExportPDF] && [options[@"KNPrintWhatTag"] integerValue] == IWSExportSlideWithNotes) {
        NSMutableDictionary *withNotes = [options mutableCopy];
        withNotes[@"KNPrintWhatTag"] = @(IWSExportIndividualSlides);
        withNotes[@"KNPrintSlidesWithNotes"] = @YES;
        options = withNotes;
    }
    id <TSUPair> info = ZKOrig(id, url, format, options);
    if ([format isEqualToString:IWSExportImages] && options[@"KNPrintHiddenSlides"] && [[info second] isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary *imageOptions = [[info second] mutableCopy];
        imageOptions[@"KNPrintHiddenSlides"] = options[@"KNPrintHiddenSlides"];
        info = [NSClassFromString(@"TSUPair") pairWithFirst:[info first] second:imageOptions];
    }
    return info;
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

static BOOL IWSSelectSlides(id root, NSArray *slides)
{
    NSMutableSet *nodes = [NSMutableSet set];
    for (id slide in slides) {
        if (!IWSIsSlideProxy(slide) || IWSDocumentRoot([slide slideNode]) != root) return NO;
        [nodes addObject:[slide slideNode]];
    }
    id node = [[slides lastObject] slideNode];
    id selection = [[NSClassFromString(@"KNSlideCollectionSelection") alloc] initWithSlideNodes:nodes slideNodeToEdit:node];
    IWSSelect(root, selection, node);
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
    if ([slides count] != 1 || !IWSSelectSlides([self documentRoot], slides)) {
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
    return NSEqualRanges(range, whole) ? text : IWSTextRange(text, range);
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

static id IWSSelection(id root)
{
    NSArray *editors = [[IWSWindowController(root) editorController] currentEditors];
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
        id node = [[IWSWindowController(root) slideTreeEditor] slideNodeToEdit];
        if (node) IWSSelect(root, [NSClassFromString(@"TSDCanvasSelection") emptySelection], node);
    } else if (IWSIsSlideProxy(first)) {
        if (!IWSSelectSlides(root, objects)) IWSFail(errAEEventFailed, @"The selection can be slides of the document, or items of one slide.");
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
        IWSSelect(root, [[NSClassFromString(@"TSWPSelection") alloc] initWithRange:range], [first storage]);
        // Text is selected in an editor, which the window makes if it can.
        for (id editor in [[IWSWindowController(root) editorController] currentEditors]) {
            if ([editor isKindOfClass:NSClassFromString(@"TSWPEditingController")] && [editor storage] == [first storage]) return;
        }
        IWSFail(errAEEventFailed, @"That text can’t be selected in the window as it is.");
    } else if ([first isKindOfClass:NSClassFromString(@"TMAScriptCellRangeWrapper")] && [objects count] == 1) {
        [[first tableInfoProxy] setScriptSelection:first];
    } else if ([first isKindOfClass:itemClass] && !IWSIsMasterProxy(first)) {
        id parent = [[first info] parentInfo];
        NSMutableSet *infos = [NSMutableSet set];
        for (id object in objects) {
            if (![object isKindOfClass:itemClass] || [[object info] parentInfo] != parent || IWSDocumentRoot(parent) != root) {
                IWSFail(errAEEventFailed, @"The selection can be slides of the document, or items of one slide.");
                return;
            }
            [infos addObject:[object info]];
        }
        id slide = parent;
        while ([slide isKindOfClass:NSClassFromString(@"TSDGroupInfo")]) slide = [slide parentInfo];
        if (![slide isKindOfClass:NSClassFromString(@"KNSlide")]) {
            IWSFail(errAEEventFailed, @"The items of a master slide can’t be selected.");
            return;
        }
        if (!IWSSelectItems(root, first, infos, [slide slideNode])) IWSFail(errAEEventFailed, @"The items couldn’t be selected.");
    } else {
        IWSFail(errAECoercionFail, @"The selection can be slides of the document, items of one slide, text, or cells of a table.");
    }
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
    IWSCopyMethods("IWSKeynoteMasterSlide", "KNMacScriptingMasterSlide");
    IWSCopyMethods("IWSTextCommentGeometry", "IWSComment");
    IWSCopyMethods("IWSKeynoteItemLink", "TMAScriptInfoProxy");
    IWSAddMethods("IWSKeynoteItemContainer", "TMAScriptDrawableContainerInfoProxy");
    IWSAddMethods("IWSKeynoteDocument", "KNMacDocument");
    IWSAddMethods("IWSKeynoteApplication", "KNMacApplication");
    IWSAddMethods("IWSKeynoteDocumentController", "TMADocumentController");
    IWSAddMethods("IWSKeynoteMoveCommand", "NSMoveCommand");
    IWSAddMethods("IWSKeynoteCloneCommand", "KNMacCloneCommand");
    IWSRegisterCreator('KnBd', ^id(NSCreateCommand *command, id container) { return IWSMakeBuild(command, container); });
    // Comments are made in text too (Annotations.m).
    IWSRegisterCreator('comt', ^id(NSCreateCommand *command, id container) {
        return IWSIsSlideProxy(container) || IWSIsMasterProxy(container) ? IWSMakeSlideComment(command, container) : nil;
    });
    IWSAddMethods("IWSKeynoteMasterItem", "TMAScriptInfoProxy");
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
