// SFICoreTests - the Core layer on the Mac (tools/ios test): the model against the API's recorded
// answers (api/examples, recorded by tools/test-api from a real Sofa), the install page's link, the errors;
// DevPortal/ (the app's updates) in DPTests.m.
#import <Foundation/Foundation.h>
#import "SFIModel.h"
#import "SFIConnection.h"
#import "SFIAPI.h"
#import "SFIChoices.h"
#import "SFITimeline.h"
#import "SFIHello.h"
#import "SFIBackoff.h"
#import "SFIInfo.h"
#import "SFIThemeTokens.h"
#import "SFIEndCards.h"

static int failures = 0, checks = 0;
void DPTestsRun(int *checks, int *failures);   // DPTests.m: DevPortal/
#define CHECK(cond, ...) do { checks++; if (!(cond)) { failures++; printf("  FAIL  %s:%d: ", __FILE__, __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static id example(NSString *name) {
    NSString *dir = NSProcessInfo.processInfo.environment[@"SOFA_API_EXAMPLES"];
    NSData *d = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:[name stringByAppendingString:@".json"]]];
    return d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
}

static void testPage(NSString *name) {
    SFIPage *p = [SFIPage pageWithJSON:example(name)];
    CHECK(p != nil, "%s parses as a page", name.UTF8String);
    CHECK(p.shelves.count > 0, "%s has shelves", name.UTF8String);
    NSUInteger items = 0;
    for (SFIShelf *s in p.shelves) items += s.items.count;
    CHECK(items > 0, "%s has items", name.UTF8String);
    for (SFIShelf *s in p.shelves) for (SFIItem *i in s.items) {
        if (i.kind == SFIItemFolder) CHECK(i.page || i.showRef || i.itemID, "%s: a folder knows where it leads (%s)", name.UTF8String, i.title.UTF8String);
        if (i.kind == SFIItemVideo) CHECK(i.stored != nil, "%s: a video carries its stored item (%s)", name.UTF8String, i.title.UTF8String);
    }
}

static void testModel(void) {
    for (NSString *n in @[@"home.200", @"appPage.200", @"show.200"]) testPage(n);
    // an empty page (Downloads with none): no shelves, the sentence to show instead
    SFIPage *empty = [SFIPage pageWithJSON:example(@"page.200")];
    CHECK(empty && empty.shelves.count == 0 && empty.empty.length > 0, "page.200: an empty page says why");
    // search without q: the recent searches
    CHECK(SFIArr(SFIDict(example(@"search.200"))[@"recent"]) != nil, "search.200: the recent searches");
    SFIStream *s = [SFIStream streamWithJSON:example(@"play.200")];
    CHECK(s && s.hls && !s.live && [s.url hasPrefix:@"/m/"] && s.duration > 0, "play.200: an HLS stream with its capability URL");
    NSDictionary *st = example(@"status.200");
    CHECK(SFIStr(st[@"gen"]) != nil, "status.200 has a gen");
    if (st[@"tv"] != NSNull.null && st[@"tv"]) CHECK([SFITvState stateWithJSON:st[@"tv"]] != nil, "status.200: the TV's state parses");
    for (id x in SFIArr(st[@"downloads"])) CHECK([SFIItem itemWithJSON:x].dl != nil, "status.200: a download carries dl");
    NSDictionary *more = example(@"more.200");
    CHECK(SFIArr(more[@"items"]).count > 0 && SFINum(more[@"more"]) != nil, "more.200: items and more");
    // defensive parsing: wrong types are absent, unknown kinds give no tile
    CHECK([SFIItem itemWithJSON:@{@"kind": @"hologram"}] == nil, "an unknown kind is no tile");
    SFIItem *odd = [SFIItem itemWithJSON:@{@"kind": @"video", @"title": @5, @"progress": @"x", @"style": @"poster"}];
    CHECK(odd && odd.title == nil && odd.progress == 0 && odd.style == SFITilePoster && odd.hasStyle, "wrong types are absent");
    CHECK([SFIPage pageWithJSON:@{@"title": @"x"}] == nil, "a page needs shelves");
}

static void testConnectLink(void) {
    SFIConnectLink *l = [SFIConnectLink linkFromURL:[NSURL URLWithString:@"sofa://connect?host=TV.example.ts.net&port=443"]];
    CHECK([l.host isEqualToString:@"tv.example.ts.net:443"] && !l.problem, "the install page's link gives the host");
    CHECK([SFIConnectLink linkFromURL:[NSURL URLWithString:@"sofa://connect?host=x.ts.net"]].host == nil, "a link without a port is unusable");
    CHECK([SFIConnectLink linkFromURL:[NSURL URLWithString:@"sofa://connect?host=x.ts.net&port=44a"]].host == nil, "the port is digits");
    CHECK([SFIConnectLink linkFromURL:[NSURL URLWithString:@"sofa://connect?host=x.ts.net%2Fevil&port=443"]].host == nil, "the host is a name");
    CHECK([SFIConnectLink linkFromURL:[NSURL URLWithString:@"https://connect?host=x&port=1"]] == nil, "only sofa:");
    CHECK([SFIConnectLink linkFromURL:[NSURL URLWithString:@"sofa://other?host=x&port=1"]] == nil, "only connect");
    // only tailnet names: Sofa's certificate is for its MagicDNS name, and a link may come from any page
    SFIConnectLink *evil = [SFIConnectLink linkFromURL:[NSURL URLWithString:@"sofa://connect?host=sofa.example.com&port=443"]];
    CHECK(evil && !evil.host && [evil.problem rangeOfString:@".ts.net"].location != NSNotFound, "a host outside the tailnet is refused with a reason");
    CHECK([SFIConnectLink linkFromURL:[NSURL URLWithString:@"sofa://connect?host=ts.net.example.com&port=443"]].host == nil, "ts.net must be the end");
    CHECK([SFIConnectLink linkFromURL:[NSURL URLWithString:@"sofa://connect?host=.ts.net&port=443"]].host == nil, "a name before .ts.net");
    CHECK(SFITailnetHost(@"imac.tail1.ts.net:7443") && !SFITailnetHost(@"imac:7443") && !SFITailnetHost(@"imac.tail1.ts.net")
          && !SFITailnetHost(@"imac.tail1.ts.net:0") && !SFITailnetHost(@"a..ts.net:1") && !SFITailnetHost(nil), "tailnet hosts");
    CHECK([SFIShortName(@"imac.tail1.ts.net:443") isEqualToString:@"imac"], "the Mac's short name");
}

static NSError *apiError(NSInteger status, NSString *code, NSString *text) {
    return [NSError errorWithDomain:SFIErrorDomain code:status userInfo:@{SFIErrorCodeKey: code, SFIErrorStatusKey: @(status), NSLocalizedDescriptionKey: text}];
}

// hello's answers sorted by what follows; only a decision changes the connection's refusal
static void testHello(void) {
    SFIHello *yes = [SFIHello helloWithJSON:example(@"hello.200") error:nil];
    CHECK(yes.access == SFIAccessAllowed && [yes refusalAfter:@"vorher"] == nil, "hello.200: allowed clears a refusal");
    CHECK([yes.features containsObject:@"end-cards"] && [yes.features containsObject:@"tv-remote"], "hello.200: the features (end-cards, tv-remote)");
    SFIHello *no = [SFIHello helloWithJSON:@{@"name": @"Sofa", @"allowed": @NO, @"refusal": @"Nur Roberts Geräte."} error:nil];
    CHECK(no.access == SFIAccessRefused && [[no refusalAfter:nil] isEqualToString:@"Nur Roberts Geräte."], "allowed:false is the refusal");
    SFIHello *forbidden = [SFIHello helloWithJSON:nil error:apiError(403, SFINotAllowed, @"Nein.")];
    CHECK(forbidden.access == SFIAccessRefused && [[forbidden refusalAfter:nil] isEqualToString:@"Nein."], "403 not_allowed is a refusal");
    SFIHello *wait = [SFIHello helloWithJSON:nil error:apiError(503, SFINotReady, @"Sofa prüft den Zugang …")];
    CHECK(wait.access == SFIAccessUndecided && wait.notReady, "503 not_ready decides nothing");
    CHECK([wait refusalAfter:nil] == nil && [[wait refusalAfter:@"alt"] isEqualToString:@"alt"], "not_ready keeps the state as it is");
    SFIHello *net = [SFIHello helloWithJSON:nil error:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil]];
    CHECK(net.access == SFIAccessUndecided && !net.notReady && [net refusalAfter:nil] == nil, "a network error decides nothing");
    SFIHello *moved = [SFIHello helloWithJSON:@{@"name": @"Sofa", @"allowed": @YES, @"address": @"SOFA.tail1.ts.net:443"} error:nil];
    CHECK([moved.address isEqualToString:@"sofa.tail1.ts.net:443"], "a Sofa that moved names its tailnet host");
    SFIHello *bogus = [SFIHello helloWithJSON:@{@"name": @"Sofa", @"allowed": @YES, @"address": @"evil.example.com:443"} error:nil];
    CHECK(bogus.address == nil && !no.address, "no address outside the tailnet, none from a refusal");
    SFIHello *other = [SFIHello helloWithJSON:@{@"name": @"Router"} error:nil];
    CHECK(other.access == SFIAccessNoSofa && [[other refusalAfter:@"alt"] isEqualToString:@"alt"], "no Sofa there");
    CHECK(SFIUndecided(apiError(503, SFINotReady, @"x")) && !SFIUndecided(apiError(403, SFINotAllowed, @"x")) && !SFIUndecided(nil), "undecided answers");
    // any request's answer: only not_allowed refuses
    SFIConnection *c = [SFIConnection new];
    CHECK(![c noteRefusal:apiError(503, SFINotReady, @"Sofa prüft den Zugang …")] && c.refusal == nil, "a not_ready answer is no refusal");
    CHECK(![c noteRefusal:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil]] && c.refusal == nil, "nor is the network");
    CHECK([c noteRefusal:apiError(403, SFINotAllowed, @"Nein.")] && [c.refusal isEqualToString:@"Nein."], "not_allowed is");
}

static void testBackoff(void) {
    SFIBackoff *b = [SFIBackoff new];
    NSMutableArray *w = [NSMutableArray array];
    for (int i = 0; i < 8; i++) [w addObject:@([b next])];
    CHECK([w isEqualToArray:(@[@1, @2, @4, @8, @16, @30, @30, @30])], "1, 2, 4 ... at most 30 s: %s", [w componentsJoinedByString:@" "].UTF8String);
    [b reset];
    CHECK([b next] == SFIBackoffFirst, "a decision starts over");
    __block int ran = 0;
    [b reset];
    [b after:^{ ran++; }];
    [b cancel];
    [b after:^{ ran += 10; }];   // in 2 s: the wait grew
    CHECK(b.waiting, "a try waits");
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2.5]];
    CHECK(ran == 10 && !b.waiting, "only the latest try runs: %d", ran);
}

static void testQuery(void) {
    CHECK([SFIQueryString(@{@"q": @"a b&c", @"app": @"zdf"}) isEqualToString:@"app=zdf&q=a%20b%26c"], "a query is sorted and encoded");
    NSDictionary *p = SFIQueryParse(@"host=x.ts.net%3A7443&code=12+34&bad");
    CHECK([p[@"host"] isEqualToString:@"x.ts.net:7443"] && [p[@"code"] isEqualToString:@"12 34"] && p.count == 2, "a query parses");
}

static void testErrors(void) {
    NSDictionary *body = example(@"tvPlay.409");
    CHECK([body[@"code"] isEqualToString:SFITvBusy], "tvPlay.409 is tv_busy");
    NSError *e = [NSError errorWithDomain:SFIErrorDomain code:409 userInfo:@{SFIErrorCodeKey: SFITvBusy, NSLocalizedDescriptionKey: body[@"error"]}];
    CHECK([[SFIAPI codeOf:e] isEqualToString:SFITvBusy] && [[SFIAPI messageOf:e] isEqualToString:body[@"error"]], "an API error keeps its code and words");
    NSError *net = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCannotFindHost userInfo:nil];
    CHECK([SFIAPI codeOf:net] == nil && [[SFIAPI messageOf:net] rangeOfString:@"Tailscale"].location != NSNotFound, "a network error names Tailscale");
    for (NSString *n in @[@"home.403", @"page.410", @"media.410"]) {
        NSDictionary *b = example(n);
        CHECK(SFIStr(b[@"error"]) && SFIStr(b[@"code"]), "%s is {error, code}", n.UTF8String);
    }
    CHECK([example(@"home.403")[@"code"] isEqualToString:SFINotAllowed], "a stranger's device hears not_allowed");
}

static NSString *labels(NSArray *choices) {
    NSMutableArray *l = [NSMutableArray array];
    for (SFIChoice *c in choices) [l addObject:c.detail ? [NSString stringWithFormat:@"%@ (%@)", c.label, c.detail] : c.label];
    return [l componentsJoinedByString:@" | "];
}

static SFIItem *item(NSDictionary *fields) {
    NSMutableDictionary *d = [@{@"kind": @"video", @"id": @"v1", @"title": @"Folge", @"d": @{@"id": @"v1"}} mutableCopy];
    [d addEntriesFromDictionary:fields];
    return [SFIItem itemWithJSON:d];
}

// the options as Sofa's own menu has them (src/Browse/SFBrowseScreen+Context.m)
static void testChoices(void) {
    NSString *l = labels([SFIChoices choicesFor:item(@{}) toPhone:YES channels:NO here:nil]);
    CHECK([l isEqualToString:@"Abspielen | Auf dem Fernseher abspielen | Später ansehen | Aufs iPhone laden | Als gesehen markieren"], "a new video: %s", l.UTF8String);
    l = labels([SFIChoices choicesFor:item(@{@"progress": @0.4, @"later": @YES, @"showRef": @"zdf:s1", @"channel": @"Terra X",
                                            @"dl": @{@"state": @"running", @"progress": @0.42}}) toPhone:NO channels:NO here:nil]);
    CHECK([l isEqualToString:@"Fortsetzen | Von Anfang abspielen | Auf dem Fernseher abspielen | Aus „Später ansehen“ entfernen | Download abbrechen (42 %) | Als gesehen markieren | Aus „Weiterschauen“ entfernen | Zur Sendung „Terra X“"],
          "a part-watched video, downloading: %s", l.UTF8String);
    l = labels([SFIChoices choicesFor:item(@{@"watched": @YES, @"showRef": @"yt:c1", @"channel": @"Kanal", @"dl": @{@"state": @"none"}}) toPhone:NO channels:YES here:nil]);
    CHECK([l isEqualToString:@"Abspielen | Auf dem Fernseher abspielen | Herunterladen | Als ungesehen markieren | Zum Kanal „Kanal“"], "a watched YouTube video: %s", l.UTF8String);
    l = labels([SFIChoices choicesFor:item(@{@"showRef": @"zdf:s1"}) toPhone:NO channels:NO here:@"zdf:s1"]);
    CHECK([l rangeOfString:@"Zur Sendung"].location == NSNotFound, "no link to the show page one is on");
    l = labels([SFIChoices choicesFor:item(@{@"drm": @YES, @"dl": @{@"state": @"none"}}) toPhone:YES channels:NO here:nil]);
    CHECK([l isEqualToString:@"Kopiergeschützt (DRM) (nicht abspielbar)"], "copy-protected: only the note: %s", l.UTF8String);
    NSArray *done = [SFIChoices choicesFor:item(@{@"dl": @{@"state": @"done", @"kept": @YES}}) toPhone:NO channels:NO here:nil];
    l = labels(done);
    CHECK([l rangeOfString:@"Behalten (An) | Download löschen"].location != NSNotFound, "a kept download: %s", l.UTF8String);
    SFIChoice *del = nil;
    for (SFIChoice *c in done) if ([c.label isEqualToString:@"Download löschen"]) del = c;
    CHECK(del.confirmTitle && del.destructive && [del.fields[@"download"] isEqual:@NO], "deleting a kept download asks first");
    l = labels([SFIChoices choicesFor:item(@{@"dl": @{@"state": @"failed", @"failure": @"Quelle weg"}}) toPhone:NO channels:NO here:nil]);
    CHECK([l rangeOfString:@"Erneut herunterladen (Quelle weg) | Aus Downloads entfernen"].location != NSNotFound, "a failed download: %s", l.UTF8String);
    l = labels([SFIChoices choicesFor:[SFIItem itemWithJSON:@{@"kind": @"live", @"title": @"ORF 1", @"d": @{@"id": @"l"}}] toPhone:YES channels:NO here:nil]);
    CHECK([l isEqualToString:@"Abspielen | Auf dem Fernseher abspielen"], "a live channel: %s", l.UTF8String);
    SFIItem *show = [SFIItem itemWithJSON:@{@"kind": @"folder", @"title": @"Terra X", @"showRef": @"zdf:s1", @"following": @NO}];
    NSArray *fc = [SFIChoices choicesFor:show toPhone:NO channels:NO here:nil];
    CHECK([labels(fc) isEqualToString:@"Öffnen | Folgen"] && [((SFIChoice *)fc.lastObject).done hasPrefix:@"Du folgst „Terra X“"], "a show: %s", labels(fc).UTF8String);
    CHECK([labels([SFIChoices choicesFor:[SFIItem itemWithJSON:@{@"kind": @"folder", @"title": @"Verlauf", @"page": @"h"}] toPhone:NO channels:NO here:nil]) isEqualToString:@"Öffnen"],
          "a folder one can't follow: only Öffnen");
    // a tile follows its item's new state in place
    SFIShelf *shelf = [SFIShelf shelfWithJSON:@{@"items": @[@{@"kind": @"video", @"id": @"a", @"title": @"A"}, @{@"kind": @"video", @"id": @"b", @"title": @"B"}]}];
    NSIndexSet *at = [shelf replaceItem:[SFIItem itemWithJSON:@{@"kind": @"video", @"id": @"b", @"title": @"B2"}]];
    CHECK(at.count == 1 && at.firstIndex == 1 && [((SFIItem *)shelf.items[1]).title isEqualToString:@"B2"], "replaceItem: the tile of the same id");
}

// the player's and the TV remote's time: texts, seek targets, the TV's position between status answers
static void testTimeline(void) {
    CHECK([SFIClockText(65.9) isEqualToString:@"1:05"] && [SFIClockText(3723) isEqualToString:@"1:02:03"] && [SFIClockText(-3) isEqualToString:@"0:00"]
          && [SFIClockText(NAN) isEqualToString:@"0:00"], "clock texts as the TV writes them");
    CHECK([SFIRemainingText(10.4, 60) isEqualToString:@"\u22120:50"], "remaining: %s", SFIRemainingText(10.4, 60).UTF8String);
    CHECK([SFIRemainingText(70, 60) isEqualToString:@"\u22120:00"], "remaining past the end is 0");
    NSDate *noon = [NSDate dateWithTimeIntervalSince1970:12 * 3600 - NSTimeZone.localTimeZone.secondsFromGMT];
    CHECK([SFIEndsAtText(90 * 60, noon) isEqualToString:@"Endet um 13:30"], "ends at: %s", SFIEndsAtText(90 * 60, noon).UTF8String);
    CHECK(SFISeekTarget(5, -10, 60) == 0 && SFISeekTarget(55, 10, 60) == 58 && SFISeekTarget(20, 10, 60) == 30 && SFISeekTarget(20, 100, 0) == 120,
          "seek targets stay inside the video");
    SFITvState *playing = [SFITvState stateWithJSON:@{@"item": @{@"kind": @"video", @"id": @"v"}, @"state": @"playing", @"position": @12, @"duration": @60, @"live": @NO}];
    SFITvClock *c = [SFITvClock clockWithState:playing at:100];
    CHECK(c.running && [c positionAt:100] == 12 && [c positionAt:105.5] == 17.5 && [c positionAt:1000] == 60, "a playing TV counts on, never past the end");
    SFITvClock *sought = [c clockAtPosition:40 at:200];
    CHECK([sought positionAt:201] == 41 && sought.state == playing, "a seek sent from here counts on from its target");
    SFITvState *paused = [SFITvState stateWithJSON:@{@"item": @{@"kind": @"video", @"id": @"v"}, @"state": @"paused", @"position": @12, @"duration": @60, @"live": @NO}];
    CHECK(![SFITvClock clockWithState:paused at:0].running && [[SFITvClock clockWithState:paused at:0] positionAt:50] == 12, "a paused TV stays");
    SFITvState *buffering = [SFITvState stateWithJSON:@{@"item": @{@"kind": @"video", @"id": @"v"}, @"state": @"buffering", @"position": @12, @"duration": @60, @"live": @NO}];
    CHECK([[SFITvClock clockWithState:buffering at:0] positionAt:50] == 12, "a buffering TV waits");
    SFITvState *live = [SFITvState stateWithJSON:@{@"item": @{@"kind": @"live", @"id": @"l"}, @"state": @"playing", @"position": @0, @"duration": @0, @"live": @YES}];
    CHECK(![SFITvClock clockWithState:live at:0].running, "live has no position to count");
    NSDictionary *control = example(@"tvControl.200");
    SFITvState *answered = [SFITvState stateWithJSON:control[@"tv"]];
    CHECK(answered && answered.duration > 0 && answered.item.stored, "tvControl.200: the TV's state with its stored item (to continue here)");
}

static BOOL same(SFIRGBA c, double r, double g, double b, double a) {
    return fabs(c.r - r / 255.0) < 1e-6 && fabs(c.g - g / 255.0) < 1e-6 && fabs(c.b - b / 255.0) < 1e-6 && fabs(c.a - a) < 1e-6;
}

// the themes of /info (SFIThemeTokens): parsed as the spec writes them, gaps filled from home, home's from the TV's base
static void testThemes(void) {
    SFIRGBA c;
    CHECK(SFIParseColor(@"rgba(255,128,0,0.5)", &c) && same(c, 255, 128, 0, 0.5), "rgba() colours");
    CHECK(SFIParseColor(@"#fa7d19", &c) && same(c, 250, 125, 25, 1), "#rrggbb colours (Item.tint)");
    CHECK(!SFIParseColor(@"rgba(300,0,0,1)", &c) && !SFIParseColor(@"rgba(1,2,3)", &c) && !SFIParseColor(@"#12345", &c)
          && !SFIParseColor(@"red", &c) && !SFIParseColor(@"#12345g", &c) && !SFIParseColor(nil, &c), "unreadable colours are refused");
    CHECK(SFIDarkTextOn((SFIRGBA){1, 1, 1, 1}) && !SFIDarkTextOn((SFIRGBA){0.85, 0, 0.1, 1}) && !SFIDarkTextOn((SFIRGBA){0, 0, 0, 1}),
          "dark text on white, white on ORF red and black");

    // the recorded answer: every theme parses and is complete
    NSDictionary *themes = [SFIInfo themesWithJSON:SFIDict(example(@"info.200"))[@"themes"]];
    SFIThemeTokens *home = themes[@"home"], *ex = themes[@"example"];
    CHECK(home && ex, "info.200: home and the Example app's theme");
    CHECK([home.wordmark isEqualToString:@"Sofa"] && !home.light && home.corner > 0 && home.fontBold.length, "home's tokens");
    CHECK([ex.wordmark isEqualToString:@"Beispiel"] && ex.headerMark == SFIHeaderMarkDot && !ex.logoImg, "the Example app: wordmark and dot, no logo");
    SFIRGBA bg = [ex color:SFIColorBackground], hbg = [home color:SFIColorBackground];
    CHECK(bg.r != hbg.r || bg.g != hbg.g || bg.b != hbg.b, "the Example app has its own background");

    // missing tokens: home's; home's missing ones: the TV's base
    SFIThemeTokens *sparse = [SFIThemeTokens tokensWithJSON:@{@"accent": @"rgba(216,0,27,1)", @"light": @YES, @"fonts": @{@"wordmark": @"HelveticaNeue-CondensedBlack"},
                                                             @"corner": @"6", @"headerMark": @"zigzag", @"logoImg": @"/img/x"} name:@"orf" base:home];
    CHECK(same([sparse color:SFIColorAccent], 216, 0, 27, 1), "a theme's own accent");
    SFIRGBA ht = [home color:SFIColorText];
    CHECK(same([sparse color:SFIColorText], ht.r * 255, ht.g * 255, ht.b * 255, ht.a), "a missing colour is home's");
    CHECK(sparse.light && [sparse.fontWordmark isEqualToString:@"HelveticaNeue-CondensedBlack"] && [sparse.fontRegular isEqualToString:home.fontRegular],
          "light, its wordmark font, the rest of the fonts home's");
    CHECK(sparse.corner == home.corner, "a corner of the wrong type is home's");
    CHECK(sparse.headerMark == home.headerMark, "an unknown header mark is home's");
    CHECK([sparse.logoImg isEqualToString:@"/img/x"] && [sparse.wordmark isEqualToString:home.wordmark], "its logo; the wordmark home's");
    SFIThemeTokens *bare = [SFIInfo themesWithJSON:@{@"home": @{}, @"x": @{}}][@"x"];
    SFIThemeTokens *base = SFIThemeTokens.fallback;
    CHECK(bare && same([bare color:SFIColorBackground], 0x10, 0x11, 0x14, 1) && bare.corner == base.corner && [bare.wordmark isEqualToString:@"Sofa"] && !bare.logoImg,
          "an empty home and theme: the TV's base");
    CHECK([SFIInfo themesWithJSON:nil][@"home"] == base && [SFIInfo themesWithJSON:@{@"x": @5}][@"x"] == nil, "no themes: home is the base; a non-object is no theme");
    CHECK([[SFIInfo.shared theme:@"nothing"].name isEqualToString:@""], "before /info: the TV's base");
}

// End cards: the recorded stream's (the Example app's four kinds), their place over the picture, their window
static void testEndCards(void) {
    SFIStream *s = [SFIStream streamWithJSON:example(@"play.200")];
    CHECK(s.endCards.count == 4, "play.200: the four end cards");
    NSMutableSet *kinds = [NSMutableSet set];
    for (SFIEndCard *c in s.endCards) {
        [kinds addObject:@(c.kind)];
        CHECK(c.item != nil && c.title.length > 0 && c.width > 0 && c.aspectRatio > 0, "an end card has its item, title and size");
        if (c.kind == SFIEndCardVideo) CHECK(c.item.kind == SFIItemVideo && c.item.stored, "a video card plays its item");
        if (c.kind == SFIEndCardPlaylist) CHECK(c.item.kind == SFIItemFolder && c.item.page, "a playlist card opens its page");
        if (c.kind == SFIEndCardChannel) CHECK(c.item.kind == SFIItemFolder && c.item.itemID && c.round, "a channel card opens the show page, round");
        if (c.kind == SFIEndCardFollow) CHECK(c.item.followable && c.round, "a follow card knows the follow state");
    }
    CHECK(kinds.count == 4, "every kind once");
    // a 16:9 picture letterboxed in a 4:3 box: the card is placed on the picture, not the box
    SFIBox pic = SFIAspectFit(1920, 1080, (SFIBox){0, 0, 400, 300});
    CHECK(pic.x == 0 && pic.y == 38 && pic.w == 400 && pic.h == 225, "aspect fit: letterboxed (%g %g %g %g)", pic.x, pic.y, pic.w, pic.h);
    SFIBox unknown = SFIAspectFit(0, 0, (SFIBox){0, 0, 160, 160});
    CHECK(unknown.h == 90, "an unknown size counts as 16:9");
    SFIEndCard *v = [SFIEndCard cardWithJSON:@{@"kind": @"video", @"item": @{@"kind": @"video", @"title": @"x"}, @"left": @0.5, @"top": @0.1,
                                               @"width": @0.4, @"aspectRatio": @2, @"start": @10, @"end": @20}];
    SFIBox b = [v boxIn:pic];
    CHECK(b.x == 200 && b.y == 38 + round(22.5) && b.w == 160 && b.h == 80, "the card's box (%g %g %g %g)", b.x, b.y, b.w, b.h);
    CHECK(![v shownAt:9.9] && [v shownAt:10] && [v shownAt:19.9] && ![v shownAt:20], "its window: start to end");
    SFIEndCard *f = [SFIEndCard cardWithJSON:@{@"kind": @"follow", @"item": @{@"kind": @"folder", @"id": @"c", @"following": @NO}, @"left": @0,
                                               @"top": @0, @"width": @0.1, @"aspectRatio": @1.3, @"start": @5}];
    CHECK(f.round && [f boxIn:pic].w == [f boxIn:pic].h && [f shownAt:1e6], "a round one is a circle, without end until the video ends");
    SFIEndCard *poll = [SFIEndCard cardWithJSON:@{@"kind": @"poll", @"item": @{@"kind": @"video"}, @"left": @0, @"top": @0, @"width": @0.1, @"aspectRatio": @1}];
    CHECK(poll == nil, "an unknown kind is no card");
    SFIEndCard *bare = [SFIEndCard cardWithJSON:@{@"kind": @"video", @"left": @0, @"top": @0, @"width": @0.1, @"aspectRatio": @1}];
    CHECK(bare == nil, "a card needs its item");
}

int main(void) {
    @autoreleasepool {
        testModel();
        testConnectLink();
        testHello();
        testBackoff();
        testQuery();
        testErrors();
        testChoices();
        testTimeline();
        testThemes();
        testEndCards();
        DPTestsRun(&checks, &failures);
        printf("%d checks, %d failed\n", checks, failures);
    }
    return failures ? 1 : 0;
}
