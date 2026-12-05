// DPRelease - a build the dev portal offers for an app (GET <portal>api/apps/<bundle id>, 200):
//   {"bundle", "name", "version", "build", "notes" | null, "install": "itms-services://...", "page"}
// and how builds compare. The portal also answers GET <page>/install with a 302 to `install`.
//
// Why an app opens <page>/install and not the itms-services link itself (measured on an iPhone,
// 2026-12): opened from inside the app, iOS's installer leaves the update "pending" for as long as the
// app stays in front. The https page brings Safari to the front, which follows the redirect to the
// installer's prompt; with the app in the background the update installs at once.
//
// Part of DevPortal/, the dev portal's update client for iOS apps distributed by the portal
// (development-signed, installed over the air). Foundation only, no app-specific code: other apps copy
// or share the folder as it is. It also builds against the Mac's 10.9 SDK (unit tests): no lightweight
// generics, no Foundation API newer than 10.9.
#import <Foundation/Foundation.h>

#ifndef NS_UNAVAILABLE
#define NS_UNAVAILABLE __attribute__((unavailable))
#endif

#pragma clang assume_nonnull begin

@interface DPRelease : NSObject
// nil unless every required field is there and well-formed (bundle, version, build, install)
+ (nullable instancetype)releaseWithJSON:(nullable id)json;
@property (nonatomic, readonly, copy) NSString *bundle;
@property (nonatomic, readonly, copy) NSString *name;               // the bundle id when the portal names none
@property (nonatomic, readonly, copy) NSString *version;            // for people: CFBundleShortVersionString
@property (nonatomic, readonly, copy) NSString *build;              // CFBundleVersion
@property (nonatomic, readonly, copy, nullable) NSString *notes;    // what changed (the publisher's words)
@property (nonatomic, readonly) NSURL *install;                     // itms-services://?action=download-manifest&url=...
@property (nonatomic, readonly, nullable) NSURL *page;              // the app's page on the portal (https)
@property (nonatomic, readonly, nullable) NSURL *installPage;       // <page>/install (https); nil without a page
// what the app opens to install: installPage, else (an older portal without a page) `install`
@property (nonatomic, readonly) NSURL *installURL;
// what to open to install, in order - each one when the one before couldn't be opened (DPOpenInOrder):
// DPSafariURL(installPage) (Safari, whatever the default browser), installPage, `install`
@property (nonatomic, readonly) NSArray *installURLs;
@end

// The https URL as x-safari-https://<host>[:port]<path> (iOS 17+): it always opens Safari, whatever the
// viewer's default browser. Only Safari hands the redirect to itms-services on to iOS's installer -
// Firefox or Chrome as the default browser would open <page>/install and stop there (seen 2026-12 with
// Firefox). nil unless an https URL with a host and no user, query or fragment (nothing is dropped).
// Older iOS doesn't know the scheme: opening it fails, and DPOpenInOrder takes the next URL.
NSURL *_Nullable DPSafariURL(NSURL *_Nullable https);

// opening one URL (UIApplication openURL:options:completionHandler: in an app); `opened` once known
typedef void (^DPOpener)(NSURL *url, void (^opened)(BOOL ok));
// opens the first of `urls` that opens; `done` with it (nil: none did)
void DPOpenInOrder(NSArray *urls, DPOpener open, void (^_Nullable done)(NSURL *_Nullable opened));

// A build as Apple's CFBundleVersion is: one or more period-separated integers ("57", "1.2.3")
BOOL DPIsBuild(NSString *_Nullable build);
// Compared part by part as integers, missing parts are 0 ("1.2" == "1.2.0" < "1.10"). Both must be
// builds (DPIsBuild); NSOrderedAscending = a is older than b.
NSComparisonResult DPCompareBuilds(NSString *a, NSString *b);

#pragma clang assume_nonnull end
