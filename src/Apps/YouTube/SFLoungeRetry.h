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
