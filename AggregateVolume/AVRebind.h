// Redirects one image's calls to imported functions by replacing its symbol
// pointers, leaving every other image's calls to them as they are.

#ifndef AVREBIND_H
#define AVREBIND_H

#include <mach-o/loader.h>
#include <stdbool.h>
#include <stdint.h>

typedef void (*AVImportVisitor)(const char *symbol, void **slot, void *context);

// Calls `visitor` for each lazy and non-lazy symbol pointer of an image of
// this process's architecture that imports a symbol whose name begins with
// `prefix`, with that name ("_AudioObjectGetPropertyData", say). The image is
// either loaded, with `slide` its slide, or a Mach-O file read into memory
// whole (`fileMapped`). Pointers outside a writable segment of a loaded image
// are skipped, as is anything the image's load commands describe out of
// bounds.
void AVVisitImports(const struct mach_header *header, intptr_t slide, bool fileMapped, const char *prefix,
                    AVImportVisitor visitor, void *context);

// Whether a loaded image links a library whose install name ends with any of
// `endings` ("/CoreAudio", say).
bool AVImageLinks(const struct mach_header *header, const char *const *endings, unsigned count);

// Whether a loaded image is a library whose install name ends with `ending`.
bool AVImageIs(const struct mach_header *header, const char *ending);

// Whether a loaded image interposes functions (has a __DATA,__interpose
// section), as a library inserted with DYLD_INSERT_LIBRARIES may.
bool AVImageInterposes(const struct mach_header *header);

typedef struct {
    const char *symbol;
    void *replacement;
} AVRebinding;

// Points the loaded image's symbol pointers for each of `rebindings`' symbols
// at its replacement. Returns a mask with bit i set when the image imports
// rebindings[i].symbol (at most 32 rebindings).
uint32_t AVRebindImage(const struct mach_header *header, intptr_t slide,
                       const AVRebinding *rebindings, unsigned count);

#endif
