// SFWebDevices - the devices that used Sofa (the TV's "Sofa auf dem iPhone" list): name, owner, when
// last seen. Remembered in the store, most recent first, at most a few dozen. A record only - who may
// is SFWebAccess's. Main thread.
#import "SFWebIdentity.h"

@interface SFWebDevice : NSObject
@property (nonatomic, readonly, copy) NSString *node, *name, *login;
@property (nonatomic, readonly) NSTimeInterval seen;   // epoch s
@end

@interface SFWebDevices : NSObject
+ (instancetype)shared;
- (NSArray *)devices;              // SFWebDevice, most recent first
- (void)saw:(SFWebPeer *)peer;     // a request of it now (written at most once a minute per device)
- (void)forget;                    // the list only
@end

extern NSString *const SFWebDevicesDidChangeNotification;
