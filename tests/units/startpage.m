// sources: src/Browse/SFStartPage.m src/Core/SFModel.m
// flags: -Isrc/Browse -Isrc/Library
// SFStartPage (2026-12-16, one start page for every app): the app delivers its own shelves only;
// the viewer's rows come in one order for every app - after "Weiterschauen", or after the app's first
// shelf when there is none (the app opens on its own content); "Suche" leads the row the app marks
// as its navigation (never found by a title), else it is a row of its own in second place; a failed
// app page still shows the viewer's rows with the library's wording. Also the shared search page
// text and SFJoin (answers in order, NSNull for none, on the main thread).
#import "SFStartPage.h"
#import <AppKit/AppKit.h>

BOOL SFDevMode = NO;   // main.m's, for SFCore.m
@interface SFAppRegistry : NSObject @end   // SFModel.m refers to it (resolving refs: not used here)
@implementation SFAppRegistry @end
static int fails = 0;
#define CHECK(c, msg) do { if (!(c)) { fprintf(stderr, "FAIL %s (%s:%d)\n", msg, __FILE__, __LINE__); fails++; } } while (0)

static SFItem *item(NSString *t) { SFItem *i = [SFItem new]; i.title = t; i.identifier = t; return i; }
static NSString *titles(SFPage *p) {
    NSMutableArray *o = [NSMutableArray new];
    for (SFShelf *s in p.shelves) [o addObject:s.title ?: [NSString stringWithFormat:@"(%@)", [s.items.firstObject title]]];
    return [o componentsJoinedByString:@", "];
}
static SFPage *appPage(BOOL nav) {
    SFShelf *a = [SFShelf shelf:@"Highlights" style:SFTileStyleLandscape items:@[item(@"h")]];
    SFShelf *n = [SFShelf shelf:@"Stöbern" style:SFTileStyleWide items:@[item(@"A-Z")]];
    n.navigation = nav;
    SFShelf *b = [SFShelf shelf:@"Neu" style:SFTileStyleLandscape items:@[item(@"n")]];
    return [SFPage page:nil theme:@"x" shelves:@[a, n, b]];
}

int main(void) {
    @autoreleasepool {
        SFStartPageParts *all = [SFStartPageParts new];
        all.continueItems = @[item(@"c")]; all.watchLater = @[item(@"w")]; all.latestEpisodes = @[item(@"e")]; all.myShows = @[item(@"m")];
        all.searchTile = item(@"Suche");
        SFPage *p = SFComposeStartPage(appPage(YES), all, @"x", @"X ist gerade nicht erreichbar.");
        CHECK([titles(p) isEqualToString:@"Weiterschauen, Später ansehen, Neue Folgen, Meine Sendungen, Highlights, Stöbern, Neu"], "the viewer's rows after Weiterschauen, then the app's");
        SFShelf *nav = p.shelves[5];
        CHECK([[nav.items.firstObject title] isEqualToString:@"Suche"] && nav.items.count == 2 && ((SFItem *)nav.items.firstObject).style == SFTileStyleWide, "Suche leads the navigation row, in its style");

        SFStartPageParts *some = [SFStartPageParts new];
        some.watchLater = @[item(@"w")]; some.searchTile = item(@"Suche");
        p = SFComposeStartPage(appPage(NO), some, @"x", @"-");
        CHECK([titles(p) isEqualToString:@"Highlights, (Suche), Später ansehen, Stöbern, Neu"], "no Weiterschauen: the app's first shelf leads; no navigation row: Suche second, as its own row; no empty rows");

        p = SFComposeStartPage(nil, all, @"x", @"X ist gerade nicht erreichbar.");
        CHECK(p && [p.emptyText isEqualToString:@"X ist gerade nicht erreichbar."] && [p.shelves.firstObject title] && [[p.shelves.firstObject title] isEqualToString:@"Weiterschauen"],
              "the app failed: the viewer's rows still show, with the library's words");
        CHECK(SFComposeStartPage(nil, [SFStartPageParts new], @"x", @"-") == nil, "nothing at all: no page (the loader's error shows)");

        // the library's wording
        CHECK([SFUnreachableText(@"ZDF") isEqualToString:@"ZDF ist gerade nicht erreichbar."], "unreachable text");
        SFPage *s = SFSearchResultsPage(@"tatort", @"x", @[[SFShelf grid:@"Videos" style:SFTileStyleLandscape items:@[]]]);
        CHECK([s.title isEqualToString:@"„tatort“"] && s.shelves.count == 0 && [s.emptyText isEqualToString:@"Keine Treffer für „tatort“."], "no hits: the empty shelf goes, the words come");
        s = SFSearchResultsPage(@"tatort", @"x", @[[SFShelf grid:@"Videos" style:SFTileStyleLandscape items:@[item(@"v")]]]);
        CHECK(s.shelves.count == 1 && !s.emptyText, "hits: no empty text");

        // SFJoin: answers in the tasks' order whatever order they come in, NSNull for none, main thread
        __block NSArray *got = nil; __block BOOL main = NO;
        SFJoin(@[^(void (^g)(id)) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC), dispatch_get_global_queue(0, 0), ^{ g(@"slow"); }); },
                 ^(void (^g)(id)) { g(nil); },
                 ^(void (^g)(id)) { g(@"fast"); g(@"again"); }], ^(NSArray *answers) { got = answers; main = [NSThread isMainThread]; });
        NSDate *until = [NSDate dateWithTimeIntervalSinceNow:2];
        while (!got && [until timeIntervalSinceNow] > 0) [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        NSArray *want = @[@"slow", [NSNull null], @"fast"];
        CHECK([got isEqualToArray:want] && main, "SFJoin: in order, NSNull for none, an answer counted once, on main");
    }
    if (fails) { fprintf(stderr, "%d failure(s)\n", fails); return 1; }
    printf("startpage ok\n");
    return 0;
}
