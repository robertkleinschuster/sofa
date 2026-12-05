// SFWebAccess - who may use Sofa from another device (docs/api.md "Access"). No pairing, no tokens:
// Sofa answers only in the tailnet, and the tailnet knows every client - its device and its owner
// (SFTailnet whois). Sofa admits the untagged devices of one person, the owner: the one chosen on the
// TV (Einstellungen -> Sofa auf dem iPhone), else the tailnet's only person. Removing a device is done
// in Tailscale's admin. The devices that used Sofa are remembered for the TV's list.
#import "SFModel.h"

extern NSString *const SFWebAccessDidChangeNotification;   // owner, people or devices changed (main thread)

@interface SFWebPeer : NSObject
@property (nonatomic, readonly, copy) NSString *node;    // Tailscale's stable id: the device's identity at Sofa
@property (nonatomic, readonly, copy) NSString *name;    // its MagicDNS name ("iphone182")
@property (nonatomic, readonly, copy) NSString *login;   // its owner
@property (nonatomic, readonly) NSTimeInterval seen;     // epoch s, last request (the TV's list)
@end

@interface SFWebAccess : NSObject
+ (instancetype)shared;
// Who the client at `address` is and whether it may: done (main thread) with the peer, or nil and a
// refusal for the person (German). Asks Tailscale once per address and a few minutes. Any thread.
- (void)identify:(NSString *)address done:(void (^)(SFWebPeer *peer, NSString *refusal))done;
@property (nonatomic, readonly, copy) NSString *owner;    // whose devices may; nil = not settled (several people, none chosen)
@property (nonatomic, readonly, copy) NSArray *people;    // the tailnet's people (logins); from the last status
@property (nonatomic, readonly) BOOL ownerChosen;          // chosen on the TV (else: the only person)
- (void)chooseOwner:(NSString *)login;                    // main thread; nil = back to the only person
- (void)refresh;                                          // the people again (main thread; answers later)
- (NSArray *)devices;                                     // SFWebPeer, most recent first. Main thread.
- (void)forgetDevices;                                    // the TV's list only
@end
