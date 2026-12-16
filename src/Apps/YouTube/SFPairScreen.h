// "Mit Handy verbinden" (an SFGuideScreen): the TV code for the YouTube app (Lounge), renewed
// shortly before it expires, and the connected phones. OK: the connection menu. Menu = back.
#import "SFGuideScreen.h"

@interface SFPairScreen : SFGuideScreen
+ (void)showConnectionMenuOn:(SFNavigator *)nav;   // phone settings (pause, share, connect, disconnect)
@end
