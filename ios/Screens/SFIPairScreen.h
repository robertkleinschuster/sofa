// SFIPairScreen - pairing this device with the Sofa on the TV (docs/ios.md "Pairing"): the camera reads
// the TV's QR code (host + code), or the viewer types the Mac's short name and the code.
#import <UIKit/UIKit.h>
#import "SFIAccount.h"

@interface SFIPairScreen : UIViewController
- (void)pairWith:(SFIPairingLink *)link;
@end
