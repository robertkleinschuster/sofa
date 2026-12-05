// Shared by SFWebServer.m (dispatch, names, security headers), SFWebServer+Node.m (Sofa's own tailnet
// node: its listeners and certificate), SFWebServer+OldAddress.m (the Mac's own tailnet address, kept
// while clients move to the node) and SFWebServer+API.m (the JSON routes).
#import "SFWebServer.h"
#import "SFLocalHTTP.h"
#import "SFWebAccess.h"
#import "SFTLS.h"

// An answer from any queue (the exchange's calls go to its server queue)
void SFWebReply(SFHTTPExchange *x, NSInteger status, id object);

// Where a request came in: Sofa's node (its own name, ports 443/80), or the old address (the Mac's
// name: 7443, and 443/80 through SofaPorts) - docs/api.md "Moving to Sofa's own node".
typedef NS_ENUM(NSInteger, SFWebVia) {
    SFWebViaNode,
    SFWebViaOld,
};

// A Sofa address: the full MagicDNS name (the certificate's) and the HTTPS port; links leave out 443.
@interface SFWebAddress : NSObject
@property (nonatomic, readonly, copy) NSString *fullName, *shortName;
@property (nonatomic, readonly) uint16_t port;
+ (instancetype)name:(NSString *)fullName short:(NSString *)shortName port:(uint16_t)port;
- (NSString *)origin;     // https://<full name>[:port]
- (NSString *)hostPort;   // <full name>:<port> - what the iOS app keeps
@end

@interface SFWebServer ()
@property (nonatomic, readonly) dispatch_queue_t queue;   // every listener's handler runs here
@property (nonatomic) BOOL devLoopback;                   // a dev instance: also loopback to loopback (old address)
@property (nonatomic, copy) NSString *devCert, *devKey;   // a dev instance's own certificate (no tailnet's)
// Set on the main thread, read anywhere. The node's address once it serves with its certificate; the
// old one once the Mac's Tailscale named it (nil without it, and once the old address is dropped).
@property (atomic, strong) SFWebAddress *nodeAddress, *oldAddress;
@property (atomic, copy) NSString *nodeProblem, *oldProblem;
// A device of the owner reached Sofa through the node: the tailnet lets them in there. From then on
// everything names the node (stored: SFStore web.node.proven).
@property (atomic, readonly) BOOL nodeProven;
- (void)noteProvenBy:(NSString *)device;
// The node's side (main thread): its listeners, the generation they belong to, its certificate
@property (nonatomic, strong) NSArray *nodeServers;
@property (nonatomic) NSUInteger nodeGeneration;
@property (nonatomic, strong) SFTLS *nodeTLS;
@property (nonatomic) BOOL nodeCertBusy;
// The old address's side (main thread): 7443 and the standard ports SofaPorts hands over, its certificate
@property (nonatomic, strong) SFLocalHTTP *oldServer;
@property (nonatomic, strong) NSArray *oldStandard;
@property (nonatomic, strong) SFTLS *oldTLS;
- (void)handle:(SFHTTPExchange *)x via:(SFWebVia)via;
- (void)statusChanged;   // main thread: names or problems changed
// The address a client is to use: the node once proven (or when it is the only one), else the old one.
- (SFWebAddress *)currentAddress;
@end

@interface SFWebServer (Node)
- (void)startNode;   // main thread, once
@end

@interface SFWebServer (OldAddress)
- (void)startOldAddress;   // main thread, once
// A request on the old address: when the node is proven, the install page is sent there (308) and the
// device using the old address is logged (hourly). YES = answered.
- (BOOL)oldAddressRequest:(SFHTTPExchange *)x;
- (void)noteOldAddressUsedBy:(NSString *)device;
@end

@interface SFWebServer (API)
// Main thread. `verdict`: SFWebAccess's for the client - allowed (`peer`: the device as the tailnet
// names it), refused (403 not_allowed; `text` why) or undecided (503 not_ready; `text`). /hello answers
// allowed and refused itself.
// `address`: where the client is to use Sofa (hello's `address`, info's `host`).
- (void)api:(SFHTTPExchange *)x parts:(NSArray *)parts address:(SFWebAddress *)address verdict:(SFWebVerdict)verdict
       peer:(SFWebPeer *)peer text:(NSString *)text;
@end
