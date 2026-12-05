// SFWebIdentity - who is behind a client's address (docs/api.md "Access"): the tailnet knows every
// device and its owner. One snapshot of the tailnet's status - Sofa's node's (SFTailnetNode; the Mac's
// `tailscale status` until the node is in), read by SFTailnet - answers for every address and
// names the tailnet's people. Kept a few minutes; an address the snapshot doesn't know asks for a fresh
// one (a device that just joined) - but not more than every few seconds, and never two at a time: every
// request waits for the one running. No snapshot (Tailscale not answering) is no answer - never a no.
// A dev instance (tests) has fixed identities instead: SOFA_WEB_TEST_PEERS, SOFA_WEB_TEST_PEOPLE; or
// none, Tailscale not answering: SOFA_WEB_TEST_TAILSCALE_DOWN.
#import "SFModel.h"

typedef NS_ENUM(NSInteger, SFWebLookup) {
    SFWebLookupFound,     // a device of the tailnet
    SFWebLookupNone,      // a fresh snapshot knows no device there
    SFWebLookupUnknown,   // no snapshot: Tailscale didn't answer
};

@interface SFWebPeer : NSObject
@property (nonatomic, readonly, copy) NSString *node;    // Tailscale's stable id: the device's identity at Sofa
@property (nonatomic, readonly, copy) NSString *name;    // its MagicDNS name ("iphone182")
@property (nonatomic, readonly, copy) NSString *login;   // its owner
@property (nonatomic, readonly) BOOL tagged;             // a tagged device belongs to no person
@property (nonatomic, readonly) BOOL shared;             // shared in from another tailnet
+ (instancetype)fromJSON:(NSDictionary *)j;
@end

@interface SFWebIdentity : NSObject
+ (instancetype)shared;
// done on the main thread
- (void)lookup:(NSString *)address done:(void (^)(SFWebPeer *peer, SFWebLookup result))done;
// The tailnet's people (logins owning untagged devices of it) of the last snapshot; nil = none yet.
// Main thread.
@property (nonatomic, readonly, copy) NSArray *people;
// a fresh snapshot (the TV's access screen); done on the main thread, YES when it came
- (void)refresh:(void (^)(BOOL ok))done;
@end

extern NSString *const SFWebIdentityDidChangeNotification;   // the people changed (main thread)
