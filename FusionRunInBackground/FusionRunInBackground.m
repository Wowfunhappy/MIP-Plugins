//
//  FusionRunInBackground.m
//  Virtual Machine > Move to Background, in VMware Fusion: closes the front
//  virtual machine's window and leaves the virtual machine running. It keeps
//  running when Fusion quits.
//
//  A running virtual machine is its own process (vmware-vmx), which Fusion
//  only displays. It stops when Fusion quits because Fusion first closes each
//  open virtual machine, and -[PLVMLayer prepareToCloseWithAbortHandler:
//  doneHandler:] powers it down and then starts over, until it finds the
//  virtual machine off and calls the done handler. Fusion then disconnects
//  from the virtual machine, which doesn't affect its process.
//
//  Fusion has a background state for a virtual machine whose window is closed:
//  -runLayerInBackground on the session's window provider enters it, and
//  showing the window again leaves it. The menu item enters that state. When
//  Fusion quits, a virtual machine in it is closed as if it were off.
//
//  - Showing the window again before the quit makes it an ordinary virtual
//    machine: Fusion powers it down as it quits.
//  - At logout, restart and shutdown, background virtual machines that Fusion
//    still has open are powered down like the others: the system is about to
//    kill their processes.
//
//  Fusion's classes are in its executable, so they exist when MIP loads this,
//  early in Fusion's launch. Written for Fusion 8.5.10. If a class or method
//  used here is missing, the plugin does nothing.
//

#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#import "ZKSwizzle.h"

enum { kPowerStateOn = 1 };     // -[DUIVMAdaptor powerState]

@interface NSObject (FusionPrivateMethods)
// PLSessionMgr
+ (id)sharedSessionMgr;
- (id)responderSession;         // of the main window, or the one in Unity
// PLVMSession
- (id)activeVMController;
- (id)windowProvider;
// PLVMController
- (id)vm;
- (id)vmID;
// DUIVM
- (int)powerState;
- (BOOL)isPowerStateTransitioning;
- (BOOL)busy;
// DUIVMID, DUICnx. Virtual machines on this Mac are on a client connection.
- (id)connection;
- (BOOL)isClientCnx;
// PLVMCommonWindowProvider
- (void)runLayerInBackground;
- (BOOL)runInBackground;
// PLVMLayer
- (id)session;
// DUIApplicationTerminationHelper
+ (id)sharedTerminationHelper;
- (BOOL)isTerminating;
@end

static BOOL gSessionEnding;     // the quit under way is for a logout, restart or shutdown

static BOOL IsVMSession(id session)
{
    return [session isKindOfClass:objc_getClass("PLVMSession")];
}

static BOOL IsRunning(id session)
{
    return [[[session activeVMController] vm] powerState] == kPowerStateOn;
}

static BOOL IsInBackground(id session)
{
    return [[session windowProvider] runInBackground];
}

#pragma mark - Menu item

@interface FusionRunInBackground : NSObject
@end

@implementation FusionRunInBackground

+ (id)frontSession
{
    id session = [[objc_getClass("PLSessionMgr") sharedSessionMgr] responderSession];
    return IsVMSession(session) ? session : nil;
}

+ (BOOL)canRunInBackground:(id)session
{
    if (!session || !IsRunning(session) || IsInBackground(session)) return NO;
    if ([[NSApp mainWindow] attachedSheet]) return NO;

    id controller = [session activeVMController];
    id vm = [controller vm];
    return ![vm isPowerStateTransitioning] && ![vm busy]
        && [[[controller vmID] connection] isClientCnx];
}

+ (BOOL)validateMenuItem:(NSMenuItem *)item
{
    return [self canRunInBackground:[self frontSession]];
}

+ (void)runInBackground:(id)sender
{
    id session = [self frontSession];
    if (![self canRunInBackground:session]) return;

    [[session windowProvider] runLayerInBackground];
}

// Adds the item below Pause.
+ (BOOL)addItemToMenu:(NSMenu *)menu
{
    for (NSMenuItem *candidate in [menu itemArray]) {
        if ([candidate action] == NSSelectorFromString(@"togglePause:")) {
            NSString *title = [[NSBundle bundleForClass:self] localizedStringForKey:@"Move to Background" value:nil table:nil];
            NSMenuItem *item = [menu insertItemWithTitle:title action:@selector(runInBackground:) keyEquivalent:@"" atIndex:[menu indexOfItem:candidate] + 1];
            [item setTarget:self];
            return YES;
        }
        if ([candidate hasSubmenu] && [self addItemToMenu:[candidate submenu]]) return YES;
    }
    return NO;
}

+ (void)appDidFinishLaunching:(NSNotification *)note
{
    if (![self addItemToMenu:[NSApp mainMenu]]) NSLog(@"FusionRunInBackground: no Pause menu item");
}

+ (BOOL)canHook
{
    struct { const char *class; const char *selector; BOOL isClassMethod; } needed[] = {
        { "PLSessionMgr", "sharedSessionMgr", YES },
        { "PLSessionMgr", "responderSession", NO },
        { "PLVMSession", "activeVMController", NO },
        { "PLVMSession", "windowProvider", NO },
        { "PLVMController", "vm", NO },
        { "PLVMController", "vmID", NO },
        { "PLVMCommonWindowProvider", "runLayerInBackground", NO },
        { "PLVMCommonWindowProvider", "runInBackground", NO },
        { "PLVMLayer", "prepareToCloseWithAbortHandler:doneHandler:", NO },
        { "PLVMLayer", "session", NO },
        { "DUIApplicationTerminationHelper", "sharedTerminationHelper", YES },
        { "DUIApplicationTerminationHelper", "isTerminating", NO },
        { "DUIApplicationTerminationHelper", "prepareForApplicationTerminationWithDoneHandler:", NO },
    };
    for (size_t i = 0; i < sizeof(needed) / sizeof(needed[0]); i++) {
        Class class = objc_getClass(needed[i].class);
        SEL selector = sel_registerName(needed[i].selector);
        if (needed[i].isClassMethod ? !class_getClassMethod(class, selector) : !class_getInstanceMethod(class, selector)) {
            NSLog(@"FusionRunInBackground: %s %s is missing", needed[i].class, needed[i].selector);
            return NO;
        }
    }
    return YES;
}

+ (void)load
{
    @autoreleasepool {
        if (![self canHook]) return;
        _ZKSwizzle(objc_getClass("FusionRunInBackground_Layer"), objc_getClass("PLVMLayer"));
        _ZKSwizzle(objc_getClass("FusionRunInBackground_TerminationHelper"), objc_getClass("DUIApplicationTerminationHelper"));
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(appDidFinishLaunching:)
                                                     name:NSApplicationDidFinishLaunchingNotification object:nil];
    }
}

@end

#pragma mark - Quitting

@interface FusionRunInBackground_Layer : NSObject
@end

@implementation FusionRunInBackground_Layer

- (void)prepareToCloseWithAbortHandler:(void (^)(BOOL, NSError *))abortHandler doneHandler:(void (^)(void))doneHandler
{
    BOOL quitting = [[objc_getClass("DUIApplicationTerminationHelper") sharedTerminationHelper] isTerminating];
    if (quitting && !gSessionEnding && IsInBackground([self session])) {
        if (doneHandler) doneHandler();
        return;
    }
    ZKOrig(void, abortHandler, doneHandler);
}

@end

@interface FusionRunInBackground_TerminationHelper : NSObject
@end

@implementation FusionRunInBackground_TerminationHelper

// Called from -applicationShouldTerminate:, while the Apple event that asked
// for the quit (if one did) is still current. An ordinary quit has no reason
// in it.
- (void)prepareForApplicationTerminationWithDoneHandler:(void (^)(void))doneHandler
{
    NSAppleEventDescriptor *event = [[NSAppleEventManager sharedAppleEventManager] currentAppleEvent];
    NSAppleEventDescriptor *reason = [event attributeDescriptorForKeyword:kAEQuitReason];
    if (!reason) reason = [event paramDescriptorForKeyword:kAEQuitReason];
    gSessionEnding = reason != nil;
    ZKOrig(void, doneHandler);
}

@end
