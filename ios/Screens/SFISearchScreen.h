// SFISearchScreen - searching an app (GET /search?app=&q=): the apps with a search to choose from,
// the household's recent searches before typing, suggestions while typing (GET /suggest), the results
// as a page of shelves - all in the theme of the app searched (as the TV's search in an app).
#import <UIKit/UIKit.h>
#import "SFINavigation.h"

@interface SFISearchScreen : UIViewController <SFIThemed>
// the app to search in first (an action tile's arg); nil: the first app with a search
@property (nonatomic, copy) NSString *appID;
@end
