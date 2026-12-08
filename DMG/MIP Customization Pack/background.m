// Draws the background of the MIP Customization Pack window, without words: a
// tray behind the grid of plugins, and an arrow from the tray to a drop target
// around the Bundles link.
//
//   background <out.png> <scale>
//
// The layout comes from the environment, in points from the window's top left,
// as build-dmg.sh sets it:
//   WIN_W, WIN_H          window content size
//   GRID_X, GRID_Y        centre of the first plugin icon
//   PITCH_X, PITCH_Y      distance between neighbouring icon centres
//   GRID_COLS, GRID_ROWS  size of the grid
//   TARGET_X, TARGET_Y    centre of the Bundles link's icon
// Scale 2 draws the same layout at twice the pixels, for Retina displays.

#import <Cocoa/Cocoa.h>

static CGFloat env(const char *name) {
    const char *value = getenv(name);
    if (!value) {
        fprintf(stderr, "background: %s is not set\n", name);
        exit(1);
    }
    return atof(value);
}

static NSColor *rgb(unsigned hex, CGFloat alpha) {
    return [NSColor colorWithSRGBRed:((hex >> 16) & 0xff) / 255.0
                               green:((hex >> 8) & 0xff) / 255.0
                                blue:(hex & 0xff) / 255.0
                               alpha:alpha];
}

static void setShadow(unsigned hex, CGFloat alpha, CGFloat blur) {
    NSShadow *shadow = [[[NSShadow alloc] init] autorelease];
    [shadow setShadowColor:rgb(hex, alpha)];
    [shadow setShadowOffset:NSMakeSize(0, -1)];  // down, in this flipped context
    [shadow setShadowBlurRadius:blur];
    [shadow set];
}

// A thick arrow pointing right, from x0 to x1 along y.
static NSBezierPath *arrowPath(CGFloat x0, CGFloat x1, CGFloat y, CGFloat shaft, CGFloat headLength,
                               CGFloat headWidth) {
    CGFloat neck = x1 - headLength;
    NSBezierPath *path = [NSBezierPath bezierPath];
    [path moveToPoint:NSMakePoint(x0 + shaft / 2, y - shaft / 2)];
    [path lineToPoint:NSMakePoint(neck, y - shaft / 2)];
    [path lineToPoint:NSMakePoint(neck, y - headWidth / 2)];
    [path lineToPoint:NSMakePoint(x1, y)];
    [path lineToPoint:NSMakePoint(neck, y + headWidth / 2)];
    [path lineToPoint:NSMakePoint(neck, y + shaft / 2)];
    [path lineToPoint:NSMakePoint(x0 + shaft / 2, y + shaft / 2)];
    [path appendBezierPathWithArcWithCenter:NSMakePoint(x0 + shaft / 2, y)
                                     radius:shaft / 2
                                 startAngle:90
                                   endAngle:270];
    [path closePath];
    [path setLineJoinStyle:NSRoundLineJoinStyle];
    return path;
}

static void draw(CGFloat W, CGFloat H) {
    CGFloat gridX = env("GRID_X"), gridY = env("GRID_Y");
    CGFloat pitchX = env("PITCH_X"), pitchY = env("PITCH_Y");
    int cols = (int)env("GRID_COLS"), rows = (int)env("GRID_ROWS");
    CGFloat targetX = env("TARGET_X"), targetY = env("TARGET_Y");
    NSColor *accent = rgb(0x2a7ae2, 1);

    // Backdrop: a soft vertical wash, lighter at the top.
    NSGradient *wash = [[NSGradient alloc] initWithStartingColor:rgb(0xfbfcfe, 1)
                                                     endingColor:rgb(0xe6ebf2, 1)];
    [wash drawInRect:NSMakeRect(0, 0, W, H) angle:90];
    [wash release];

    // The tray behind the plugins: each icon's centre is 46 points below the
    // tray's top edge, and its two-line label ends 70 points below its centre.
    NSRect tray = NSMakeRect(gridX - pitchX / 2, gridY - 46, cols * pitchX,
                             (rows - 1) * pitchY + 46 + 70);
    NSBezierPath *trayPath = [NSBezierPath bezierPathWithRoundedRect:tray xRadius:16 yRadius:16];
    [NSGraphicsContext saveGraphicsState];
    setShadow(0x1c2a3a, 0.10, 4);
    [rgb(0xffffff, 0.72) setFill];
    [trayPath fill];
    [NSGraphicsContext restoreGraphicsState];
    [rgb(0x1c2a3a, 0.08) setStroke];
    [trayPath setLineWidth:1];
    [trayPath stroke];

    // The drop target around the Bundles link (its icon's centre sits a little
    // below the middle of the icon and its label).
    CGFloat radius = 68;
    NSRect ring = NSMakeRect(targetX - radius, targetY - radius + 6, radius * 2, radius * 2);
    NSBezierPath *ringPath = [NSBezierPath bezierPathWithOvalInRect:ring];
    [[accent colorWithAlphaComponent:0.09] setFill];
    [ringPath fill];
    CGFloat dash[] = {8, 6};
    [ringPath setLineDash:dash count:2 phase:0];
    [ringPath setLineWidth:2.5];
    [[accent colorWithAlphaComponent:0.6] setStroke];
    [ringPath stroke];

    // The arrow from the tray to the target, level with the link's icon.
    CGFloat arrowStart = NSMaxX(tray) + 16, arrowEnd = NSMinX(ring) - 14;
    NSBezierPath *arrow = arrowPath(arrowStart, arrowEnd, targetY, 20, 30, 52);
    [NSGraphicsContext saveGraphicsState];
    setShadow(0x0b3a7a, 0.28, 3);
    [accent setFill];
    [arrow fill];
    [NSGraphicsContext restoreGraphicsState];
    NSGradient *sheen = [[NSGradient alloc] initWithStartingColor:rgb(0x5aa2f5, 1)
                                                      endingColor:rgb(0x1f66cc, 1)];
    [sheen drawInBezierPath:arrow angle:90];
    [sheen release];
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 3) {
            fprintf(stderr, "usage: background <out.png> <scale>\n");
            return 1;
        }
        NSString *out = [NSString stringWithUTF8String:argv[1]];
        CGFloat scale = atof(argv[2]);
        CGFloat W = env("WIN_W"), H = env("WIN_H");

        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef cg = CGBitmapContextCreate(NULL, (size_t)(W * scale), (size_t)(H * scale), 8, 0,
                                                space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        // Points, with the origin at the top left like Finder's icon positions.
        CGContextScaleCTM(cg, scale, scale);
        CGContextTranslateCTM(cg, 0, H);
        CGContextScaleCTM(cg, 1, -1);

        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithGraphicsPort:cg
                                                                                         flipped:YES]];
        draw(W, H);
        [NSGraphicsContext restoreGraphicsState];

        CGImageRef image = CGBitmapContextCreateImage(cg);
        NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithCGImage:image] autorelease];
        [rep setSize:NSMakeSize(W, H)];  // 72 dpi at scale 1, 144 at scale 2
        NSData *png = [rep representationUsingType:NSPNGFileType properties:@{}];
        CGImageRelease(image);
        CGContextRelease(cg);
        CGColorSpaceRelease(space);
        if (![png writeToFile:out atomically:YES]) {
            fprintf(stderr, "background: can't write %s\n", argv[1]);
            return 1;
        }
    }
    return 0;
}
