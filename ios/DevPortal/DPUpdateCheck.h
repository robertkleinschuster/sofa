// DPUpdateCheck - asks the dev portal whether a newer build of this app is published.
//
// The portal's contract (fixed): GET <portal>api/apps/<bundle id>?installed=<this app's build>
// (`installed` tells the portal which build this device runs - its catalog shows it per device; the
// answer is the same without it)
//   200 DPRelease's JSON          - the published build (DPRelease.h)
//   404 {"code": "not_published"} - nothing published for this app
//   403 {"code": "not_allowed", "message"} - this device may not (the portal's words)
//   503 {"code": "not_ready"}     - the portal can't tell yet: ask again later
// <portal> is the base URL (ending in "/"), built into the app (the app's Info.plist); without one
// nothing is asked and nothing is shown (state DPUpdateOff).
//
// An answer that decides nothing (503, the network, an answer no portal gives) keeps the state as it is
// and is asked again after 1, 2, 4 ... at most 300 s - only while `active` (the app in front): an
// update is never urgent. One request at a time. Main thread.
//
// Part of DevPortal/ (Foundation only, no app-specific code - see DPRelease.h).
#import "DPRelease.h"

#pragma clang assume_nonnull begin

typedef NS_ENUM(NSInteger, DPUpdateState) {
    DPUpdateOff,            // no portal configured: nothing is asked
    DPUpdateUnknown,        // not decided yet (not asked, or no deciding answer so far)
    DPUpdateCurrent,        // the published build is not newer than this one
    DPUpdateAvailable,      // a newer build is published (`published`)
    DPUpdateNotPublished,   // the portal has no build of this app
    DPUpdateRefused,        // the portal won't tell this device (`message`)
};

// what one answer of the portal means
typedef NS_ENUM(NSInteger, DPAnswerKind) {
    DPAnswerPublished,      // `published`
    DPAnswerNotPublished,
    DPAnswerRefused,        // `message`
    DPAnswerUndecided,      // `message`: what went wrong, for a settings line
};

@interface DPAnswer : NSObject
// one answer: the HTTP status (0 when there was none), its body, the transport error. `bundle`: the
// app asking - a release of another bundle is no answer of the portal's.
+ (instancetype)answerWithStatus:(NSInteger)status body:(nullable NSData *)body error:(nullable NSError *)error bundle:(NSString *)bundle;
@property (nonatomic, readonly) DPAnswerKind kind;
@property (nonatomic, readonly, nullable) DPRelease *published;
@property (nonatomic, readonly, nullable) NSString *message;   // German, for the viewer
@end

// the transport: one GET, its answer on the main queue (status 0 = no HTTP answer)
typedef void (^DPFetchDone)(NSInteger status, NSData *_Nullable body, NSError *_Nullable error);
typedef void (^DPFetch)(NSURLRequest *request, DPFetchDone done);

@interface DPUpdateCheck : NSObject
// `portal`: the base URL ("https://<host>:<port>/"), nil = off. `build`: this app's CFBundleVersion.
- (instancetype)initWithPortal:(nullable NSURL *)portal bundle:(NSString *)bundle installedBuild:(NSString *)build;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly, nullable) NSURL *portal;
@property (nonatomic, readonly, copy) NSString *bundle;
@property (nonatomic, readonly, copy) NSString *installedBuild;
@property (nonatomic, readonly, nullable) NSURL *requestURL;   // <portal>api/apps/<bundle id>?installed=<build>

@property (nonatomic, readonly) DPUpdateState state;
// the latest published build (Current, Available); nil otherwise
@property (nonatomic, readonly, nullable) DPRelease *published;
// Refused: the portal's words; otherwise why the latest answer decided nothing (nil when it did)
@property (nonatomic, readonly, nullable) NSString *message;
@property (nonatomic, readonly) BOOL asking;                   // a request is on its way

// the app is in front: answers that decide nothing are asked again only then. Not active drops a
// waiting retry; becoming active doesn't ask by itself (the app calls `check` when it comes to the front)
@property (nonatomic) BOOL active;
// called on the main thread when state, release, message or asking changed
@property (nonatomic, copy, nullable) void (^changed)(void);
// the transport (tests put their own); default: an ephemeral NSURLSession, 30-s timeout
@property (nonatomic, copy) DPFetch fetch;

// ask now (a waiting retry is dropped); nothing while a request is on its way or with no portal
- (void)check;

// the time before the n-th retry in a row (n from 0): 1, 2, 4 ... at most 300 s
+ (NSTimeInterval)retryDelay:(NSUInteger)n;
@end

#pragma clang assume_nonnull end
