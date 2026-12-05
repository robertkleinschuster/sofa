#import "SFIFormats.h"
#import <VideoToolbox/VideoToolbox.h>

@implementation SFIFormats

+ (NSArray *)preferred {
    static NSArray *list;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableArray *l = [NSMutableArray array];
        if (VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1)) [l addObject:@"av01"];
        if (VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)) [l addObject:@"hvc1"];
        [l addObjectsFromArray:@[@"avc1", @"mp4a"]];
        list = l;
    });
    return list;
}

@end
