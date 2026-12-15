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
//    NSScriptSuiteRegistry loads once the app has launched. They extend the
//    app's own classes (<class-extension>), and their Cocoa keys are
//    implemented by the methods the other files add to iWork's scripting
//    classes.
//  - The script. AppleScript reads an app's dictionary from the app's
//    bundle, not from the running app, so it never sees those additions. The
//    same terminology is therefore also in a script library,
//    "iWork Scripting"; a script that begins
//        use script "iWork Scripting"
//    can use the new terms in its tell blocks.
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

void IWSEnqueue(id documentRoot, id command)
{
    [[documentRoot commandController] enqueueCommand:command];
}

void IWSOpenGroup(id documentRoot)
{
    [[documentRoot commandController] openGroup];
}

void IWSCloseGroup(id documentRoot)
{
    [[documentRoot commandController] closeGroup];
}

NSColor *IWSColorFromModel(id tsuColor)
{
    return [tsuColor NSColor];
}

id IWSModelColor(NSColor *color)
{
    return color ? [NSClassFromString(@"TSUColor") colorWithNSColor:color] : nil;
}

@interface iWorkScripting : NSObject
@end

@implementation iWorkScripting

+ (void)load
{
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(applicationDidFinishLaunching:) name:NSApplicationDidFinishLaunchingNotification object:nil];
}

+ (void)applicationDidFinishLaunching:(NSNotification *)notification
{
    // Pages.bundle, Keynote.bundle or Numbers.bundle.
    NSString *app = [[[NSBundle mainBundle] bundleIdentifier] pathExtension];
    NSString *path = [[NSBundle bundleForClass:self] pathForResource:app ofType:@"bundle"];
    if (path) [[NSScriptSuiteRegistry sharedScriptSuiteRegistry] loadSuitesFromBundle:[NSBundle bundleWithPath:path]];
}

@end
