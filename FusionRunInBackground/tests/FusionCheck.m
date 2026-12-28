//
//  FusionCheck.m
//  Inserted into the Fusion executable: loads the plugin, checks that it
//  hooked Fusion's own classes, and exits before Fusion's main() runs.
//

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <dlfcn.h>

static const char *ImageOf(const char *class, const char *selector)
{
    Dl_info info = {0};
    IMP imp = class_getMethodImplementation(objc_getClass(class), sel_registerName(selector));
    return imp && dladdr((void *)imp, &info) ? strrchr(info.dli_fname, '/') + 1 : "nothing";
}

__attribute__((constructor)) static void Check(void)
{
    const char *plugin = getenv("PLUGIN");
    if (!plugin || !objc_getClass("PLVMSession")) return;   // some other process
    int failures = 0;
    if (!dlopen(plugin, RTLD_NOW)) { printf("FAIL  %s\n", dlerror()); fflush(stdout); _exit(1); }
    const char *hooks[][2] = {
        { "PLVMLayer", "prepareToCloseWithAbortHandler:doneHandler:" },
        { "DUIApplicationTerminationHelper", "prepareForApplicationTerminationWithDoneHandler:" },
    };
    for (int i = 0; i < 2; i++) {
        const char *image = ImageOf(hooks[i][0], hooks[i][1]);
        BOOL ok = strcmp(image, "FusionRunInBackground") == 0;
        if (!ok) failures++;
        printf("%s  -[%s %s] is in %s\n", ok ? "ok  " : "FAIL", hooks[i][0], hooks[i][1], image);
    }
    fflush(stdout);
    _exit(failures != 0);
}
