#import "../Models.h"
#include <assert.h>
int main(void) { @autoreleasepool {
    assert([NDLanguage(@"en_US")isEqual:@"en-US"]);
    assert([NDLanguage(@"en-AU")isEqual:@"en-US"]);
    assert([NDLanguage(@"ja_JP")isEqual:@"ja-JP"]);
    assert([NDLanguage(@"fr_CH")isEqual:@"fr-FR"]);
    assert([NDLanguage(@"no_NO")isEqual:@"nb-NO"]);
    assert(!NDLanguage(@"el_GR") && !NDLanguage(@"he_IL"));
    assert(!NDLanguage(@"zh_HK") && !NDLanguage(@"yue_Hant_HK"));
    assert([NDLocales()count]==32);
    NSString *root=[NSTemporaryDirectory()stringByAppendingPathComponent:[[NSProcessInfo processInfo]globallyUniqueString]];
    NSString *bundlePath=[root stringByAppendingPathComponent:@"Bundled Models.bundle"];
    NSString *resources=[bundlePath stringByAppendingPathComponent:@"Contents/Resources"];
    NSString *models=[resources stringByAppendingPathComponent:@"Models"];
    NSFileManager *fm=[NSFileManager defaultManager];
    [fm createDirectoryAtPath:models withIntermediateDirectories:YES attributes:nil error:NULL];
    [@{ @"CFBundleIdentifier":@"test.NEMODictation",@"CFBundlePackageType":@"BNDL" } writeToFile:[bundlePath stringByAppendingPathComponent:@"Contents/Info.plist"] atomically:YES];
    NSBundle *bundle=[NSBundle bundleWithPath:bundlePath];
    assert(!NDBundledModel(bundle,@"en-US") && !NDBundledModel(bundle,@"fr-FR"));
    NSString *english=[models stringByAppendingPathComponent:NDEnglishModelFilename];
    NSString *multilingual=[models stringByAppendingPathComponent:NDMultilingualModelFilename];
    // Header fixtures only; the production build checks full model hashes.
    [@"GGUF-english-fixture" writeToFile:english atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    [@"GGUF-multilingual-fixture" writeToFile:multilingual atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    assert([NDBundledModel(bundle,NDLanguage(@"en_US"))isEqual:english]);
    assert([NDBundledModel(bundle,NDLanguage(@"en_GB"))isEqual:english]);
    assert([NDBundledModel(bundle,NDLanguage(@"en_AU"))isEqual:english]);
    assert([NDBundledModel(bundle,NDLanguage(@"fr_FR"))isEqual:multilingual]);
    assert([NDBundledModel(bundle,NDLanguage(@"ja_JP"))isEqual:multilingual]);
    [@"corrupt" writeToFile:english atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    assert(!NDBundledModel(bundle,@"en-US"));
    assert([NDBundledModel(bundle,@"fr-FR")isEqual:multilingual]);
    [fm removeItemAtPath:root error:NULL];
    puts("Bundled model selection and language mapping: PASS");
}return 0;}
