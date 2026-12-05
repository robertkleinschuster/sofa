// SFIItemPreview - the head of an item's menu (a long press on a tile), as the TV's info panel shows it: the
// picture, title, subtitle, a channel's now and next, the plot, the copy protection note.
#import <UIKit/UIKit.h>
#import "SFIModel.h"

@interface SFIItemPreview : UIViewController
- (instancetype)initWithItem:(SFIItem *)item NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithNibName:(NSString *)n bundle:(NSBundle *)b NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)c NS_UNAVAILABLE;
@end
