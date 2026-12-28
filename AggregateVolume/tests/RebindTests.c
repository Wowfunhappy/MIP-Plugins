// Checks, in the installed files of the images whose calls the plugin redirects,
// that AVRebind finds a symbol pointer for each AudioObject function they call.
// SystemUIServer can't be loaded into another process, so this is the check
// of its imports.

#include <fcntl.h>
#include <mach-o/arch.h>
#include <mach-o/fat.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#include <libkern/OSByteOrder.h>
#include "../AVRebind.h"

static const char *const kSymbols[] = {
    "_AudioObjectHasProperty", "_AudioObjectIsPropertySettable", "_AudioObjectGetPropertyDataSize",
    "_AudioObjectGetPropertyData", "_AudioObjectSetPropertyData", "_AudioObjectAddPropertyListenerBlock",
    "_AudioObjectRemovePropertyListenerBlock",
};
#define SYMBOL_COUNT (sizeof kSymbols / sizeof *kSymbols)

static void Found(const char *symbol, void **slot, void *context)
{
    unsigned *found = context;
    for (unsigned i = 0; i < SYMBOL_COUNT; i++)
        if (strcmp(symbol, kSymbols[i]) == 0) *found |= 1u << i;
}

// The slice of this process's architecture, in a file read into memory.
static const struct mach_header *Slice(const uint8_t *file, size_t size)
{
#ifdef __LP64__
    cpu_type_t cpu = CPU_TYPE_X86_64;
#else
    cpu_type_t cpu = CPU_TYPE_I386;
#endif
    const struct fat_header *fat = (const void *)file;
    if (size >= sizeof *fat && OSSwapBigToHostInt32(fat->magic) == FAT_MAGIC) {
        const struct fat_arch *archs = (const void *)(fat + 1);
        for (uint32_t i = 0; i < OSSwapBigToHostInt32(fat->nfat_arch); i++)
            if ((cpu_type_t)OSSwapBigToHostInt32(archs[i].cputype) == cpu &&
                OSSwapBigToHostInt32(archs[i].offset) < size)
                return (const void *)(file + OSSwapBigToHostInt32(archs[i].offset));
        return NULL;
    }
    const struct mach_header *header = (const void *)file;
    return size >= sizeof *header && header->cputype == cpu ? header : NULL;
}

// Each image, and the functions it calls (bits of kSymbols): StandardAdditions
// calls only these three.
static const struct {
    const char *path;
    unsigned symbols;
} kImages[] = {
    {"/System/Library/CoreServices/SystemUIServer.app/Contents/MacOS/SystemUIServer", (1u << SYMBOL_COUNT) - 1},
    {"/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/MacOS/BezelServices", (1u << SYMBOL_COUNT) - 1},
    {"/System/Library/PreferencePanes/Sound.prefPane/Contents/MacOS/Sound", (1u << SYMBOL_COUNT) - 1},
    {"/System/Library/ScriptingAdditions/StandardAdditions.osax/Contents/MacOS/StandardAdditions",
     1u << 1 | 1u << 3 | 1u << 4},
};

int main(void)
{
    int failures = 0;
    for (unsigned i = 0; i < sizeof kImages / sizeof *kImages; i++) {
        const char *path = kImages[i].path;
        int fd = open(path, O_RDONLY);
        struct stat info;
        if (fd < 0 || fstat(fd, &info) != 0) {
            printf("FAIL: can't open %s\n", path);
            failures++;
            continue;
        }
        uint8_t *file = mmap(NULL, info.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
        close(fd);
        const struct mach_header *slice = file == MAP_FAILED ? NULL : Slice(file, info.st_size);
        if (!slice) {  // SystemUIServer is 64-bit only
            continue;
        }
        unsigned found = 0;
        AVVisitImports(slice, 0, true, "_Audio", Found, &found);
        if ((found & kImages[i].symbols) != kImages[i].symbols) {
            failures++;
            printf("FAIL %s:", path);
            for (unsigned s = 0; s < SYMBOL_COUNT; s++)
                if (kImages[i].symbols & ~found & (1u << s)) printf(" %s", kSymbols[s]);
            printf(" not found\n");
        }
        munmap(file, info.st_size);
    }
    printf("%s: %s\n", getprogname(), failures ? "FAILED" : "passed");
    return failures != 0;
}
