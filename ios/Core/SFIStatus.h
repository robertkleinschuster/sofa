// SFIStatus - Sofa's status (GET /status?since=, a long poll): what the TV plays and the TV's downloads
// on their way. Polls only while someone listens and the app is in front (docs/api.md: "poll only
// while visible"); every new answer is posted as SFIStatusChanged. Foundation only (Core layer).
#import "SFICompat.h"
#import "SFIModel.h"

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const SFIStatusChanged;

@interface SFIStatus : NSObject
+ (instancetype)shared;
@property (nonatomic, readonly, nullable) SFITvState *tv;      // nil: the TV plays nothing
@property (nonatomic, readonly) NSTimeInterval tvAt;           // when it arrived (systemUptime): SFITvClock counts on from it
@property (nonatomic, readonly) NSArray *downloads;            // SFIItem with dl
@property (nonatomic, readonly) BOOL known;                    // an answer arrived
// listeners: polling runs while at least one is registered and active is YES
- (void)addListener:(id)listener;
- (void)removeListener:(id)listener;
@property (nonatomic) BOOL active;                             // the app is in front
// ask now (after this device changed something on the TV)
- (void)refresh;
@end

NS_ASSUME_NONNULL_END
