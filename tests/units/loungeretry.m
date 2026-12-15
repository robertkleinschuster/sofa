// The phone connection asks YouTube again at a human pace (2026-12-15: 403s, and the pairing screen
// asked every 10 s with a new token each time). SFLoungeRetry.h.
#import "../../src/Apps/YouTube/SFLoungeRetry.h"
#import "../../src/Apps/YouTube/SFLoungeForm.h"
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

        // the refusal of 2026-12-15 as YouTube sent it: only a new screenId helps
        NSData *page = [@"<HTML>\n<HEAD>\n<TITLE>Invalid or missing screen id secret.</TITLE>\n</HEAD>\n<BODY BGCOLOR=\"#FFFFFF\" TEXT=\"#000000\">\n"
                         "<!-- GSE Default Error -->\n<H1>Invalid or missing screen id secret.</H1>\n<H2>Error 403</H2>\n</BODY>\n</HTML>\n" dataUsingEncoding:NSUTF8StringEncoding];
        NSString *text = SFLoungeRefusalText(page);
        expect([text isEqualToString:@"Invalid or missing screen id secret. Invalid or missing screen id secret. Error 403"], "an HTML refusal: its text for the log");
        expect(SFLoungeScreenGone(403, text), "403 screen id secret: the screen is gone");
        expect(!SFLoungeScreenGone(403, @"Forbidden") && !SFLoungeScreenGone(401, text) && !SFLoungeScreenGone(403, nil), "other refusals: not");
        expect([SFLoungeRefusalText(nil) isEqualToString:@"(empty)"] && SFLoungeRefusalText([[@"" stringByPaddingToLength:500 withString:@"x" startingAtIndex:0] dataUsingEncoding:NSUTF8StringEncoding]).length == 200,
               "nothing / a long body: (empty) / 200 characters");
        expect(SFLoungeScreenRenewMin >= 3600, "a new screenId at most once an hour");

        // the screen identity with its secret (YouTube since 2026-12): the pair, or nothing
        NSString *secret = nil, *id64 = [@"" stringByPaddingToLength:64 withString:@"a" startingAtIndex:0];
        NSData *pair = [[NSString stringWithFormat:@"{\"screenId\": \"%@\", \"screenIdSecret\": \"c2VjcmV0Kys=\"}", id64] dataUsingEncoding:NSUTF8StringEncoding];
        expect([SFLoungeScreenFrom(pair, &secret) isEqualToString:id64] && [secret isEqualToString:@"c2VjcmV0Kys="], "screenId and its secret");
        expect(!SFLoungeScreenFrom([@"abcdefghijklmnopqrstuvwxyz" dataUsingEncoding:NSUTF8StringEncoding], NULL), "the old plain id: no use any more");
        expect(!SFLoungeScreenFrom([@"{\"screenId\": \"abcdefghijklmnop\"}" dataUsingEncoding:NSUTF8StringEncoding], NULL) && !SFLoungeScreenFrom(nil, NULL), "no secret / nothing: nil");
        NSString *body = formBody(SFLoungeSecretParams(@"c2Vj+cmV0="));
        expect([body isEqualToString:@"screenIdSecret=c2Vj%2BcmV0%3D&enforce_screen_id_secret_validation=true"], "sent with every bind and pairing code, form-encoded");
    }
    return bad ? 1 : 0;
}
