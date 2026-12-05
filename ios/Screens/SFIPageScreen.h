// SFIPageScreen - a page of Sofa (Page: shelves of tiles) - the start page, an app's start page, a
// folder's page: rails scroll sideways, grids wrap; a rail loads more (GET /more/{handle}) as it nears
// its end; pull to reload; a 410 page_gone loads the start page again. A tap goes to SFIOpen.
#import <UIKit/UIKit.h>
#import "SFIAPI.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFIPageScreen : UIViewController
// path below /api/v1: "home", "app/<id>", "page/<handle>", "show" (query ref, title)
- (instancetype)initWithPath:(NSString *)path query:(nullable NSDictionary *)query title:(nullable NSString *)title NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithNibName:(nullable NSString *)nib bundle:(nullable NSBundle *)bundle NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
- (void)reload;
@end

NS_ASSUME_NONNULL_END
