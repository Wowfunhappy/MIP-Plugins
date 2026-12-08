// Suppress peripheral battery alerts and the Bluetooth menu's low-battery
// state on Mavericks. Battery percentages and IORegistry properties stay real.
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <objc/runtime.h>
#include <string.h>

static IMP gOriginalIsActionCanceled;
static IMP gOriginalBatteryLow;
static IMP gOriginalBatteryDangerouslyLow;

static BOOL NoBluetoothLowBatteryWarningsIsActionCanceled(id self, SEL selector,
                                                         id action, id message,
                                                         id name, io_service_t service)
{
    @try {
        // DriverServices uses this message flag to identify battery alerts
        // for its own rate limiting. Match the legacy action names as well.
        // Checking the device's BatteryLow flag here would also cancel its
        // connection alerts and other actions while its battery was low.
        if ([message isKindOfClass:[NSDictionary class]] &&
            [[message objectForKey:@"SuppressBatteryActions"] boolValue]) return YES;
        if ([name isKindOfClass:[NSString class]] &&
            [name rangeOfString:@"LowBattery" options:NSCaseInsensitiveSearch].location != NSNotFound) return YES;
    }
    @catch (NSException *exception) {
        // If the private message format changes, keep the original behavior.
    }

    return ((BOOL (*)(id, SEL, id, id, id, io_service_t))gOriginalIsActionCanceled)
        (self, selector, action, message, name, service);
}

static BOOL NoBluetoothLowBatteryWarningsBatteryFlag(id self, SEL selector)
{
    (void)self;
    (void)selector;
    return NO;
}

// Do not replace a private method if its calling convention has changed.
// Adding a local override also avoids changing a superclass's implementation.
static BOOL NoBluetoothLowBatteryWarningsInstall(Class target, SEL selector,
                                                IMP replacement, IMP *original,
                                                BOOL hasActionArguments)
{
    if (*original) return YES;
    Method method = class_getInstanceMethod(target, selector);
    if (!method) return NO;

    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    BOOL matches = [signature numberOfArguments] == (hasActionArguments ? 6 : 2) &&
        strcmp([signature methodReturnType], @encode(BOOL)) == 0;
    if (matches && hasActionArguments) {
        for (NSUInteger i = 2; i < 5; ++i)
            matches = matches && strcmp([signature getArgumentTypeAtIndex:i], @encode(id)) == 0;
        matches = matches && strcmp([signature getArgumentTypeAtIndex:5], @encode(io_service_t)) == 0;
    }
    if (!matches) {
        NSLog(@"[NoBluetoothLowBatteryWarnings] Incompatible method -[%@ %@]; left unchanged",
              NSStringFromClass(target), NSStringFromSelector(selector));
        return NO;
    }

    *original = method_getImplementation(method);
    if (!class_addMethod(target, selector, replacement, method_getTypeEncoding(method)))
        method_setImplementation(method, replacement);
    NSLog(@"[NoBluetoothLowBatteryWarnings] Installed -[%@ %@]",
          NSStringFromClass(target), NSStringFromSelector(selector));
    return YES;
}

@interface NoBluetoothLowBatteryWarnings : NSObject
@end

@implementation NoBluetoothLowBatteryWarnings

+ (void)installHooks:(NSNotification *)notification
{
    (void)notification;
    if (![NSThread isMainThread]) {
        [self performSelectorOnMainThread:@selector(installHooks:) withObject:nil waitUntilDone:NO];
        return;
    }

    NSString *bundleID = [[NSBundle mainBundle] bundleIdentifier];
    BOOL installed = NO;
    if ([bundleID isEqualToString:@"com.apple.loginwindow"]) {
        Class target = objc_getClass("DriverServices");
        if (target)
            installed = NoBluetoothLowBatteryWarningsInstall(target,
                @selector(isActionCanceled:forMessage:withName:andService:),
                (IMP)NoBluetoothLowBatteryWarningsIsActionCanceled, &gOriginalIsActionCanceled, YES);
    }
    else if ([bundleID isEqualToString:@"com.apple.systemuiserver"]) {
        Class target = objc_getClass("AppleBluetoothHIDDevice");
        if (target) {
            BOOL low = NoBluetoothLowBatteryWarningsInstall(target, @selector(batteryLow),
                (IMP)NoBluetoothLowBatteryWarningsBatteryFlag, &gOriginalBatteryLow, NO);
            BOOL critical = NoBluetoothLowBatteryWarningsInstall(target, @selector(batteryDangerouslyLow),
                (IMP)NoBluetoothLowBatteryWarningsBatteryFlag, &gOriginalBatteryDangerouslyLow, NO);
            installed = low && critical;
        }
    }
    if (installed)
        [[NSNotificationCenter defaultCenter] removeObserver:self name:NSBundleDidLoadNotification object:nil];
}

+ (void)load
{
    @autoreleasepool {
        NSString *bundleID = [[NSBundle mainBundle] bundleIdentifier];
        if (![bundleID isEqualToString:@"com.apple.loginwindow"] &&
            ![bundleID isEqualToString:@"com.apple.systemuiserver"]) return;

        // MIP loads early: BezelServices.loginPlugin and Bluetooth.menu can
        // arrive later. Observe their loads rather than giving up after a timer.
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(installHooks:)
                                                    name:NSBundleDidLoadNotification object:nil];
        [self installHooks:nil];
    }
}

@end
