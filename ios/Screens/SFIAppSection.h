// SFIAppSection - Settings' "App" section (docs/ios.md "Updates"): the installed version, until when the
// profile lets it launch, a published newer build with "Aktualisieren", and what the portal said
// (App/SFIUpdates). The settings screen hands the section's rows to it.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SFIAppSection : NSObject
- (NSInteger)rows;
- (NSString *)header;
- (nullable NSString *)footer;
- (UITableViewCell *)cellAt:(NSInteger)row;
- (BOOL)selectable:(NSInteger)row;
- (void)select:(NSInteger)row from:(UIViewController *)from;
@end

NS_ASSUME_NONNULL_END
