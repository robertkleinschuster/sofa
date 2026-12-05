// SFIOpen - what a tap on a tile does (Item.kind): a video or live channel plays, a folder opens its
// page (or the show page of its showRef), an action opens an app's start page or its search.
#import <UIKit/UIKit.h>
#import "SFIModel.h"

@interface SFIOpen : NSObject
+ (void)item:(SFIItem *)item from:(UIViewController *)from;
+ (void)show:(SFIItem *)item from:(UIViewController *)from;   // the show page (a folder's, or a video's showRef)
@end
