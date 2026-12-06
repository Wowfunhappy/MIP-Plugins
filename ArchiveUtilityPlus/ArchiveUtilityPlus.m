//
//  ArchiveUtilityPlus.m
//  Archive Utility opens more archive formats (7z, RAR, xz, LZMA, Zstandard,
//  CAB, ARJ, ar, LHA/LZH), through the 7-Zip command-line tool in the
//  bundle's Resources (7zz, with MacPorts' legacy support library in
//  Frameworks), with a real progress bar; and those files get icons.
//
//  Extracting: Archive Utility asks -[BAHController isDearchivable:...] which
//  decompressor handles a file. For these formats it gets an
//  ArchiveUtilityPlus_Decompressor (a BAHDecompressor subclass made at load
//  time, as BAHDecompressor is Archive Utility's), whose
//  -_decompressPerformCopy runs 7zz. 7zz reports its progress (-bsp1) as
//  " NN%" updates, which feed Archive Utility's own determinate progress bar
//  (-[BAHCodec _updateProgressBar:], a percentage). Its output is read as it
//  comes, so a long listing can't fill the pipe and stall it.
//
//  Icons: the plugin extends Archive Utility's own LaunchServices document
//  claims in the mutable metadata copy used during registration. Its existing
//  formats are preserved, and the additional icons point to ordinary resources
//  in this plugin. Neither Archive Utility's files nor another app are needed.
//  The type definitions live in Resources/ArchiveTypes.plist. Registration is
//  refreshed whenever Archive Utility launches, after its initial check-in.
//
//  MIP loads this while the app is checking in with LaunchServices, so
//  everything that calls LaunchServices waits until the app has finished
//  launching.
//

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <CoreServices/CoreServices.h>
#import <dlfcn.h>
#import "ZKSwizzle.h"

// Extension -> the type declared for it (in Resources/ArchiveTypes.plist).
static NSDictionary *ArchiveUtilityPlusTypes(void)
{
    static NSDictionary *types;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        types = [@{
            @"7z": @"org.7-zip.7-zip-archive",
            @"rar": @"com.rarlab.rar-archive",
            @"xz": @"org.tukaani.xz-archive",
            @"txz": @"org.tukaani.xz-tar-archive",
            @"lzh": @"public.archive.lzh",
            @"lha": @"public.archive.lha",
            @"lzma": @"org.tukaani.lzma-archive",
            @"zst": @"org.facebook.zstandard-archive",
            @"tzst": @"org.facebook.zstandard-tar-archive",
            @"cab": @"com.microsoft.cab-archive",
            @"arj": @"public.archive.arj",
            @"ar": @"public.archive.ar",
        } retain];
    });
    return types;
}

@interface ArchiveUtilityPlus : NSObject
@end

#pragma mark - Extracting

static Ivar ArchiveUtilityPlusIvar(id object, const char *name)
{
    return class_getInstanceVariable(object_getClass(object), name);
}

static BOOL ArchiveUtilityPlusCanceled(id self)
{
    Ivar ivar = ArchiveUtilityPlusIvar(self, "_progressCanceled");
    return ivar && *(BOOL *)((char *)self + ivar_getOffset(ivar));
}

static void ArchiveUtilityPlusEnableProgress(id self, BOOL enable)
{
    ((void (*)(id, SEL, BOOL))objc_msgSend)(self, @selector(_enableProgressBar:), enable);
}

// Starts the bar over (it only moves forward otherwise), at 0.
static void ArchiveUtilityPlusResetProgress(id self)
{
    Ivar last = ArchiveUtilityPlusIvar(self, "_lastPercent");
    if (last) *(double *)((char *)self + ivar_getOffset(last)) = 0;
    [self performSelectorOnMainThread:@selector(updateProgressBar:) withObject:@0.0 waitUntilDone:NO];
}

// The last " NN%" in 7zz's progress output so far, or -1.
static double ArchiveUtilityPlusLastPercent(NSData *data)
{
    const char *bytes = [data bytes];
    for (NSInteger i = (NSInteger)[data length] - 1; i > 0; i--) {
        if (bytes[i] != '%') continue;
        NSInteger start = i;
        while (start > 0 && bytes[start - 1] >= '0' && bytes[start - 1] <= '9') start--;
        if (start == i) continue;
        return (double)strtol(bytes + start, NULL, 10);
    }
    return -1;
}

static BOOL ArchiveUtilityPlusExtract(id self, SEL _cmd)
{
    if (!((BOOL (*)(id, SEL))objc_msgSend)(self, @selector(_decompressSetupTarget))) return NO;

    NSString *sourcePath = ((id (*)(id, SEL))objc_msgSend)(self, @selector(copySource));
    NSString *targetPath = ((id (*)(id, SEL))objc_msgSend)(self, @selector(copyTarget));
    NSString *finalDest = ((id (*)(id, SEL))objc_msgSend)(self, @selector(finalDestDirectory));

    Ivar determinate = ArchiveUtilityPlusIvar(self, "_allowDeterminateProgressBar");
    if (determinate) *(BOOL *)((char *)self + ivar_getOffset(determinate)) = YES;
    ArchiveUtilityPlusEnableProgress(self, YES);
    ((void (*)(id, SEL, BOOL))objc_msgSend)(self, @selector(_enableProgressCancel:), YES);

    NSString *sevenZip = [[NSBundle bundleForClass:[ArchiveUtilityPlus class]] pathForResource:@"7zz" ofType:nil];
    NSString *password = nil;
    BOOL firstAttempt = YES;

    while (YES) {
        if (!firstAttempt) {
            NSMutableString *passwordString = [NSMutableString string];
            NSDictionary *passwordDict = @{ @"PWSheetFileNamePrompt": sourcePath, @"PWSheetReturnedPW": passwordString };
            [self performSelector:@selector(askForArchivePassword:) withObject:passwordDict];

            Ivar progressViewIvar = ArchiveUtilityPlusIvar(self, "_progressView");
            id progressView = progressViewIvar ? object_getIvar(self, progressViewIvar) : nil;
            if ([progressView respondsToSelector:@selector(userDidCancelPasswordSheet)] &&
                ((BOOL (*)(id, SEL))objc_msgSend)(progressView, @selector(userDidCancelPasswordSheet))) {
                ArchiveUtilityPlusEnableProgress(self, NO);
                return NO;
            }
            password = [NSString stringWithString:passwordString];
        }
        ArchiveUtilityPlusResetProgress(self);

        NSTask *task = [[[NSTask alloc] init] autorelease];
        [task setLaunchPath:sevenZip];
        [task setArguments:@[ @"x", @"-y", @"-bsp1", [@"-o" stringByAppendingString:targetPath],
                              [password length] ? [@"-p" stringByAppendingString:password] : @"-p",
                              sourcePath ]];
        NSPipe *outputPipe = [NSPipe pipe], *errorPipe = [NSPipe pipe];
        [task setStandardOutput:outputPipe];
        [task setStandardError:errorPipe];

        // Read as it comes, on their own queues.
        NSMutableData *output = [NSMutableData data], *errors = [NSMutableData data];
        [[outputPipe fileHandleForReading] setReadabilityHandler:^(NSFileHandle *handle) {
            NSData *chunk = [handle availableData];
            double percent;
            @synchronized (output) {
                [output appendData:chunk];
                percent = ArchiveUtilityPlusLastPercent(output);
            }
            if (percent >= 0) ((void (*)(id, SEL, double))objc_msgSend)(self, @selector(_updateProgressBar:), percent);
        }];
        [[errorPipe fileHandleForReading] setReadabilityHandler:^(NSFileHandle *handle) {
            NSData *chunk = [handle availableData];
            @synchronized (errors) { [errors appendData:chunk]; }
        }];

        [task launch];
        BOOL canceled = NO;
        while ([task isRunning]) {
            if (ArchiveUtilityPlusCanceled(self)) {
                [task terminate];
                canceled = YES;
                break;
            }
            [NSThread sleepForTimeInterval:0.1];
        }
        [task waitUntilExit];

        [[outputPipe fileHandleForReading] setReadabilityHandler:nil];
        [[errorPipe fileHandleForReading] setReadabilityHandler:nil];
        NSData *restOfOutput = [[outputPipe fileHandleForReading] readDataToEndOfFile];
        NSData *restOfErrors = [[errorPipe fileHandleForReading] readDataToEndOfFile];
        NSString *outputString, *errorString;
        @synchronized (output) {
            [output appendData:restOfOutput];
            outputString = [[[NSString alloc] initWithData:output encoding:NSUTF8StringEncoding] autorelease];
        }
        @synchronized (errors) {
            [errors appendData:restOfErrors];
            errorString = [[[NSString alloc] initWithData:errors encoding:NSUTF8StringEncoding] autorelease];
        }

        if (canceled) {
            ArchiveUtilityPlusEnableProgress(self, NO);
            return NO;
        }

        BOOL noFilesExtracted = [outputString rangeOfString:@"No files to process"].location != NSNotFound;
        BOOL isPasswordError = noFilesExtracted
            || [errorString rangeOfString:@"Wrong password"].location != NSNotFound
            || [errorString rangeOfString:@"Data Error in encrypted file"].location != NSNotFound
            || [errorString rangeOfString:@"Can not open encrypted archive"].location != NSNotFound;

        if ([task terminationStatus] != 0 || noFilesExtracted) {
            if (isPasswordError) {
                firstAttempt = NO;
                continue;
            }
            ArchiveUtilityPlusEnableProgress(self, NO);
            return NO;
        }
        break;
    }

    ((void (*)(id, SEL, double))objc_msgSend)(self, @selector(_updateProgressBar:), 100);
    ArchiveUtilityPlusEnableProgress(self, NO);

    NSArray *contents = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:targetPath error:nil];
    NSString *finalTargetPath = ([contents count] == 1)
        ? [finalDest stringByAppendingPathComponent:[contents objectAtIndex:0]]
        : [finalDest stringByAppendingPathComponent:[[sourcePath lastPathComponent] stringByDeletingPathExtension]];
    [self performSelector:@selector(setFinalTargetPath:) withObject:finalTargetPath];
    return YES;
}

static Class ArchiveUtilityPlusDecompressorClass(void)
{
    static Class decompressor;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class base = objc_getClass("BAHDecompressor");
        if (!base) return;
        decompressor = objc_allocateClassPair(base, "ArchiveUtilityPlus_Decompressor", 0);
        if (!decompressor) return;
        Method method = class_getInstanceMethod(base, @selector(_decompressPerformCopy));
        class_addMethod(decompressor, @selector(_decompressPerformCopy), (IMP)ArchiveUtilityPlusExtract, method_getTypeEncoding(method));
        objc_registerClassPair(decompressor);
    });
    return decompressor;
}

static NSDictionary *ArchiveUtilityPlusPreferences(void)
{
    NSMutableDictionary *options = [NSMutableDictionary dictionary];
    for (NSString *key in @[ @"dearchive-move-after", @"dearchive-into", @"dearchive-reveal-after",
                             @"openIfSingleItem", @"dearchive-move-intermediate-after", @"dearchive-recursively" ]) {
        id value = CFBridgingRelease(CFPreferencesCopyAppValue((CFStringRef)key, CFSTR("com.apple.archiveutility")));
        if (value) options[key] = value;
    }
    return options;
}

@interface ArchiveUtilityPlus_BAHController : NSObject
@end

@implementation ArchiveUtilityPlus_BAHController

- (BOOL)isDearchivable:(NSString *)path whichController:(id *)controller isPrimaryArchive:(BOOL)isPrimary
{
    NSString *extension = [[path pathExtension] lowercaseString];
    Class decompressor = ArchiveUtilityPlusDecompressorClass();
    if (controller && decompressor && ArchiveUtilityPlusTypes()[extension]) {
        *controller = ((id (*)(id, SEL, id, id))objc_msgSend)([decompressor alloc], @selector(initWithFile:andOptions:),
                                                              path, ArchiveUtilityPlusPreferences());
        return YES;
    }
    return ZKOrig(BOOL, path, controller, isPrimary);
}

@end

#pragma mark - Types and icons

// Archive Utility opens these types (and files with these extensions, if
// another app's type claims them).
//
// A handler is only set when it isn't Archive Utility already: changing one
// on 10.9 can make LaunchServices rewrite its preferences
// (com.apple.LaunchServices) without the apps set to open in 32-bit mode
// (Get Info's checkbox, LSArchitecturesForX86_64v2), a while after the call
// returns - whoever changes the handler (seen with LSSetDefaultRoleHandler-
// ForContentType from a plain tool). So this happens only the first time
// Archive Utility runs after installing, or after a handler was changed.
static void ArchiveUtilityPlusSetHandler(CFStringRef uti)
{
    CFStringRef current = LSCopyDefaultRoleHandlerForContentType(uti, kLSRolesViewer);
    BOOL already = current && CFStringCompare(current, CFSTR("com.apple.archiveutility"), kCFCompareCaseInsensitive) == kCFCompareEqualTo;
    if (current) CFRelease(current);
    if (!already) LSSetDefaultRoleHandlerForContentType(uti, kLSRolesViewer | kLSRolesEditor, CFSTR("com.apple.archiveutility"));
}

static void ArchiveUtilityPlusSetDefaultHandler(void)
{
    NSDictionary *types = ArchiveUtilityPlusTypes();
    for (NSString *extension in types) {
        ArchiveUtilityPlusSetHandler((CFStringRef)types[extension]);
        CFStringRef uti = UTTypeCreatePreferredIdentifierForTag(kUTTagClassFilenameExtension, (CFStringRef)extension, kUTTypeData);
        if (uti) {
            ArchiveUtilityPlusSetHandler(uti);
            CFRelease(uti);
        }
    }
}

// Mavericks rereads the app's plist through this private function during
// registration. Hook the mutable copy, rather than changing the main bundle's
// cached dictionary (which that reader does not use) or any files on disk.
static CFMutableDictionaryRef (*ArchiveUtilityPlusOriginalCopyInfo)(CFBundleRef);

static NSArray *ArchiveUtilityPlusTypeDeclarations(void)
{
    static NSArray *declarations;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *path = [[NSBundle bundleForClass:[ArchiveUtilityPlus class]] pathForResource:@"ArchiveTypes" ofType:@"plist"];
        declarations = path ? [[NSArray arrayWithContentsOfFile:path] retain] : nil;
        if (![declarations count]) NSLog(@"ArchiveUtilityPlus: archive type declarations are missing");
    });
    return declarations;
}

// _LSIconPath is relative to the registered app, even when the resource lives
// in the plugin. Compute the path from the actual bundle locations so moving
// the plugin does not require changing its metadata.
static NSString *ArchiveUtilityPlusRelativeIconPath(NSString *icon, NSString *app)
{
    NSArray *from = [[app stringByStandardizingPath] pathComponents];
    NSArray *to = [[icon stringByStandardizingPath] pathComponents];
    NSUInteger common = 0;
    while (common < [from count] && common < [to count] && [from[common] isEqualToString:to[common]]) common++;
    NSMutableArray *parts = [NSMutableArray array];
    for (NSUInteger i = common; i < [from count]; i++) [parts addObject:@".."];
    for (NSUInteger i = common; i < [to count]; i++) [parts addObject:to[i]];
    return [NSString pathWithComponents:parts];
}

static CFMutableDictionaryRef ArchiveUtilityPlusCopyRegistrationInfo(CFBundleRef bundle)
{
    CFMutableDictionaryRef result = ArchiveUtilityPlusOriginalCopyInfo(bundle);
    if (!result || ![(NSString *)CFBundleGetIdentifier(bundle) isEqualToString:@"com.apple.archiveutility"]) return result;

    NSMutableDictionary *info = (NSMutableDictionary *)result;
    NSMutableArray *documents = [NSMutableArray arrayWithArray:info[@"CFBundleDocumentTypes"] ?: @[]];
    NSMutableArray *exports = [NSMutableArray arrayWithArray:info[@"UTExportedTypeDeclarations"] ?: @[]];
    NSMutableSet *nativeExtensions = [NSMutableSet set], *nativeTypes = [NSMutableSet set];
    for (NSDictionary *document in documents) {
        [nativeExtensions addObjectsFromArray:document[@"CFBundleTypeExtensions"] ?: @[]];
        [nativeTypes addObjectsFromArray:document[@"LSItemContentTypes"] ?: @[]];
    }
    for (NSDictionary *type in exports) if (type[@"UTTypeIdentifier"]) [nativeTypes addObject:type[@"UTTypeIdentifier"]];

    NSBundle *plugin = [NSBundle bundleForClass:[ArchiveUtilityPlus class]];
    NSURL *appURL = (NSURL *)CFBridgingRelease(CFBundleCopyBundleURL(bundle));
    for (NSDictionary *type in ArchiveUtilityPlusTypeDeclarations()) {
        NSArray *extensions = type[@"UTTypeTagSpecification"][@"public.filename-extension"];
        NSString *uti = type[@"UTTypeIdentifier"];
        if ([nativeTypes containsObject:uti] || [nativeExtensions intersectsSet:[NSSet setWithArray:extensions]]) continue;
        NSString *icon = [plugin pathForResource:type[@"UTTypeIconFile"] ofType:@"icns"];
        if (!icon) {
            NSLog(@"ArchiveUtilityPlus: icon for %@ is missing", uti);
            continue;
        }
        // Follow Archive Utility's existing extension-based document claims.
        // _LSIconPath is the resolved icon field consumed by LS registration;
        // CFBundleTypeIconFile would be searched inside Apple's app instead.
        [documents addObject:@{
            @"CFBundleTypeName": type[@"UTTypeDescription"],
            @"CFBundleTypeRole": @"Viewer",
            @"CFBundleTypeExtensions": extensions,
            @"LSIsAppleDefaultForType": @YES,
            @"_LSIconPath": ArchiveUtilityPlusRelativeIconPath(icon, [appURL path]),
        }];
        NSMutableDictionary *export = [[type mutableCopy] autorelease];
        // The document claims supply icons; the exported types supply the
        // identifiers, extension mappings, and conformance used by Quick Look.
        [export removeObjectForKey:@"UTTypeIconFile"];
        [exports addObject:export];
    }
    info[@"CFBundleDocumentTypes"] = documents;
    info[@"UTExportedTypeDeclarations"] = exports;
    return result;
}

static void ArchiveUtilityPlusInstallRegistrationHook(void)
{
    typedef const void *(*ImageFn)(const char *);
    typedef void *(*SymbolFn)(const void *, const char *);
    typedef void (*HookFn)(void *, void *, void **);
    ImageFn imageNamed = (ImageFn)dlsym(RTLD_DEFAULT, "MSGetImageByName");
    SymbolFn findSymbol = (SymbolFn)dlsym(RTLD_DEFAULT, "MSFindSymbol");
    HookFn hookFunction = (HookFn)dlsym(RTLD_DEFAULT, "MSHookFunction");
    Dl_info imageInfo;
    if (!imageNamed || !findSymbol || !hookFunction || !dladdr((void *)LSRegisterURL, &imageInfo)) {
        NSLog(@"ArchiveUtilityPlus: MIP registration hooks are unavailable; archive icons cannot be registered");
        return;
    }
    const void *image = imageNamed(imageInfo.dli_fname);
    void *target = image ? findSymbol(image, "__ZL34_LSCopyMutableBundleInfoDictionaryP10__CFBundle") : NULL;
    if (!target) {
        NSLog(@"ArchiveUtilityPlus: this LaunchServices version has no supported registration reader");
        return;
    }
    hookFunction(target, (void *)ArchiveUtilityPlusCopyRegistrationInfo, (void **)&ArchiveUtilityPlusOriginalCopyInfo);
    if (!ArchiveUtilityPlusOriginalCopyInfo) NSLog(@"ArchiveUtilityPlus: installing the registration hook failed");
}

static void ArchiveUtilityPlusRegisterIcons(void)
{
    if (!ArchiveUtilityPlusOriginalCopyInfo) return;
    OSStatus status = LSRegisterURL((CFURLRef)[[NSBundle mainBundle] bundleURL], true);
    if (status != noErr) NSLog(@"ArchiveUtilityPlus: registering Archive Utility's document icons failed: %d", (int)status);
}

@implementation ArchiveUtilityPlus

+ (void)appDidFinishLaunching:(NSNotification *)note
{
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0), ^{
        ArchiveUtilityPlusRegisterIcons();
        ArchiveUtilityPlusSetDefaultHandler();
    });
}

+ (void)load
{
    ArchiveUtilityPlusInstallRegistrationHook();
    ZKSwizzle(ArchiveUtilityPlus_BAHController, BAHController);
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(appDidFinishLaunching:)
                                                 name:NSApplicationDidFinishLaunchingNotification object:nil];
}

@end
