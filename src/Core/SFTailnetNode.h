// SFTailnetNode - Sofa's own node in the tailnet (docs/api.md "Finding Sofa"): Tailscale in userspace
// inside Sofa (libtailscale, overlay port devel/libtailscale), with its own MagicDNS name ("sofa") and
// addresses, so Sofa serves on the standard ports 443 and 80 - "sofa/" in Safari - without root, without
// touching the Mac's own Tailscale, and without a helper. Outgoing traffic (sources, YouTube) never goes
// through it: the node only listens.
//
// The node is tagged (tag:sofa): it belongs to no person, its key doesn't expire, the tailnet policy
// decides who reaches it. It logs in with an auth key from ~/.config/sofa/authkey (removed once the
// node is in) or, without one, through the login link Tailscale hands out (logged, on the TV, in
// node.json). A key that is refused is tried again every 5 minutes (the policy may change); a new key
// file is used within a minute. Its state (keys, certificates) lives in <data>/node - one Sofa at a
// time (an flock), never shared with a dev instance. No log upload to Tailscale.
//
// What it gives Sofa: listeners on its ports (SFLocalHTTP startOnListener), its certificate
// (Let's Encrypt through the coordination server, renewed by the node), and the tailnet's status
// (every device it sees and its owner: SFTailnet, Sofa's access control).
//
// Dev instances: off unless SOFA_NODE=1 - with SOFA_NODE_CONTROL (a test control server's URL,
// tools/test-node), SOFA_NODE_NAME, SOFA_NODE_TAGS ("" = untagged), SOFA_NODE_KEY (the key file),
// SOFA_NODE_DIR (the state, e.g. to log the real node in before Sofa itself serves on it).
#import "SFCore.h"

extern NSString *const SFTailnetNodeDidChangeNotification;   // status or listeners changed (main thread)

@interface SFTailnetNode : NSObject
+ (instancetype)shared;
// Main thread, once at launch: starts the node (when enabled) and keeps it running.
- (void)start;
@property (nonatomic, readonly) BOOL enabled;
// The latest status (main thread): Tailscale's backend state ("NeedsLogin", "Running", ...), the full
// MagicDNS name, the certificate's name, addresses, tags, health warnings, the login link, an error.
@property (nonatomic, readonly, copy) NSString *state, *name, *certDomain, *authURL, *error;
@property (nonatomic, readonly, copy) NSArray *ips, *tags, *health;
@property (atomic, readonly) BOOL running;         // in the tailnet, with a name (any thread)
// Bumped whenever the node (re)starts: listeners of an earlier generation are gone.
@property (nonatomic, readonly) NSUInteger generation;
// Why Sofa isn't reachable through the node (German, for the TV); nil while running.
@property (nonatomic, readonly, copy) NSString *problem;

// Blocking (background queues). The status with every device it sees (ipnstate.Status, as
// `tailscale status --json` prints it); nil when the node isn't running.
- (NSDictionary *)statusJSON;
// A listener on the node's `port` (every address of it): done (main thread) with its descriptor for
// SFLocalHTTP, or -1 and why. Asynchronous: the node may be busy (a certificate being issued).
- (void)listen:(uint16_t)port done:(void (^)(int fd, NSString *why))done;
// The certificate for `domain` (certDomain) into the two files (key 0600; written beside, then moved).
// A first one takes a while (ACME through the coordination server); the node keeps and renews it.
- (BOOL)fetchCertificateFor:(NSString *)domain cert:(NSString *)certPath key:(NSString *)keyPath error:(NSString **)why;
@end

// An acceptor for a node listener (SFHTTPAcceptor): admits tailnet addresses only.
int SFTailnetNodeAccept(int listener, NSString *__autoreleasing *peer, BOOL *gone);
