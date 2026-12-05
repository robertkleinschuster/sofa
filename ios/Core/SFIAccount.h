// SFIAccount - which Sofa this device is paired with: its host (full MagicDNS name:port) and the
// device token (docs/api.md "Finding Sofa and pairing"). The token lives in the Keychain (this device
// only, available after the first unlock: background playback reports with it), the host in defaults.
// Pairing: from the TV's QR link, or from the short name ("imac") through GET /discover.
// Foundation + Security only (Core layer).

#import "SFICompat.h"
#import "SFIAPI.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFIPairingLink : NSObject
@property (nonatomic, readonly) NSString *host;   // "<full name>:<port>"
@property (nonatomic, readonly) NSString *code;   // the 6-digit code
// the TV's QR link: https://.../sofa/pair#host=<host>&code=<code>; nil when it isn't one
+ (nullable instancetype)linkFromURL:(NSURL *)url;
@end

@interface SFIAccount : NSObject
+ (instancetype)shared;

@property (nonatomic, readonly, nullable) NSString *host;
@property (nonatomic, readonly) BOOL paired;
// the client of the paired Sofa (nil when not paired)
@property (nonatomic, readonly, nullable) SFIAPI *api;

// the full name for a short one ("imac" -> "imac.tailnet.ts.net:7443") via GET http://<short>:7443/discover
- (void)discover:(NSString *)shortName done:(void (^)(NSString *_Nullable host, NSError *_Nullable error))done;
// POST /pair with the code; on success the account is paired (token stored)
// name: what the TV's device list shows (the device's name)
- (void)pairWithHost:(NSString *)host code:(NSString *)code name:(NSString *)name done:(void (^)(NSError *_Nullable error))done;
// forget the pairing (the TV removed this device, or the viewer asked): POST /unpair when asked to
- (void)forgetTellingSofa:(BOOL)tell;

// what this app says about itself at pairing (client: {kind, app, version})
+ (NSDictionary *)clientInfo;
@end

extern NSNotificationName const SFIAccountChanged;   // paired or forgotten

NS_ASSUME_NONNULL_END
