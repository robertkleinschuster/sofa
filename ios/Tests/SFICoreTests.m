// SFICoreTests - the Core layer on the Mac (tools/ios test): the model against the API's recorded
// answers (api/examples, recorded by tools/test-api from a real Sofa), the pairing link, the errors.
#import <Foundation/Foundation.h>
#import "SFIModel.h"
#import "SFIAccount.h"
#import "SFIAPI.h"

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

static void testPairingLink(void) {
    SFIPairingLink *l = [SFIPairingLink linkFromURL:[NSURL URLWithString:@"https://example.github.io/sofa/pair#host=tv.example.ts.net:7443&code=123456"]];
    CHECK([l.host isEqualToString:@"tv.example.ts.net:7443"] && [l.code isEqualToString:@"123456"], "the TV's QR link gives host and code");
    CHECK([SFIPairingLink linkFromURL:[NSURL URLWithString:@"https://example.github.io/sofa/pair#host=x"]] == nil, "a link without a code is none");
    CHECK([SFIPairingLink linkFromURL:[NSURL URLWithString:@"http://example.github.io/sofa/pair#host=x&code=1"]] == nil, "only https");
    CHECK([SFIPairingLink linkFromURL:[NSURL URLWithString:@"https://example.org/other#host=x&code=1"]] == nil, "only the pairing path");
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
    for (NSString *n in @[@"home.401", @"page.410", @"media.410"]) {
        NSDictionary *b = example(n);
        CHECK(SFIStr(b[@"error"]) && SFIStr(b[@"code"]), "%s is {error, code}", n.UTF8String);
    }
}

int main(void) {
    @autoreleasepool {
        testModel();
        testPairingLink();
        testQuery();
        testErrors();
        printf("%d checks, %d failed\n", checks, failures);
    }
    return failures ? 1 : 0;
}
