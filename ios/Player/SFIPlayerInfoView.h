// SFIPlayerInfoView - below the picture in the player (portrait): the channel (its picture and name; a
// tap opens its page), the title, "Endet um" / Live / "Auf dem iPhone", the actions as Apple's TV app
// lays them out - Fernseher (continue on the TV), the channel or show, Mehr (the item's options, the
// TV's menu) - and the description. It reads the one playback (SFIPlayback); the screen decides
// what the actions do.
#import <UIKit/UIKit.h>
#import "SFIModel.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFIPlayerInfoView : UIScrollView
@property (nonatomic, copy, nullable) void (^onToTV)(void);
@property (nonatomic, copy, nullable) void (^onShow)(SFIItem *item);                  // the channel's / show's page
@property (nonatomic, copy, nullable) UIMenu *_Nullable (^menu)(SFIItem *item);         // Mehr
- (void)update;           // the item or its state changed
- (void)updateMeta;       // the time moved on ("Endet um")
@end

NS_ASSUME_NONNULL_END
