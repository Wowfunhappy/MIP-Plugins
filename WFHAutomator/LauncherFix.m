#import <AppKit/AppKit.h>
#import <objc/runtime.h>

// Automator Launcher is a single, system-wide process. Every Automator Runner
// checks in with it over Distributed Objects before its workflow is allowed to
// run, so one stuck Launcher stops every workflow on the machine. This plugin
// fixes the two ways it stops working.
//
// The deadlock. The Launcher's -[AMLauncher workflowRunner...] callbacks arrive
// on a Distributed Objects thread and hand their work to the main queue with
// dispatch_barrier_sync. That is safe from a background thread and fatal from
// the main thread, and the Launcher has a path that reaches them from the main
// thread: while one callback's main-queue block makes a synchronous Distributed
// Objects call, it spins a nested run loop, and that nested run loop delivers
// the next Runner's callback on the main thread. Its dispatch_barrier_sync then
// waits for a main queue the outer block still occupies. Both wait forever.
// Two workflows starting within about a second of each other are enough. The
// Launcher is then wedged for the rest of its life, every later run blocks in
// -[AMApplicationStub connectToLauncher], and stuck automator and Automator
// Runner processes pile up until something kills the Launcher.
//
// This plugin forwards each callback to the original implementation whenever it
// arrives on a background thread, which is the common case and the threading
// the method expects. When a callback arrives on the main thread it runs the
// original on a serial background queue instead and returns, so the nested run
// loop keeps turning, the main queue is free to drain, and the barrier never
// waits on the thread it needs. Callback order is preserved because the queue
// is serial.
//
// The crash. When a Runner's connection drops, -[AMLauncher connectionDied:]
// takes the runner's entry out of its list with -removeObject:, which compares
// the stored dictionaries using -isEqual:. Those dictionaries hold the Runner's
// distant object, so the comparison is sent over the connection that just died
// and raises NSInvalidReceivePortException. Nothing catches it and the Launcher
// aborts.
//
// This plugin answers those comparisons locally instead: two proxies that are
// the same object are equal, and a proxy whose connection has gone is equal to
// nothing. -removeObject: then finds the dead Runner's entry by identity and
// takes it out, so the entry leaves the menu and nothing is raised. The runner
// callbacks and connectionDied: are wrapped as well, so anything else that
// raises still cannot abort the Launcher.
//
// Staying resident matters because a Launcher is spawned on demand and quits
// when the last workflow finishes. Injection races a Launcher spawned mid-burst,
// and worse, several Runners starting at once with no Launcher running spawn
// several Launchers that then wedge each other. A Launcher that is already
// running and already patched is the one every later Runner connects to, so this
// plugin keeps the Launcher alive once it is loaded. The first workflow of a
// login session still starts a Launcher from cold; three or more starting in the
// same moment can wedge that one before the plugin is in it.
//
// Preferences (domain: this bundle's identifier), all optional:
//   KeepResident (bool, default YES)
//     Keep the Launcher running instead of letting it quit when idle.
//   Verbose (bool, default NO)
//     Log each deferred callback to the system log (view in Console).
// Example:
//   defaults write Wowfunhappy.AutomatorLauncherDeadlockFix Verbose -bool YES

static NSString *const kPrefsAppID = @"Wowfunhappy.AutomatorLauncherDeadlockFix";
static NSString *const kTargetBundleID = @"com.apple.Automator-Launcher";

#pragma mark - Preferences

static BOOL boolPref(CFStringRef key, BOOL fallback) {
	BOOL result = fallback;
	CFPropertyListRef value = CFPreferencesCopyAppValue(key, (CFStringRef)kPrefsAppID);
	if (value) {
		if (CFGetTypeID(value) == CFBooleanGetTypeID())
			result = CFBooleanGetValue((CFBooleanRef)value);
		CFRelease(value);
	}
	return result;
}

static BOOL verboseLogging(void) {
	return boolPref(CFSTR("Verbose"), NO);
}

static void noteException(NSException *exception, SEL selector) {
	NSLog(@"[AutomatorLauncherDeadlockFix] caught %@ out of -[AMLauncher %@]: %@",
		[exception name], NSStringFromSelector(selector), [exception reason]);
}

#pragma mark - Deferred callback queue

// Serial, so callbacks that have to be moved off the main thread still reach
// the Launcher in the order the Runners sent them.
static dispatch_queue_t deferralQueue(void) {
	static dispatch_queue_t queue;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		queue = dispatch_queue_create("Wowfunhappy.AutomatorLauncherDeadlockFix.callbacks", NULL);
	});
	return queue;
}

#pragma mark - Swizzled callbacks

// Every hooked selector returns void and takes only object arguments, so one
// replacement per argument count covers them all. The original implementation
// is looked up by selector, which keeps the replacements free of per-method
// boilerplate.
#define kMaxHooks 16
static struct { SEL selector; IMP original; } gHooks[kMaxHooks];
static int gHookCount = 0;

static IMP originalImplementation(SEL selector) {
	for (int i = 0; i < gHookCount; i++) {
		if (gHooks[i].selector == selector)
			return gHooks[i].original;
	}
	return NULL;
}

static void noteDeferral(SEL selector) {
	if (verboseLogging())
		NSLog(@"[AutomatorLauncherDeadlockFix] -[AMLauncher %@] arrived on the main "
			@"thread; running it on the deferral queue", NSStringFromSelector(selector));
}

typedef void (*Callback1IMP)(id, SEL, id);
typedef void (*Callback2IMP)(id, SEL, id, id);
typedef void (*Callback3IMP)(id, SEL, id, id, id);

static void replacementCallback1(id self, SEL _cmd, id first) {
	Callback1IMP original = (Callback1IMP)originalImplementation(_cmd);
	if (!original)
		return;
	if (![NSThread isMainThread]) {
		@try { original(self, _cmd, first); }
		@catch (NSException *exception) { noteException(exception, _cmd); }
		return;
	}
	noteDeferral(_cmd);
	dispatch_async(deferralQueue(), ^{
		@try { original(self, _cmd, first); }
		@catch (NSException *exception) { noteException(exception, _cmd); }
	});
}

static void replacementCallback2(id self, SEL _cmd, id first, id second) {
	Callback2IMP original = (Callback2IMP)originalImplementation(_cmd);
	if (!original)
		return;
	if (![NSThread isMainThread]) {
		@try { original(self, _cmd, first, second); }
		@catch (NSException *exception) { noteException(exception, _cmd); }
		return;
	}
	noteDeferral(_cmd);
	dispatch_async(deferralQueue(), ^{
		@try { original(self, _cmd, first, second); }
		@catch (NSException *exception) { noteException(exception, _cmd); }
	});
}

static void replacementCallback3(id self, SEL _cmd, id first, id second, id third) {
	Callback3IMP original = (Callback3IMP)originalImplementation(_cmd);
	if (!original)
		return;
	if (![NSThread isMainThread]) {
		@try { original(self, _cmd, first, second, third); }
		@catch (NSException *exception) { noteException(exception, _cmd); }
		return;
	}
	noteDeferral(_cmd);
	dispatch_async(deferralQueue(), ^{
		@try { original(self, _cmd, first, second, third); }
		@catch (NSException *exception) { noteException(exception, _cmd); }
	});
}

// -[AMLauncher connectionDied:] runs as a notification observer, so it is left
// on the thread it was posted on and only needs the exception guard.
static void replacementConnectionDied(id self, SEL _cmd, id notification) {
	Callback1IMP original = (Callback1IMP)originalImplementation(_cmd);
	if (!original)
		return;
	@try { original(self, _cmd, notification); }
	@catch (NSException *exception) { noteException(exception, _cmd); }
}

// Swap in a replacement only when the method's signature is the one the
// replacement is written for, so a mismatch is skipped rather than called with
// arguments it cannot read.
static BOOL hookMethod(Class launcherClass, const char *name, const char *expectedTypes,
		IMP replacement) {
	SEL selector = sel_getUid(name);
	Method method = class_getInstanceMethod(launcherClass, selector);
	if (!method) {
		NSLog(@"[AutomatorLauncherDeadlockFix] -[AMLauncher %s] not found; left alone", name);
		return NO;
	}

	const char *types = method_getTypeEncoding(method);
	if (!types || strcmp(types, expectedTypes) != 0) {
		NSLog(@"[AutomatorLauncherDeadlockFix] -[AMLauncher %s] has signature \"%s\", "
			@"expected \"%s\"; left alone", name, types ? types : "(none)", expectedTypes);
		return NO;
	}

	if (gHookCount >= kMaxHooks)
		return NO;

	gHooks[gHookCount].selector = selector;
	gHooks[gHookCount].original = method_setImplementation(method, replacement);
	gHookCount++;
	return YES;
}

#pragma mark - Comparing distant objects whose connection has gone

typedef BOOL (*IsEqualIMP)(id, SEL, id);
typedef id (*ConnectionForProxyIMP)(id, SEL);
static IsEqualIMP gOriginalDistantIsEqual = NULL;
static ConnectionForProxyIMP gConnectionForProxy = NULL;

static BOOL replacementDistantIsEqual(id self, SEL _cmd, id other) {
	// Identity is the answer -removeObject: is looking for, and it needs no
	// round trip to the other end of the connection.
	if (self == other)
		return YES;

	if (gConnectionForProxy) {
		id connection = nil;
		@try { connection = gConnectionForProxy(self, @selector(connectionForProxy)); }
		@catch (NSException *exception) { return NO; }
		// A proxy whose connection has gone is equal to nothing, rather than
		// raising NSInvalidReceivePortException on the way to finding out.
		if (!connection || ![connection isValid])
			return NO;
	}

	if (!gOriginalDistantIsEqual)
		return NO;

	@try { return gOriginalDistantIsEqual(self, _cmd, other); }
	@catch (NSException *exception) { return NO; }
}

static BOOL installDistantObjectHook(void) {
	Class distantObject = objc_getClass("NSDistantObject");
	if (!distantObject)
		return NO;

	Method connectionForProxy = class_getInstanceMethod(distantObject,
		@selector(connectionForProxy));
	if (connectionForProxy)
		gConnectionForProxy = (ConnectionForProxyIMP)method_getImplementation(connectionForProxy);

	Method isEqual = class_getInstanceMethod(distantObject, @selector(isEqual:));
	if (!isEqual)
		return NO;

	const char *types = method_getTypeEncoding(isEqual);
	if (!types || strcmp(types, "c24@0:8@16") != 0) {
		NSLog(@"[AutomatorLauncherDeadlockFix] -[NSDistantObject isEqual:] has signature "
			@"\"%s\", expected \"c24@0:8@16\"; left alone", types ? types : "(none)");
		return NO;
	}

	gOriginalDistantIsEqual = (IsEqualIMP)method_setImplementation(isEqual,
		(IMP)replacementDistantIsEqual);
	return YES;
}

#pragma mark - Keeping the Launcher resident

typedef void (*TerminateIMP)(id, SEL, id);
static TerminateIMP gOriginalTerminate = NULL;

static void replacementTerminate(id self, SEL _cmd, id sender) {
	if (boolPref(CFSTR("KeepResident"), YES)) {
		if (verboseLogging())
			NSLog(@"[AutomatorLauncherDeadlockFix] staying resident instead of quitting");
		return;
	}
	if (gOriginalTerminate)
		gOriginalTerminate(self, _cmd, sender);
}

static void installResidencyHook(void) {
	Method terminate = class_getInstanceMethod([NSApplication class], @selector(terminate:));
	if (!terminate)
		return;
	gOriginalTerminate = (TerminateIMP)method_setImplementation(terminate, (IMP)replacementTerminate);
}

#pragma mark - Entry point

static BOOL installForCurrentProcess(void) {
	Class launcherClass = objc_getClass("AMLauncher");
	if (!launcherClass)
		return NO;

	int hooked = 0;
	hooked += hookMethod(launcherClass, "workflowRunnerWillRun:", "v24@0:8@16",
		(IMP)replacementCallback1);
	hooked += hookMethod(launcherClass, "workflowRunnerDidRun:", "v24@0:8@16",
		(IMP)replacementCallback1);
	hooked += hookMethod(launcherClass, "workflowRunnerWillStop:", "v24@0:8@16",
		(IMP)replacementCallback1);
	hooked += hookMethod(launcherClass, "workflowRunnerDidStop:", "v24@0:8@16",
		(IMP)replacementCallback1);
	hooked += hookMethod(launcherClass, "workflowRunner:willRunAction:", "v32@0:8@16@24",
		(IMP)replacementCallback2);
	hooked += hookMethod(launcherClass, "workflowRunner:didRunAction:", "v32@0:8@16@24",
		(IMP)replacementCallback2);
	hooked += hookMethod(launcherClass, "workflowRunner:didError:", "v32@0:8@16@24",
		(IMP)replacementCallback2);
	hooked += hookMethod(launcherClass, "workflowRunner:progressDidChange:forAction:",
		"v40@0:8@16@24@32", (IMP)replacementCallback3);

	int guarded = hookMethod(launcherClass, "connectionDied:", "v24@0:8@16",
		(IMP)replacementConnectionDied);
	BOOL comparisons = installDistantObjectHook();

	installResidencyHook();

	NSLog(@"[AutomatorLauncherDeadlockFix] guarding %d of 8 AMLauncher callbacks against "
		@"main-thread delivery; connectionDied: guard %@; dead-connection comparisons %@",
		hooked, guarded ? @"installed" : @"unavailable",
		comparisons ? @"answered locally" : @"unavailable");
	return YES;
}

@interface AutomatorLauncherDeadlockFix : NSObject
@end

@implementation AutomatorLauncherDeadlockFix

+ (void)tryInstall:(NSNumber *)attemptsRemaining {
	if (installForCurrentProcess())
		return;

	NSInteger remaining = [attemptsRemaining integerValue];
	if (remaining <= 0) {
		NSLog(@"[AutomatorLauncherDeadlockFix] AMLauncher not found; workflow launching "
			@"is unchanged");
		return;
	}
	[self performSelector:@selector(tryInstall:)
		withObject:[NSNumber numberWithInteger:remaining - 1]
		afterDelay:1.0];
}

+ (void)load {
	if (![[[NSBundle mainBundle] bundleIdentifier] isEqualToString:kTargetBundleID])
		return;

	// AMLauncher lives in the Launcher's own binary and is present at startup,
	// so this normally succeeds on the first attempt.
	[self tryInstall:[NSNumber numberWithInteger:5]];
}

@end
