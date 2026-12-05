// SFIBackoff - asking again after an answer that decided nothing yet (Sofa's 503 not_ready, a network
// error): 1, 2, 4, ... at most 30 s between tries, back to 1 s once an answer decides. One try is
// waiting at a time; a new `after:` replaces it, `cancel` drops it.
// Foundation only (Core layer).
#import "SFICompat.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFIBackoff : NSObject
// the wait before the next try (and the one after it doubled, up to the maximum)
- (NSTimeInterval)next;
// an answer decided: the next wait is the first again; a waiting try is dropped
- (void)reset;
// run `block` on the main queue after the next wait, unless cancelled, reset or replaced before
- (void)after:(void (^)(void))block;
- (void)cancel;
@property (nonatomic, readonly) BOOL waiting;   // a try is scheduled
@end

extern const NSTimeInterval SFIBackoffFirst, SFIBackoffMax;

NS_ASSUME_NONNULL_END
