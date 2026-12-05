// SFIActions - what can be done with an item besides opening it, as the TV's options menu offers it
// (POST /mark): Später ansehen, gesehen / nicht gesehen, folgen, aus Weiterschauen entfernen, auf dem
// Fernseher abspielen, auf dem Fernseher herunterladen. `changed` gets the item as it is now.
#import <UIKit/UIKit.h>
#import "SFIModel.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFIActions : NSObject
+ (nullable UIMenu *)menuFor:(SFIItem *)item from:(UIViewController *)from changed:(void (^)(SFIItem *_Nullable now))changed;
// POST /mark with the fields; tells the viewer a failure (or the TV's toast for a download)
+ (void)mark:(SFIItem *)item fields:(NSDictionary *)fields from:(UIViewController *)from changed:(void (^)(SFIItem *_Nullable now))changed;
+ (void)toast:(NSString *)message from:(UIViewController *)from;
@end

NS_ASSUME_NONNULL_END
