// SFICompat - what Core needs from Foundation that the Mac's 10.9 SDK (the unit tests) lacks.
// On iOS these come from the SDK; Core headers import this instead of relying on newer macros, and
// avoid lightweight generics (the 10.9 SDK's collections aren't parameterized) and Foundation APIs
// newer than 10.9 (NSURLQueryItem: SFIQuery below).

#import <Foundation/Foundation.h>

#ifndef NS_ASSUME_NONNULL_BEGIN
#define NS_ASSUME_NONNULL_BEGIN _Pragma("clang assume_nonnull begin")
#define NS_ASSUME_NONNULL_END _Pragma("clang assume_nonnull end")
#endif
#ifndef NS_DESIGNATED_INITIALIZER
#define NS_DESIGNATED_INITIALIZER __attribute__((objc_designated_initializer))
#endif
#ifndef NS_UNAVAILABLE
#define NS_UNAVAILABLE __attribute__((unavailable))
#endif
#if !defined(SOFA_IOS) && !defined(NS_ERROR_ENUM) && !defined(__IPHONE_OS_VERSION_MIN_REQUIRED)
typedef NSString *NSErrorDomain;
typedef NSString *NSNotificationName;
#endif

// "a=1&b=x%20y" of a dictionary (keys sorted), values percent-encoded for a query
NSString *SFIQueryString(NSDictionary *query);
// the dictionary of a query-shaped string (a URL's query or fragment)
NSDictionary *SFIQueryParse(NSString *query);
