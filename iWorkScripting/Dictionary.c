//
//  Dictionary.c
//  The bundle's executable. MIP loads it into every app.
//
//  In Pages, Keynote and Numbers it loads the other binary of the bundle,
//  iWorkCommands, which carries out the added terms (iWorkScripting.m).
//
//  In every app it puts the added terms in the dictionaries of those three.
//  An app's dictionary is read by whichever process compiles, shows or opens
//  a script or a dictionary: AppleScript Editor, Automator, osascript and so
//  on. The process reads it from the app on disk, with the
//  OSACopyScriptingDefinition functions of OpenScripting. The calls that
//  AppleScript and OSAKit make to them come here instead, and when the
//  dictionary is that of Pages 5, Keynote 6 or Numbers 3 it is returned with
//  the added suites at its end. The suites are those the app itself loads:
//  Resources/Pages.bundle and so on.
//
//  This is C, for both architectures, so that it loads into garbage-collected
//  and 32-bit apps as well. iWorkCommands is for 64-bit apps without garbage
//  collection, as the iWork apps are.
//

#include <Carbon/Carbon.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <string.h>
#include <sys/syslimits.h>
#include <syslog.h>
#include "AVRebind.h"

static const struct {
    const char *name;
    CFStringRef identifier;
    SInt32 version;             // the major version that the added terms are for
} kIWSApps[] = {
    {"Pages", CFSTR("com.apple.iWork.Pages"), 5},
    {"Keynote", CFSTR("com.apple.iWork.Keynote"), 6},
    {"Numbers", CFSTR("com.apple.iWork.Numbers"), 3},
};
#define IWS_APP_COUNT (sizeof kIWSApps / sizeof *kIWSApps)

static char gIWSContents[PATH_MAX];     // the path of the bundle's Contents folder

// The name of the app with this Info.plist, if the added terms are for it.
static const char *IWSAppWithInfo(CFDictionaryRef info)
{
    CFTypeRef identifier = info ? CFDictionaryGetValue(info, kCFBundleIdentifierKey) : NULL;
    CFTypeRef version = info ? CFDictionaryGetValue(info, CFSTR("CFBundleShortVersionString")) : NULL;
    if (!identifier || CFGetTypeID(identifier) != CFStringGetTypeID()) return NULL;
    if (!version || CFGetTypeID(version) != CFStringGetTypeID()) return NULL;
    for (unsigned i = 0; i < IWS_APP_COUNT; i++) {
        if (CFEqual(identifier, kIWSApps[i].identifier))
            return CFStringGetIntValue(version) == kIWSApps[i].version ? kIWSApps[i].name : NULL;
    }
    return NULL;
}

static CFDataRef IWSCopyFile(const char *path)
{
    CFURLRef url = CFURLCreateFromFileSystemRepresentation(NULL, (const UInt8 *)path, strlen(path), false);
    CFReadStreamRef stream = url ? CFReadStreamCreateWithFile(NULL, url) : NULL;
    CFMutableDataRef data = NULL;
    if (stream && CFReadStreamOpen(stream)) {
        UInt8 buffer[16384];
        CFIndex count;
        data = CFDataCreateMutable(NULL, 0);
        while ((count = CFReadStreamRead(stream, buffer, sizeof buffer)) > 0) CFDataAppendBytes(data, buffer, count);
        if (count < 0) {
            CFRelease(data);
            data = NULL;
        }
        CFReadStreamClose(stream);
    }
    if (stream) CFRelease(stream);
    if (url) CFRelease(url);
    return data;
}

// Where `text` is last found in the data, or kCFNotFound.
static CFIndex IWSLast(CFDataRef data, const char *text)
{
    CFDataRef sought = CFDataCreateWithBytesNoCopy(NULL, (const UInt8 *)text, strlen(text), kCFAllocatorNull);
    CFRange found = CFDataFind(data, sought, CFRangeMake(0, CFDataGetLength(data)), kCFDataSearchBackwards);
    CFRelease(sought);
    return found.location;
}

static CFIndex IWSFirst(CFDataRef data, const char *text)
{
    CFDataRef sought = CFDataCreateWithBytesNoCopy(NULL, (const UInt8 *)text, strlen(text), kCFAllocatorNull);
    CFRange found = CFDataFind(data, sought, CFRangeMake(0, CFDataGetLength(data)), 0);
    CFRelease(sought);
    return found.location;
}

// Replaces *sdef, the dictionary of the app at `url`, with one that has the
// added suites too, if there are any for that app. Both are XML in UTF-8.
static void IWSAddSuites(CFURLRef url, CFDataRef *sdef)
{
    CFStringRef scheme = CFURLCopyScheme(url);
    Boolean isFile = scheme && CFStringCompare(scheme, CFSTR("file"), kCFCompareCaseInsensitive) == kCFCompareEqualTo;
    if (scheme) CFRelease(scheme);
    if (!isFile) return;

    CFDictionaryRef info = CFBundleCopyInfoDictionaryForURL(url);
    const char *app = IWSAppWithInfo(info);
    if (info) CFRelease(info);
    if (!app) return;

    char path[PATH_MAX];
    snprintf(path, sizeof path, "%s/Resources/%s.bundle/Contents/Resources/%s.sdef", gIWSContents, app, app);
    CFDataRef additions = IWSCopyFile(path);
    if (!additions) return;

    static const char kEnd[] = "</suite>";
    CFIndex start = IWSFirst(additions, "<suite "), end = IWSLast(additions, kEnd);
    CFIndex place = IWSLast(*sdef, "</dictionary>");
    if (start != kCFNotFound && end != kCFNotFound && place != kCFNotFound) {
        CFMutableDataRef whole = CFDataCreateMutableCopy(NULL, 0, *sdef);
        CFDataReplaceBytes(whole, CFRangeMake(place, 0), CFDataGetBytePtr(additions) + start,
                           end + (CFIndex)strlen(kEnd) - start);
        CFRelease(*sdef);
        *sdef = whole;
    }
    CFRelease(additions);
}

#pragma mark OpenScripting's functions

// They are looked up when called, by which time AppleScript or OSAKit has
// loaded OpenScripting: linked, it would load into every app.

static void IWSAddSuitesForRef(const FSRef *ref, CFDataRef *sdef)
{
    CFURLRef url = CFURLCreateFromFSRef(NULL, ref);
    if (!url) return;
    IWSAddSuites(url, sdef);
    CFRelease(url);
}

static OSAError IWSCopyScriptingDefinition(const FSRef *ref, SInt32 modeFlags, CFDataRef *sdef)
{
    OSAError (*original)(const FSRef *, SInt32, CFDataRef *) = dlsym(RTLD_DEFAULT, "OSACopyScriptingDefinition");
    if (!original) return errOSACantAccess;
    OSAError error = original(ref, modeFlags, sdef);
    if (error == noErr && ref && sdef && *sdef) IWSAddSuitesForRef(ref, sdef);
    return error;
}

// Private. `sdefURL`, which may be NULL, receives where the dictionary is.
static OSAError IWSCopyScriptingDefinitionFromFile(const FSRef *ref, SInt32 modeFlags, CFDataRef *sdef,
                                                   CFURLRef *sdefURL)
{
    OSAError (*original)(const FSRef *, SInt32, CFDataRef *, CFURLRef *) =
        dlsym(RTLD_DEFAULT, "OSACopyScriptingDefinitionFromFile");
    if (!original) return errOSACantAccess;
    OSAError error = original(ref, modeFlags, sdef, sdefURL);
    if (error == noErr && ref && sdef && *sdef) IWSAddSuitesForRef(ref, sdef);
    return error;
}

static OSAError IWSCopyScriptingDefinitionFromURL(CFURLRef url, SInt32 modeFlags, CFDataRef *sdef)
{
    OSAError (*original)(CFURLRef, SInt32, CFDataRef *) = dlsym(RTLD_DEFAULT, "OSACopyScriptingDefinitionFromURL");
    if (!original) return errOSACantAccess;
    OSAError error = original(url, modeFlags, sdef);
    if (error == noErr && url && sdef && *sdef) IWSAddSuites(url, sdef);
    return error;
}

static const AVRebinding kIWSRebindings[] = {
    {"_OSACopyScriptingDefinition", (void *)IWSCopyScriptingDefinition},
    {"_OSACopyScriptingDefinitionFromFile", (void *)IWSCopyScriptingDefinitionFromFile},
    {"_OSACopyScriptingDefinitionFromURL", (void *)IWSCopyScriptingDefinitionFromURL},
};

// Called by dyld, with its lock held, for every image already loaded and every
// image loaded later. AppleScript loads when an app first needs it.
static void IWSImageAdded(const struct mach_header *header, intptr_t slide)
{
    if (header->filetype != MH_DYLIB) return;
    if (AVImageIs(header, "/AppleScript.framework/Versions/A/AppleScript") ||
        AVImageIs(header, "/OSAKit.framework/Versions/A/OSAKit"))
        AVRebindImage(header, slide, kIWSRebindings, sizeof kIWSRebindings / sizeof *kIWSRebindings);
}

__attribute__((constructor)) static void IWSInstall(void)
{
    Dl_info info;
    if (!dladdr((const void *)IWSInstall, &info) || !info.dli_fname) return;
    // .../iWorkScripting.bundle/Contents/MacOS/iWorkScripting
    strlcpy(gIWSContents, info.dli_fname, sizeof gIWSContents);
    for (int i = 0; i < 2; i++) {
        char *slash = strrchr(gIWSContents, '/');
        if (!slash) return;
        *slash = '\0';
    }

#ifdef __LP64__
    CFBundleRef main = CFBundleGetMainBundle();
    if (main && IWSAppWithInfo(CFBundleGetInfoDictionary(main))) {
        char path[PATH_MAX];
        snprintf(path, sizeof path, "%s/MacOS/iWorkCommands", gIWSContents);
        if (!dlopen(path, RTLD_LAZY | RTLD_LOCAL)) syslog(LOG_ERR, "iWorkScripting: %s", dlerror());
    }
#endif

    _dyld_register_func_for_add_image(IWSImageAdded);
}
