// sources: src/Library/SFLiveWindow.m src/Library/SFLivePace.m
// flags: -Isrc/Library
// A live presentation's playlist (SFLiveWindow): the window slides (media sequence), segments that slid
// out stay as long as RFC 8216 asks and then go, a new rendition opens with a discontinuity and its own
// init section, the discontinuity sequence counts what slid out, the target never shrinks. The live
// encoder's pace (SFLivePace): behind by a whole segment only by work beyond real time, never banked.
#import "SFLiveWindow.h"
#import "SFLivePace.h"
BOOL SFDevMode = YES;   // SFCore (linked to every unit test)

static int bad = 0;
static void expect(BOOL c, const char *what) { printf("%s %s\n", c ? "ok  " : "FAIL", what); fflush(stdout); if (!c) bad++; }
static NSData *D(int i) { return [[NSString stringWithFormat:@"seg%d", i] dataUsingEncoding:NSUTF8StringEncoding]; }
static NSUInteger Count(NSString *s, NSString *what) { return [s componentsSeparatedByString:what].count - 1; }

int main(void) { @autoreleasepool {
    SFLiveWindow *w = [[SFLiveWindow alloc] initWithListed:3 target:4];
    expect(w.playlist == nil, "no playlist before the first segment");
    expect([w addInit:[@"init0" dataUsingEncoding:NSUTF8StringEncoding]] == 0, "the first init is init/0");
    for (int i = 0; i < 2; i++) [w addSegment:D(i) seconds:4];
    NSString *p = w.playlist;
    expect([p hasPrefix:@"#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-TARGETDURATION:4\n#EXT-X-MEDIA-SEQUENCE:0\n#EXT-X-DISCONTINUITY-SEQUENCE:0\n"], "header: target, media sequence 0");
    expect([p rangeOfString:@"#EXT-X-MAP:URI=\"init/0.mp4\"\n#EXTINF:4.000,\ns/0.m4s\n#EXTINF:4.000,\ns/1.m4s\n"].location != NSNotFound, "init map, then the segments");
    expect([p rangeOfString:@"ENDLIST"].location == NSNotFound && [p rangeOfString:@"PLAYLIST-TYPE"].location == NSNotFound, "live: no ENDLIST, no playlist type");
    for (int i = 2; i < 5; i++) [w addSegment:D(i) seconds:4];
    p = w.playlist;
    expect(w.listedCount == 3 && [p rangeOfString:@"#EXT-X-MEDIA-SEQUENCE:2\n"].location != NSNotFound && Count(p, @"#EXTINF") == 3, "the window slides: the newest three, media sequence 2");
    expect([w segment:0] != nil && ![w isGone:0], "a segment that slid out is still answered");
    for (int i = 5; i < 9; i++) [w addSegment:D(i) seconds:4];
    expect([w segment:0] == nil && [w isGone:0] && [w segment:1] == nil, "... until it is more than the window and as many again behind");
    expect([[w segment:2] isEqualToData:D(2)] && [w segment:9] == nil && ![w isGone:9], "kept: the last seven; the next is not made yet (not gone)");

    // a new rendition: its own init, a discontinuity before its first segment
    expect([w addInit:[@"init1" dataUsingEncoding:NSUTF8StringEncoding]] == 1, "a new rendition's init is init/1");
    [w addSegment:D(9) seconds:4.04];
    [w addSegment:D(10) seconds:4];
    p = w.playlist;
    expect([p rangeOfString:@"#EXT-X-MAP:URI=\"init/0.mp4\"\n#EXTINF:4.000,\ns/8.m4s\n#EXT-X-DISCONTINUITY\n#EXT-X-MAP:URI=\"init/1.mp4\"\n#EXTINF:4.040,\ns/9.m4s\n"].location != NSNotFound,
           "a discontinuity and the new map before the new rendition's first segment");
    expect([p rangeOfString:@"#EXT-X-DISCONTINUITY-SEQUENCE:0\n"].location != NSNotFound, "discontinuity sequence 0 while it is listed");
    expect([w mapSection:0] != nil && [w mapSection:1] != nil, "both inits kept while a kept segment needs them");
    for (int i = 11; i < 14; i++) [w addSegment:D(i) seconds:4];
    p = w.playlist;
    expect([p rangeOfString:@"#EXT-X-DISCONTINUITY-SEQUENCE:1\n"].location != NSNotFound && Count(p, @"#EXT-X-DISCONTINUITY\n") == 0,
           "once the segment that opened it slid out: discontinuity sequence 1, no tag");
    expect([p rangeOfString:@"#EXT-X-MAP:URI=\"init/1.mp4\""].location != NSNotFound && [p rangeOfString:@"init/0.mp4"].location == NSNotFound, "only the new map listed");
    for (int i = 14; i < 20; i++) [w addSegment:D(i) seconds:4];
    expect([w mapSection:0] == nil && [w mapSection:1] != nil, "an init no kept segment needs is gone");
    [w addSegment:D(20) seconds:6.4];
    expect([w.playlist rangeOfString:@"#EXT-X-TARGETDURATION:6\n"].location != NSNotFound, "a longer segment raises the target (rounded)");
    [w addSegment:D(21) seconds:4];
    expect([w.playlist rangeOfString:@"#EXT-X-TARGETDURATION:6\n"].location != NSNotFound, "... and it never shrinks");
    NSUInteger held = w.bytes;
    [w dropSegments];
    expect(w.playlist == nil && w.bytes < held && [w isGone:21] && w.nextNumber == 22, "dropped: nothing kept, the numbering goes on");
    [w addInit:[NSData data]];
    [w addSegment:D(22) seconds:4];
    p = w.playlist;
    expect([p rangeOfString:@"#EXT-X-MEDIA-SEQUENCE:22\n#EXT-X-DISCONTINUITY-SEQUENCE:1\n"].location != NSNotFound
           && [p rangeOfString:@"#EXT-X-DISCONTINUITY\n#EXT-X-MAP:URI=\"init/2.mp4\""].location != NSNotFound, "after a drop: the next job's segment opens a discontinuity");
    w.ended = YES;
    expect([w.playlist hasSuffix:@"#EXT-X-ENDLIST\n"], "the source ended: ENDLIST");

    // the pace: work beyond the segment's length puts the encoder behind; spare time pays it back only
    SFLivePace *pace = [[SFLivePace alloc] initWithSegment:4];
    expect(![pace madeSeconds:4 cost:1.6] && pace.behind == 0 && pace.speed == 2.5, "2.5x real time: not behind");
    expect(![pace madeSeconds:4 cost:1.0] && pace.behind == 0, "spare time is not banked");
    expect(![pace madeSeconds:4 cost:6] && pace.behind == 2, "a slow segment: 2 s behind");
    expect(![pace madeSeconds:4 cost:3] && pace.behind == 1, "a faster one pays back 1 s");
    expect([pace madeSeconds:4 cost:7] && pace.behind == 4, "a whole segment behind: too slow for real time");
    return bad ? 1 : 0;
} }
