// When the phone connection asks YouTube again (pure; tests/units/loungeretry.m). 2026-12-15: YouTube
// answered 403 for a while, and the pairing screen asked every 10 s with a new token each time -
// three requests per try, as long as the screen stayed open.
#import <Foundation/Foundation.h>

// a new lounge token cures only a refused token (401 Unauthorized, 410 Gone) - any other refusal it
// does not, a second try with one is just one more request
static inline BOOL SFLoungeRetryWithNewToken(NSInteger status) { return status == 401 || status == 410; }

// the pairing screen without a code: the first retry after 10 s, then doubling up to 5 min
static const NSTimeInterval SFPairRetryFirst = 10, SFPairRetryMax = 300;
static inline NSTimeInterval SFPairRetryNext(NSTimeInterval wait) { return MIN(MAX(wait, SFPairRetryFirst) * 2, SFPairRetryMax); }

// What YouTube says with a refusal, for the log and the decisions below: the text of an HTML error
// page, at most 200 characters (no ids or tokens are echoed in it).
static inline NSString *SFLoungeRefusalText(NSData *d) {
    NSString *t = [[NSString alloc] initWithData:d ?: [NSData data] encoding:NSUTF8StringEncoding] ?: @"";
    t = [t stringByReplacingOccurrencesOfString:@"<[^>]*>" withString:@" " options:NSRegularExpressionSearch range:NSMakeRange(0, t.length)];
    t = [t stringByReplacingOccurrencesOfString:@"\\s+" withString:@" " options:NSRegularExpressionSearch range:NSMakeRange(0, t.length)];
    t = [t stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    return t.length ? [t substringToIndex:MIN(t.length, (NSUInteger)200)] : @"(empty)";
}

// YouTube no longer knows this screen (2026-12-15, after a phone left: 403 "Invalid or missing
// screen id secret" on bind and get_pairing_code, also with a fresh lounge token): only a new
// screenId helps - what "Alle Handys trennen" does; phones of the old one pair again.
static inline BOOL SFLoungeScreenGone(NSInteger status, NSString *refusal) {
    return status == 403 && refusal && [refusal rangeOfString:@"screen id secret" options:NSCaseInsensitiveSearch].location != NSNotFound;
}
// a new screenId at most this often: one that is refused too is not replaced in a loop
static const NSTimeInterval SFLoungeScreenRenewMin = 3600;
