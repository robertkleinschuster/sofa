// SFIUpdates - Sofa's own updates (docs/ios.md "Updates"): the dev portal's update check (DevPortal/,
// the portal's base URL from Info.plist `DevPortalURL`, put in by tools/ios build; without it nothing is
// asked and nothing shown), the profile's expiry, and the notice over the app (UI/SFIUpdateBanner) when
// DPNotice says so - never while something is in the player (installing replaces the app). Settings shows
// the same (Screens/SFIAppSection).
#import <UIKit/UIKit.h>
#import "DPUpdateCheck.h"
#import "DPNotice.h"

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const SFIUpdatesChanged;   // the check's state or the notice changed

@interface SFIUpdates : NSObject
+ (instancetype)shared;
@property (nonatomic, readonly) DPUpdateCheck *check;
@property (nonatomic, readonly) NSString *installedVersion, *installedBuild;
@property (nonatomic, readonly, nullable) NSDate *expiry;    // the profile's ExpirationDate
@property (nonatomic, readonly) BOOL expiresSoon;            // within DPNotice's warning time

// the scene's window: the notice shows over its root (also a root put there later)
- (void)attachToWindow:(UIWindow *)window;
// the scene is in front: becoming active asks the portal (its retries run only meanwhile)
@property (nonatomic) BOOL active;
// open iOS's installer for the published build; while something plays, asks first
- (void)installFrom:(UIViewController *)from;

// German texts shared by the notice and Settings
- (NSString *)versionText:(NSString *)version build:(NSString *)build;   // "0.2 (58)"
- (nullable NSString *)expiryText;   // "Die App läuft in 12 Tagen ab." - nil when not soon
@end

NS_ASSUME_NONNULL_END
