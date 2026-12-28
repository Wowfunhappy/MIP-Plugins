//
//  GreenFullscreen.m
//  The green window button toggles full screen, as in OS X 10.10 and later,
//  in windows that can go full screen (and is disabled in the rest); the
//  full-screen button at the top right and the Zoom menu items go away; and
//  the button shows Yosemite's full-screen arrows where it showed a +.
//
//  Loaded by MIP while the app is still launching, before its menus exist:
//  Zoom items are taken out once it has finished launching, and again as
//  windows update, for apps that build their menus later or their own way
//  (Firefox). An item goes if its action is the standard one (-performZoom:,
//  -zoomAll:), whatever the app's language, or if it is titled Zoom or
//  Zoom All in an English Window menu.
//
//  The arrows: AppKit draws the title bar buttons with CoreUI's CUIDraw
//  (widget "titlebarzoom", state "rollover" or "pressed" showing the glyph).
//  The + is part of that art - whichever art it is: Mavericks', or Snow
//  Leopard's from SnowLeopardWindows - so for a zoom button that toggles full
//  screen, the button is drawn as usual but off screen, along with its
//  glyph-less "normal" state (and "rollover", to find the +), both as a key
//  window has them (kCUIPresentationStateActiveKey): a window that is not key,
//  or whose app is not active, shows the same coloured rollover and pressed
//  art when the mouse is over its buttons, but grey or paler normal art.
//  SnowLeopardWindows draws a key utility panel's normal buttons grey too;
//  the normal art is asked for with its "SLWindows.state" option set to
//  "key", for 10.6's coloured utility panel button (other windows have no
//  "key" art, and CoreUI ignores the option);
//    - the + is where the rollover art differs from the normal art (they
//      differ only there);
//    - rollover without the + is the normal art; pressed without it is the
//      pressed art with the + filled in from the normal art, mapped the way
//      pressed darkens normal elsewhere (a per-channel linear fit);
//    - the arrows (Yosemite's, Resources/FullScreenEnterGlyph[@2x].png: how far each
//      pixel moves toward the glyph colour, extracted from OS X 10.10's
//      SystemAppearance.car) are scaled so that Yosemite's + would match this
//      +, centred where it was, and darken the button as the + did, channel by
//      channel. (Only the enter arrows: Mavericks shows no title bar buttons
//      in full screen.)
//  Results are cached by CUIDraw's options. CUIDraw is hooked once the app has
//  finished launching, so that it comes before any other plugin's hook that
//  draws the buttons itself (SnowLeopardWindows), whose art it then gets.
//  Only zoom buttons GreenFullscreen set up are changed: AppKit's cell marks
//  them while it draws (Carbon windows, which keep zooming, keep their +).
//  Some windows supply images instead of using CoreUI (QuickTime's and
//  FaceTime's dark windows): a window class that has its own custom-image
//  provider (-_customImageForStandardWindowButton:state:dirty:controlTint:)
//  gets it hooked when one of its windows first updates, for the same glyph
//  replacement, at 1x and 2x.
//
//  AppKit finds a window's zoom and full-screen buttons by their actions
//  (-_setNeedsZoom:, -toggleFullScreen:) before asking the frame view, so
//  -standardWindowButton: is corrected: the zoom button GreenFullscreen set up
//  is the zoom button, never the full-screen button. (Kaleidoscope gives the
//  full-screen button a cell of its own; FaceTime's frame view has no zoom
//  button accessor.)
//

#import <AppKit/AppKit.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#import "ZKSwizzle.h"

typedef OSStatus (*GreenFullscreenCUIDrawFn)(CFTypeRef renderer, CGRect rect, CGContextRef ctx, CFDictionaryRef options, CFDictionaryRef *result);
static GreenFullscreenCUIDrawFn orig_CUIDraw;

static __thread BOOL gDrawingZoom;              // set while a full-screen zoom button draws

static CGImageRef gArrows[2];                   // [0 = 1x, 1 = 2x]: coverage masks (Gray)
static NSMutableDictionary *gArtCache;          // options + scale -> CGImage
static NSMutableDictionary *gCustomArtCache;    // custom source images -> NSImage
static char gOurZoomButtonKey;                  // associated with zoom buttons that toggle full screen

// A zoom button that -[GreenFullscreen_NSWindow update] set up.
static BOOL GreenFullscreenIsMarkedZoomButton(NSButton *button)
{
    return button && objc_getAssociatedObject(button, &gOurZoomButtonKey) && [button action] == @selector(toggleFullScreen:);
}

#pragma mark - Zoom menu items

static BOOL GreenFullscreenIsZoomItem(NSMenuItem *item, BOOL inWindowMenu)
{
    SEL action = [item action];
    if (action == @selector(performZoom:) || action == @selector(zoomAll:)) return YES;
    return inWindowMenu && ([[item title] isEqualToString:@"Zoom"] || [[item title] isEqualToString:@"Zoom All"]);
}

static void GreenFullscreenRemoveZoomItems(NSMenu *menu, BOOL inWindowMenu)
{
    for (NSInteger i = [menu numberOfItems] - 1; i >= 0; i--) {
        if (GreenFullscreenIsZoomItem([menu itemAtIndex:i], inWindowMenu)) [menu removeItemAtIndex:i];
    }
}

static void GreenFullscreenRemoveAllZoomItems(void)
{
    NSMenu *windowsMenu = [NSApp windowsMenu];
    if (windowsMenu) GreenFullscreenRemoveZoomItems(windowsMenu, YES);
    for (NSMenuItem *top in [[NSApp mainMenu] itemArray]) {
        NSMenu *menu = [top submenu];
        if (menu && menu != windowsMenu) GreenFullscreenRemoveZoomItems(menu, [[top title] isEqualToString:@"Window"]);
    }
}

#pragma mark - The arrows

// Premultiplied BGRA pixels of the button as CUIDraw draws it with `options`
// (unflipped), `w` x `h` pixels at `scale`.
static NSMutableData *GreenFullscreenRender(CFTypeRef renderer, NSDictionary *options, size_t w, size_t h, CGFloat scale)
{
    NSMutableData *pixels = [NSMutableData dataWithLength:w * h * 4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate([pixels mutableBytes], w, h, 8, w * 4, space,
                                             kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    if (!ctx) return nil;
    CGContextScaleCTM(ctx, scale, scale);
    NSMutableDictionary *o = [[options mutableCopy] autorelease];
    o[@"is.flipped"] = @NO;
    orig_CUIDraw(renderer, CGRectMake(0, 0, w / scale, h / scale), ctx, (CFDictionaryRef)o, NULL);
    CGContextRelease(ctx);
    return pixels;
}

// `glyph` drawn into a w x h coverage mask (0-255), `size` pixels square,
// centred at (cx, cy) (pixels, from the bottom left).
static NSMutableData *GreenFullscreenGlyphMask(CGImageRef glyph, size_t w, size_t h, CGFloat size, CGFloat cx, CGFloat cy)
{
    NSMutableData *mask = [NSMutableData dataWithLength:w * h];
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef ctx = CGBitmapContextCreate([mask mutableBytes], w, h, 8, w, gray, (CGBitmapInfo)kCGImageAlphaNone);
    CGColorSpaceRelease(gray);
    if (!ctx) return nil;
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    CGContextDrawImage(ctx, CGRectMake(cx - size / 2, cy - size / 2, size, size), glyph);
    CGContextRelease(ctx);
    return mask;
}

static CGImageRef GreenFullscreenCopyReplacingGlyph(NSMutableData *shownData, NSMutableData *normalData,
                                                    NSMutableData *rolloverData, size_t w, size_t h, BOOL pressed)
{
    if (!shownData || !normalData || !rolloverData) return nil;
    uint8_t *shown = [shownData mutableBytes];
    const uint8_t *normal = [normalData bytes], *rollover = [rolloverData bytes];

    // The +: where rollover differs from normal. Its strongest pixel, and its extent.
    size_t n = w * h, core = 0;
    int coreDiff = 0, minX = (int)w, maxX = -1, minY = (int)h, maxY = -1;
    NSMutableData *inGlyphData = [NSMutableData dataWithLength:n];
    uint8_t *inGlyph = [inGlyphData mutableBytes];
    for (size_t i = 0; i < n; i++) {
        int d = abs(normal[4 * i] - rollover[4 * i]) + abs(normal[4 * i + 1] - rollover[4 * i + 1]) + abs(normal[4 * i + 2] - rollover[4 * i + 2]);
        if (d <= 6) continue;
        inGlyph[i] = 1;
        if (d > coreDiff) { coreDiff = d; core = i; }
        if (d > 60) {
            int x = (int)(i % w), y = (int)(i / w);
            if (x < minX) minX = x;
            if (x > maxX) maxX = x;
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
        }
    }
    if (maxX < minX) return nil;                // no glyph to replace

    // The button without it.
    NSMutableData *bodyData = [NSMutableData dataWithData:pressed ? shownData : normalData];
    uint8_t *body = [bodyData mutableBytes];
    if (pressed) {
        for (int c = 0; c < 3; c++) {
            double sx = 0, sy = 0, sxx = 0, sxy = 0, count = 0;
            for (size_t i = 0; i < n; i++) {
                if (inGlyph[i] || normal[4 * i + 3] < 255) continue;
                double x = normal[4 * i + c], y = shown[4 * i + c];
                sx += x; sy += y; sxx += x * x; sxy += x * y; count++;
            }
            double denominator = count * sxx - sx * sx;
            double a = denominator > 0 ? (count * sxy - sx * sy) / denominator : 1, b = count > 0 ? (sy - a * sx) / count : 0;
            for (size_t i = 0; i < n; i++) {
                if (!inGlyph[i]) continue;
                double v = a * normal[4 * i + c] + b;
                body[4 * i + c] = (uint8_t)MAX(0, MIN(body[4 * i + 3], round(v)));
            }
        }
    }

    // How the + darkened the button, per channel, at its strongest pixel.
    double ratio[3];
    for (int c = 0; c < 3; c++) ratio[c] = body[4 * core + c] ? MIN(1.0, (double)shown[4 * core + c] / body[4 * core + c]) : 0;

    // The arrows, scaled as Yosemite's + (8 points square) would be to this one.
    CGFloat plusSize = MAX(maxX - minX, maxY - minY) + 1;
    CGFloat glyphScale = plusSize / 8.0;
    CGImageRef glyph = gArrows[plusSize > 10 ? 1 : 0];
    if (!glyph) return nil;
    CGFloat glyphSize = 16 * glyphScale;
    // Pixel rows run top to bottom in memory; CoreGraphics' y runs bottom to top.
    CGFloat cx = (minX + maxX + 1) / 2.0, cy = h - (minY + maxY + 1) / 2.0;
    NSMutableData *maskData = GreenFullscreenGlyphMask(glyph, w, h, glyphSize, cx, cy);
    if (!maskData) return nil;
    const uint8_t *mask = [maskData bytes];
    for (size_t i = 0; i < n; i++) {
        double m = mask[i] / 255.0;
        for (int c = 0; c < 3; c++) body[4 * i + c] = (uint8_t)round(body[4 * i + c] * (1 - m * (1 - ratio[c])));
    }

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef)bodyData);
    CGImageRef image = CGImageCreate(w, h, 8, 32, w * 4, space, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little,
                                     provider, NULL, false, kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    CGColorSpaceRelease(space);
    return image;
}

static CGImageRef GreenFullscreenCopyArt(CFTypeRef renderer, NSDictionary *options, CGSize size, CGFloat scale)
{
    size_t w = (size_t)ceil(size.width * scale), h = (size_t)ceil(size.height * scale);
    if (w == 0 || h == 0 || w > 256 || h > 256) return nil;
    BOOL pressed = [options[@"state"] isEqualToString:@"pressed"];
    NSMutableDictionary *o = [[options mutableCopy] autorelease];
    NSMutableData *shown = GreenFullscreenRender(renderer, options, w, h, scale);
    // The key window's art (see the top).
    if (o[@"kCUIPresentationStateKey"]) o[@"kCUIPresentationStateKey"] = @"kCUIPresentationStateActiveKey";
    o[@"state"] = @"normal";
    o[@"SLWindows.state"] = @"key";
    NSMutableData *normal = GreenFullscreenRender(renderer, o, w, h, scale);
    [o removeObjectForKey:@"SLWindows.state"];
    o[@"state"] = @"rollover";
    NSMutableData *rollover = GreenFullscreenRender(renderer, o, w, h, scale);
    return GreenFullscreenCopyReplacingGlyph(shown, normal, rollover, w, h, pressed);
}

static OSStatus GreenFullscreen_CUIDraw(CFTypeRef renderer, CGRect rect, CGContextRef ctx, CFDictionaryRef options, CFDictionaryRef *result)
{
    NSDictionary *o = (NSDictionary *)options;
    if (!gDrawingZoom || !ctx || ![o isKindOfClass:[NSDictionary class]] || ![o[@"widget"] isEqual:@"titlebarzoom"]
        || !([o[@"state"] isEqual:@"rollover"] || [o[@"state"] isEqual:@"pressed"]) || [o[@"kCUIMaskOnlyKey"] boolValue])
        return orig_CUIDraw(renderer, rect, ctx, options, result);

    CGFloat scale = CGContextGetUserSpaceToDeviceSpaceTransform(ctx).a;
    scale = scale >= 1.5 ? 2 : 1;
    NSMutableDictionary *key = [[o mutableCopy] autorelease];
    key[@"GreenFullscreen.scale"] = @(scale);
    key[@"GreenFullscreen.size"] = [NSValue valueWithSize:NSSizeFromCGSize(rect.size)];
    key[@"GreenFullscreen.tint"] = @([NSColor currentControlTint]);
    CGImageRef image;
    @synchronized (gArtCache) {
        image = (CGImageRef)gArtCache[key];
        if (!image) {
            image = GreenFullscreenCopyArt(renderer, o, rect.size, scale);
            if (!image) return orig_CUIDraw(renderer, rect, ctx, options, result);
            if ([gArtCache count] > 64) [gArtCache removeAllObjects];
            gArtCache[key] = (id)image;
            CGImageRelease(image);              // the cache keeps it
        }
        CGImageRetain(image);
    }
    CGContextSaveGState(ctx);
    if ([o[@"is.flipped"] boolValue]) {
        CGContextTranslateCTM(ctx, 0, CGRectGetMaxY(rect) + CGRectGetMinY(rect));
        CGContextScaleCTM(ctx, 1, -1);
    }
    CGContextDrawImage(ctx, rect, image);
    CGContextRestoreGState(ctx);
    CGImageRelease(image);
    return noErr;
}

#pragma mark - Hooks

static void GreenFullscreenHookCustomImages(Class cls);

@interface GreenFullscreen_NSWindow : NSWindow
@end

@implementation GreenFullscreen_NSWindow

- (void)update
{
    ZKOrig(void);

    NSButton *zoomButton = [self standardWindowButton:NSWindowZoomButton];
    if (zoomButton) objc_setAssociatedObject(zoomButton, &gOurZoomButtonKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [zoomButton setAction:@selector(toggleFullScreen:)];

    ZKIMP origShowsFullScreenButton = ZKOriginalImplementation(self, @selector(showsFullScreenButton), __PRETTY_FUNCTION__);
    [zoomButton setEnabled:((BOOL (*)(id, SEL))origShowsFullScreenButton)(self, @selector(showsFullScreenButton))];

    GreenFullscreenRemoveAllZoomItems();
    GreenFullscreenHookCustomImages(object_getClass(self));
}

- (BOOL)showsFullScreenButton
{
    return NO;
}

- (NSButton *)standardWindowButton:(NSWindowButton)button
{
    NSButton *found = ZKOrig(NSButton *, button);
    if (button == NSWindowZoomButton && !found) {
        NSButton *byAction = ZKOrig(NSButton *, NSWindowFullScreenButton);
        if (GreenFullscreenIsMarkedZoomButton(byAction)) return byAction;
    } else if (button == NSWindowFullScreenButton && GreenFullscreenIsMarkedZoomButton(found)) {
        NSView *frameView = [found superview];
        return [frameView respondsToSelector:@selector(fullScreenButton)] ? [frameView performSelector:@selector(fullScreenButton)] : nil;
    }
    return found;
}

@end

// The custom-image provider's state bits: active = 1, disabled = 2, active without key = 4,
// pressed = 8, rollover = 16. Rollover takes precedence over pressed.
static NSMutableData *GreenFullscreenRenderImage(NSImage *image, size_t w, size_t h, CGFloat scale)
{
    NSMutableData *pixels = [NSMutableData dataWithLength:w * h * 4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate([pixels mutableBytes], w, h, 8, w * 4, space,
                                             kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    if (!ctx) return nil;
    CGContextScaleCTM(ctx, scale, scale);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithGraphicsPort:ctx flipped:NO]];
    [image drawInRect:NSMakeRect(0, 0, w / scale, h / scale) fromRect:NSZeroRect operation:NSCompositeCopy fraction:1];
    [NSGraphicsContext restoreGraphicsState];
    CGContextRelease(ctx);
    return pixels;
}

typedef NSImage *(*GreenFullscreenCustomImageFn)(id, SEL, NSWindowButton, NSUInteger, BOOL, NSControlTint);

// `window`'s image for a window button, from `original` (its class's own
// -_customImageForStandardWindowButton:state:dirty:controlTint:), with the
// arrows in place of the + on a zoom button that toggles full screen.
static NSImage *GreenFullscreenCustomImage(NSWindow *window, GreenFullscreenCustomImageFn original, SEL sel,
                                           NSWindowButton button, NSUInteger state, BOOL dirty, NSControlTint tint)
{
    // A provider that calls its superclass's, hooked too: the outermost one replaces the glyph.
    static __thread int depth;
    depth++;
    NSImage *shown = original(window, sel, button, state, dirty, tint);
    // Hover and pressed art is coloured even when the window is not key.
    // Compare it with the coloured active art, rather than the grey no-key art.
    BOOL replaces = depth == 1 && shown && button == NSWindowZoomButton && (state & (8 | 16)) && !(state & 2)
        && [[window standardWindowButton:NSWindowZoomButton] action] == @selector(toggleFullScreen:);
    NSImage *normal = replaces ? original(window, sel, button, 1, dirty, tint) : nil;
    NSImage *rollover = replaces ? original(window, sel, button, 1 | 16, dirty, tint) : nil;
    depth--;
    if (!normal || !rollover) return shown;

    NSArray *key = @[shown, normal, rollover, @(state), @(tint)];
    @synchronized (gCustomArtCache) {
        NSImage *image = gCustomArtCache[key];
        if (image) return image;
        NSSize size = [shown size];
        if (size.width <= 0 || size.height <= 0 || size.width > 128 || size.height > 128) return shown;
        image = [[[NSImage alloc] initWithSize:size] autorelease];
        for (int scale = 1; scale <= 2; scale++) {
            size_t w = (size_t)ceil(size.width * scale), h = (size_t)ceil(size.height * scale);
            NSMutableData *rolloverPixels = GreenFullscreenRenderImage(rollover, w, h, scale);
            NSMutableData *normalPixels = GreenFullscreenRenderImage(normal, w, h, scale);
            CGImageRef art = GreenFullscreenCopyReplacingGlyph(GreenFullscreenRenderImage(shown, w, h, scale),
                normalPixels, rolloverPixels, w, h, !(state & 16) && (state & 8));
            if (!art) return shown;
            NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithCGImage:art] autorelease];
            CGImageRelease(art);
            [rep setSize:size];
            [image addRepresentation:rep];
        }
        if ([gCustomArtCache count] > 64) [gCustomArtCache removeAllObjects];
        gCustomArtCache[key] = image;
        return image;
    }
}

// Hooks the custom-image provider of each class from `cls` up to (not
// including) NSWindow that implements one itself. Each class is looked at once.
static void GreenFullscreenHookCustomImages(Class cls)
{
    static NSMutableSet *seen;          // classes looked at
    static NSMutableArray *hooks;       // the blocks behind the hooks, kept alive
    if (!gCustomArtCache) return;
    SEL sel = @selector(_customImageForStandardWindowButton:state:dirty:controlTint:);
    @synchronized (gCustomArtCache) {
        if (!seen) { seen = [[NSMutableSet alloc] init]; hooks = [[NSMutableArray alloc] init]; }
        for (; cls && cls != [NSWindow class]; cls = class_getSuperclass(cls)) {
            NSValue *entry = [NSValue valueWithPointer:cls];
            if ([seen containsObject:entry]) return;    // and so its superclasses
            [seen addObject:entry];
            unsigned int count = 0;
            Method *methods = class_copyMethodList(cls, &count);
            for (unsigned int i = 0; i < count; i++) {
                if (method_getName(methods[i]) != sel) continue;
                GreenFullscreenCustomImageFn original = (GreenFullscreenCustomImageFn)method_getImplementation(methods[i]);
                id hook = [[^NSImage *(NSWindow *window, NSWindowButton button, NSUInteger state, BOOL dirty, NSControlTint tint) {
                    return GreenFullscreenCustomImage(window, original, sel, button, state, dirty, tint);
                } copy] autorelease];
                [hooks addObject:hook];
                method_setImplementation(methods[i], imp_implementationWithBlock(hook));
            }
            free(methods);
        }
    }
}

// AppKit's title bar button cell (_NSThemeWidgetCell): marks the drawing of a
// zoom button that toggles full screen - drawn, or (a layer-backed button)
// its layer updated.
static BOOL GreenFullscreenIsOurZoomButton(NSView *view)
{
    NSWindow *window = [view window];
    return window && view == [window standardWindowButton:NSWindowZoomButton] && [(NSButton *)view action] == @selector(toggleFullScreen:);
}

@interface GreenFullscreen_NSThemeWidgetCell : NSButtonCell
@end

@implementation GreenFullscreen_NSThemeWidgetCell

- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view
{
    BOOL outer = gDrawingZoom;
    gDrawingZoom = GreenFullscreenIsOurZoomButton(view);
    ZKOrig(void, frame, view);
    gDrawingZoom = outer;
}

- (void)updateLayerWithFrame:(NSRect)frame inView:(NSView *)view
{
    BOOL outer = gDrawingZoom;
    gDrawingZoom = GreenFullscreenIsOurZoomButton(view);
    ZKOrig(void, frame, view);
    gDrawingZoom = outer;
}

@end

@interface GreenFullscreen : NSObject
@end

@implementation GreenFullscreen

+ (void)appDidFinishLaunching:(NSNotification *)note
{
    GreenFullscreenRemoveAllZoomItems();

    // After every bundle's +load, so this hook comes first (see the top).
    typedef void (*HookFn)(void *symbol, void *replacement, void **original);
    HookFn hookFunction = (HookFn)dlsym(RTLD_DEFAULT, "MSHookFunction");
    void *cuiDraw = dlsym(RTLD_DEFAULT, "CUIDraw");
    NSBundle *bundle = [NSBundle bundleForClass:self];
    for (int x2 = 0; x2 < 2; x2++) {
        NSURL *url = [bundle URLForResource:x2 ? @"FullScreenEnterGlyph@2x" : @"FullScreenEnterGlyph" withExtension:@"png"];
        CGImageSourceRef source = url ? CGImageSourceCreateWithURL((CFURLRef)url, NULL) : NULL;
        if (!source) continue;
        gArrows[x2] = CGImageSourceCreateImageAtIndex(source, 0, NULL);
        CFRelease(source);
    }
    if (!gArrows[0] || !gArrows[1]) {
        NSLog(@"GreenFullscreen: the zoom button keeps its + (the bundle's arrows are missing).");
        return;
    }
    gCustomArtCache = [[NSMutableDictionary alloc] init];
    if (!hookFunction || !cuiDraw) {
        NSLog(@"GreenFullscreen: CoreUI zoom buttons keep their + (no MSHookFunction or CUIDraw).");
        return;
    }
    gArtCache = [[NSMutableDictionary alloc] init];
    hookFunction(cuiDraw, (void *)GreenFullscreen_CUIDraw, (void **)&orig_CUIDraw);
    ZKSwizzle(GreenFullscreen_NSThemeWidgetCell, _NSThemeWidgetCell);
}

+ (void)load
{
    ZKSwizzle(GreenFullscreen_NSWindow, NSWindow);
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(appDidFinishLaunching:)
                                                 name:NSApplicationDidFinishLaunchingNotification object:nil];
}

@end
