// SFIAPI - the client of Sofa's web API (docs/api.md, api/openapi.yaml): JSON requests to
// https://<host>/api/v1/..., the device's bearer token, and the API's errors ({error, code}) as NSErrors.
// Foundation only (Core layer): builds for iOS and for the Mac's unit tests.

#import "SFICompat.h"

NS_ASSUME_NONNULL_BEGIN

extern NSErrorDomain const SFIErrorDomain;
extern NSString *const SFIErrorCodeKey;     // userInfo: the API's machine-readable code ("not_paired", ...)
extern NSString *const SFIErrorStatusKey;   // userInfo: the HTTP status (NSNumber)
extern NSString *const SFIErrorBodyKey;     // userInfo: the whole error answer (NSDictionary), e.g. tv_busy's `busy`

// Error codes the app branches on (SFWebErrors.h on the Mac, the spec's ErrorCode)
extern NSString *const SFINotPaired;        // 401: the TV removed this device - pair again
extern NSString *const SFIPageGone;         // 410: load the start page again
extern NSString *const SFIStreamGone;       // 410: play again
extern NSString *const SFITvBusy;           // 409: ask, then send with replace

typedef void (^SFIDone)(id _Nullable json, NSError *_Nullable error);

@interface SFIAPI : NSObject
// host: "<full MagicDNS name>:<port>"; token nil before pairing
- (instancetype)initWithHost:(NSString *)host token:(nullable NSString *)token NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly) NSString *host;
@property (nonatomic, copy, nullable) NSString *token;

// path below /api/v1 ("home", "page/<handle>"); query items appended
- (NSURLSessionDataTask *)get:(NSString *)path query:(nullable NSDictionary *)query done:(SFIDone)done;
- (NSURLSessionDataTask *)post:(NSString *)path body:(NSDictionary *)body done:(SFIDone)done;
// a long poll (GET /status?since=): a longer timeout than the others (the answer comes within 25 s)
- (NSURLSessionDataTask *)poll:(NSString *)path query:(nullable NSDictionary *)query done:(SFIDone)done;

// an absolute URL of a server path the API handed out (/img/..., /m/<stream>/...)
- (NSURL *)urlForPath:(NSString *)path;

// the error's API code, nil for a network error
+ (nullable NSString *)codeOf:(nullable NSError *)error;
// what to tell the viewer: the server's own words (German), or the network's
+ (NSString *)messageOf:(NSError *)error;
@end

NS_ASSUME_NONNULL_END
