#import <Foundation/Foundation.h>
#import "WFHAutomator.h"

// Installs the fix that belongs to the app this bundle is loaded into.

@interface WFHAutomator : NSObject
@end

@implementation WFHAutomator

// Called from +load. MIP also sends +install, if there is one, to a SIMBL
// plugin's principal class after loading it, so a method with that name would
// install the hooks a second time.
+ (BOOL)installForHost {
	NSString *host = [[NSBundle mainBundle] bundleIdentifier];
	if ([host isEqualToString:@"com.apple.Automator-Launcher"])
		return WFHInstallLauncherFix();
	if ([host isEqualToString:@"com.apple.Automator"])
		return WFHInstallResultsFix();
	return YES;
}

+ (void)tryInstall:(NSNumber *)attemptsRemaining {
	if ([self installForHost])
		return;

	NSInteger remaining = [attemptsRemaining integerValue];
	if (remaining <= 0) {
		NSLog(@"[WFHAutomator] the classes to fix were not found in %@; it is unchanged",
			[[NSBundle mainBundle] bundleIdentifier]);
		return;
	}
	[self performSelector:@selector(tryInstall:)
		withObject:[NSNumber numberWithInteger:remaining - 1]
		afterDelay:1.0];
}

+ (void)load {
	// The classes live in the host's own binary and in Automator.framework,
	// which it links, so this normally succeeds on the first attempt.
	[self tryInstall:[NSNumber numberWithInteger:5]];
}

@end
