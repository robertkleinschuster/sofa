// SFITvRemoteView - the TV's remote on the phone (feature tv-remote; the 7-button Apple Remote the TV is
// made for): a click pad - tap an edge for an arrow, the middle for OK, or swipe across it - with MENU,
// Play/Pause and the volume below. Holding OK is the TV's "OK halten" (options), holding MENU its quick
// menu; the line below says so (no hidden gestures). Every press is felt (haptics) and sent as it
// happens (`onKey` with the API's key name).
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SFITvRemoteView : UIView
@property (nonatomic, copy, nullable) void (^onKey)(NSString *key);
- (CGFloat)heightForWidth:(CGFloat)width;
@end

NS_ASSUME_NONNULL_END
