// SFWebServer - Sofa for the iOS app (docs/ios.md, docs/api.md): the HTTPS API, the media routes and
// the app's install page, over the tailnet only - on Sofa's own tailnet node (SFTailnetNode: "sofa",
// ports 443 and 80; +Node), and while clients move there also at the Mac's own address (+OldAddress).
// TLS with the tailnet's certificate for the MagicDNS name (SFTLS); plain HTTP on the same ports
// answers `discover` (the full name for the short one) and redirects everything else to https. The
// contract: api/openapi.yaml. Who may use the API is the tailnet's word (SFWebAccess: the owner's devices); the
// capability routes (/m/<stream>, signed /img) are handed out only inside allowed answers.
#import "SFCore.h"
#import "SFPlayerHost.h"

extern NSString *const SFWebServerStatusDidChangeNotification;   // address/problem changed (main thread)
// The API's version (docs/api.md "Versions"): /api/v<n>/ for min <= n <= version; additions within a
// version are announced as `features` in /api/hello, a breaking change is a new version.
extern const NSInteger SFWebAPIVersion, SFWebAPIMinVersion;

@interface SFWebServer : NSObject
+ (instancetype)shared;
// Main thread, once at launch: the real app always; a dev instance only with SOFA_WEB_PORT (the old
// address on that port; SOFA_WEB_LOOPBACK=1: also on 127.0.0.1) and/or SOFA_NODE=1 (a node of its own,
// SFTailnetNode) - SOFA_WEB_CERT + SOFA_WEB_KEY: its own certificate, SOFA_WEB_TEST_PEERS: who is behind
// which address (SFWebIdentity). `host`: the TV's player for "Auf dem Fernseher abspielen" (SFWebTV).
- (void)startWithHost:(id<SFPlayerHost>)host;
// Where clients are to use Sofa (the node, or the old address until a device came through the node)
@property (nonatomic, readonly) uint16_t port;
@property (nonatomic, readonly, copy) NSString *shortName;   // what to type ("sofa"); nil until known
@property (nonatomic, readonly, copy) NSString *fullName;    // the certificate's name
@property (nonatomic, readonly, copy) NSString *problem;     // why it can't be reached (German, for the TV); nil = fine
@property (nonatomic, readonly) BOOL standardPorts;          // on 443/80: "sofa/" in Safari
@property (nonatomic, readonly, copy) NSString *installURL;  // the install page: https://<full name>[:port]/; nil until known
@end
