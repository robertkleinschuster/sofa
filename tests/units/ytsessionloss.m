// A lost engine session ends only the playbacks that depend on it: a stored playback outlives a
// browser restart (2026-12-08), a session loss with a sid ends only that session's playback.
#import "../../src/Apps/YouTube/SFYTSessionLoss.h"
BOOL SFDevMode = YES;   // (the units harness links SFCore)
static int bad = 0;
static void expect(BOOL c, const char *what) { printf("%s %s\n", c ? "ok  " : "FAIL", what); if (!c) bad++; }

int main(void) {
    @autoreleasepool {
        NSDictionary *online = @{@"sid": @"a1", @"sabr": @YES}, *stored = @{@"sid": @"b2", @"sabr": @YES, @"stored": @YES};
        expect(SFYTSessionLossEnds(online, nil), "browser restart ends an online playback");
        expect(!SFYTSessionLossEnds(stored, nil), "browser restart leaves a stored playback playing");
        expect(SFYTSessionLossEnds(online, @"a1"), "its own session gone ends it");
        expect(!SFYTSessionLossEnds(online, @"zz"), "another session gone leaves it");
        expect(SFYTSessionLossEnds(stored, @"b2"), "a stored playback's own session gone ends it");
    }
    return bad ? 1 : 0;
}
