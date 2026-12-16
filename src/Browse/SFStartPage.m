#import "SFStartPage.h"

@implementation SFStartPageParts
@end

SFPage *SFComposeStartPage(SFPage *app, SFStartPageParts *parts, NSString *theme, NSString *unreachable) {
    NSMutableArray *mine = [NSMutableArray new];   // the viewer's rows after "Weiterschauen"
    if (parts.watchLater.count) [mine addObject:[SFShelf shelf:@"Später ansehen" style:SFTileStyleLandscape items:parts.watchLater]];
    if (parts.latestEpisodes.count) [mine addObject:[SFShelf shelf:@"Neue Folgen" style:SFTileStyleLandscape items:parts.latestEpisodes]];
    if (parts.myShows.count) [mine addObject:[SFShelf shelf:@"Meine Sendungen" style:SFTileStyleWide items:parts.myShows]];
    SFShelf *cont = parts.continueItems.count ? [SFShelf shelf:@"Weiterschauen" style:SFTileStyleLandscape items:parts.continueItems] : nil;
    if (!app && !cont && !mine.count) return nil;
    NSMutableArray *own = [app.shelves mutableCopy] ?: [NSMutableArray new];
    // the search tile: first in the app's navigation row, else a row of its own
    SFShelf *nav = nil;
    for (SFShelf *s in own) if (s.navigation && s.layout == SFShelfRail) { nav = s; break; }
    SFItem *search = parts.searchTile;
    if (search && nav) { search.style = nav.style; nav.items = [@[search] arrayByAddingObjectsFromArray:nav.items ?: @[]]; search = nil; }
    NSMutableArray *sh = [NSMutableArray new];
    if (cont) { [sh addObject:cont]; [sh addObjectsFromArray:mine]; [sh addObjectsFromArray:own]; }
    else {   // the app opens on its own content
        if (own.count) [sh addObject:own[0]];
        [sh addObjectsFromArray:mine];
        if (own.count > 1) [sh addObjectsFromArray:[own subarrayWithRange:NSMakeRange(1, own.count - 1)]];
    }
    if (search) [sh insertObject:[SFShelf shelf:nil style:SFTileStyleWide items:@[search]] atIndex:MIN((NSUInteger)1, sh.count)];
    SFPage *p = app ?: [SFPage page:nil theme:theme shelves:@[]];
    p.shelves = sh;
    if (!app) p.emptyText = unreachable;
    return p;
}
