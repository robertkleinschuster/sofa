#import "SFEncoderSlot.h"
#import "SFCore.h"

NSString *const SFWebTranscodeBusyMessage = @"Gerade wird schon ein Video für ein anderes Gerät umgewandelt – bitte später noch einmal versuchen.";

static __weak id<SFEncoderHolder> gHolder;   // guarded by the class

@implementation SFEncoderSlot

+ (BOOL)take:(id<SFEncoderHolder>)holder why:(NSString **)why {
    id<SFEncoderHolder> other = nil;
    @synchronized (self) {
        other = gHolder;
        if (other == holder) return YES;
        if (other && ![other isIdle] && ![other.holderDevice isEqualToString:holder.holderDevice]) {
            SFLog(@"transcode: refused for stream %@ - stream %@ (another device) encodes", [holder.holderStream substringToIndex:6], [other.holderStream substringToIndex:6]);
            if (why) *why = SFWebTranscodeBusyMessage;
            return NO;
        }
        gHolder = holder;
    }
    if (other) {
        SFLog(@"transcode: stream %@ takes over the encoder from %@", [holder.holderStream substringToIndex:6], [other.holderStream substringToIndex:6]);
        [other close];
    }
    return YES;
}

+ (void)leave:(id<SFEncoderHolder>)holder {
    @synchronized (self) { if (gHolder == holder) gHolder = nil; }
}
@end
