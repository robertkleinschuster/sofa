// SFIConnection - which Sofa this app talks to (docs/ios.md "Connecting"): its host, the full MagicDNS
// name and port, kept in defaults. There is no code and no token: Sofa lets a device in by its tailnet
// identity (docs/api.md "Access"), so connecting is finding Sofa and asking GET /hello whether this
// device may (SFIHello). Where from: the install page's "Sofa öffnen" link (sofa://connect), or the
// Mac's short name ("imac") through GET /discover. Only tailnet names (".ts.net": Sofa's certificate is
// for its MagicDNS name) are accepted.
// A Sofa that moved (its own tailnet node, docs/api.md "Moving to Sofa's own node") names its new address
// in hello: the app connects there by itself and keeps it once that hello says allowed.
// The Sofa in use changes only when the new one's hello says allowed; a refusal changes the state only
// for the Sofa in use; an answer that decides nothing (503 not_ready, the network) changes nothing and is
// asked again (SFIBackoff) while the app is in front.
// Foundation only (Core layer).

#import "SFICompat.h"
#import "SFIAPI.h"

NS_ASSUME_NONNULL_BEGIN

// a host Sofa can be at: "<name>.ts.net:<port>" (a tailnet's MagicDNS name)
BOOL SFITailnetHost(NSString *_Nullable host);
// the Mac's own name in a host: "imac" of "imac.tailnet.ts.net:443"
NSString *SFIShortName(NSString *host);

// the install page's link: sofa://connect?host=<full name>&port=<port>
@interface SFIConnectLink : NSObject
@property (nonatomic, readonly, nullable) NSString *host;      // "<full name>:<port>"; nil when unusable
@property (nonatomic, readonly, nullable) NSString *problem;   // why it is unusable (German)
+ (nullable instancetype)linkFromURL:(NSURL *)url;             // nil when it isn't a sofa://connect link
@end

@interface SFIConnection : NSObject
+ (instancetype)shared;

@property (nonatomic, readonly, nullable) NSString *host;
// the client of this Sofa (nil before connecting)
@property (nonatomic, readonly, nullable) SFIAPI *api;
// Sofa said no (the hello's refusal, or a not_allowed answer): why, in Sofa's words (German); the app
// shows it on the connect screen until a hello says yes
@property (nonatomic, readonly, nullable) NSString *refusal;
// what the Sofa in use offers (its last allowed hello's features); empty before
@property (nonatomic, readonly) NSArray *features;
- (BOOL)offers:(NSString *)feature;
// connected and allowed: the app shows Sofa
@property (nonatomic, readonly) BOOL usable;
// the app is in front: undecided answers are asked again only then (YES at start)
@property (nonatomic) BOOL active;

// the full name for a short one ("sofa" -> "sofa.tailnet.ts.net:443") via GET http://<short>/discover
// (port 80; a Sofa from before its own node: port 7443)
- (void)discover:(NSString *)shortName done:(void (^)(NSString *_Nullable host, NSError *_Nullable error))done;
// GET /hello at host. Allowed: it is the Sofa in use now, done(nil). Refused: done(the refusal); the
// state takes it only when no Sofa is in use (a Sofa in use stays). While Sofa says not_ready, `waiting`
// is called and it asks again (backoff, while active). A later connect or `forget` drops this one.
- (void)connectTo:(NSString *)host waiting:(nullable void (^)(void))waiting done:(void (^)(NSError *_Nullable error))done;
// ask the current Sofa again (the app came to the front); only a decision changes the state, an
// undecided answer is asked again
- (void)check:(nullable void (^)(NSError *_Nullable error))done;
// an answer of any request: a not_allowed one means this device may not anymore (refusal set); YES then.
// not_ready and network errors decide nothing: NO, the state stays
- (BOOL)noteRefusal:(nullable NSError *)error;
// forget this Sofa (the viewer wants another Mac); Sofa itself keeps nothing to undo
- (void)forget;
@end

extern NSNotificationName const SFIConnectionChanged;   // host, refusal or usable changed

NS_ASSUME_NONNULL_END
