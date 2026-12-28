#include "AVRebind.h"

#include <mach-o/nlist.h>
#include <mach/vm_prot.h>
#include <string.h>

#ifdef __LP64__
typedef struct mach_header_64 AVHeader;
typedef struct segment_command_64 AVSegment;
typedef struct section_64 AVSection;
typedef struct nlist_64 AVSymbol;
#define AV_MAGIC MH_MAGIC_64
#define AV_SEGMENT_COMMAND LC_SEGMENT_64
#else
typedef struct mach_header AVHeader;
typedef struct segment_command AVSegment;
typedef struct section AVSection;
typedef struct nlist AVSymbol;
#define AV_MAGIC MH_MAGIC
#define AV_SEGMENT_COMMAND LC_SEGMENT
#endif

// The load command at `offset`, when it lies within the load commands.
static const struct load_command *AVCommand(const AVHeader *header, uint32_t offset)
{
    if (offset > header->sizeofcmds || header->sizeofcmds - offset < sizeof(struct load_command)) return NULL;
    const struct load_command *command = (const void *)((const uint8_t *)(header + 1) + offset);
    if (command->cmdsize < sizeof *command || command->cmdsize > header->sizeofcmds - offset) return NULL;
    return command;
}

// Whether the install name in a dylib load command ends with any of `endings`.
// The name fills the rest of the command, padded with zeros. An app's images
// have thousands of these commands, so the name is read from its end only.
static bool AVNameEnds(const struct load_command *command, const char *const *endings, unsigned count)
{
    if (command->cmdsize < sizeof(struct dylib_command)) return false;
    uint32_t start = ((const struct dylib_command *)command)->dylib.name.offset, end = command->cmdsize;
    if (start < sizeof(struct dylib_command) || start >= end) return false;
    const char *bytes = (const char *)command;
    while (end > start && bytes[end - 1] == '\0') end--;
    for (unsigned i = 0; i < count; i++) {
        size_t length = strlen(endings[i]);
        if (end - start >= length && memcmp(bytes + end - length, endings[i], length) == 0) return true;
    }
    return false;
}

static bool AVHasDylibCommand(const struct mach_header *image, bool identity, const char *const *endings,
                              unsigned count)
{
    if (!image || image->magic != AV_MAGIC) return false;
    const AVHeader *header = (const AVHeader *)image;
    uint32_t offset = 0;
    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command *command = AVCommand(header, offset);
        if (!command) return false;
        offset += command->cmdsize;
        bool matches = identity ? command->cmd == LC_ID_DYLIB :
            command->cmd == LC_LOAD_DYLIB || command->cmd == LC_LOAD_WEAK_DYLIB ||
            command->cmd == LC_REEXPORT_DYLIB || command->cmd == LC_LAZY_LOAD_DYLIB ||
            command->cmd == LC_LOAD_UPWARD_DYLIB;
        if (matches && AVNameEnds(command, endings, count)) return true;
    }
    return false;
}

bool AVImageLinks(const struct mach_header *header, const char *const *endings, unsigned count)
{
    return AVHasDylibCommand(header, false, endings, count);
}

bool AVImageIs(const struct mach_header *header, const char *ending)
{
    return AVHasDylibCommand(header, true, &ending, 1);
}

bool AVImageInterposes(const struct mach_header *image)
{
    if (!image || image->magic != AV_MAGIC) return false;
    const AVHeader *header = (const AVHeader *)image;
    uint32_t offset = 0;
    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command *command = AVCommand(header, offset);
        if (!command) return false;
        offset += command->cmdsize;
        if (command->cmd != AV_SEGMENT_COMMAND || command->cmdsize < sizeof(AVSegment)) continue;
        const AVSegment *segment = (const void *)command;
        if (segment->nsects > (command->cmdsize - sizeof *segment) / sizeof(AVSection)) continue;
        const AVSection *sections = (const void *)(segment + 1);
        for (uint32_t s = 0; s < segment->nsects; s++)
            if (strncmp(sections[s].sectname, "__interpose", sizeof sections[s].sectname) == 0) return true;
    }
    return false;
}

void AVVisitImports(const struct mach_header *image, intptr_t slide, bool fileMapped, const char *prefix,
                    AVImportVisitor visitor, void *context)
{
    if (!image || image->magic != AV_MAGIC || !prefix || !visitor) return;
    size_t prefixLength = strlen(prefix);
    const AVHeader *header = (const AVHeader *)image;
    const uint8_t *base = (const uint8_t *)header;

    const struct symtab_command *symtab = NULL;
    const struct dysymtab_command *dysymtab = NULL;
    const AVSegment *linkedit = NULL;
    uint32_t offset = 0;
    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command *command = AVCommand(header, offset);
        if (!command) return;
        if (command->cmd == LC_SYMTAB && command->cmdsize >= sizeof *symtab)
            symtab = (const void *)command;
        else if (command->cmd == LC_DYSYMTAB && command->cmdsize >= sizeof *dysymtab)
            dysymtab = (const void *)command;
        else if (command->cmd == AV_SEGMENT_COMMAND && command->cmdsize >= sizeof *linkedit &&
                 strncmp(((const AVSegment *)command)->segname, SEG_LINKEDIT, sizeof linkedit->segname) == 0)
            linkedit = (const void *)command;
        offset += command->cmdsize;
    }
    if (!symtab || !dysymtab || !linkedit || dysymtab->nindirectsyms == 0) return;

    // The symbol tables' offsets are file offsets: in a loaded image they lie
    // in __LINKEDIT, which is mapped at its vmaddr.
    const uint8_t *tables = fileMapped ? base : (const uint8_t *)(slide + linkedit->vmaddr - linkedit->fileoff);
    const AVSymbol *symbols = (const void *)(tables + symtab->symoff);
    const char *strings = (const char *)(tables + symtab->stroff);
    const uint32_t *indirect = (const void *)(tables + dysymtab->indirectsymoff);
    if (!fileMapped) {
        uint64_t start = linkedit->fileoff, end = linkedit->fileoff + linkedit->filesize;
        if (symtab->symoff < start || symtab->symoff + (uint64_t)symtab->nsyms * sizeof *symbols > end ||
            symtab->stroff < start || symtab->stroff + (uint64_t)symtab->strsize > end ||
            dysymtab->indirectsymoff < start ||
            dysymtab->indirectsymoff + (uint64_t)dysymtab->nindirectsyms * sizeof *indirect > end) return;
    }

    offset = 0;
    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command *command = AVCommand(header, offset);
        if (!command) return;
        offset += command->cmdsize;
        if (command->cmd != AV_SEGMENT_COMMAND || command->cmdsize < sizeof(AVSegment)) continue;
        const AVSegment *segment = (const void *)command;
        if (!fileMapped && !(segment->initprot & VM_PROT_WRITE)) continue;
        if (segment->nsects > (command->cmdsize - sizeof *segment) / sizeof(AVSection)) continue;
        const AVSection *sections = (const void *)(segment + 1);

        for (uint32_t s = 0; s < segment->nsects; s++) {
            const AVSection *section = &sections[s];
            uint32_t type = section->flags & SECTION_TYPE;
            if (type != S_LAZY_SYMBOL_POINTERS && type != S_NON_LAZY_SYMBOL_POINTERS) continue;
            if (!fileMapped && (section->addr < segment->vmaddr ||
                                section->addr + section->size > segment->vmaddr + segment->vmsize)) continue;
            void **slots = fileMapped ? (void **)(uintptr_t)(base + section->offset)
                                      : (void **)(uintptr_t)(slide + section->addr);
            uint64_t count = section->size / sizeof(void *);
            for (uint64_t k = 0; k < count; k++) {
                uint64_t index = (uint64_t)section->reserved1 + k;
                if (index >= dysymtab->nindirectsyms) break;
                uint32_t symbol = indirect[index];
                if (symbol & (INDIRECT_SYMBOL_LOCAL | INDIRECT_SYMBOL_ABS) || symbol >= symtab->nsyms) continue;
                uint32_t name = symbols[symbol].n_un.n_strx;
                // Few of an image's imports, of which it may have thousands,
                // have the prefix: it is compared before all else.
                if (name >= symtab->strsize || symtab->strsize - name <= prefixLength ||
                    memcmp(strings + name, prefix, prefixLength) != 0 ||
                    !memchr(strings + name, '\0', symtab->strsize - name)) continue;
                visitor(strings + name, &slots[k], context);
            }
        }
    }
}

typedef struct {
    const AVRebinding *rebindings;
    unsigned count;
    uint32_t found;
} AVRebindState;

static void AVRebindSlot(const char *symbol, void **slot, void *context)
{
    AVRebindState *state = context;
    for (unsigned i = 0; i < state->count; i++) {
        if (strcmp(symbol, state->rebindings[i].symbol) != 0) continue;
        if (*slot != state->rebindings[i].replacement) *slot = state->rebindings[i].replacement;
        state->found |= 1u << i;
        return;
    }
}

uint32_t AVRebindImage(const struct mach_header *header, intptr_t slide,
                       const AVRebinding *rebindings, unsigned count)
{
    if (count == 0) return 0;
    if (count > 32) count = 32;
    // What the symbols' names all begin with.
    char prefix[64];
    strlcpy(prefix, rebindings[0].symbol, sizeof prefix);
    for (unsigned i = 1; i < count; i++) {
        size_t shared = 0;
        while (prefix[shared] && prefix[shared] == rebindings[i].symbol[shared]) shared++;
        prefix[shared] = '\0';
    }
    AVRebindState state = {rebindings, count, 0};
    AVVisitImports(header, slide, false, prefix, AVRebindSlot, &state);
    return state.found;
}
