// SFStartPage - gathering the viewer's rows for an app and composing them (SFStartPage.m).
#import "SFStartPage.h"
#import "SFApp.h"
#import "SFStore.h"
#import "SFLibrary.h"
#import "SFFollows.h"
#import "SFDownloads.h"
#import "SFWatchLater.h"
#import "SFSearch.h"
#import "SFLibraryPages.h"

SFPageLoader SFStartPageLoader(NSString *source) {
    Class<SFApp> app = [SFAppRegistry appNamed:source];
    if (!app) return nil;
    SFPageLoader own = [app homeLoader];
    BOOL follows = !([app respondsToSelector:@selector(homeIncludesFollows)] && [app homeIncludesFollows]);
    NSString *unreachable = SFUnreachableText([app appName]);
    return ^(SFPageDone done) {
        own(^(SFPage *page, NSError *err) {
            [[SFLibrary shared] whenReady:^{
                SFStartPageParts *parts = [SFStartPageParts new];
                parts.continueItems = [[SFStore shared] continueWatching:20 source:source];
                parts.watchLater = [[SFWatchLater shared] items:source];
                if (follows) {
                    SFFollows *fo = [SFFollows shared];
                    parts.latestEpisodes = [fo latest:30 source:source];
                    NSMutableArray *mine = [NSMutableArray new];
                    for (SFItem *f in [fo follows:source]) { f.style = SFTileStyleWide; [mine addObject:f]; }
                    SFDownloads *dl = [SFDownloads shared];
                    BOOL anyDL = [dl bytesUsedFor:source] > 0;
                    for (SFItem *a in [dl active]) if ([a.source isEqualToString:source]) anyDL = YES;
                    if (anyDL) [mine addObject:[SFLibraryPages downloadsTile:source]];
                    parts.myShows = mine;
                }
                parts.searchTile = SFHasSearch(source) ? SFSearchTile(source) : nil;
                SFPage *p = SFComposeStartPage(page, parts, source, unreachable);
                done(p, p ? nil : err);
            }];
        });
    };
}
