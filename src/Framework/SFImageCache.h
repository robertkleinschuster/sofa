// The pictures every image layer shows (SFImageCache.m): decoded at the size shown, shared memory and
// disk cache, one fetch per picture.
#import "SFCore.h"

@interface SFImageCache : NSObject
+ (instancetype)shared;
- (void)imageForSource:(NSString *)src maxPixel:(CGFloat)px blurred:(BOOL)blur
            completion:(void (^)(CGImageRef img))done;   // done on the main thread
- (void)trim;
@end

// Set by the shell while Sofa rests: new pictures are kept in memory only, not written to the disk cache
// (the disk stays quiet with the screen off; one that drops out of memory and is loaded again awake is
// stored then).
extern BOOL SFImageDiskWritesPaused;
