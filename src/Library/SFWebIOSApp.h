// SFWebIOSApp - Sofa for iOS, installed from Sofa itself (docs/ios.md "Distribution"): tools/ios publish
// puts the newest development-signed build into the data folder (ios/Sofa.ipa, ios/app.json: bundle id,
// version, build). Sofa answers only in the tailnet, so the page is open there: "imac/" in Safari (port
// 80, tools/standard-ports) is redirected to https://<full name>/, the install page; its link hands
// iOS's installer the manifest (/ios/manifest.plist), which names the package (/ios/Sofa-<build>.ipa).
#import "SFModel.h"

@interface SFWebIOSApp : NSObject
// "" (the page), "ios/manifest.plist", "ios/Sofa-<build>.ipa"; nil = no such (or nothing published)
// `origin`: https://<full name>[:port] as the client addressed Sofa; nil while the name is unknown
+ (NSData *)file:(NSString *)path origin:(NSString *)origin type:(NSString **)type;
@end
