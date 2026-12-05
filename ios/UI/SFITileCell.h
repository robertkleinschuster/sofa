// SFITileCell - one tile in the TV's styles (landscape, poster, circle, app, wide, button): the picture
// (or the tint with the title), progress, the badge (duration, LIVE, the TV's chip), title and subtitle
// below. The picture loads at the size it is shown (SFIImages).
#import <UIKit/UIKit.h>
#import "SFIModel.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFITileCell : UICollectionViewCell
@property (nonatomic, readonly, nullable) SFIItem *item;
// style: the shelf's; the item's own style wins
- (void)setItem:(SFIItem *)item style:(SFITileStyle)style;
// the caption's height below the picture (0 for app and button tiles)
+ (CGFloat)textHeight;
// a duration as the TV writes it (1:02:03, 4:05)
+ (NSString *)clock:(double)seconds;
@end

NS_ASSUME_NONNULL_END
