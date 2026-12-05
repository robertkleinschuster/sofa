// SFIActions - an item's options (SFIChoices: the TV's options menu for the item's state) as a menu, and
// running one: play here or on the TV, POST /mark (asking first what can't be undone), the phone's
// copy, the show. `changed` gets the item as it is now.
#import <UIKit/UIKit.h>
#import "SFIModel.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFIActions : NSObject
// `here`: the show page it is shown on (its ref), if any - no link to the page one is on
+ (nullable UIMenu *)menuFor:(SFIItem *)item here:(nullable NSString *)here from:(UIViewController *)from changed:(void (^)(SFIItem *_Nullable now))changed;
+ (void)toast:(NSString *)message from:(UIViewController *)from;   // a short note that goes by itself
+ (void)tell:(NSString *)message from:(UIViewController *)from;    // a note with OK
@end

NS_ASSUME_NONNULL_END
