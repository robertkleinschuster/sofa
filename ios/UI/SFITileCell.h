// SFITileCell - one tile in the TV's styles (src/Framework/SFTile.m), drawn through the page's theme:
// landscape, poster and circle pictures with the title (and a line) below; app tiles with the app's logo
// fitted on its tint (else its wordmark); wide tiles with the title in the picture; buttons as pills.
// On the picture as on the TV: the badge top left (LIVE, DRM, NEU), the duration bottom right, the TV's
// download chip bottom left, the progress (watched, or how far a live programme has run). A touch shows
// the TV's focus frame in the theme's focus colour. Pictures load at the size they are shown (SFIImages).
#import <UIKit/UIKit.h>
#import "SFIModel.h"
#import "SFITheme.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFITileCell : UICollectionViewCell
@property (nonatomic, readonly, nullable) SFIItem *item;
// style: the shelf's (an item's own style wins); theme: the page's
- (void)setItem:(SFIItem *)item style:(SFITileStyle)style theme:(SFITheme *)theme;
// the caption's height below a style's picture (0: app, wide and button tiles carry their text inside)
+ (CGFloat)captionHeight:(SFITileStyle)style theme:(SFITheme *)theme;
@end

NS_ASSUME_NONNULL_END
