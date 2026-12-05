// SFWebAccess - who may use Sofa from another device (docs/api.md "Access"). No pairing, no tokens:
// Sofa answers only in the tailnet, and the tailnet knows every client (SFWebIdentity). Sofa admits the
// untagged devices of one person, the owner. The owner is settled once and kept: the tailnet's only
// person the first time Sofa sees the tailnet, or whoever is chosen on the TV (Einstellungen -> Sofa auf
// dem iPhone) - never changed by who happens to be in the tailnet later. Removing a device is done in
// Tailscale's admin.
//
// Three answers: allowed, refused (with why, for the person), or undecided - Sofa can't tell yet
// (Tailscale not answering, the owner to be settled from a status not yet taken). Undecided is no "no":
// the API answers 503 not_ready and the app asks again.
#import "SFWebIdentity.h"

typedef NS_ENUM(NSInteger, SFWebVerdict) {
    SFWebAllowed,
    SFWebRefused,
    SFWebUndecided,
};

@interface SFWebAccess : NSObject
+ (instancetype)shared;
// The client at `address`: done (main thread) with the verdict, the peer (allowed), the text for the
// person (refused, undecided; German). Any thread.
- (void)check:(NSString *)address done:(void (^)(SFWebVerdict verdict, SFWebPeer *peer, NSString *text))done;
@property (nonatomic, readonly, copy) NSString *owner;   // whose devices may; nil = not settled yet
- (void)chooseOwner:(NSString *)login;                   // main thread (the TV's choice)
@end

extern NSString *const SFWebAccessDidChangeNotification;   // the owner changed (main thread)
