// SFISearchScreen - searching an app (GET /search?app=&q=): the apps with a search to choose from,
// the household's recent searches before typing, suggestions while typing (GET /suggest), the results
// as a page of shelves.
#import <UIKit/UIKit.h>

@interface SFISearchScreen : UIViewController
// the app to search in first (an action tile's arg); nil: the first app with a search
@property (nonatomic, copy) NSString *appID;
@end
