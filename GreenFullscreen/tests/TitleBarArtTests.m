#import "../GreenFullscreen.m"
#import <mach-o/dyld.h>
#include <assert.h>
#include <fcntl.h>
#include <unistd.h>

// The CUIDraw hook, given AppKit's options for a hovered or pressed zoom
// button (as -[_NSThemeWidgetCell coreUIDrawWithFrame:inView:] passes them),
// in every window type and presentation state, at 1x and 2x, flipped or not.
// The art is CoreUI's; with --check-in the test checks in with LaunchServices
// first, so that MIP loads the installed plugins and the art is theirs
// (SnowLeopardWindows'). The art is in the control tint of the test's
// preferences (AppleAquaColorVariant, which CoreUI reads for the current
// application before the global domain): run.sh runs it in both tints.

@interface NSAppearance (GreenFullscreenTests)
- (CFTypeRef)_coreUIRenderer;
@end

static CFTypeRef renderer;

// Premultiplied BGRA pixels of `draw` drawing `options` into a `size` rect at `scale`.
static NSMutableData *Draw(GreenFullscreenCUIDrawFn draw, NSDictionary *options, CGSize size, CGFloat scale)
{
    size_t w = size.width * scale, h = size.height * scale;
    NSMutableData *pixels = [NSMutableData dataWithLength:w * h * 4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate([pixels mutableBytes], w, h, 8, w * 4, space,
                                             kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    CGContextScaleCTM(ctx, scale, scale);
    if ([options[@"is.flipped"] boolValue]) {
        CGContextTranslateCTM(ctx, 0, size.height);
        CGContextScaleCTM(ctx, 1, -1);
    }
    assert(draw(renderer, CGRectMake(0, 0, size.width, size.height), ctx, (CFDictionaryRef)options, NULL) == noErr);
    CGContextRelease(ctx);
    return pixels;
}

// The largest difference between two renderings, in any channel.
static int MaxDifference(NSData *a, NSData *b)
{
    assert([a length] == [b length]);
    const uint8_t *p = [a bytes], *q = [b bytes];
    int most = 0;
    for (size_t i = 0; i < [a length]; i++) most = MAX(most, abs(p[i] - q[i]));
    return most;
}

// Mean colourfulness (max - min channel) of the button's opaque pixels.
static double Colourfulness(NSData *pixels)
{
    const uint8_t *p = [pixels bytes];
    double sum = 0, count = 0;
    for (size_t i = 0; i < [pixels length] / 4; i++) {
        if (p[4*i+3] < 192) continue;
        int b = p[4*i], g = p[4*i+1], r = p[4*i+2];
        sum += MAX(r, MAX(g, b)) - MIN(r, MIN(g, b));
        count++;
    }
    assert(count > 0);
    return sum / count;
}

int main(int argc, const char *argv[])
{
    @autoreleasepool {
        assert(argc >= 2);
        BOOL checkIn = argc > 2 && !strcmp(argv[2], "--check-in");
        if (checkIn) {
            // MIP loads the installed GreenFullscreen too, whose classes have the
            // same names as this test's: the runtime's warnings about that go.
            int savedStderr = dup(STDERR_FILENO), devNull = open("/dev/null", O_WRONLY);
            dup2(devNull, STDERR_FILENO);
            [NSApplication sharedApplication];
            dup2(savedStderr, STDERR_FILENO);
            close(devNull);
            close(savedStderr);
        }
        NSString *art = @"CoreUI";
        for (uint32_t i = 0; i < _dyld_image_count(); i++)
            if (strstr(_dyld_get_image_name(i), "/SnowLeopardWindows.bundle/")) art = @"SnowLeopardWindows";
        if (checkIn) assert([art isEqualToString:@"SnowLeopardWindows"]);

        for (int i = 0; i < 2; i++) {
            NSString *path = [@(argv[1]) stringByAppendingPathComponent:i ? @"FullScreenEnterGlyph@2x.png" : @"FullScreenEnterGlyph.png"];
            CGImageSourceRef source = CGImageSourceCreateWithURL((CFURLRef)[NSURL fileURLWithPath:path], NULL);
            assert(source);
            gArrows[i] = CGImageSourceCreateImageAtIndex(source, 0, NULL);
            CFRelease(source);
        }
        gArtCache = [NSMutableDictionary new];
        orig_CUIDraw = (GreenFullscreenCUIDrawFn)dlsym(RTLD_DEFAULT, "CUIDraw");
        assert(orig_CUIDraw);
        renderer = [[NSAppearance currentAppearance] _coreUIRenderer];
        assert(renderer);

        NSDictionary *windowTypes = @{ @"regularwin": [NSValue valueWithSize:NSMakeSize(14, 16)],
                                       @"kCUIWindowTypeTextured": [NSValue valueWithSize:NSMakeSize(14, 16)],
                                       @"utilwin.variant2": [NSValue valueWithSize:NSMakeSize(13, 14)] };
        NSArray *presentations = @[@"kCUIPresentationStateActiveKey", @"kCUIPresentationStateActiveMain", @"kCUIPresentationStateInactive"];
        int checked = 0;
        for (NSString *windowType in windowTypes) {
            CGSize size = NSSizeToCGSize([windowTypes[windowType] sizeValue]);
            for (NSString *state in @[@"rollover", @"pressed", @"normal", @"disabled"]) {
                BOOL replaced = [state isEqualToString:@"rollover"] || [state isEqualToString:@"pressed"];
                for (int scale = 1; scale <= 2; scale++) {
                    for (int flipped = 0; flipped < 2; flipped++) {
                        NSData *keyResult = nil;
                        for (NSString *presentation in presentations) {
                            NSDictionary *options = @{ @"widget": @"titlebarzoom", @"windowtype": windowType, @"state": state,
                                                       @"kCUIPresentationStateKey": presentation, @"is.flipped": @(flipped) };
                            NSData *shown = Draw(orig_CUIDraw, options, size, scale);
                            gDrawingZoom = NO;          // not a zoom button GreenFullscreen set up
                            assert(MaxDifference(Draw(GreenFullscreen_CUIDraw, options, size, scale), shown) == 0);
                            gDrawingZoom = YES;
                            NSData *result = Draw(GreenFullscreen_CUIDraw, options, size, scale);
                            gDrawingZoom = NO;
                            if (!replaced) {
                                assert(MaxDifference(result, shown) == 0);
                                continue;
                            }
                            // The + gives way to the arrows: the button keeps its colours
                            // (the arrows cover less of it than the + did; the grey
                            // normal art of a window that is not key, or of any of
                            // SnowLeopardWindows' utility panels, comes to under half).
                            assert(MaxDifference(result, shown) > 40);
                            assert(Colourfulness(result) > 0.65 * Colourfulness(shown));
                            // The button is the key window's, whether or not the window is key.
                            if (!keyResult) keyResult = result;
                            else assert(MaxDifference(result, keyResult) == 0);
                            checked++;
                        }
                    }
                }
            }
        }
        assert(checked == 3 * 2 * 2 * 2 * 3);
        NSLog(@"Passed %d hovered and pressed zoom buttons (window types, key, main and inactive windows, scales, flipping) and pass-through states: %@ art, %@", checked, art,
              [NSColor currentControlTint] == NSGraphiteControlTint ? @"Graphite" : @"Blue");
    }
    return 0;
}
