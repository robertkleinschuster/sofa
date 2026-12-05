// SFIImages - pictures of the API (signed /img/... paths): fetched with the session's cache, decoded
// off the main thread at the size they are shown (filling it, or fitted into it: logos), kept in memory (NSCache) and on disk (URLCache).
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SFIImages : NSObject
+ (instancetype)shared;
// done on the main queue; nil when it failed. The returned token cancels (a reused cell).
- (nullable id)load:(nullable NSString *)path size:(CGSize)points done:(void (^)(UIImage *_Nullable image))done;
// fit: the whole picture inside `points`, its transparency kept (logos); else it fills them (photos)
- (nullable id)load:(nullable NSString *)path size:(CGSize)points fit:(BOOL)fit done:(void (^)(UIImage *_Nullable image))done;
// the picture when it is in memory at that size (drawn at once: nothing fades in that was there)
- (nullable UIImage *)cached:(nullable NSString *)path size:(CGSize)points fit:(BOOL)fit;
- (void)cancel:(nullable id)token;
@end

NS_ASSUME_NONNULL_END
