// SFIPageScreen - a page of Sofa (Page: shelves of tiles) - the start page, an app's start page, a
// folder's page - in its theme, as the TV shows it: the app's brand at the top left (SFIBrand), "Suche"
// for an app that searches, the page's title below an app's start, its shelves on the theme's ground.
// Rails scroll sideways, grids wrap; a rail loads more (GET /more/{handle}) as it nears its end; pull to
// reload; a 410 page_gone loads the start page again. A tap goes to SFIOpen.
//
// The theme is known before the page (the tile that opened it names it), so the bars change with the
// slide; the page is shown once the themes (/info) and the brand's logo are there - it never changes its
// look after it appeared (an answer naming another theme, rare, crossfades).
#import <UIKit/UIKit.h>
#import "SFIAPI.h"
#import "SFINavigation.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFIPageScreen : UIViewController <SFIThemed>
// path below /api/v1: "home", "app/<id>", "page/<handle>", "show" (query ref, title); theme: the page's as
// far as known (the opening item's `theme`, an app's id), nil: home
- (instancetype)initWithPath:(NSString *)path query:(nullable NSDictionary *)query title:(nullable NSString *)title
                       theme:(nullable NSString *)theme NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithNibName:(nullable NSString *)nib bundle:(nullable NSBundle *)bundle NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
- (void)reload;
@end

NS_ASSUME_NONNULL_END
