// SFIGlow - a playing item's picture as the light behind a now-playing screen (as Apple's Music and TV
// apps do): blurred, dimmed and running out into the page's ground towards the bottom. A new picture
// crossfades in once it is loaded; nothing shows before (no grey box, no jump).
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SFIGlow : UIView
- (void)showPicture:(nullable NSString *)path;   // an /img/ path of the API; nil: none
@end

NS_ASSUME_NONNULL_END
