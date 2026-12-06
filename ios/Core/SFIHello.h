// SFIHello - what GET /hello (docs/api.md "Access") says about this device, sorted by what follows:
// - allowed: Sofa lets this device in;
// - refused: Sofa's final no (`allowed: false` with its `refusal`, or 403 not_allowed);
// - undecided: Sofa can't tell yet (503 not_ready: its tailnet lookup is pending or failed, the people
//   are not known yet after a restart) or the network failed - nothing changes, ask again later;
// - no Sofa: something else answers there (or an answer no Sofa gives).
// Foundation only (Core layer).
#import "SFICompat.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SFIAccess) {
    SFIAccessAllowed,
    SFIAccessRefused,
    SFIAccessUndecided,
    SFIAccessNoSofa,
};

@interface SFIHello : NSObject
+ (instancetype)helloWithJSON:(nullable id)json error:(nullable NSError *)error;
@property (nonatomic, readonly) SFIAccess access;
// refused: Sofa's words (German); undecided, no Sofa: what to tell the viewer; allowed: nil
@property (nonatomic, readonly, nullable) NSString *message;
// Sofa says it can't decide yet (not_ready) - as opposed to the network failing
@property (nonatomic, readonly) BOOL notReady;
// where Sofa is to be used ("<full name>:<port>", feature `address`): a Sofa that moved to its own
// tailnet node names it at the old address too; nil when not said (an older Sofa) or not a tailnet host
@property (nonatomic, readonly, nullable) NSString *address;
// allowed: what this Sofa offers within the API version (`features`: ask for a feature, never a version)
@property (nonatomic, readonly) NSArray *features;
// the connection's refusal after this answer: a decision replaces it, anything else keeps `current`
- (nullable NSString *)refusalAfter:(nullable NSString *)current;
@end

// an answer of any request that decides nothing about this device: not_ready, or the network
BOOL SFIUndecided(NSError *_Nullable error);

NS_ASSUME_NONNULL_END
