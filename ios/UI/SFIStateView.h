// SFIStateView - what a screen shows while it has no content: loading (a spinner after a moment, so a
// fast answer never flashes one), an error with "Erneut versuchen", or an empty page's sentence.
#import <UIKit/UIKit.h>

@interface SFIStateView : UIView
@property (nonatomic, copy) void (^retry)(void);
- (void)showLoading;
- (void)showError:(NSString *)message;
- (void)showEmpty:(NSString *)message;
- (void)hide;
@end
