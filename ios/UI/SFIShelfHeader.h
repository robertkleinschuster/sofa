// SFIShelfHeader - a shelf's title above its tiles, as the TV's row title: the theme's bold face and
// text colour, in capitals where the theme writes headers so (SFITheme headerText:)
#import <UIKit/UIKit.h>
#import "SFITheme.h"

@interface SFIShelfHeader : UICollectionReusableView
- (void)setText:(NSString *)text theme:(SFITheme *)theme;
+ (CGFloat)heightFor:(SFITheme *)theme;   // one line and the space to the tiles
@end
