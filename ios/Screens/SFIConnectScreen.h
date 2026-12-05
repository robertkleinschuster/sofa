// SFIConnectScreen - finding Sofa (docs/ios.md "Connecting"): the viewer types the Mac's name, or the
// install page's link brings the host. No code: Sofa decides by this device's tailnet identity. When Sofa
// said no, the screen shows why (SFIConnection.refusal) and offers to ask again.
#import <UIKit/UIKit.h>
#import "SFIConnection.h"

@interface SFIConnectScreen : UIViewController
- (void)connectTo:(NSString *)host;
- (void)showRefusal;   // SFIConnection.refusal changed
@end
