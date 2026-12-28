#import <Cocoa/Cocoa.h>

BOOL WFHDockInstallMenuStyling(void);
void WFHDockBeginMenuStyling(NSDictionary *request);
void WFHDockEndMenuStyling(void);
void WFHDockCancelStyledMenu(void);
NSDictionary *WFHDockTakeReplacementClick(void);
BOOL WFHDockTakeQuickLookChoice(void);
