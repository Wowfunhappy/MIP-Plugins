#import <Foundation/Foundation.h>

// Each installs its hooks into the current process and returns YES, or returns
// NO when the class it hooks is not there.
BOOL WFHInstallLauncherFix(void); // Automator Launcher (LauncherFix.m)
BOOL WFHInstallResultsFix(void);  // Automator (ResultsFix.m)
