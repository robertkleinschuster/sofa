// SFIPageBackground - a page's ground as the TV's (src/Framework/SFLayers.m SFGradientBackground): the
// theme's backgroundTop at the top running into its background by 70 % of the height. It stays put
// behind the content (a collection view's backgroundView), as the TV's screen does behind its rows.
#import <UIKit/UIKit.h>
#import "SFITheme.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFIPageBackground : UIView
@property (nonatomic, strong) SFITheme *theme;
@end

NS_ASSUME_NONNULL_END
