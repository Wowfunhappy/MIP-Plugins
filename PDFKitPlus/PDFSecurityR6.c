//
//  PDFSecurityR6.c
//  OS X 10.9.5's CoreGraphics already includes AESV3 (256-bit AES) content
//  decryption and accepts V=5, R=6 in CGPDFSecurityHandlerCreate, but it
//  leaves R=6 password verification unfinished:
//    - _CGPDFSecurityHandlerCreate skips reading /O, /OE, /U, /UE when R != 5
//      and logs "encountered unexpected /Perms entry."
//    - _CGPDFSecurityHandlerAuthenticateUserPassword and
//      _CGPDFSecurityHandlerAuthenticateOwnerPassword only branch on R == 5.
//    - _CGPDFSecurityHandlerUnlock only applies modern /P permission bits for
//      R == 3 or R == 4.
//    - _CGPDFCryptFilterCreate defaults an omitted /Length in an AESV3 crypt
//      filter dictionary to 16 bytes (128-bit) instead of 32 bytes (256-bit).
//
//  This hooks those local CoreGraphics functions via MIP's Substitute helpers
//  and implements ISO 32000-2 Algorithm 2.B (SHA-256/384/512 + AES-128-CBC)
//  and Algorithm 13 (/Perms validation) using CommonCrypto, which already
//  ships on OS X 10.9. Loaded system-wide into AppKit apps so Preview, Quick
//  Look (PDF.qldisplay), Mail, Safari, and other viewers all benefit.
//

#if defined(__x86_64__)

#include <CommonCrypto/CommonCryptor.h>
#include <CommonCrypto/CommonDigest.h>
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <limits.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <syslog.h>

// Layout of CoreGraphics's CGPDFSecurityHandler on OS X 10.9.5 (x86_64).
// Verified against _CGPDFSecurityHandlerCreate (calloc(1, 0xc0)),
// _CGPDFSecurityHandlerAuthenticateUserPassword,
// _CGPDFSecurityHandlerAuthenticateOwnerPassword, and
// _CGPDFSecurityHandlerUnlock.
typedef struct {
    int32_t R;                  // 0x00
    int32_t _pad0;              // 0x04
    size_t key_length;          // 0x08 (bytes: 32 for V=5)
    uint32_t P;                 // 0x10
    int32_t _pad1;              // 0x14
    CGPDFStringRef file_id;     // 0x18
    uint8_t encrypt_metadata;   // 0x20
    uint8_t U[32];              // 0x21..0x40
    uint8_t U_val_salt[8];      // 0x41..0x48
    uint8_t U_key_salt[8];      // 0x49..0x50
    uint8_t _pad2[7];           // 0x51..0x57
    CGPDFStringRef UE;          // 0x58
    uint8_t O[32];              // 0x60..0x7f
    uint8_t O_val_salt[8];      // 0x80..0x87
    uint8_t O_key_salt[8];      // 0x88..0x8f
    CGPDFStringRef OE;          // 0x90
    uint8_t unlocked;           // 0x98
    uint8_t _pad3[3];           // 0x99..0x9b
    uint32_t permissions;       // 0x9c
    uint8_t encryption_key[32]; // 0xa0..0xbf
} CGPDFSecurityHandler10_9;

// Extended handler allocated for V=5, R=6. CoreGraphics's
// _CGPDFSecurityHandlerRelease only calls free(handler), so trailing fields
// past 0xc0 are safe and keep the 0x00..0xbf prefix layout identical.
typedef struct {
    CGPDFSecurityHandler10_9 base; // 0x00..0xbf
    CGPDFStringRef perms;          // 0xc0
} CGPDFSecurityHandlerR6;

// Layout of CoreGraphics's CGPDFCryptFilter on OS X 10.9.5 (x86_64).
// Verified against _CGPDFCryptFilterCreate (calloc(1, 0x18)).
typedef struct {
    void *manager;              // 0x00
    int32_t cfm;                // 0x08 (1=V2, 2=AESV2, 3=AESV3)
    uint8_t is_identity;        // 0x0c
    uint8_t _pad[3];            // 0x0d..0x0f
    size_t key_length;          // 0x10 (bytes)
} CGPDFCryptFilter10_9;

_Static_assert(sizeof(CGPDFSecurityHandler10_9) == 0xc0, "unexpected handler size");
_Static_assert(offsetof(CGPDFSecurityHandlerR6, base) == 0x00, "base offset");
_Static_assert(offsetof(CGPDFSecurityHandlerR6, perms) == 0xc0, "perms offset");
_Static_assert(offsetof(CGPDFSecurityHandler10_9, file_id) == 0x18, "file_id offset");
_Static_assert(offsetof(CGPDFSecurityHandler10_9, encrypt_metadata) == 0x20, "encrypt_metadata offset");
_Static_assert(offsetof(CGPDFSecurityHandler10_9, U) == 0x21, "U offset");
_Static_assert(offsetof(CGPDFSecurityHandler10_9, U_val_salt) == 0x41, "U_val_salt offset");
_Static_assert(offsetof(CGPDFSecurityHandler10_9, U_key_salt) == 0x49, "U_key_salt offset");
_Static_assert(offsetof(CGPDFSecurityHandler10_9, UE) == 0x58, "UE offset");
_Static_assert(offsetof(CGPDFSecurityHandler10_9, O) == 0x60, "O offset");
_Static_assert(offsetof(CGPDFSecurityHandler10_9, O_val_salt) == 0x80, "O_val_salt offset");
_Static_assert(offsetof(CGPDFSecurityHandler10_9, O_key_salt) == 0x88, "O_key_salt offset");
_Static_assert(offsetof(CGPDFSecurityHandler10_9, OE) == 0x90, "OE offset");
_Static_assert(offsetof(CGPDFSecurityHandler10_9, unlocked) == 0x98, "unlocked offset");
_Static_assert(offsetof(CGPDFSecurityHandler10_9, permissions) == 0x9c, "permissions offset");
_Static_assert(offsetof(CGPDFSecurityHandler10_9, encryption_key) == 0xa0, "encryption_key offset");
_Static_assert(sizeof(CGPDFCryptFilter10_9) == 0x18, "unexpected crypt filter size");
_Static_assert(offsetof(CGPDFCryptFilter10_9, cfm) == 0x08, "cfm offset");
_Static_assert(offsetof(CGPDFCryptFilter10_9, key_length) == 0x10, "key_length offset");

typedef CGPDFDictionaryRef (*GetDictFn)(void *manager);
typedef CGPDFArrayRef (*GetArrayFn)(void *manager);
typedef CGPDFSecurityHandler10_9 *(*HandlerCreateFn)(void *manager);
typedef bool (*HandlerAuthFn)(CGPDFSecurityHandler10_9 *handler, const uint8_t *password, size_t length);
typedef bool (*HandlerUnlockFn)(CGPDFSecurityHandler10_9 *handler, const uint8_t *password, size_t length);
typedef CGPDFCryptFilter10_9 *(*CryptFilterCreateFn)(void *manager, CGPDFDictionaryRef dict);

static GetDictFn gGetEncryptionDictionary;
static GetArrayFn gGetFileIDs;
static HandlerCreateFn gOrigCreate;
static HandlerAuthFn gOrigAuthUser;
static HandlerAuthFn gOrigAuthOwner;
static HandlerUnlockFn gOrigUnlock;
static CryptFilterCreateFn gOrigCryptFilterCreate;
static pthread_mutex_t *gHandlerLock;
static uint32_t gPermissionsNone;
static uint32_t gPermissionsAll;

static void wipe_bytes(void *ptr, size_t len)
{
    volatile uint8_t *p = (volatile uint8_t *)ptr;
    while (len--) *p++ = 0;
}

static bool ct_equal32(const uint8_t a[32], const uint8_t b[32])
{
    uint8_t diff = 0;
    for (size_t i = 0; i < 32; i++) diff |= (uint8_t)(a[i] ^ b[i]);
    return diff == 0;
}

static bool is_v5_r6(CGPDFDictionaryRef dict)
{
    CGPDFInteger v = 0;
    CGPDFReal r = 0;
    if (!dict) return false;
    if (!CGPDFDictionaryGetInteger(dict, "V", &v) || v != 5) return false;
    if (!CGPDFDictionaryGetNumber(dict, "R", &r) || r != 6.0) return false;
    return true;
}

// ISO 32000-2, Section 7.6.4.3.4, Algorithm 2.B.
// udata is empty (udata_len == 0) for user passwords and the 48-byte
// U[0..31] || U_val_salt[0..7] || U_key_salt[0..7] for owner passwords.
static bool pdf_r6_hash(const uint8_t *password, size_t pw_len,
                        const uint8_t salt[8],
                        const uint8_t *udata, size_t udata_len,
                        uint8_t out[32])
{
    if (pw_len > 127) pw_len = 127;
    if (udata_len > 48) return false;

    uint8_t K[64];
    size_t klen = 32;

    CC_SHA256_CTX sha256;
    CC_SHA256_Init(&sha256);
    if (pw_len > 0) CC_SHA256_Update(&sha256, password, (CC_LONG)pw_len);
    CC_SHA256_Update(&sha256, salt, 8);
    if (udata_len > 0) CC_SHA256_Update(&sha256, udata, (CC_LONG)udata_len);
    CC_SHA256_Final(K, &sha256);

    // Maximum unit size: 127 (password) + 64 (SHA-512 K) + 48 (U) = 239 bytes.
    // 64 repetitions fit in 15296 bytes.
    uint8_t k1[64 * 239];
    uint8_t E[64 * 239];
    bool ok = false;

    for (uint32_t round = 1; round <= 287; round++) {
        size_t unit_len = pw_len + klen + udata_len;
        size_t k1_len = unit_len * 64;

        uint8_t *dst = k1;
        for (size_t i = 0; i < 64; i++) {
            if (pw_len > 0) {
                memcpy(dst, password, pw_len);
                dst += pw_len;
            }
            memcpy(dst, K, klen);
            dst += klen;
            if (udata_len > 0) {
                memcpy(dst, udata, udata_len);
                dst += udata_len;
            }
        }

        size_t encrypted_len = 0;
        CCCryptorStatus status = CCCrypt(kCCEncrypt, kCCAlgorithmAES128, 0,
                                         K, kCCKeySizeAES128, K + 16,
                                         k1, k1_len, E, k1_len, &encrypted_len);
        if (status != kCCSuccess || encrypted_len != k1_len) goto cleanup;

        // 256 == 1 (mod 3), so the big-endian integer E[0..15] mod 3 equals
        // the sum of its bytes mod 3.
        unsigned sum = 0;
        for (size_t i = 0; i < 16; i++) sum += E[i];
        unsigned mod3 = sum % 3;

        if (mod3 == 0) {
            CC_SHA256(E, (CC_LONG)k1_len, K);
            klen = CC_SHA256_DIGEST_LENGTH;
        } else if (mod3 == 1) {
            CC_SHA384(E, (CC_LONG)k1_len, K);
            klen = CC_SHA384_DIGEST_LENGTH;
        } else {
            CC_SHA512(E, (CC_LONG)k1_len, K);
            klen = CC_SHA512_DIGEST_LENGTH;
        }

        if (round >= 64 && (uint32_t)E[k1_len - 1] <= (round - 32)) {
            memcpy(out, K, 32);
            ok = true;
            break;
        }
    }

cleanup:
    wipe_bytes(K, sizeof(K));
    wipe_bytes(k1, sizeof(k1));
    wipe_bytes(E, sizeof(E));
    return ok;
}

static bool pdf_r6_unwrap_key(const uint8_t key[32], CGPDFStringRef wrapped, uint8_t out[32])
{
    if (!wrapped || CGPDFStringGetLength(wrapped) != 32) return false;
    const uint8_t *bytes = CGPDFStringGetBytePtr(wrapped);
    if (!bytes) return false;

    uint8_t zero_iv[16] = { 0 };
    size_t out_len = 0;
    CCCryptorStatus status = CCCrypt(kCCDecrypt, kCCAlgorithmAES128, 0,
                                     key, kCCKeySizeAES256, zero_iv,
                                     bytes, 32, out, 32, &out_len);
    if (status != kCCSuccess || out_len != 32) {
        wipe_bytes(out, 32);
        return false;
    }
    return true;
}

// Mirrors CoreGraphics's permission bit mapping at 0x1a839c..0x1a8412 for R >= 3,
// except accessibility extraction (0x200) does not set the shared extract bit
// (0x08) that CGPDFDocumentAllowsCopying checks, keeping copy (0x010) and
// accessibility (0x200) distinct per ISO 32000-2 Table 22.
static uint32_t pdf_permissions_from_P(uint32_t p, uint32_t base_permissions)
{
    uint32_t out = base_permissions & 0xffff0000u;
    uint32_t low = base_permissions & 0xffffu;
    if (p & 0x004u) low |= (p & 0x800u) ? 0x007u : 0x003u;
    if (p & 0x010u) low |= 0x028u;
    if (p & 0x200u) low |= 0x010u;
    if (p & 0x008u) low |= 0x840u;
    if (p & 0x020u) low |= (p & 0x008u) ? 0x3c0u : 0x340u;
    if (p & 0x100u) low |= 0x240u;
    if (p & 0x400u) low |= 0x440u;
    return out | (low & 0xffffu);
}

// ISO 32000-2, Section 7.6.4.4.12 (Algorithm 13): validate /Perms using the
// candidate 32-byte file encryption key.
static bool pdf_r6_verify_perms(const CGPDFSecurityHandlerR6 *r6, const uint8_t file_key[32])
{
    if (!r6->perms || CGPDFStringGetLength(r6->perms) != 16) return false;
    const uint8_t *bytes = CGPDFStringGetBytePtr(r6->perms);
    if (!bytes) return false;

    uint8_t dec[16];
    size_t out_len = 0;
    CCCryptorStatus status = CCCrypt(kCCDecrypt, kCCAlgorithmAES128, kCCOptionECBMode,
                                     file_key, kCCKeySizeAES256, NULL,
                                     bytes, 16, dec, 16, &out_len);
    bool ok = false;
    if (status == kCCSuccess && out_len == 16) {
        uint32_t perms_p = (uint32_t)dec[0] |
                           ((uint32_t)dec[1] << 8) |
                           ((uint32_t)dec[2] << 16) |
                           ((uint32_t)dec[3] << 24);
        uint8_t expected_meta = r6->base.encrypt_metadata ? 'T' : 'F';
        ok = (dec[9] == 'a' && dec[10] == 'd' && dec[11] == 'b' &&
              dec[8] == expected_meta &&
              perms_p == r6->base.P);
    }
    wipe_bytes(dec, sizeof(dec));
    return ok;
}

static CGPDFSecurityHandler10_9 *PDFKitPlusHandlerCreate(void *manager)
{
    CGPDFDictionaryRef dict = gGetEncryptionDictionary ? gGetEncryptionDictionary(manager) : NULL;
    if (!is_v5_r6(dict)) return gOrigCreate(manager);

    // Always return an allocated handler for V=5, R=6 so CoreGraphics keeps
    // the document encrypted and locked instead of treating a NULL handler as
    // unencrypted. Missing/malformed entries leave perms/UE/OE unset so every
    // unlock attempt fails closed.
    CGPDFSecurityHandlerR6 *r6 = calloc(1, sizeof(*r6));
    if (!r6) return NULL;
    CGPDFSecurityHandler10_9 *handler = &r6->base;
    handler->R = 6;
    handler->key_length = 32;
    handler->unlocked = 0;
    handler->permissions = gPermissionsNone;
    handler->encrypt_metadata = 1;

    CGPDFArrayRef file_ids = gGetFileIDs ? gGetFileIDs(manager) : NULL;
    if (file_ids) {
        CGPDFStringRef first_id = NULL;
        if (CGPDFArrayGetString(file_ids, 0, &first_id)) handler->file_id = first_id;
    }

    CGPDFStringRef o_str = NULL, oe_str = NULL, u_str = NULL, ue_str = NULL, perms_str = NULL;
    CGPDFInteger p_val = 0;
    if (!CGPDFDictionaryGetString(dict, "O", &o_str) || CGPDFStringGetLength(o_str) < 48) return handler;
    if (!CGPDFDictionaryGetString(dict, "OE", &oe_str) || CGPDFStringGetLength(oe_str) != 32) return handler;
    if (!CGPDFDictionaryGetString(dict, "U", &u_str) || CGPDFStringGetLength(u_str) < 48) return handler;
    if (!CGPDFDictionaryGetString(dict, "UE", &ue_str) || CGPDFStringGetLength(ue_str) != 32) return handler;
    if (!CGPDFDictionaryGetInteger(dict, "P", &p_val)) return handler;

    const uint8_t *o_bytes = CGPDFStringGetBytePtr(o_str);
    const uint8_t *u_bytes = CGPDFStringGetBytePtr(u_str);
    if (!o_bytes || !u_bytes) return handler;

    handler->P = (uint32_t)p_val;
    if (CGPDFDictionaryGetString(dict, "Perms", &perms_str) && CGPDFStringGetLength(perms_str) == 16) {
        r6->perms = perms_str;
    }

    memcpy(handler->O, o_bytes, 32);
    memcpy(handler->O_val_salt, o_bytes + 32, 8);
    memcpy(handler->O_key_salt, o_bytes + 40, 8);
    handler->OE = oe_str;

    memcpy(handler->U, u_bytes, 32);
    memcpy(handler->U_val_salt, u_bytes + 32, 8);
    memcpy(handler->U_key_salt, u_bytes + 40, 8);
    handler->UE = ue_str;

    CGPDFBoolean enc_meta = 1;
    if (CGPDFDictionaryGetBoolean(dict, "EncryptMetadata", &enc_meta)) {
        handler->encrypt_metadata = enc_meta ? 1 : 0;
    }

    return handler;
}

static bool has_non_ascii(const uint8_t *bytes, size_t len)
{
    for (size_t i = 0; i < len; i++) {
        if (bytes[i] >= 0x80) return true;
    }
    return false;
}

static bool pdf_r6_auth_bytes(CGPDFSecurityHandler10_9 *handler,
                              const uint8_t *password, size_t length,
                              bool is_owner)
{
    const uint8_t *val_salt = is_owner ? handler->O_val_salt : handler->U_val_salt;
    const uint8_t *key_salt = is_owner ? handler->O_key_salt : handler->U_key_salt;
    const uint8_t *expected = is_owner ? handler->O : handler->U;
    CGPDFStringRef wrapped = is_owner ? handler->OE : handler->UE;

    uint8_t udata[48];
    size_t udata_len = 0;
    if (is_owner) {
        memcpy(udata, handler->U, 32);
        memcpy(udata + 32, handler->U_val_salt, 8);
        memcpy(udata + 40, handler->U_key_salt, 8);
        udata_len = sizeof(udata);
    }

    uint8_t digest[32];
    if (!pdf_r6_hash(password, length, val_salt, udata_len ? udata : NULL, udata_len, digest)) {
        return false;
    }
    bool match = ct_equal32(digest, expected);
    wipe_bytes(digest, sizeof(digest));
    if (!match) return false;

    uint8_t file_key_key[32];
    if (!pdf_r6_hash(password, length, key_salt, udata_len ? udata : NULL, udata_len, file_key_key)) {
        return false;
    }
    uint8_t candidate[32];
    bool ok = pdf_r6_unwrap_key(file_key_key, wrapped, candidate);
    wipe_bytes(file_key_key, sizeof(file_key_key));
    if (ok) {
        ok = pdf_r6_verify_perms((const CGPDFSecurityHandlerR6 *)handler, candidate);
        if (ok) {
            memcpy(handler->encryption_key, candidate, sizeof(candidate));
        }
    }
    wipe_bytes(candidate, sizeof(candidate));
    return ok;
}

// OS X 10.9.5's PDFKit _SASLPrep mistakenly uses NFKD
// (decomposedStringWithCompatibilityMapping) instead of RFC 4013's NFKC.
// Retry non-ASCII UTF-8 passwords normalized with NFKC so accented passwords
// match PDFs created by compliant readers.
static bool pdf_r6_auth(CGPDFSecurityHandler10_9 *handler,
                        const uint8_t *password, size_t length,
                        bool is_owner)
{
    if (!password && length != 0) return false;
    if (pdf_r6_auth_bytes(handler, password, length, is_owner)) return true;
    if (!password || !has_non_ascii(password, length) || length > (size_t)LONG_MAX) return false;

    CFStringRef raw = CFStringCreateWithBytes(kCFAllocatorDefault, password, (CFIndex)length,
                                              kCFStringEncodingUTF8, false);
    if (!raw) return false;

    CFMutableStringRef norm = CFStringCreateMutableCopy(kCFAllocatorDefault, 0, raw);
    CFRelease(raw);
    if (!norm) return false;

    CFStringNormalize(norm, kCFStringNormalizationFormKC);
    CFIndex full_len = CFStringGetLength(norm);
    CFIndex utf8_cap = 0;
    CFStringGetBytes(norm, CFRangeMake(0, full_len), kCFStringEncodingUTF8,
                     0, false, NULL, 0, &utf8_cap);

    bool ok = false;
    if (utf8_cap > 0) {
        uint8_t *utf8 = malloc((size_t)utf8_cap);
        if (utf8) {
            CFIndex used = 0;
            CFIndex converted = CFStringGetBytes(norm, CFRangeMake(0, full_len),
                                                 kCFStringEncodingUTF8, 0, false,
                                                 utf8, utf8_cap, &used);
            if (converted == full_len && used > 0 &&
                ((size_t)used != length || memcmp(utf8, password, length) != 0)) {
                ok = pdf_r6_auth_bytes(handler, utf8, (size_t)used, is_owner);
            }
            wipe_bytes(utf8, (size_t)utf8_cap);
            free(utf8);
        }
    }

    CFRelease(norm);
    return ok;
}

static bool PDFKitPlusAuthUser(CGPDFSecurityHandler10_9 *handler, const uint8_t *password, size_t length)
{
    if (!handler || handler->R != 6) return gOrigAuthUser(handler, password, length);
    return pdf_r6_auth(handler, password, length, false);
}

static bool PDFKitPlusAuthOwner(CGPDFSecurityHandler10_9 *handler, const uint8_t *password, size_t length)
{
    if (!handler || handler->R != 6) return gOrigAuthOwner(handler, password, length);
    return pdf_r6_auth(handler, password, length, true);
}

static bool PDFKitPlusUnlock(CGPDFSecurityHandler10_9 *handler, const uint8_t *password, size_t length)
{
    if (!handler || handler->R != 6) return gOrigUnlock(handler, password, length);
    if (!password && length != 0) return false;

    // Check owner before user to match PDFKit's -[PDFDocument unlockWithPassword:]
    // so identical user/owner passwords grant owner permissions consistently.
    pthread_mutex_lock(gHandlerLock);
    if (pdf_r6_auth(handler, password, length, true)) {
        handler->unlocked = 1;
        handler->permissions = gPermissionsAll;
    } else if (pdf_r6_auth(handler, password, length, false)) {
        handler->unlocked = 1;
        handler->permissions = pdf_permissions_from_P(handler->P, gPermissionsNone);
    } else {
        handler->unlocked = 0;
        handler->permissions = gPermissionsNone;
    }
    bool unlocked = handler->unlocked != 0;
    pthread_mutex_unlock(gHandlerLock);
    return unlocked;
}

static CGPDFCryptFilter10_9 *PDFKitPlusCryptFilterCreate(void *manager, CGPDFDictionaryRef dict)
{
    CGPDFCryptFilter10_9 *filter = gOrigCryptFilterCreate(manager, dict);
    if (filter && filter->cfm == 3 && filter->key_length == 16 && dict) {
        CGPDFInteger length = 0;
        if (!CGPDFDictionaryGetInteger(dict, "Length", &length)) {
            filter->key_length = 32;
        }
    }
    return filter;
}

static void PDFKitPlusInstallPDFSecurityR6Hooks(void)
{
    typedef const void *(*ImageFn)(const char *);
    typedef void *(*SymbolFn)(const void *, const char *);
    typedef void (*HookFn)(void *, void *, void **);

    ImageFn imageNamed = (ImageFn)dlsym(RTLD_DEFAULT, "MSGetImageByName");
    SymbolFn findSymbol = (SymbolFn)dlsym(RTLD_DEFAULT, "MSFindSymbol");
    HookFn hookFunction = (HookFn)dlsym(RTLD_DEFAULT, "MSHookFunction");
    Dl_info imageInfo;
    memset(&imageInfo, 0, sizeof(imageInfo));
    if (!imageNamed || !findSymbol || !hookFunction ||
        !dladdr((void *)CGPDFDocumentUnlockWithPassword, &imageInfo) || !imageInfo.dli_fname) {
        syslog(LOG_NOTICE, "PDFKitPlus: MIP hooks unavailable; PDF R=6 passwords are not enabled.");
        return;
    }

    const void *cg = imageNamed(imageInfo.dli_fname);
    if (!cg) {
        syslog(LOG_NOTICE, "PDFKitPlus: CoreGraphics image unavailable; PDF R=6 passwords are not enabled.");
        return;
    }

    void *fnCreate = findSymbol(cg, "_CGPDFSecurityHandlerCreate");
    void *fnAuthUser = findSymbol(cg, "_CGPDFSecurityHandlerAuthenticateUserPassword");
    void *fnAuthOwner = findSymbol(cg, "_CGPDFSecurityHandlerAuthenticateOwnerPassword");
    void *fnUnlock = findSymbol(cg, "_CGPDFSecurityHandlerUnlock");
    void *fnCryptFilter = findSymbol(cg, "_CGPDFCryptFilterCreate");
    gGetEncryptionDictionary = (GetDictFn)findSymbol(cg, "_CGPDFSecurityManagerGetEncryptionDictionary");
    gGetFileIDs = (GetArrayFn)findSymbol(cg, "_CGPDFSecurityManagerGetFileIDs");
    gHandlerLock = (pthread_mutex_t *)findSymbol(cg, "_lock");

    uint32_t *pNone = (uint32_t *)findSymbol(cg, "_CGPDFPermissionsNone");
    uint32_t *pAll = (uint32_t *)findSymbol(cg, "_CGPDFPermissionsAll");

    if (!fnCreate || !fnAuthUser || !fnAuthOwner || !fnUnlock ||
        !gGetEncryptionDictionary || !gGetFileIDs || !gHandlerLock || !pNone || !pAll) {
        syslog(LOG_NOTICE, "PDFKitPlus: CoreGraphics PDF security symbols missing; PDF R=6 passwords are not enabled.");
        return;
    }

    gPermissionsNone = *pNone;
    gPermissionsAll = *pAll;

    hookFunction(fnCreate, (void *)PDFKitPlusHandlerCreate, (void **)&gOrigCreate);
    hookFunction(fnAuthUser, (void *)PDFKitPlusAuthUser, (void **)&gOrigAuthUser);
    hookFunction(fnAuthOwner, (void *)PDFKitPlusAuthOwner, (void **)&gOrigAuthOwner);
    hookFunction(fnUnlock, (void *)PDFKitPlusUnlock, (void **)&gOrigUnlock);
    if (fnCryptFilter) {
        hookFunction(fnCryptFilter, (void *)PDFKitPlusCryptFilterCreate, (void **)&gOrigCryptFilterCreate);
    } else {
        syslog(LOG_NOTICE, "PDFKitPlus: _CGPDFCryptFilterCreate missing; AESV3 PDFs without /Length may fail to open.");
    }
}

__attribute__((constructor))
static void PDFKitPlusInit(void)
{
    PDFKitPlusInstallPDFSecurityR6Hooks();
}

#endif /* __x86_64__ */
