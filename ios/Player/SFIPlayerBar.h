// SFIPlayerBar - the playback above the tabs while another tab shows: the moving picture (the surface
// moves here, so Picture in Picture can start from any tab), title and channel, play/pause, close.
// A tap opens the player. On iOS 26 it is the tab bar's accessory (UITabAccessory); SFIRoot places it.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SFIPlayerBar : UIView
@property (nonatomic, copy, nullable) void (^onOpen)(void);
+ (CGFloat)height;   // as an own bar (before iOS 26)
@end

NS_ASSUME_NONNULL_END
