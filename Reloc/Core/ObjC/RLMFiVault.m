#import "RLMFiVault.h"
#import <CommonCrypto/CommonCrypto.h>

#if __has_include("RLMFiVaultData.generated.h")
#import "RLMFiVaultData.generated.h"
#else
#define RL_MFI_VAULT_PRESENT 0
#endif

static NSError *RLVaultError(NSString *message) {
    return [NSError errorWithDomain:@"RLMFiVault"
                               code:-1
                           userInfo:@{NSLocalizedDescriptionKey: message}];
}

#if RL_MFI_VAULT_PRESENT

// HKDF-SHA256 (RFC 5869). Mirrors scripts/embed_mfi_vault.py hkdf() exactly.
static NSData *RLVaultHKDF(const uint8_t *ikm, size_t ikmLen,
                           const uint8_t *salt, size_t saltLen,
                           const uint8_t *info, size_t infoLen,
                           size_t length) {
    uint8_t prk[CC_SHA256_DIGEST_LENGTH];
    CCHmac(kCCHmacAlgSHA256, salt, saltLen, ikm, ikmLen, prk);

    NSMutableData *out = [NSMutableData dataWithCapacity:length];
    uint8_t t[CC_SHA256_DIGEST_LENGTH];
    size_t tLen = 0;
    uint8_t counter = 1;
    while (out.length < length) {
        CCHmacContext ctx;
        CCHmacInit(&ctx, kCCHmacAlgSHA256, prk, sizeof(prk));
        if (tLen) CCHmacUpdate(&ctx, t, tLen);
        CCHmacUpdate(&ctx, info, infoLen);
        CCHmacUpdate(&ctx, &counter, 1);
        CCHmacFinal(&ctx, t);
        tLen = CC_SHA256_DIGEST_LENGTH;
        [out appendBytes:t length:tLen];
        counter++;
    }
    return [out subdataWithRange:NSMakeRange(0, length)];
}

static BOOL RLConstantTimeEqual(const uint8_t *a, const uint8_t *b, size_t len) {
    uint8_t diff = 0;
    for (size_t i = 0; i < len; i++) diff |= (uint8_t)(a[i] ^ b[i]);
    return diff == 0;
}

#endif

@implementation RLMFiVault

+ (BOOL)isAvailable {
    return RL_MFI_VAULT_PRESENT ? YES : NO;
}

+ (nullable RLMFiSigner *)embeddedSignerWithError:(NSError * _Nullable * _Nullable)error {
#if !RL_MFI_VAULT_PRESENT
    if (error) *error = RLVaultError(@"No embedded MFi vault in this build");
    return nil;
#else
    // 1) Reconstruct the 64-byte master secret from the split segments + permutation.
    uint8_t secret[64];
    for (int i = 0; i < 64; i++) {
        uint8_t p = kRLVPerm[i];
        if (p >= 64) { if (error) *error = RLVaultError(@"Vault permutation out of range"); return nil; }
        secret[i] = (uint8_t)(kRLVSeg0[p] ^ kRLVSeg1[i] ^ kRLVSeg2[p]);
    }

    // 2) Brand context = HMAC-SHA256(brandSalt, runtime bundle identifier).
    NSString *bundleId = [[NSBundle mainBundle] bundleIdentifier] ?: @"";
    NSData *bundleIdData = [bundleId dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
    uint8_t bc[CC_SHA256_DIGEST_LENGTH];
    CCHmac(kCCHmacAlgSHA256, kRLVBrandSalt, sizeof(kRLVBrandSalt),
           bundleIdData.bytes, bundleIdData.length, bc);

    // 3) Derive encryption key, MAC key, and IV.
    NSData *encKey = RLVaultHKDF(secret, sizeof(secret), bc, sizeof(bc),
                                 (const uint8_t *)"reloc-mfi-enc-v1", 16, 32);
    NSData *macKey = RLVaultHKDF(secret, sizeof(secret), bc, sizeof(bc),
                                 (const uint8_t *)"reloc-mfi-mac-v1", 16, 32);
    NSData *iv = RLVaultHKDF(secret, sizeof(secret), bc, sizeof(bc),
                             (const uint8_t *)"reloc-mfi-iv-v1", 15, 16);
    memset(secret, 0, sizeof(secret));

    // 4) Verify the ciphertext HMAC (brand-bound via macKey). Fails for a rebranded fork.
    uint8_t tag[CC_SHA256_DIGEST_LENGTH];
    CCHmac(kCCHmacAlgSHA256, macKey.bytes, macKey.length, kRLVBlob, kRLVBlobLen, tag);
    if (!RLConstantTimeEqual(tag, kRLVTag, CC_SHA256_DIGEST_LENGTH)) {
        if (error) *error = RLVaultError(@"MFi vault integrity/brand check failed");
        return nil;
    }

    // 5) AES-256-CTR decrypt (big-endian counter, matches Python modes.CTR).
    NSMutableData *payload = [NSMutableData dataWithLength:kRLVBlobLen];
    CCCryptorRef cryptor = NULL;
    CCCryptorStatus st = CCCryptorCreateWithMode(kCCDecrypt, kCCModeCTR, kCCAlgorithmAES, ccNoPadding,
                                                 iv.bytes, encKey.bytes, encKey.length,
                                                 NULL, 0, 0, kCCModeOptionCTR_BE, &cryptor);
    if (st != kCCSuccess || !cryptor) {
        if (error) *error = RLVaultError(@"MFi vault cipher init failed");
        return nil;
    }
    size_t moved = 0, total = 0;
    st = CCCryptorUpdate(cryptor, kRLVBlob, kRLVBlobLen,
                         payload.mutableBytes, payload.length, &moved);
    total += moved;
    if (st == kCCSuccess) {
        st = CCCryptorFinal(cryptor, (uint8_t *)payload.mutableBytes + total,
                            payload.length - total, &moved);
        total += moved;
    }
    CCCryptorRelease(cryptor);
    if (st != kCCSuccess) {
        if (error) *error = RLVaultError(@"MFi vault decryption failed");
        return nil;
    }
    payload.length = total;

    // 6) Parse payload = certLen(4, BE) || cert || scalar(32).
    const uint8_t *p = payload.bytes;
    if (payload.length < 4) { if (error) *error = RLVaultError(@"Vault payload too short"); return nil; }
    uint32_t certLen = ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) |
                       ((uint32_t)p[2] << 8) | (uint32_t)p[3];
    if ((size_t)4 + certLen + 32 != payload.length) {
        if (error) *error = RLVaultError(@"Vault payload length mismatch");
        return nil;
    }
    NSData *cert = [payload subdataWithRange:NSMakeRange(4, certLen)];
    NSData *scalar = [payload subdataWithRange:NSMakeRange(4 + certLen, 32)];

    RLMFiSigner *signer = [[RLMFiSigner alloc] initWithCertificateData:cert rawP256Scalar:scalar error:error];
    // Best-effort wipe of the recovered plaintext payload.
    memset(payload.mutableBytes, 0, payload.length);
    return signer;
#endif
}

@end
