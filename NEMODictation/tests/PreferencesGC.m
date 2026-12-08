#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>
#include <mach-o/dyld.h>
#include <string.h>
#include <assert.h>
@interface NSObject (PreferencesGCTests)
+ (id)availableLocalRecognizerLanguageItems;
+ (id)networkBasedDictationSupportedLanguages;
- (BOOL)doesLanguageDataNeedToBeDownloadedForLocaleIdentifier:(id)locale;
- (BOOL)useOnlyOfflineDictation;
@end
static id NativeLanguages(id self,SEL cmd) { return @[@"native"]; }
static BOOL NativeNo(id self,SEL cmd) { return NO; }
static BOOL NativeDownload(id self,SEL cmd,id locale) { return YES; }
static NSUInteger syncCalls,descriptionCalls;
static void Sync(id self,SEL cmd) { syncCalls++; }
static void Description(id self,SEL cmd) { descriptionCalls++; }
@interface Outlet : NSObject
@property BOOL hidden;
@end
@implementation Outlet
@synthesize hidden;
@end
static void AssertNoDictationFramework(void)
{
    for(uint32_t i=0;i<_dyld_image_count();i++)
        assert(!strstr(_dyld_get_image_name(i),"/DictationServices.framework/"));
}
int main(int argc,char **argv) { @autoreleasepool {
    assert(argc==2);
#ifdef ND_TEST_GC
    assert([NSGarbageCollector defaultCollector]);
#else
    assert(![NSGarbageCollector defaultCollector]);
#endif
    AssertNoDictationFramework();
    NSBundle *bundle=[NSBundle bundleWithPath:[NSString stringWithUTF8String:argv[1]]];
    assert([bundle load]);
    AssertNoDictationFramework();
    assert(!objc_getClass("SODictationPreferences"));
    // The host loads speech later. NSBundle's notification must install the
    // language hooks without our plugin forcing DictationServices into dyld.
    NSBundle *speech=[NSBundle bundleWithPath:@"/System/Library/PrivateFrameworks/SpeechObjects.framework"];
    assert([speech load]);
    assert([[objc_getClass("SOSRLanguageItem") availableLocalRecognizerLanguageItems]count]==32);
    [[NSGarbageCollector defaultCollector] collectExhaustively];
    assert([[objc_getClass("SOSRLanguageItem") availableLocalRecognizerLanguageItems]count]==32);
    // Stand-ins for the pane's subsequently loaded classes let both GC modes
    // test late hooks without depending on this Mac's replacement WebKit.
    Class prefs=objc_allocateClassPair([NSObject class],"SODictationPreferences",0);
    assert(prefs);
    class_addMethod(object_getClass(prefs),@selector(networkBasedDictationSupportedLanguages),(IMP)NativeLanguages,"@@:");
    class_addMethod(prefs,@selector(useOnlyOfflineDictation),(IMP)NativeNo,"c@:");
    class_addMethod(prefs,@selector(doesLanguageDataNeedToBeDownloadedForLocaleIdentifier:),(IMP)NativeDownload,"c@:@");
    objc_registerClassPair(prefs);
    Class controller=objc_allocateClassPair([NSObject class],"SODictationPreferencesViewController",0);
    assert(controller);
    class_addIvar(controller,"_offlineDictationOnlyCheckbox",sizeof(id),3,"@");
    class_addIvar(controller,"_offlineDictationDescTextField",sizeof(id),3,"@");
    class_addMethod(controller,sel_registerName("_syncEnableStates"),(IMP)Sync,"v@:");
    class_addMethod(controller,sel_registerName("_updateDescription"),(IMP)Description,"v@:");
    objc_registerClassPair(controller);
    // Repeated bundle notifications must not wrap a wrapper recursively.
    for(int i=0;i<3;i++) [[NSNotificationCenter defaultCenter]postNotificationName:NSBundleDidLoadNotification object:bundle];
    assert([[prefs networkBasedDictationSupportedLanguages]count]==32);
    id settings=[prefs new];
    assert([settings useOnlyOfflineDictation]);
    assert(![settings doesLanguageDataNeedToBeDownloadedForLocaleIdentifier:@"en_US"]);
    id view=[controller new]; Outlet *checkbox=[Outlet new],*description=[Outlet new];
    [view setValue:checkbox forKey:@"_offlineDictationOnlyCheckbox"];
    [view setValue:description forKey:@"_offlineDictationDescTextField"];
    [view performSelector:sel_registerName("_syncEnableStates")];
    assert(syncCalls==1 && checkbox.hidden && description.hidden);
    checkbox.hidden=description.hidden=NO;
    [view performSelector:sel_registerName("_updateDescription")];
    assert(descriptionCalls==1 && checkbox.hidden && description.hidden);
    AssertNoDictationFramework();
    puts([NSGarbageCollector defaultCollector]?"Deferred preferences hooks, GC host: PASS":"Deferred preferences hooks, MRC host: PASS");
}return 0;}
