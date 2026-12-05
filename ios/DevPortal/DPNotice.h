// DPNotice - whether the app shows a notice about its updates now, and which. The app decides how it
// looks; this decides when, so every app behaves the same:
// - never while the app is busy (the app says: e.g. something plays) - installing replaces the app;
// - an update (a newer build published): once per build and launch - dismissed, it comes back only
//   for a newer build or after the next launch;
// - the profile running out (DPProvision) within `warnBefore` (default 30 days) and no update to offer
//   (an update is the way out then, so its notice comes first): dismissed, it comes back after the
//   next launch or a day later, whichever is first - an app kept in memory still reminds daily;
// Dismissals live in memory only: a launch starts afresh.
//
// Part of DevPortal/ (Foundation only, no app-specific code - see DPRelease.h).
#import "DPUpdateCheck.h"

#pragma clang assume_nonnull begin

typedef NS_ENUM(NSInteger, DPNoticeKind) {
    DPNoticeNone,
    DPNoticeUpdate,     // a newer build is published: offer to install it
    DPNoticeExpiry,     // the app stops launching soon: a new build must be published
};

@interface DPNotice : NSObject
@property (nonatomic) NSTimeInterval warnBefore;   // default 30 days

// the notice for this moment. `release`: the published build when an update is available (else nil);
// `expiry`: the profile's ExpirationDate (nil = unknown, no warning)
- (DPNoticeKind)noticeFor:(nullable DPRelease *)release expiry:(nullable NSDate *)expiry now:(NSDate *)now busy:(BOOL)busy;
// the profile runs out within warnBefore (or has)
- (BOOL)expiresSoon:(nullable NSDate *)expiry now:(NSDate *)now;
// the viewer closed the notice: an update's for its build, an expiry warning for a day
- (void)dismiss:(DPNoticeKind)kind release:(nullable DPRelease *)release now:(NSDate *)now;
@end

#pragma clang assume_nonnull end
