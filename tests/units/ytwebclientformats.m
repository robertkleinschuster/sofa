// sources: src/Apps/YouTube/SFYTWebClientFormats.m
// flags: -Isrc/Apps/YouTube
// Which of YouTube's formats the web API's client gets (SFYTWebClientCodecs): its codecs in its order
// of preference as the engine's requirement - only what YouTube offers in fragmented MP4 (AV1, H.264;
// AAC), HEVC left out (YouTube has none), H.264 resp. AAC when the client names none of a kind.
#import "SFYTWebClientFormats.h"
#import <stdio.h>
BOOL SFDevMode = YES;
static int bad = 0;
static void expect(BOOL c, const char *what) { printf("%s %s\n", c ? "ok  " : "FAIL", what); fflush(stdout); if (!c) bad++; }

int main(void) {
    @autoreleasepool {
        NSDictionary *c = SFYTWebClientCodecs(@[@"av01", @"hvc1", @"avc1", @"mp4a"]);
        expect([c[@"vcodecs"] isEqual:@[@"av01", @"avc1"]], "an AV1 iPhone: AV1 first, then H.264 (HEVC: YouTube has none)");
        expect([c[@"acodecs"] isEqual:@[@"mp4a"]], "... AAC");
        c = SFYTWebClientCodecs(@[@"avc1", @"av01", @"mp4a"]);
        expect([c[@"vcodecs"] isEqual:@[@"avc1", @"av01"]], "the client's order, not Sofa's");
        c = SFYTWebClientCodecs(@[@"hvc1"]);
        expect([c[@"vcodecs"] isEqual:@[@"avc1"]] && [c[@"acodecs"] isEqual:@[@"mp4a"]], "none of a kind YouTube offers: H.264 + AAC");
        c = SFYTWebClientCodecs((NSArray *)@"avc1");
        expect([c[@"vcodecs"] isEqual:@[@"avc1"]] && [c[@"acodecs"] isEqual:@[@"mp4a"]], "not a list: H.264 + AAC");
        c = SFYTWebClientCodecs(@[@"vp09", @"opus", @1, @"av01"]);
        expect([c[@"vcodecs"] isEqual:@[@"av01"]] && [c[@"acodecs"] isEqual:@[@"mp4a"]], "codecs Apple's HLS doesn't play (VP9, Opus) and non-strings are ignored");
    }
    return bad ? 1 : 0;
}
