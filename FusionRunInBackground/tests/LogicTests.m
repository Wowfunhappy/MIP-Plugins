//
//  LogicTests.m
//  Loads the built plugin into an app with stand-ins for the Fusion classes
//  it uses, then works the menu item and quits.
//

#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#include <dlfcn.h>

static int gFailures, gTerminations;
static void Check(BOOL ok, NSString *what) { printf("%s  %s\n", ok ? "ok  " : "FAIL", [what UTF8String]); if (!ok) gFailures++; }

@interface DUICnx : NSObject @property BOOL isClientCnx; @end
@implementation DUICnx @end
@interface DUIVMID : NSObject @property (retain) DUICnx *connection; @end
@implementation DUIVMID @end
@interface PLVM : NSObject @property int powerState; @property BOOL isPowerStateTransitioning, busy; @end
@implementation PLVM @end
@interface PLVMController : NSObject @property (retain) PLVM *vm; @property (retain) DUIVMID *vmID; @end
@implementation PLVMController @end
@interface PLVMCommonWindowProvider : NSObject @property BOOL runInBackground; @end
@implementation PLVMCommonWindowProvider
- (void)runLayerInBackground { self.runInBackground = YES; }
@end

static NSMutableArray *gSessions;
static id gFront;

@class PLVMLayer;
@interface PLVMSession : NSObject
@property (retain) PLVMLayer *layer;
@property (retain) PLVMController *activeVMController; @property (retain) PLVMCommonWindowProvider *windowProvider;
@end
@implementation PLVMSession
@end
@interface PLLibrarySession : NSObject @end
@implementation PLLibrarySession @end
@interface PLSessionMgr : NSObject @end
@implementation PLSessionMgr
+ (id)sharedSessionMgr { static id m; return m ?: (m = [self new]); }
- (id)responderSession { return gFront; }
- (NSArray *)allSessions { return gSessions; }
@end

@interface DUIApplicationTerminationHelper : NSObject @property BOOL isTerminating; @end
@implementation DUIApplicationTerminationHelper
+ (id)sharedTerminationHelper { static id h; return h ?: (h = [self new]); }
- (void)prepareForApplicationTerminationWithDoneHandler:(void (^)(void))done { self.isTerminating = YES; if (done) done(); }
@end

// Suspends a running VM, and starts over once that is done.
@interface PLVMLayer : NSObject @property (assign) PLVMSession *session; @end
@implementation PLVMLayer
- (void)prepareToCloseWithAbortHandler:(void (^)(BOOL, NSError *))abort doneHandler:(void (^)(void))done
{
    if (self.session.activeVMController.vm.powerState != 1) { if (done) done(); return; }
    self.session.activeVMController.vm.powerState = 2;
    [self prepareToCloseWithAbortHandler:abort doneHandler:done];
}
@end

@interface TestApp : NSApplication @end
@implementation TestApp
- (void)terminate:(id)sender { gTerminations++; }
@end

static PLVMSession *NewVM(void)
{
    PLVMSession *s = [PLVMSession new];
    s.activeVMController = [PLVMController new]; s.activeVMController.vm = [PLVM new]; s.activeVMController.vm.powerState = 1;
    s.activeVMController.vmID = [DUIVMID new]; s.activeVMController.vmID.connection = [DUICnx new]; s.activeVMController.vmID.connection.isClientCnx = YES;
    s.windowProvider = [PLVMCommonWindowProvider new]; s.layer = [PLVMLayer new]; s.layer.session = s;
    return s;
}

static void Spin(void) { [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]]; }

// Closes every session the way Fusion does as it quits. YES if each was done, once.
static BOOL Quit(void)
{
    __block int done = 0; int expected = 0;
    [[DUIApplicationTerminationHelper sharedTerminationHelper] prepareForApplicationTerminationWithDoneHandler:nil];
    for (PLVMSession *s in gSessions) {
        if (![s isKindOfClass:[PLVMSession class]]) continue;
        expected++;
        [s.layer prepareToCloseWithAbortHandler:nil doneHandler:^{ done++; }];
    }
    [[DUIApplicationTerminationHelper sharedTerminationHelper] setIsTerminating:NO];
    return done == expected;
}

// Delivers a quit event with the given reason and quits while it is current.
static int gQuitEvents;
@interface QuitHandler : NSObject @end
@implementation QuitHandler
+ (void)quit:(NSAppleEventDescriptor *)event reply:(NSAppleEventDescriptor *)reply { gQuitEvents++; Quit(); }
@end
static void QuitByAppleEvent(OSType reason, BOOL asEnum)
{
    NSAppleEventDescriptor *me = [NSAppleEventDescriptor descriptorWithDescriptorType:typeKernelProcessID bytes:&(pid_t){getpid()} length:sizeof(pid_t)];
    NSAppleEventDescriptor *event = [NSAppleEventDescriptor appleEventWithEventClass:kCoreEventClass eventID:kAEQuitApplication targetDescriptor:me returnID:kAutoGenerateReturnID transactionID:kAnyTransactionID];
    if (reason) [event setAttributeDescriptor:asEnum ? [NSAppleEventDescriptor descriptorWithEnumCode:reason] : [NSAppleEventDescriptor descriptorWithTypeCode:reason] forKeyword:kAEQuitReason];
    NSAppleEventManager *manager = [NSAppleEventManager sharedAppleEventManager];
    [manager setEventHandler:[QuitHandler class] andSelector:@selector(quit:reply:) forEventClass:kCoreEventClass andEventID:kAEQuitApplication];
    AppleEvent reply = {typeNull, NULL};
    int before = gQuitEvents;
    [manager dispatchRawAppleEvent:[event aeDesc] withRawReply:&reply handlerRefCon:0];
    if (gQuitEvents != before + 1) Check(NO, @"the quit event was delivered");
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        [TestApp sharedApplication];
        NSMenu *main = [NSMenu new], *vmMenu = [[NSMenu alloc] initWithTitle:@"Virtual Machine"];
        [[main addItemWithTitle:@"File" action:nil keyEquivalent:@""] setSubmenu:[NSMenu new]];
        [[main addItemWithTitle:@"Virtual Machine" action:nil keyEquivalent:@""] setSubmenu:vmMenu];
        [vmMenu addItemWithTitle:@"Shut Down" action:@selector(shutDown:) keyEquivalent:@""];
        [[vmMenu addItemWithTitle:@"Pause" action:@selector(togglePause:) keyEquivalent:@""] setTarget:main];
        [vmMenu addItemWithTitle:@"Settings" action:@selector(settings:) keyEquivalent:@""];
        [NSApp setMainMenu:main];

        if (!dlopen(argv[1], RTLD_NOW)) { printf("FAIL  %s\n", dlerror()); return 1; }
        [[NSNotificationCenter defaultCenter] postNotificationName:NSApplicationDidFinishLaunchingNotification object:NSApp];

        NSMenuItem *item = [vmMenu itemAtIndex:2];
        Check([vmMenu numberOfItems] == 4 && [[item title] isEqual:@"Move to Background"], @"the item is below Pause");
        id target = [item target];
        #define ENABLED [target validateMenuItem:item]
        #define CHOOSE ({ gTerminations = 0; [NSApp sendAction:[item action] to:target from:item]; Spin(); })

        PLVMSession *a = NewVM(), *b = NewVM(); PLLibrarySession *library = [PLLibrarySession new];
        PLVM *vm = a.activeVMController.vm;
        gSessions = [@[library, a] mutableCopy];

        gFront = nil;     Check(!ENABLED, @"disabled with no window");
        gFront = library; Check(!ENABLED, @"disabled in the Library");
        gFront = a;       Check(ENABLED, @"enabled for a running VM");
        vm.powerState = 0; Check(!ENABLED, @"disabled for a VM that is off");
        CHOOSE; Check(!a.windowProvider.runInBackground && gTerminations == 0, @"and does nothing if chosen anyway"); vm.powerState = 1;
        vm.busy = YES; Check(!ENABLED, @"disabled while the VM is busy"); vm.busy = NO;
        vm.isPowerStateTransitioning = YES; Check(!ENABLED, @"disabled while suspending or starting"); vm.isPowerStateTransitioning = NO;
        a.activeVMController.vmID.connection.isClientCnx = NO; Check(!ENABLED, @"disabled for a VM on a server"); a.activeVMController.vmID.connection.isClientCnx = YES;

        CHOOSE;
        Check(a.windowProvider.runInBackground && gTerminations == 0, @"one VM: goes to the background, Fusion stays open");
        Check(vm.powerState == 1, @"it is still running");
        Check(!ENABLED, @"disabled for a VM in the background");
        Check(Quit() && vm.powerState == 1, @"quitting leaves it running, and the quit continues");
        QuitByAppleEvent(0, NO); Check(vm.powerState == 1, @"left running: quit event without a reason");
        QuitByAppleEvent(kAEShutDown, NO); Check(vm.powerState == 2, @"suspended at shutdown"); vm.powerState = 1;
        QuitByAppleEvent(kAEReallyLogOut, YES); Check(vm.powerState == 2, @"suspended at logout (enum reason)"); vm.powerState = 1;
        Check(Quit() && vm.powerState == 1, @"left running by an ordinary quit after a cancelled logout");

        a.windowProvider.runInBackground = NO;
        Check(Quit() && vm.powerState == 2, @"window shown again: suspended on quit, as usual"); vm.powerState = 1;

        [gSessions addObject:b];
        CHOOSE;
        Check(a.windowProvider.runInBackground && gTerminations == 0, @"another VM running in a window: goes to the background, Fusion stays open");
        Check(Quit() && vm.powerState == 1 && b.activeVMController.vm.powerState == 2, @"quitting later suspends only the VM in a window");

        b.activeVMController.vm.powerState = 1; gFront = b;
        CHOOSE;
        Check(b.windowProvider.runInBackground && gTerminations == 0, @"every VM in the background: Fusion stays open");
        Check(Quit() && vm.powerState == 1 && b.activeVMController.vm.powerState == 1, @"quitting leaves them all running");
        QuitByAppleEvent(kAERestart, NO); Check(vm.powerState == 2 && b.activeVMController.vm.powerState == 2, @"all suspended at restart");
        vm.powerState = 1; a.windowProvider.runInBackground = NO;

        [a.layer prepareToCloseWithAbortHandler:nil doneHandler:nil]; Check(vm.powerState == 2, @"closing without quitting is unchanged");
    }
    printf("%d failures\n", gFailures);
    return gFailures != 0;
}
