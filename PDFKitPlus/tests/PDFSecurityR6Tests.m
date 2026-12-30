//
//  PDFSecurityR6Tests.m
//  Generates real ISO 32000-2 (V=5, R=6, AESV3) and R=5 encrypted PDFs and
//  checks unlocking, permissions, and decrypted content/metadata through both
//  PDFKit (Preview) and CoreGraphics directly (Quick Look's PDF.qldisplay)
//  against PDFKitPlus.bundle.
//

#import <Cocoa/Cocoa.h>
#import <Quartz/Quartz.h>
#import <CommonCrypto/CommonCryptor.h>
#import <CommonCrypto/CommonDigest.h>
#import <dlfcn.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>

extern bool CGPDFDocumentAuthenticateUserPassword(CGPDFDocumentRef document, const char *password);
extern bool CGPDFDocumentAuthenticateOwnerPassword(CGPDFDocumentRef document, const char *password);
extern uint32_t CGPDFDocumentGetPermissions(CGPDFDocumentRef document);

static void fail(const char *msg)
{
    fprintf(stderr, "FAIL: %s\n", msg);
    exit(1);
}

static void assert_true(bool cond, const char *msg)
{
    if (!cond) fail(msg);
}

static void sha256_once(const uint8_t *data, size_t len, uint8_t out[32])
{
    CC_SHA256(data, (CC_LONG)len, out);
}

static void r6_hash_spec(const uint8_t *password, size_t pw_len,
                         const uint8_t salt[8],
                         const uint8_t *udata, size_t udata_len,
                         uint8_t out[32])
{
    if (pw_len > 127) pw_len = 127;

    uint8_t K[64];
    size_t klen = 32;
    CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    if (pw_len) CC_SHA256_Update(&ctx, password, (CC_LONG)pw_len);
    CC_SHA256_Update(&ctx, salt, 8);
    if (udata_len) CC_SHA256_Update(&ctx, udata, (CC_LONG)udata_len);
    CC_SHA256_Final(K, &ctx);

    uint8_t k1[64 * 239];
    uint8_t E[64 * 239];
    for (uint32_t round = 1; ; round++) {
        size_t unit = pw_len + klen + udata_len;
        size_t total = unit * 64;
        uint8_t *p = k1;
        for (size_t i = 0; i < 64; i++) {
            if (pw_len) { memcpy(p, password, pw_len); p += pw_len; }
            memcpy(p, K, klen); p += klen;
            if (udata_len) { memcpy(p, udata, udata_len); p += udata_len; }
        }
        size_t out_len = 0;
        CCCryptorStatus st = CCCrypt(kCCEncrypt, kCCAlgorithmAES128, 0,
                                     K, 16, K + 16, k1, total, E, total, &out_len);
        assert_true(st == kCCSuccess && out_len == total, "r6 CCCrypt");

        unsigned sum = 0;
        for (size_t i = 0; i < 16; i++) sum += E[i];
        switch (sum % 3) {
            case 0: CC_SHA256(E, (CC_LONG)total, K); klen = 32; break;
            case 1: CC_SHA384(E, (CC_LONG)total, K); klen = 48; break;
            case 2: CC_SHA512(E, (CC_LONG)total, K); klen = 64; break;
        }
        if (round >= 64 && (uint32_t)E[total - 1] <= round - 32) break;
    }
    memcpy(out, K, 32);
}

static void r5_hash_spec(const uint8_t *password, size_t pw_len,
                         const uint8_t salt[8],
                         const uint8_t *udata, size_t udata_len,
                         uint8_t out[32])
{
    if (pw_len > 127) pw_len = 127;
    CC_SHA256_CTX ctx;
    CC_SHA256_Init(&ctx);
    if (pw_len) CC_SHA256_Update(&ctx, password, (CC_LONG)pw_len);
    CC_SHA256_Update(&ctx, salt, 8);
    if (udata_len) CC_SHA256_Update(&ctx, udata, (CC_LONG)udata_len);
    CC_SHA256_Final(out, &ctx);
}

static NSData *aes256_cbc_encrypt(const uint8_t key[32], const uint8_t iv[16],
                                  const void *plain, size_t len, bool pad)
{
    size_t cap = len + 16;
    NSMutableData *out = [NSMutableData dataWithLength:cap];
    size_t moved = 0;
    CCCryptorStatus st = CCCrypt(kCCEncrypt, kCCAlgorithmAES128,
                                 pad ? kCCOptionPKCS7Padding : 0,
                                 key, 32, iv, plain, len,
                                 out.mutableBytes, cap, &moved);
    assert_true(st == kCCSuccess, "aes256_cbc_encrypt");
    [out setLength:moved];
    return out;
}

static NSData *aes256_cbc_encrypt_with_iv(const uint8_t key[32], const uint8_t iv[16],
                                          const void *plain, size_t len)
{
    NSMutableData *out = [NSMutableData dataWithBytes:iv length:16];
    [out appendData:aes256_cbc_encrypt(key, iv, plain, len, true)];
    return out;
}

static NSString *hex_string(const uint8_t *bytes, size_t len)
{
    NSMutableString *s = [NSMutableString stringWithCapacity:len * 2];
    for (size_t i = 0; i < len; i++) [s appendFormat:@"%02x", bytes[i]];
    return s;
}

static void deterministic_bytes(uint8_t *out, size_t len, uint8_t seed)
{
    uint8_t buf[32];
    sha256_once(&seed, 1, buf);
    for (size_t i = 0; i < len; i++) {
        if (i > 0 && (i % 32) == 0) sha256_once(buf, 32, buf);
        out[i] = buf[i % 32];
    }
}

typedef struct {
    int revision;
    const char *user_pw;
    const char *owner_pw;
    int32_t P;
    bool omit_cf_length;
    bool encrypt_metadata;
    bool omit_perms;
    bool tamper_perms_p;
    bool tamper_perms_meta;
    uint8_t seed;
    const char *text;
    const char *title;
} PDFSpec;

static NSData *build_encrypted_pdf(PDFSpec spec)
{
    uint8_t file_key[32], u_val_salt[8], u_key_salt[8], o_val_salt[8], o_key_salt[8];
    uint8_t file_id[16], iv_stream[16], iv_title[16], perms_rand[4];
    deterministic_bytes(file_key, 32, (uint8_t)(spec.seed + 1));
    deterministic_bytes(u_val_salt, 8, (uint8_t)(spec.seed + 2));
    deterministic_bytes(u_key_salt, 8, (uint8_t)(spec.seed + 3));
    deterministic_bytes(o_val_salt, 8, (uint8_t)(spec.seed + 4));
    deterministic_bytes(o_key_salt, 8, (uint8_t)(spec.seed + 5));
    deterministic_bytes(file_id, 16, (uint8_t)(spec.seed + 6));
    deterministic_bytes(iv_stream, 16, (uint8_t)(spec.seed + 7));
    deterministic_bytes(iv_title, 16, (uint8_t)(spec.seed + 8));
    deterministic_bytes(perms_rand, 4, (uint8_t)(spec.seed + 9));

    const uint8_t *upw = (const uint8_t *)spec.user_pw;
    size_t ulen = strlen(spec.user_pw);
    const uint8_t *opw = (const uint8_t *)spec.owner_pw;
    size_t olen = strlen(spec.owner_pw);

    uint8_t U[48], O[48], tmp_key[32];
    uint8_t zero_iv[16] = { 0 };
    if (spec.revision == 6) {
        r6_hash_spec(upw, ulen, u_val_salt, NULL, 0, U);
    } else {
        r5_hash_spec(upw, ulen, u_val_salt, NULL, 0, U);
    }
    memcpy(U + 32, u_val_salt, 8);
    memcpy(U + 40, u_key_salt, 8);

    if (spec.revision == 6) {
        r6_hash_spec(upw, ulen, u_key_salt, NULL, 0, tmp_key);
    } else {
        r5_hash_spec(upw, ulen, u_key_salt, NULL, 0, tmp_key);
    }
    NSData *UE = aes256_cbc_encrypt(tmp_key, zero_iv, file_key, 32, false);

    if (spec.revision == 6) {
        r6_hash_spec(opw, olen, o_val_salt, U, 48, O);
    } else {
        r5_hash_spec(opw, olen, o_val_salt, U, 48, O);
    }
    memcpy(O + 32, o_val_salt, 8);
    memcpy(O + 40, o_key_salt, 8);

    if (spec.revision == 6) {
        r6_hash_spec(opw, olen, o_key_salt, U, 48, tmp_key);
    } else {
        r5_hash_spec(opw, olen, o_key_salt, U, 48, tmp_key);
    }
    NSData *OE = aes256_cbc_encrypt(tmp_key, zero_iv, file_key, 32, false);

    uint8_t perms_plain[16];
    int32_t perms_p_val = spec.tamper_perms_p ? (spec.P ^ 0x010) : spec.P;
    uint32_t pu = (uint32_t)perms_p_val;
    perms_plain[0] = (uint8_t)(pu & 0xff);
    perms_plain[1] = (uint8_t)((pu >> 8) & 0xff);
    perms_plain[2] = (uint8_t)((pu >> 16) & 0xff);
    perms_plain[3] = (uint8_t)((pu >> 24) & 0xff);
    perms_plain[4] = perms_plain[5] = perms_plain[6] = perms_plain[7] = 0xff;
    bool perms_meta = spec.tamper_perms_meta ? !spec.encrypt_metadata : spec.encrypt_metadata;
    perms_plain[8] = perms_meta ? 'T' : 'F';
    perms_plain[9] = 'a';
    perms_plain[10] = 'd';
    perms_plain[11] = 'b';
    memcpy(perms_plain + 12, perms_rand, 4);

    uint8_t perms_enc[16];
    size_t perms_moved = 0;
    CCCryptorStatus pst = CCCrypt(kCCEncrypt, kCCAlgorithmAES128, kCCOptionECBMode,
                                  file_key, 32, NULL, perms_plain, 16,
                                  perms_enc, 16, &perms_moved);
    assert_true(pst == kCCSuccess && perms_moved == 16, "perms ecb");

    NSString *stream_plain = [NSString stringWithFormat:
                              @"BT /F1 18 Tf 72 720 Td (%s) Tj ET\n", spec.text];
    NSData *stream_plain_data = [stream_plain dataUsingEncoding:NSASCIIStringEncoding];
    NSData *stream_enc = aes256_cbc_encrypt_with_iv(file_key, iv_stream,
                                                    stream_plain_data.bytes,
                                                    stream_plain_data.length);
    NSData *title_enc = aes256_cbc_encrypt_with_iv(file_key, iv_title,
                                                   spec.title, strlen(spec.title));

    static const uint8_t pdf_header[] = "%PDF-1.7\n%\xe2\xe3\xcf\xd3\n";
    NSMutableData *pdf = [NSMutableData data];
    NSMutableArray *offsets = [NSMutableArray array];

    void (^addObj)(NSData *) = ^(NSData *body) {
        [offsets addObject:@(pdf.length)];
        NSString *hdr = [NSString stringWithFormat:@"%lu 0 obj\n", (unsigned long)offsets.count];
        [pdf appendData:[hdr dataUsingEncoding:NSASCIIStringEncoding]];
        [pdf appendData:body];
        [pdf appendData:[@"\nendobj\n" dataUsingEncoding:NSASCIIStringEncoding]];
    };

    [pdf appendBytes:pdf_header length:sizeof(pdf_header) - 1];

    // 1: Catalog
    addObj([@"<< /Type /Catalog /Pages 2 0 R /Extensions << /ADBE << /BaseVersion /1.7 /ExtensionLevel 8 >> >> >>"
            dataUsingEncoding:NSASCIIStringEncoding]);
    // 2: Pages
    addObj([@"<< /Type /Pages /Kids [3 0 R] /Count 1 >>" dataUsingEncoding:NSASCIIStringEncoding]);
    // 3: Page
    addObj([@"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] "
             "/Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>"
            dataUsingEncoding:NSASCIIStringEncoding]);
    // 4: Font
    addObj([@"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>" dataUsingEncoding:NSASCIIStringEncoding]);
    // 5: Content stream (encrypted)
    {
        NSMutableData *obj = [NSMutableData data];
        NSString *dict = [NSString stringWithFormat:@"<< /Length %lu >>\nstream\n",
                          (unsigned long)stream_enc.length];
        [obj appendData:[dict dataUsingEncoding:NSASCIIStringEncoding]];
        [obj appendData:stream_enc];
        [obj appendData:[@"\nendstream" dataUsingEncoding:NSASCIIStringEncoding]];
        addObj(obj);
    }
    // 6: Info dict (encrypted string)
    {
        NSString *s = [NSString stringWithFormat:@"<< /Title <%@> >>",
                       hex_string(title_enc.bytes, title_enc.length)];
        addObj([s dataUsingEncoding:NSASCIIStringEncoding]);
    }
    // 7: Encrypt dict
    {
        NSString *cf_len = spec.omit_cf_length ? @"" : @"/Length 32 ";
        NSString *enc_meta = spec.encrypt_metadata ? @"" : @"/EncryptMetadata false ";
        NSString *perms_entry = spec.omit_perms
            ? @""
            : [NSString stringWithFormat:@"/Perms <%@> ", hex_string(perms_enc, 16)];
        NSString *s = [NSString stringWithFormat:
                       @"<< /Filter /Standard /V 5 /R %d /Length 256 "
                        "/CF << /StdCF << /AuthEvent /DocOpen /CFM /AESV3 %@>> >> "
                        "/StmF /StdCF /StrF /StdCF %@"
                        "/P %d "
                        "/O <%@> /OE <%@> "
                        "/U <%@> /UE <%@> "
                        "%@>>",
                       spec.revision, cf_len, enc_meta, spec.P,
                       hex_string(O, 48), hex_string(OE.bytes, OE.length),
                       hex_string(U, 48), hex_string(UE.bytes, UE.length),
                       perms_entry];
        addObj([s dataUsingEncoding:NSASCIIStringEncoding]);
    }

    size_t xref_off = pdf.length;
    [pdf appendData:[[NSString stringWithFormat:@"xref\n0 %lu\n0000000000 65535 f \n",
                      (unsigned long)(offsets.count + 1)] dataUsingEncoding:NSASCIIStringEncoding]];
    for (NSNumber *n in offsets) {
        [pdf appendData:[[NSString stringWithFormat:@"%010lu 00000 n \n",
                          (unsigned long)n.unsignedLongValue] dataUsingEncoding:NSASCIIStringEncoding]];
    }
    NSString *fid_hex = hex_string(file_id, 16);
    NSString *trailer = [NSString stringWithFormat:
                         @"trailer\n<< /Size %lu /Root 1 0 R /Info 6 0 R /Encrypt 7 0 R /ID [<%@> <%@>] >>\n"
                          "startxref\n%lu\n%%%%EOF\n",
                         (unsigned long)(offsets.count + 1), fid_hex, fid_hex,
                         (unsigned long)xref_off];
    [pdf appendData:[trailer dataUsingEncoding:NSASCIIStringEncoding]];
    return pdf;
}

static CGPDFDocumentRef create_cgpdf_from_data(NSData *data)
{
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef)data);
    assert_true(provider != NULL, "CGDataProviderCreateWithCFData");
    CGPDFDocumentRef cgDoc = CGPDFDocumentCreateWithProvider(provider);
    CGDataProviderRelease(provider);
    assert_true(cgDoc != NULL, "CGPDFDocumentCreateWithProvider");
    return cgDoc;
}

static void check_cgpdf_direct(PDFSpec spec, const char *label, bool expect_r6_support)
{
    // Mirrors Quick Look's PDF.qldisplay, which calls
    // CGPDFDocumentUnlockWithPassword with NSUTF8StringEncoding directly
    // (bypassing PDFKit).
    NSData *data = build_encrypted_pdf(spec);
    bool should_open = (spec.revision == 5) || expect_r6_support;

    CGPDFDocumentRef cgDoc = create_cgpdf_from_data(data);
    assert_true(CGPDFDocumentIsEncrypted(cgDoc), "cgpdf isEncrypted");
    if (strlen(spec.user_pw) > 0) {
        assert_true(!CGPDFDocumentUnlockWithPassword(cgDoc, "definitely-wrong-password"),
                    "cgpdf wrong password must fail");
    }
    bool ok = CGPDFDocumentUnlockWithPassword(cgDoc, spec.user_pw);
    if (should_open) {
        if (!ok) {
            fprintf(stderr, "FAIL [%s] (CGPDF direct): user password failed to unlock\n", label);
            exit(1);
        }
        assert_true(CGPDFDocumentIsUnlocked(cgDoc), "cgpdf isUnlocked after unlock");
        assert_true(CGPDFDocumentGetNumberOfPages(cgDoc) == 1, "cgpdf page count");
        if (spec.revision == 6 && strcmp(spec.user_pw, spec.owner_pw) != 0) {
            bool expectPrint = (spec.P & 0x004) != 0;
            bool expectCopy = (spec.P & 0x010) != 0;
            assert_true(CGPDFDocumentAllowsPrinting(cgDoc) == expectPrint,
                        "cgpdf direct allowsPrinting mismatch");
            assert_true(CGPDFDocumentAllowsCopying(cgDoc) == expectCopy,
                        "cgpdf direct allowsCopying mismatch");
        }
    } else {
        assert_true(!ok, "cgpdf baseline should reject R=6");
    }
    CGPDFDocumentRelease(cgDoc);
}

static void check_pdf(PDFSpec spec, const char *label, bool expect_r6_support)
{
    check_cgpdf_direct(spec, label, expect_r6_support);
    NSData *data = build_encrypted_pdf(spec);
    NSString *userPW = [NSString stringWithUTF8String:spec.user_pw];
    NSString *ownerPW = [NSString stringWithUTF8String:spec.owner_pw];
    NSString *expectedText = [NSString stringWithUTF8String:spec.text];
    NSString *expectedTitle = [NSString stringWithUTF8String:spec.title];

    bool should_open = (spec.revision == 5) || expect_r6_support;

    // 1. Wrong password must always fail.
    {
        PDFDocument *doc = [[[PDFDocument alloc] initWithData:data] autorelease];
        assert_true(doc != nil, "initWithData");
        assert_true([doc isEncrypted], "isEncrypted");
        if (strlen(spec.user_pw) > 0) {
            assert_true([doc isLocked], "isLocked before unlock");
            assert_true(![doc unlockWithPassword:@"definitely-wrong-password"],
                        "wrong password must fail");
        }
    }

    // 2. User password (when non-empty, or empty auto-unlock).
    {
        PDFDocument *doc = [[[PDFDocument alloc] initWithData:data] autorelease];
        BOOL ok = (strlen(spec.user_pw) == 0)
            ? ![doc isLocked]
            : [doc unlockWithPassword:userPW];
        if (should_open) {
            if (!ok) {
                fprintf(stderr, "FAIL [%s]: user password failed to unlock\n", label);
                exit(1);
            }
            NSString *pageText = [[doc pageAtIndex:0] string] ?: @"";
            if ([pageText rangeOfString:expectedText].location == NSNotFound) {
                fprintf(stderr, "FAIL [%s]: user decrypted text mismatch: got '%s'\n",
                        label, pageText.UTF8String);
                exit(1);
            }
            NSString *title = [doc documentAttributes][PDFDocumentTitleAttribute] ?: @"";
            if (![title isEqualToString:expectedTitle]) {
                fprintf(stderr, "FAIL [%s]: user decrypted title mismatch: got '%s'\n",
                        label, title.UTF8String);
                exit(1);
            }
            // Check permissions (only R=6 is fixed by our Unlock hook).
            if (spec.revision == 6) {
                BOOL expectPrint = (spec.P & 0x004) != 0;
                BOOL expectCopy = (spec.P & 0x010) != 0;
                if ([doc allowsPrinting] != expectPrint || [doc allowsCopying] != expectCopy) {
                    fprintf(stderr, "FAIL [%s]: user perms mismatch print=%d(exp %d) copy=%d(exp %d)\n",
                            label, [doc allowsPrinting], expectPrint, [doc allowsCopying], expectCopy);
                    exit(1);
                }
                BOOL isHighRes = (spec.P & 0x800) != 0;
                CGPDFDocumentRef cgDoc = [doc documentRef];
                uint32_t rawPerms = CGPDFDocumentGetPermissions(cgDoc);
                // CoreGraphics _pdf_document_get_permissions maps: 0x1=print, 0x2=high-res print, 0x4=copy.
                BOOL hasHighRes = (rawPerms & 0x002u) != 0;
                BOOL hasCopyBit = (rawPerms & 0x004u) != 0;
                if ((expectPrint && hasHighRes != isHighRes) || hasCopyBit != expectCopy) {
                    fprintf(stderr, "FAIL [%s]: permission bits mismatch raw=0x%x\n", label, rawPerms);
                    exit(1);
                }
                if (!expectPrint && !expectCopy && rawPerms != 0) {
                    fprintf(stderr, "FAIL [%s]: expected raw permissions 0, got 0x%x\n", label, rawPerms);
                    exit(1);
                }
                if (strcmp(spec.user_pw, spec.owner_pw) != 0) {
                    assert_true([doc permissionsStatus] == kPDFDocumentPermissionsUser,
                                "user unlock must report user permissionsStatus");
                    assert_true(!CGPDFDocumentAuthenticateOwnerPassword(cgDoc, spec.user_pw),
                                "user password must not authenticate as owner");
                }
            }
        } else {
            assert_true(!ok, "baseline without PDFKitPlus should reject R=6 user password");
        }
    }

    // 3. Owner password.
    {
        PDFDocument *doc = [[[PDFDocument alloc] initWithData:data] autorelease];
        BOOL ok = [doc unlockWithPassword:ownerPW];
        if (should_open) {
            if (!ok) {
                fprintf(stderr, "FAIL [%s]: owner password failed to unlock\n", label);
                exit(1);
            }
            NSString *pageText = [[doc pageAtIndex:0] string] ?: @"";
            if ([pageText rangeOfString:expectedText].location == NSNotFound) {
                fprintf(stderr, "FAIL [%s]: owner decrypted text mismatch: got '%s'\n",
                        label, pageText.UTF8String);
                exit(1);
            }
            NSString *title = [doc documentAttributes][PDFDocumentTitleAttribute] ?: @"";
            if (![title isEqualToString:expectedTitle]) {
                fprintf(stderr, "FAIL [%s]: owner decrypted title mismatch: got '%s'\n",
                        label, title.UTF8String);
                exit(1);
            }
            if (![doc allowsPrinting] || ![doc allowsCopying]) {
                fprintf(stderr, "FAIL [%s]: owner should have full print/copy perms\n", label);
                exit(1);
            }
            if (spec.revision == 6) {
                assert_true([doc permissionsStatus] == kPDFDocumentPermissionsOwner,
                            "owner unlock must report owner permissionsStatus");
                if (strcmp(spec.user_pw, spec.owner_pw) != 0) {
                    assert_true(!CGPDFDocumentAuthenticateUserPassword([doc documentRef], spec.owner_pw),
                                "owner password must not authenticate as user");
                }
            }
        } else {
            assert_true(!ok, "baseline without PDFKitPlus should reject R=6 owner password");
        }
    }

    printf("PASS [%s]\n", label);
}

static void check_pdf_rejected(PDFSpec spec, const char *label)
{
    NSData *data = build_encrypted_pdf(spec);
    {
        CGPDFDocumentRef cgDoc = create_cgpdf_from_data(data);
        assert_true(CGPDFDocumentIsEncrypted(cgDoc), "cgpdf rejected pdf must be encrypted");
        assert_true(!CGPDFDocumentIsUnlocked(cgDoc), "cgpdf rejected pdf must remain locked");
        assert_true(!CGPDFDocumentUnlockWithPassword(cgDoc, spec.user_pw),
                    "cgpdf rejected pdf must refuse user password");
        assert_true(!CGPDFDocumentUnlockWithPassword(cgDoc, spec.owner_pw),
                    "cgpdf rejected pdf must refuse owner password");
        CGPDFDocumentRelease(cgDoc);
    }
    PDFDocument *doc = [[[PDFDocument alloc] initWithData:data] autorelease];
    assert_true(doc != nil, "initWithData for rejected pdf");
    assert_true([doc isEncrypted], "rejected pdf must still be reported encrypted");
    assert_true([doc isLocked], "rejected pdf must remain locked");
    if (strlen(spec.user_pw) > 0) {
        if ([doc unlockWithPassword:[NSString stringWithUTF8String:spec.user_pw]]) {
            fprintf(stderr, "FAIL [%s]: invalid /Perms PDF unlocked with user password\n", label);
            exit(1);
        }
    } else {
        if (![doc isLocked]) {
            fprintf(stderr, "FAIL [%s]: invalid /Perms PDF auto-unlocked\n", label);
            exit(1);
        }
    }
    if ([doc unlockWithPassword:[NSString stringWithUTF8String:spec.owner_pw]]) {
        fprintf(stderr, "FAIL [%s]: invalid /Perms PDF unlocked with owner password\n", label);
        exit(1);
    }
    printf("PASS [%s]\n", label);
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        // Optional mode: write R=6 sample PDFs for independent verification (e.g. Ghostscript).
        if (argc == 3 && strcmp(argv[1], "--generate") == 0) {
            NSString *dir = [NSString stringWithUTF8String:argv[2]];
            PDFSpec s1 = { 6, "secret-user", "secret-owner", (int32_t)0xfffff0c4u, false, true, false, false, false, 10,
                           "Hello R6 World", "R6 Sample Title" };
            PDFSpec s2 = { 6, "", "empty-owner", (int32_t)0xfffff0d0u, true, false, false, false, false, 20,
                           "Omitted Length R6", "No Meta Title" };
            [build_encrypted_pdf(s1) writeToFile:[dir stringByAppendingPathComponent:@"r6_basic.pdf"] atomically:YES];
            [build_encrypted_pdf(s2) writeToFile:[dir stringByAppendingPathComponent:@"r6_empty_omitlen.pdf"] atomically:YES];
            PDFSpec s3 = { 6, "caf\xc3\xa9-42", "owner-\xc3\xbc", (int32_t)0xfffff0d4u, false, true, false, false, false, 40,
                           "UTF8 Password R6", "UTF8 Title" };
            [build_encrypted_pdf(s3) writeToFile:[dir stringByAppendingPathComponent:@"r6_utf8.pdf"] atomically:YES];
            return 0;
        }

        if (argc != 2 && argc != 3) {
            fprintf(stderr, "usage: %s <baseline|plugin> [PDFKitPlus.bundle]\n", argv[0]);
            return 2;
        }

        bool expect_r6 = strcmp(argv[1], "plugin") == 0;
        if (expect_r6) {
            if (argc != 3) fail("missing PDFKitPlus.bundle path");
            if (!dlsym(RTLD_DEFAULT, "MSHookFunction")) {
                fail("MSHookFunction not present (run with DYLD_INSERT_LIBRARIES=/usr/share/mip/loader.dylib)");
            }
            NSBundle *bundle = [NSBundle bundleWithPath:[NSString stringWithUTF8String:argv[2]]];
            if (!bundle || ![bundle load]) fail("failed to load PDFKitPlus.bundle");
        }

        // Standard R=6: print allowed (0x004), copy disallowed (no 0x010), high-res print (0x800)
        PDFSpec basic = { 6, "secret-user", "secret-owner", (int32_t)0xfffff8c4u, false, true, false, false, false, 10,
                          "Hello R6 World", "R6 Sample Title" };
        check_pdf(basic, "r6-basic-print-only", expect_r6);

        // R=6: copy allowed (0x010), print disallowed (no 0x004), EncryptMetadata=false
        PDFSpec copyOnly = { 6, "copy-pass", "copy-owner", (int32_t)0xfffff0d0u, false, false, false, false, false, 20,
                             "Copy Only R6", "Copy Title" };
        check_pdf(copyOnly, "r6-copy-only-nometa", expect_r6);

        // R=6: omitted /Length in /CF /StdCF
        PDFSpec omitLen = { 6, "omit-user", "omit-owner", (int32_t)0xfffff0d4u, true, true, false, false, false, 30,
                            "Omitted Length R6", "Omit Title" };
        check_pdf(omitLen, "r6-omit-cf-length", expect_r6);

        // R=6: non-ASCII UTF-8 password (already NFKC-normal)
        PDFSpec utf8 = { 6, "caf\xc3\xa9-42", "owner-\xc3\xbc", (int32_t)0xfffff0d4u, false, true, false, false, false, 40,
                         "UTF8 Password R6", "UTF8 Title" };
        check_pdf(utf8, "r6-utf8-password", expect_r6);

        // R=6: >127 byte password (truncated to 127 bytes per spec)
        char longpw[140];
        memset(longpw, 'A', 135);
        longpw[135] = '\0';
        PDFSpec longSpec = { 6, longpw, "long-owner", (int32_t)0xfffff0d4u, false, true, false, false, false, 50,
                             "Long Password R6", "Long Title" };
        check_pdf(longSpec, "r6-long-127-truncate", expect_r6);

        // R=6: empty user password
        PDFSpec emptyUser = { 6, "", "empty-owner", (int32_t)0xfffff0d4u, false, true, false, false, false, 60,
                              "Empty User R6", "Empty User Title" };
        check_pdf(emptyUser, "r6-empty-user-pw", expect_r6);

        // R=6: low-res print only (0x004 without 0x800) and all-denied (0xfffff0c0)
        PDFSpec lowResPrint = { 6, "low-user", "low-owner", (int32_t)0xfffff0c4u, false, true, false, false, false, 61,
                                "Low Res Print R6", "Low Res Title" };
        check_pdf(lowResPrint, "r6-low-res-print-only", expect_r6);
        PDFSpec denied = { 6, "deny-user", "deny-owner", (int32_t)0xfffff0c0u, false, true, false, false, false, 62,
                           "All Denied R6", "Denied Title" };
        check_pdf(denied, "r6-all-denied", expect_r6);

        // R=6: accessibility-only (0x200 set, copy 0x010 and print 0x004 clear)
        PDFSpec a11yOnly = { 6, "a11y-user", "a11y-owner", (int32_t)0xfffff2c0u, false, true, false, false, false, 63,
                             "Accessibility Only R6", "A11y Title" };
        check_pdf(a11yOnly, "r6-accessibility-only", expect_r6);

        // R=6: identical user and owner passwords must grant owner permissions
        PDFSpec samePw = { 6, "same-secret", "same-secret", (int32_t)0xfffff0c0u, false, true, false, false, false, 64,
                           "Same Password R6", "Same PW Title" };
        if (expect_r6) {
            NSData *data = build_encrypted_pdf(samePw);
            PDFDocument *doc = [[[PDFDocument alloc] initWithData:data] autorelease];
            assert_true([doc unlockWithPassword:@"same-secret"], "same user/owner password unlock");
            assert_true([doc permissionsStatus] == kPDFDocumentPermissionsOwner,
                        "same user/owner password must report owner status");
            assert_true([doc allowsPrinting] && [doc allowsCopying],
                        "same user/owner password must grant full owner permissions");
            printf("PASS [r6-same-user-owner-pw]\n");
        } else {
            check_pdf(samePw, "r6-same-user-owner-pw", false);
        }

        // R=6: /Perms integrity checks (missing, tampered /P, tampered EncryptMetadata)
        if (expect_r6) {
            PDFSpec missingPerms = { 6, "mp-user", "mp-owner", (int32_t)0xfffff0d4u, false, true, true, false, false, 65,
                                     "Missing Perms", "MP Title" };
            check_pdf_rejected(missingPerms, "r6-missing-perms");

            PDFSpec badP = { 6, "bp-user", "bp-owner", (int32_t)0xfffff0d4u, false, true, false, true, false, 66,
                             "Tampered P", "BP Title" };
            check_pdf_rejected(badP, "r6-tampered-perms-p");

            PDFSpec badMeta = { 6, "bm-user", "bm-owner", (int32_t)0xfffff0d4u, false, true, false, false, true, 67,
                                "Tampered Meta", "BM Title" };
            check_pdf_rejected(badMeta, "r6-tampered-perms-meta");
        }

        // R=5 regression check
        PDFSpec r5 = { 5, "r5-user", "r5-owner", (int32_t)0xfffff0d4u, false, true, false, false, false, 70,
                       "Hello R5 World", "R5 Title" };
        check_pdf(r5, "r5-regression", expect_r6);

        printf("All PDF security tests passed (%s).\n", argv[1]);
    }
    return 0;
}
