// SFEncoderSlot - one video-encoding session at a time across the web API's devices (docs/streaming.md
// "Encoders"): this Mac encodes one stream in real time with room for the TV's own playback, not two. A
// segmented playback (SFWebTranscode) or a live one (SFLiveTranscode) that encodes takes the slot; another
// device's session is refused while the holder is in use, the same device's new one takes it over (the
// old one closes), an idle or closed holder gives way. Any thread.
#import <Foundation/Foundation.h>

extern NSString *const SFWebTranscodeBusyMessage;   // the viewer's message when another device's playback encodes

@protocol SFEncoderHolder <NSObject>
@property (nonatomic, readonly, copy) NSString *holderDevice, *holderStream;
- (BOOL)isIdle;   // closed, or nobody asked anything of it for a while
- (void)close;
@end

@interface SFEncoderSlot : NSObject
// YES: `holder` has the slot (a former holder of the same device, or an idle one, is closed); NO + *why
// (SFWebTranscodeBusyMessage) while another device's holder is in use
+ (BOOL)take:(id<SFEncoderHolder>)holder why:(NSString **)why;
+ (void)leave:(id<SFEncoderHolder>)holder;   // it closed
@end
