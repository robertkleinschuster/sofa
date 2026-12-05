// SFICoreTests - the Core layer on the Mac (tools/ios test): the model against the API's recorded
// answers (api/examples, recorded by tools/test-api from a real Sofa), the install page's link, the errors.
#import <Foundation/Foundation.h>
#import "SFIModel.h"
#import "SFIConnection.h"
#import "SFIAPI.h"
#import "SFIChoices.h"

static int failures = 0, checks = 0;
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
    CHECK([l.host isEqualToString:@"tv.example.ts.net:443"], "the install page's link gives the host");
    CHECK([SFIConnectLink linkFromURL:[NSURL URLWithString:@"sofa://connect?host=x.ts.net"]] == nil, "a link without a port is none");
    CHECK([SFIConnectLink linkFromURL:[NSURL URLWithString:@"sofa://connect?host=x.ts.net&port=44a"]] == nil, "the port is digits");
    CHECK([SFIConnectLink linkFromURL:[NSURL URLWithString:@"sofa://connect?host=x.ts.net%2Fevil&port=443"]] == nil, "the host is a name");
    CHECK([SFIConnectLink linkFromURL:[NSURL URLWithString:@"https://connect?host=x&port=1"]] == nil, "only sofa:");
    CHECK([SFIConnectLink linkFromURL:[NSURL URLWithString:@"sofa://other?host=x&port=1"]] == nil, "only connect");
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

int main(void) {
    @autoreleasepool {
        testModel();
        testConnectLink();
        testQuery();
        testErrors();
        testChoices();
        printf("%d checks, %d failed\n", checks, failures);
    }
    return failures ? 1 : 0;
}
