// SFIConnection - which Sofa this app talks to (docs/ios.md "Connecting"): its host, the full MagicDNS
// name and port, kept in defaults. There is no code and no token: Sofa lets a device in by its tailnet
// identity (docs/api.md "Access"), so connecting is finding Sofa and asking GET /hello whether this
// device may. Where from: the install page's "Sofa öffnen" link (sofa://connect), or the Mac's short
// name ("imac") through GET /discover.
// Foundation only (Core layer).

#import "SFICompat.h"
#import "SFIAPI.h"

NS_ASSUME_NONNULL_BEGIN

// the install page's link: sofa://connect?host=<full name>&port=<port>
@interface SFIConnectLink : NSObject
@property (nonatomic, readonly) NSString *host;   // "<full name>:<port>"
+ (nullable instancetype)linkFromURL:(NSURL *)url;   // nil when it isn't one
@end

@interface SFIConnection : NSObject
+ (instancetype)shared;

@property (nonatomic, readonly, nullable) NSString *host;
// the client of this Sofa (nil before connecting)
@property (nonatomic, readonly, nullable) SFIAPI *api;
// Sofa said no (the hello's refusal, or a not_allowed answer): why, in Sofa's words (German); the app
// shows it on the connect screen until a hello says yes
@property (nonatomic, readonly, nullable) NSString *refusal;
// connected and allowed: the app shows Sofa
@property (nonatomic, readonly) BOOL usable;

// the full name for a short one ("imac" -> "imac.tailnet.ts.net:443") via GET http://<short>:7443/discover
- (void)discover:(NSString *)shortName done:(void (^)(NSString *_Nullable host, NSError *_Nullable error))done;
// GET /hello at host: allowed -> this is the Sofa now; refused -> an error with the refusal (also kept)
- (void)connectTo:(NSString *)host done:(void (^)(NSError *_Nullable error))done;
// ask the current Sofa again (the app came to the front, the viewer tapped "Erneut versuchen"); a network
// error changes nothing - only Sofa's answer does
- (void)check:(nullable void (^)(NSError *_Nullable error))done;
// an answer of any request: a not_allowed one means this device may not anymore (refusal set); YES then
- (BOOL)noteRefusal:(nullable NSError *)error;
// forget this Sofa (the viewer wants another Mac); Sofa itself keeps nothing to undo
- (void)forget;
@end

extern NSNotificationName const SFIConnectionChanged;   // host, refusal or usable changed

NS_ASSUME_NONNULL_END
