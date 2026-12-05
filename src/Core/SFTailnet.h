// SFTailnet - what Sofa's web server needs to know about the tailnet (docs/api.md): who a client is
// (the tailnet knows every device and its owner: that is Sofa's access control), read from a status
// (ipnstate.Status) - Sofa's own node's (SFTailnetNode). The Mac's own Tailscale only for the old address
// (docs/api.md "Moving to Sofa's own node"): its MagicDNS name and certificate, and the status until the
// node is in. Of its CLI only the read-only `status` and `cert` are run: never anything that changes,
// stops or restarts the tunnel (on some machines Tailscale is the only way in). Blocking: background
// queues only.
#import "SFCore.h"
#include <sys/socket.h>

@interface SFTailnet : NSObject
+ (NSString *)cliPath;   // the tailscale CLI; nil = Tailscale is not installed
// A status (ipnstate.Status, as `tailscale status --json` prints it) read: @{certDomain (nil = HTTPS certificates are off for the tailnet), dnsName, ips,
// people: the logins owning untagged devices of this tailnet (this one included; devices shared in from
// another tailnet are none of its people), peers: every device this node sees by each of its addresses
// -> @{node (stable id), name (its MagicDNS name), login (its owner), tagged (@YES: belongs to no person),
// shared (@YES: shared in from another tailnet)}}; nil when Tailscale is missing, not running or not
// logged in.
+ (NSDictionary *)statusFromJSON:(NSDictionary *)json;
// The Mac's Tailscale's (`tailscale status --json`), read as above - the old address
+ (NSDictionary *)hostStatus;
// `tailscale cert` for `domain` into the two files (the key 0600). tailscaled answers with its
// cached certificate until it nears expiry; a new one takes a while (ACME, ~40 s measured).
+ (BOOL)fetchCertificateFor:(NSString *)domain cert:(NSString *)certPath key:(NSString *)keyPath error:(NSString **)why;
@end

// A tailnet address: 100.64.0.0/10 (also IPv4-mapped) or Tailscale's IPv6 range fd7a:115c:a1e0::/48.
BOOL SFIsTailnetAddress(const struct sockaddr *a);
BOOL SFIsLoopbackAddress(const struct sockaddr *a);
