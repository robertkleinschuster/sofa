// The phone connection asks YouTube again at a human pace (2026-12-15: 403s, and the pairing screen
// asked every 10 s with a new token each time). SFLoungeRetry.h.
#import "../../src/Apps/YouTube/SFLoungeRetry.h"
BOOL SFDevMode = YES;   // (the units harness links SFCore)
static int bad = 0;
static void expect(BOOL c, const char *what) { printf("%s %s\n", c ? "ok  " : "FAIL", what); if (!c) bad++; }

int main(void) {
    @autoreleasepool {
        expect(SFLoungeRetryWithNewToken(401) && SFLoungeRetryWithNewToken(410), "a refused token: once more with a new one");
        expect(!SFLoungeRetryWithNewToken(403) && !SFLoungeRetryWithNewToken(429) && !SFLoungeRetryWithNewToken(0) && !SFLoungeRetryWithNewToken(500),
               "403, rate limit, no answer, server error: no second request");
        NSTimeInterval w = SFPairRetryFirst, total = 0;
        int tries = 0;
        while (total < 3600) { total += w; w = SFPairRetryNext(w); tries++; }
        expect(SFPairRetryFirst == 10 && SFPairRetryNext(10) == 20 && SFPairRetryNext(200) == 300 && SFPairRetryNext(300) == 300, "10 s, doubling, at most 5 min");
        expect(tries <= 16, "an hour with the screen open and no code: at most 16 tries (was 360)");
    }
    return bad ? 1 : 0;
}
