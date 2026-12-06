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

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <CoreServices/CoreServices.h>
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

#pragma mark -

@interface PreviewPlus : NSObject
@end

@implementation PreviewPlus

+ (void)appDidFinishLaunching:(NSNotification *)note
{
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0), ^{
        PreviewPlusSetDefaultHandlers();
    });
}

+ (void)load
{
    ZKSwizzle(PreviewPlus_PVDocumentController, PVDocumentController);
    ZKSwizzle(PreviewPlus_PVAnnotation, PVAnnotation);
    ZKSwizzle(PreviewPlus_PVPDFAnnotationImageStamp, PVPDFAnnotationImageStamp);
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(appDidFinishLaunching:)
                                                 name:NSApplicationDidFinishLaunchingNotification object:nil];
}

@end
