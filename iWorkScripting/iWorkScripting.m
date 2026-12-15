//
//  iWorkScripting.m
//  More AppleScript for Pages, Keynote and Numbers.
//
//  The apps come with a small scripting dictionary. This adds the rest of
//  what a script needs to read and write a document: character and paragraph
//  formatting, styles, lists and links in text; the look of shapes, images
//  and lines; table cell formatting and formulas; charts; and what is
//  particular to each app.
//
//  How the terminology gets to both ends:
//  - The app. Each app's additions are a scripting definition in a bundle
//    inside this one (Resources/Pages.bundle and so on), which
//    NSScriptSuiteRegistry loads as the app launches. They extend the app's
//    own classes (<class-extension>), and their Cocoa keys are implemented
//    by the methods the other files add to iWork's scripting classes.
//  - The script. AppleScript reads an app's dictionary from the app's
//    bundle, not from the running app, so it never sees those additions.
//    The build therefore also makes a script library for each app, holding
//    the app's own dictionary and the additions as one. A script compiles
//    against it with
//        tell application "Pages"
//            using terms from script "Pages Scripting"
//    and every term, old or new, is then the application's as far as
//    AppleScript can tell. (Terms that a script merely imports with `use
//    script` are not: a command or a `make` of a class that comes from a
//    library is sent to the library, not to the app.)
//
//  iWork's classes are in each app's executable, so they exist when MIP
//  loads this, early in the app's launch.
//

#import "iWorkScripting.h"

BOOL IWSIsPages(void)   { return NSClassFromString(@"TPDocumentRoot") != Nil; }
BOOL IWSIsKeynote(void) { return NSClassFromString(@"KNDocumentRoot") != Nil; }
BOOL IWSIsNumbers(void) { return NSClassFromString(@"TNDocumentRoot") != Nil; }

void IWSAddMethods(const char *source, const char *target)
{
    Class targetClass = objc_getClass(target);
    if (targetClass) _ZKSwizzle(objc_getClass(source), targetClass);
}

void IWSCopyMethods(const char *source, const char *target)
{
    Class targetClass = objc_getClass(target);
    if (!targetClass) return;
    unsigned int count = 0;
    Method *methods = class_copyMethodList(objc_getClass(source), &count);
    for (unsigned int i = 0; i < count; i++) {
        class_addMethod(targetClass, method_getName(methods[i]), method_getImplementation(methods[i]), method_getTypeEncoding(methods[i]));
    }
    free(methods);
}

id IWSFail(int number, NSString *format, ...)
{
    va_list arguments;
    va_start(arguments, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:arguments];
    va_end(arguments);
    NSScriptCommand *command = [NSScriptCommand currentCommand];
    [command setScriptErrorNumber:number];
    [command setScriptErrorString:message];
    return nil;
}

id IWSDocumentRoot(id modelObject)
{
    return [[modelObject context] documentObject];
}

id IWSDocumentRootForScriptObject(id object)
{
    if ([object isKindOfClass:[NSArray class]]) object = [object count] ? [object objectAtIndex:0] : nil;
    if ([object isKindOfClass:[NSDocument class]]) return [object documentRoot];
    if ([object isKindOfClass:NSClassFromString(@"TMAScriptTextStorage")]) return IWSDocumentRoot([object storage]);
    if ([object isKindOfClass:NSClassFromString(@"TMAScriptInfoProxy")]) {
        // A page of a Pages document isn't an object of the document itself.
        id info = [object info];
        return [info respondsToSelector:@selector(context)] ? IWSDocumentRoot(info) : IWSDocumentRootForScriptObject([object container]);
    }
    if ([object respondsToSelector:@selector(iwsDocumentRoot)]) return [object iwsDocumentRoot];
    return nil;
}

void IWSPerformGrouped(id documentRoot, void (^block)(void))
{
    if (!documentRoot) {
        block();
        return;
    }
    IWSOpenGroup(documentRoot);
    @try {
        block();
    }
    @finally {
        IWSCloseGroup(documentRoot);
    }
}

void IWSEnqueue(id documentRoot, id command)
{
    [[documentRoot commandController] enqueueCommand:command];
}

// Commands enqueued in a group normally wait for the group to close.
// "Progressive enqueuing" performs each at once, so that the next can be
// made from the document as the last left it; they still undo together.
void IWSOpenGroup(id documentRoot)
{
    id controller = [documentRoot commandController];
    [controller openGroup];
    [controller enableProgressiveEnqueuingInCurrentGroup];
}

void IWSCloseGroup(id documentRoot)
{
    [[documentRoot commandController] closeGroup];
}

void IWSApplyProperties(NSCreateCommand *command, id object)
{
    NSDictionary *properties = [command resolvedKeyDictionary];
    for (NSString *key in properties) {
        if ([command scriptErrorNumber] != noErr) break;
        [object setValue:[object coerceValue:[properties objectForKey:key] forKey:key] forKey:key];
    }
}

#pragma mark Colors

// A script's {red, green, blue} reaches Cocoa as a color in the calibrated
// ("generic") RGB space, and iWork keeps colors in sRGB. Left to itself iWork
// matches one to the other, so a script that sets a color to {65535, 0, 0}
// reads back {64633, 466, 1797}. The numbers are taken as sRGB components
// instead, which is what the color picker's sliders show, and round-trips.

NSColor *IWSScriptColor(NSColor *color)
{
    NSColor *rgb = [color colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    if (!rgb) return color;
    return [NSColor colorWithCalibratedRed:[rgb redComponent] green:[rgb greenComponent] blue:[rgb blueComponent] alpha:[rgb alphaComponent]];
}

NSColor *IWSDocumentColor(NSColor *color)
{
    NSColor *rgb = [color colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
    if (!rgb) return color;
    return [NSColor colorWithSRGBRed:[rgb redComponent] green:[rgb greenComponent] blue:[rgb blueComponent] alpha:[rgb alphaComponent]];
}

NSColor *IWSColorFromModel(id tsuColor)
{
    return tsuColor ? IWSScriptColor([tsuColor NSColor]) : nil;
}

id IWSModelColor(NSColor *color)
{
    return color ? [NSClassFromString(@"TSUColor") colorWithNSColor:IWSDocumentColor(color)] : nil;
}

// The color properties iWork already had get the same treatment.

@interface IWSStockTextColor : NSObject
@end

@implementation IWSStockTextColor

- (NSColor *)foregroundColor
{
    NSColor *color = ZKOrig(NSColor *);
    return color ? IWSScriptColor(color) : nil;
}

- (void)setForegroundColor:(NSColor *)color
{
    ZKOrig(void, [color isKindOfClass:[NSColor class]] ? IWSDocumentColor(color) : color);
}

@end

@interface IWSStockCellColors : NSObject
@end

@implementation IWSStockCellColors

- (NSColor *)scriptTextColor
{
    NSColor *color = ZKOrig(NSColor *);
    return [color isKindOfClass:[NSColor class]] ? IWSScriptColor(color) : color;
}

- (void)setScriptTextColor:(NSColor *)color
{
    ZKOrig(void, [color isKindOfClass:[NSColor class]] ? IWSDocumentColor(color) : color);
}

- (NSColor *)scriptFillColor
{
    NSColor *color = ZKOrig(NSColor *);
    return [color isKindOfClass:[NSColor class]] ? IWSScriptColor(color) : color;
}

- (void)setScriptFillColor:(NSColor *)color
{
    ZKOrig(void, [color isKindOfClass:[NSColor class]] ? IWSDocumentColor(color) : color);
}

@end

@interface iWorkScripting : NSObject
@end

@implementation iWorkScripting

+ (void)load
{
    IWSAddMethods("IWSStockTextColor", "TMAScriptTextStorage");
    IWSAddMethods("IWSStockCellColors", "TMAScriptCellRangeWrapper");
    // Before the app has finished launching, not after: an app that starts
    // with an alert (after a crash, say) hasn't finished until the alert is
    // answered, and scripts can reach it sooner than that.
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applicationWillFinishLaunching:) name:NSApplicationWillFinishLaunchingNotification object:nil];
}

+ (void)applicationWillFinishLaunching:(NSNotification *)notification
{
    // Pages.bundle, Keynote.bundle or Numbers.bundle.
    NSString *app = [[[NSBundle mainBundle] bundleIdentifier] pathExtension];
    NSString *path = [[NSBundle bundleForClass:self] pathForResource:app ofType:@"bundle"];
    if (path) [[NSScriptSuiteRegistry sharedScriptSuiteRegistry] loadSuitesFromBundle:[NSBundle bundleWithPath:path]];
}

@end
