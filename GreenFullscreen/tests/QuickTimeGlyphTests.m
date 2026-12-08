#import "../GreenFullscreen.m"
#include <assert.h>

// Exercise the real hook without opening or changing a user's QuickTime windows.
// This provider mirrors MGCinematicWindow's state mapping and uses its TIFFs.
static NSString *artDirectory;
static NSMutableDictionary *sourceImages;
static SEL buttonAction;

@interface TestZoomButton : NSObject
- (SEL)action;
@end
@implementation TestZoomButton
- (SEL)action { return buttonAction; }
@end

@interface MGCinematicWindow : NSObject
- (NSButton *)standardWindowButton:(NSWindowButton)button;
- (NSImage *)_customImageForStandardWindowButton:(NSWindowButton)button state:(NSUInteger)state dirty:(BOOL)dirty controlTint:(NSControlTint)tint;
@end
@implementation MGCinematicWindow
- (NSButton *)standardWindowButton:(NSWindowButton)button
{
    static TestZoomButton *zoom;
    if (!zoom) zoom = [TestZoomButton new];
    return (NSButton *)zoom;
}
- (NSImage *)_customImageForStandardWindowButton:(NSWindowButton)button state:(NSUInteger)state dirty:(BOOL)dirty controlTint:(NSControlTint)tint
{
    NSString *name = button == NSWindowZoomButton ? @"zoom" : @"close";
    NSString *appearance = state & 16 ? @"rollover" : state & 8 ? @"pd" : state & 4 ? @"activenokey" : state & 2 ? @"inactive-disabled" : @"active";
    NSString *path = [artDirectory stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@-%@.tiff", name, appearance, tint == NSBlueControlTint ? @"color" : @"graphite"]];
    NSImage *image = sourceImages[path];
    if (!image) {
        image = [[[NSImage alloc] initWithContentsOfFile:path] autorelease];
        assert(image);
        sourceImages[path] = image;
    }
    return image;
}
@end

static void CheckGlyph(NSImage *image, NSImage *shown, NSImage *normal, int scale, BOOL pressed)
{
    NSSize size = [image size];
    assert(NSEqualSizes(size, [shown size]));
    size_t w = size.width * scale, h = size.height * scale;
    NSData *output = GreenFullscreenRenderImage(image, w, h, scale);
    NSData *before = GreenFullscreenRenderImage(shown, w, h, scale);
    NSData *body = GreenFullscreenRenderImage(normal, w, h, scale);
    const uint8_t *a = [output bytes], *b = [before bytes], *c = [body bytes];
    size_t changed = 0, newGlyph = 0, removedPlus = 0;
    for (size_t i = 0; i < w * h; i++) {
        assert(abs(a[4*i+3] - b[4*i+3]) <= 1); // Preserve the button outline/alpha.
        int delta = 0, oldGlyph = 0;
        for (int channel = 0; channel < 3; channel++) {
            delta += abs(a[4*i+channel] - b[4*i+channel]);
            oldGlyph += abs(b[4*i+channel] - c[4*i+channel]);
        }
        if (delta > 12) changed++;
        if (delta > 12 && oldGlyph <= 6) newGlyph++;
        if (oldGlyph > 60 && a[4*i+1] > b[4*i+1] + 5) removedPlus++;
    }
    assert(changed > 4 * scale);
    if (!pressed) assert(newGlyph > 0);
    assert(removedPlus > 0);
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        assert(argc >= 3);
        for (int i = 0; i < 2; i++) {
            NSString *path = [@(argv[1]) stringByAppendingPathComponent:i ? @"FullScreenEnterGlyph@2x.png" : @"FullScreenEnterGlyph.png"];
            CGImageSourceRef source = CGImageSourceCreateWithURL((CFURLRef)[NSURL fileURLWithPath:path], NULL);
            assert(source);
            gArrows[i] = CGImageSourceCreateImageAtIndex(source, 0, NULL);
            CFRelease(source);
        }
        gCustomArtCache = [NSMutableDictionary new];
        sourceImages = [NSMutableDictionary new];
        assert(ZKSwizzle(GreenFullscreen_MGCinematicWindow, MGCinematicWindow));
        MGCinematicWindow *window = [MGCinematicWindow new];
        SEL selector = @selector(_customImageForStandardWindowButton:state:dirty:controlTint:);
        typedef NSImage *(*Provider)(id, SEL, NSWindowButton, NSUInteger, BOOL, NSControlTint);
        Provider original = (Provider)class_getMethodImplementation([MGCinematicWindow class], NSSelectorFromString(@"_ZK_old_GreenFullscreen_MGCinematicWindow__customImageForStandardWindowButton:state:dirty:controlTint:"));
        for (int directory = 2; directory < argc; directory++) {
            artDirectory = @(argv[directory]);
            for (NSControlTint tint = NSBlueControlTint; tint <= NSGraphiteControlTint; tint += NSGraphiteControlTint - NSBlueControlTint) {
                for (NSUInteger state = 0; state < 32; state++) {
                    buttonAction = @selector(toggleFullScreen:);
                    NSImage *shown = original(window, selector, NSWindowZoomButton, state, NO, tint);
                    NSImage *image = [window _customImageForStandardWindowButton:NSWindowZoomButton state:state dirty:NO controlTint:tint];
                    BOOL changes = (state & (8 | 16)) && !(state & 2);
                    if (changes) {
                        assert(image != shown);
                        assert([[image representations] count] == 2);
                        NSImage *normal = original(window, selector, NSWindowZoomButton, 1, NO, tint);
                        for (int scale = 1; scale <= 2; scale++) CheckGlyph(image, shown, normal, scale, !(state & 16) && (state & 8));
                        assert(image == [window _customImageForStandardWindowButton:NSWindowZoomButton state:state dirty:NO controlTint:tint]);
                    } else assert(image == shown);
                    buttonAction = @selector(performZoom:);
                    assert(shown == [window _customImageForStandardWindowButton:NSWindowZoomButton state:state dirty:NO controlTint:tint]);
                    buttonAction = @selector(toggleFullScreen:);
                    NSImage *close = original(window, selector, NSWindowCloseButton, state, YES, tint);
                    assert(close == [window _customImageForStandardWindowButton:NSWindowCloseButton state:state dirty:YES controlTint:tint]);
                }
            }
            NSLog(@"Passed QuickTime glyph states, tints, scales, cache and exclusions: %@", artDirectory);
        }
    }
    return 0;
}
