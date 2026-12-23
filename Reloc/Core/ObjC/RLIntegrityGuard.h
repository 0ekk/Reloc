#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Inspects the loaded Mach-O images for dylibs injected from non-system, non-app locations and
/// reports a summary for the protocol log. Detect-and-log only: it NEVER blocks decryption or app
/// launch, because Reloc runs under LiveContainer, which legitimately injects dylibs.
@interface RLIntegrityGuard : NSObject

/// A JSON summary: {"event":"integrity_scan","image_count":N,"suspicious":[...paths]}.
+ (NSString *)scanSummary;

@end

NS_ASSUME_NONNULL_END
