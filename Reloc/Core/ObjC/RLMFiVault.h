#import <Foundation/Foundation.h>
#import "RLMFiSigner.h"

NS_ASSUME_NONNULL_BEGIN

/// Decrypts the brand-bound, key-split AES-256-CTR + HMAC-SHA256 MFi vault that is compiled into the
/// binary by scripts/embed_mfi_vault.py, and builds an RLMFiSigner entirely in memory (no plaintext
/// ever touches disk). See docs/plans/2026-12-24-mfi-encrypted-vault.md.
@interface RLMFiVault : NSObject

/// YES when a vault was embedded at build time (RLMFiVaultData.generated.h present).
+ (BOOL)isAvailable;

/// Reconstructs the signer from the embedded vault, bound to this app's bundle identifier.
/// Returns nil (with error) when no vault is embedded, the brand binding does not match, the HMAC
/// fails, or the recovered identity is invalid.
+ (nullable RLMFiSigner *)embeddedSignerWithError:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
