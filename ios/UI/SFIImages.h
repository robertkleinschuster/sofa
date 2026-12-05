// SFIImages - pictures of the API (signed /img/... paths): fetched with the session's cache, decoded
// off the main thread at the size they are shown, kept in memory (NSCache) and on disk (URLCache).
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SFIImages : NSObject
+ (instancetype)shared;
// done on the main queue; nil when it failed. The returned token cancels (a reused cell).
- (nullable id)load:(nullable NSString *)path size:(CGSize)points done:(void (^)(UIImage *_Nullable image))done;
- (void)cancel:(nullable id)token;
@end

NS_ASSUME_NONNULL_END
