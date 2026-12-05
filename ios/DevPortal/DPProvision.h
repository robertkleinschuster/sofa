// DPProvision - when this app stops launching: the ExpirationDate of its provisioning profile.
//
// A development-signed app carries its profile as embedded.mobileprovision in the bundle. The file is a
// CMS (PKCS #7) SignedData message whose encapsulated content is the profile itself, an XML property list
// stored as it is (not encrypted, not compressed): its bytes run from "<?xml" to the first "</plist>"
// after it. iOS has no public CMS API, and the signature is iOS's business (it verified it at install),
// so the plist is read from exactly those bytes - nothing else is guessed. Its ExpirationDate (a date)
// is when iOS stops launching the app; installing a build with a renewed profile moves it.
//
// Part of DevPortal/ (Foundation only, no app-specific code - see DPRelease.h).
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

@interface DPProvision : NSObject
// the profile's ExpirationDate; nil when the data holds no such profile
+ (nullable NSDate *)expirationOfProfile:(nullable NSData *)profile;
// the app's own (the main bundle's embedded.mobileprovision); nil without one (App Store, simulator)
+ (nullable NSDate *)expirationOfEmbeddedProfile;
// whole days from `now` until `expiry`, rounded down (0 = expires within a day; negative = expired)
+ (NSInteger)daysFrom:(NSDate *)now until:(NSDate *)expiry;
@end

#pragma clang assume_nonnull end
