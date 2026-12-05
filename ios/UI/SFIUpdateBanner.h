// SFIUpdateBanner - a quiet card above the tab bar (App/SFIUpdates decides when): a symbol, a title, a
// line or two, an optional action button and a close button. It slides in, never covers the content's
// controls beyond its own height, and goes when closed or when SFIUpdates takes it away.
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SFIUpdateBanner : UIView
- (instancetype)initWithSymbol:(NSString *)symbol title:(NSString *)title detail:(NSString *)detail action:(nullable NSString *)action;
@property (nonatomic, copy, nullable) void (^onAction)(void);
@property (nonatomic, copy, nullable) void (^onClose)(void);
// into `view` (animated): above `bar` (the tab bar) when given, else above the safe area's bottom
- (void)showIn:(UIView *)view above:(nullable UIView *)bar;
- (void)hide;   // fades out and leaves its superview
@end

NS_ASSUME_NONNULL_END
