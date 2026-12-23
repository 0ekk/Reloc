# Encrypt the bundled MFi credentials (remove plaintext key from the IPA)

## Problem

The IPA shipped `MFi/certificate.p7b` and `MFi/identity.pk8` as plaintext bundle resources.
Anyone could unzip the IPA and read the P-256 private key. (This is how the iReloc fork obtained
the credentials.)

## Security ceiling (stated honestly)

The app must use the private key at runtime, so the decryption key must also live in the app.
This cannot be made secret; it only raises extraction from "unzip and read a file" to "reverse
engineer the binary and reproduce the key derivation". That is the same ceiling iReloc hit.

## Design

Build-time encryption into the binary, in-memory decryption at runtime, no plaintext on disk.

- Payload: `P = certLen(4, big-endian) || cert.p7b || scalar(32)` (raw P-256 private scalar).
- Master secret `S` (64 random bytes) is stored split, never as one array:
  `S[i] = seg0[perm[i]] ^ seg1[i] ^ seg2[perm[i]]`, where `perm` is a permutation of 0..63.
- Brand binding: `BC = HMAC-SHA256(key=brandSalt, msg=runtimeBundleIdentifier)`. `brandSalt` is
  embedded; the bundle id is read at runtime, so a rebranded fork (different bundle id) derives a
  different BC and decryption fails.
- Keys via HKDF-SHA256(ikm=S, salt=BC): `encKey` (info "reloc-mfi-enc-v1", 32),
  `macKey` ("reloc-mfi-mac-v1", 32), `iv` ("reloc-mfi-iv-v1", 16).
- `blob = AES-256-CTR(encKey, iv, P)`; `tag = HMAC-SHA256(macKey, blob)` (encrypt-then-MAC).
- Generated file `Reloc/Core/ObjC/RLMFiVaultData.generated.h` holds `perm, seg0, seg1, seg2,
  brandSalt, tag, blob` as byte arrays. It is gitignored; `RLMFiVault.m` uses `#if __has_include`
  so a clone without it still builds (no credentials, `loadBundledMFiSigner` returns nil).

## Anti-tamper: detect-and-log only (never block)

Reloc runs under LiveContainer, which legitimately loads the guest into a host process and injects
dylibs. Fatal dylib-injection detection or Mach-O sealing would refuse to run there. So
`RLIntegrityGuard` only inspects loaded images for suspicious injected dylibs and records a
`integrity_scan` protocol-log event. It never blocks decryption or app launch.

## Signatures

- Python `scripts/embed_mfi_vault.py`: `build_vault(cert: bytes, scalar: bytes, bundle_id: str) -> dict`,
  `decode_vault(v: dict, bundle_id: str) -> bytes`, `emit_header(v: dict) -> str`; `--selftest`.
- ObjC `RLMFiVault`: `+ (nullable RLMFiSigner *)embeddedSignerWithError:(NSError **)error;`
- ObjC `RLMFiSigner`: add
  `- (nullable instancetype)initWithCertificateData:(NSData *)pkcs7 rawP256Scalar:(NSData *)scalar error:(NSError **)error;`
  (existing `initWithCertificateData:privateKeyData:` refactored to share the cert+scalar core).
- ObjC `RLIntegrityGuard`: `+ (NSString *)scanSummary;` (log-only).
- Swift `CredentialStore.loadBundledMFiSigner()` -> calls `RLMFiVault.embeddedSigner()`.

## Impact

- `project.yml`: drop the `Reloc/Resources/MFi` resource folder.
- `codemagic.yaml`: replace the plaintext-decode step with an embed step that runs the Python
  script (needs `pip3 install cryptography`), before `xcodegen generate`.
- `.gitignore`: ignore `RLMFiVaultData.generated.h`.

## Implementation record

- 2026-12-24: implemented the encrypted vault end to end.
  - `scripts/embed_mfi_vault.py` (build-time encryptor + `--selftest`): the self-test passes
    (round-trip, brand-binding rejects a wrong bundle id, tamper-detect rejects a flipped bit).
  - `RLMFiVault.{h,m}` runtime decoder (CommonCrypto: HKDF-SHA256, AES-256-CTR big-endian, HMAC
    constant-time compare) mirrors the Python `decode_vault` step for step.
  - `RLMFiSigner` gained `initWithCertificateData:rawP256Scalar:error:`; the PKCS#8 init now shares
    the cert+scalar core `rl_setupWithCertificateData:scalar:error:`.
  - `RLIntegrityGuard.{h,m}`: log-only dyld image scan; `RelocViewModel.init` emits one
    `integrity_scan` protocol event on launch.
  - `CredentialStore.loadBundledMFiSigner()` now returns `RLMFiVault.embeddedSigner()`.
  - `project.yml` drops the `Reloc/Resources/MFi` resource; `codemagic.yaml` runs the embed script
    (`pip3 install cryptography`) before `xcodegen generate`; `.gitignore` ignores the generated header.
- Verification: Python self-test green. ObjC/Swift not compiled locally (no Xcode on Linux); pending a
  Codemagic build + device check that MFi signing still works and the tab/app behave normally under
  LiveContainer.

