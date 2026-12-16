// SFStartPage - an app's start page as every app gets it: the app delivers only its own shelves
// (SFApp homeLoader); what belongs to the viewer is added here, the same way for every app:
//   Weiterschauen · Später ansehen · Neue Folgen · Meine Sendungen (followed shows + this app's
//   downloads; not when the app shows its follows itself, homeIncludesFollows) · the app's shelves
// The viewer's rows follow "Weiterschauen"; without it they follow the app's first shelf - the app
// opens on its own content. The "Suche" tile leads the app's navigation row (SFShelf navigation),
// else it is a row of its own in second place. Nothing is found by a shelf's title.
#import "SFModel.h"

// What a start page holds besides the app's own shelves (empty arrays: none).
@interface SFStartPageParts : NSObject
@property (nonatomic, copy) NSArray *continueItems, *watchLater, *latestEpisodes, *myShows;
@property (nonatomic, strong) SFItem *searchTile;   // nil: the app has no search
@end

// The composed page (pure; tests/units/startpage.m). `app` nil: the app's page failed - the
// viewer's rows still show, with `unreachable` as the page's text; nil when there is nothing at all.
SFPage *SFComposeStartPage(SFPage *app, SFStartPageParts *parts, NSString *theme, NSString *unreachable);

// The start page loader of the app `source` (nil for an unknown app).
SFPageLoader SFStartPageLoader(NSString *source);
