#import "SFWebAccess.h"
#import "SFWebDevices.h"
#import "SFSettings.h"

NSString *const SFWebAccessDidChangeNotification = @"SFWebAccessDidChangeNotification";
static NSString *const kUndecided = @"Sofa prüft gerade, wer zugreifen darf – gleich noch einmal versuchen.";

@implementation SFWebAccess

+ (instancetype)shared {
    static SFWebAccess *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [SFWebAccess new]; });
    return s;
}

- (NSString *)owner { return SFWebOwner(); }

- (void)chooseOwner:(NSString *)login {
    if (!login.length || [login isEqualToString:self.owner]) return;
    SFSetWebOwner(login);
    SFLog(@"web: access for the devices of %@ (chosen on the TV)", login);
    [[NSNotificationCenter defaultCenter] postNotificationName:SFWebAccessDidChangeNotification object:self];
}

- (void)check:(NSString *)address done:(void (^)(SFWebVerdict, SFWebPeer *, NSString *))done {
    SFMain(^{
        [[SFWebIdentity shared] lookup:address done:^(SFWebPeer *peer, SFWebLookup result) {
            [self decide:peer result:result done:done];
        }];
    });
}

- (void)decide:(SFWebPeer *)peer result:(SFWebLookup)result done:(void (^)(SFWebVerdict, SFWebPeer *, NSString *))done {
    if (result == SFWebLookupUnknown) { done(SFWebUndecided, nil, kUndecided); return; }
    if (!peer) { done(SFWebRefused, nil, @"Sofa kennt dieses Gerät nicht – es muss mit Tailscale im selben Netz sein."); return; }
    if (peer.tagged) { done(SFWebRefused, nil, [NSString stringWithFormat:@"„%@“ gehört keiner Person (ein Tailscale-Tag) – Sofa ist für persönliche Geräte.", peer.name]); return; }
    if (peer.shared) { done(SFWebRefused, nil, [NSString stringWithFormat:@"„%@“ ist aus einem anderen Tailnet geteilt – Sofa ist nur für die Geräte dieses Tailnets.", peer.name]); return; }
    NSString *owner = self.owner ?: [self settle];
    if (!owner) { done(SFWebRefused, nil, @"Am Fernseher festlegen, wessen Geräte Sofa benutzen dürfen: Einstellungen → Sofa auf dem iPhone."); return; }
    if (![peer.login isEqualToString:owner]) { done(SFWebRefused, nil, [NSString stringWithFormat:@"„%@“ gehört nicht %@ – Sofa ist nur für dessen Geräte.", peer.name, owner]); return; }
    [[SFWebDevices shared] saw:peer];
    done(SFWebAllowed, peer, nil);
}

// No owner yet: the tailnet's only person becomes it - once, kept from then on (the lookup above took
// the snapshot naming the people). Several people: the TV chooses.
- (NSString *)settle {
    NSArray *people = [SFWebIdentity shared].people;
    if (people.count != 1) return nil;
    SFSetWebOwner(people.firstObject);
    SFLog(@"web: access for the devices of %@ (the tailnet's only person)", people.firstObject);
    [[NSNotificationCenter defaultCenter] postNotificationName:SFWebAccessDidChangeNotification object:self];
    return people.firstObject;
}

@end
