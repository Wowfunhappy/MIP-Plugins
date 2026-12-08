#import "Models.h"

NSString * const NDEnglishModelFilename = @"nemotron-speech-streaming-en-0.6b.q8_0.gguf";
NSString * const NDMultilingualModelFilename = @"nemotron-3.5-asr-streaming-0.6b.q8_0.gguf";

NSString *NDBundledModel(NSBundle *bundle, NSString *language)
{
    NSString *filename=[language hasPrefix:@"en-"]?NDEnglishModelFilename:NDMultilingualModelFilename;
    NSString *path=[[[bundle resourcePath] stringByAppendingPathComponent:@"Models"] stringByAppendingPathComponent:filename];
    NSFileHandle *file=[NSFileHandle fileHandleForReadingAtPath:path];
    if (!file) return nil;
    NSData *header=nil;
    @try { header=[file readDataOfLength:4]; } @catch (id exception) {}
    [file closeFile];
    return [header length]==4 && !memcmp([header bytes],"GGUF",4)?path:nil;
}

NSDictionary *NDEnvironment(void)
{
    NSMutableDictionary *environment=[[[NSProcessInfo processInfo] environment] mutableCopy];
    // Isolate the bundled runtime from caller-specific backend/config settings
    // and library overrides. Recognition uses local paths through the C SDK.
    for (NSString *key in [environment allKeys])
        if ([key hasPrefix:@"NEMO_SPEECH_"] || [key hasPrefix:@"DYLD_"]) [environment removeObjectForKey:key];
    return [environment autorelease];
}

NSArray *NDLocales(void)
{
    return @[@"en_US", @"en_GB", @"es_US", @"es_ES", @"fr_FR", @"fr_CA", @"it_IT",
             @"pt_BR", @"pt_PT", @"nl_NL", @"de_DE", @"tr_TR", @"ru_RU", @"ar_AR",
             @"hi_IN", @"ja_JP", @"ko_KR", @"vi_VN", @"uk_UA", @"pl_PL", @"sv_SE",
             @"cs_CZ", @"nb_NO", @"da_DK", @"bg_BG", @"fi_FI", @"hr_HR", @"sk_SK",
             @"zh_CN", @"hu_HU", @"ro_RO", @"et_EE"];
}

NSString *NDLanguage(NSString *locale)
{
    NSString *normalized = [[locale stringByReplacingOccurrencesOfString:@"-" withString:@"_"]
                             componentsSeparatedByString:@"@"][0];
    if ([normalized isEqual:@"zh_HK"] || [normalized hasPrefix:@"yue"]) return nil;
    if ([NDLocales() containsObject:normalized]) return [normalized stringByReplacingOccurrencesOfString:@"_" withString:@"-"];
    // Mavericks exposes regional variants without distinct NEMO prompts.
    NSDictionary *aliases = @{@"en":@"en-US", @"es":@"es-ES", @"fr":@"fr-FR",
                              @"it":@"it-IT", @"de":@"de-DE", @"pt":@"pt-PT",
                              @"ar":@"ar-AR", @"no":@"nb-NO", @"nb":@"nb-NO"};
    NSString *language = [[normalized componentsSeparatedByString:@"_"] firstObject];
    if (aliases[language]) return aliases[language];
    for (NSString *supported in NDLocales()) {
        if ([[supported componentsSeparatedByString:@"_"][0] isEqual:language])
            return [supported stringByReplacingOccurrencesOfString:@"_" withString:@"-"];
    }
    return nil;
}
