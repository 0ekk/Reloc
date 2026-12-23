#import "RLIntegrityGuard.h"
#import <mach-o/dyld.h>

@implementation RLIntegrityGuard

+ (NSString *)scanSummary {
    uint32_t count = _dyld_image_count();
    NSMutableArray<NSString *> *suspicious = [NSMutableArray array];
    for (uint32_t i = 0; i < count; i++) {
        const char *cname = _dyld_get_image_name(i);
        if (!cname) continue;
        NSString *path = [NSString stringWithUTF8String:cname];
        if (path.length == 0) continue;
        // System libraries, caches, and the app bundle itself are expected.
        if ([path hasPrefix:@"/usr/lib/"] ||
            [path hasPrefix:@"/System/"] ||
            [path hasPrefix:@"/Developer/"] ||
            [path hasPrefix:@"/Library/Caches/com.apple.dyld"] ||
            [path containsString:@".app/"] ||
            [path containsString:@"/Frameworks/"]) {
            continue;
        }
        [suspicious addObject:path];
    }
    NSDictionary *summary = @{@"event": @"integrity_scan",
                              @"image_count": @(count),
                              @"suspicious": suspicious};
    NSData *json = [NSJSONSerialization dataWithJSONObject:summary options:0 error:NULL];
    if (json) {
        NSString *s = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
        if (s) return s;
    }
    return @"{\"event\":\"integrity_scan\",\"error\":\"serialize_failed\"}";
}

@end
