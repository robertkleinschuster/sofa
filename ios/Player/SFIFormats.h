// SFIFormats - the codecs this device plays, for POST /play's `formats` (docs/api.md "Playing:
// formats"): Apple's HLS codecs, the ones decoded in hardware, best first - AV1 where the chip has a
// decoder (A17 Pro / M3 and later), HEVC, H.264, and AAC.
#import <Foundation/Foundation.h>

@interface SFIFormats : NSObject
+ (NSArray *)preferred;
@end
