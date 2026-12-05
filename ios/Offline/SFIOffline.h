// SFIOffline - videos kept on this device to watch without Sofa (docs/ios.md "Downloads"). A phone's
// copy always comes from the TV's copy: an item not yet on the TV is downloaded there first (POST /mark
// download - the TV's own pace, no extra traffic at the sources), then its stream (POST /play, the
// device's formats) is fetched whole by AVAssetDownloadURLSession - in the background, resumed by the
// system - and played from the app's container. The list survives restarts (Application Support).
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import "SFIModel.h"

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const SFIOfflineChanged;   // a download's state or progress changed

typedef NS_ENUM(NSInteger, SFIOfflineState) {
    SFIOfflineOnTV,        // waiting for the TV's copy
    SFIOfflineLoading,     // fetching to this device
    SFIOfflineDone,
    SFIOfflineFailed,
};

@interface SFIOfflineVideo : NSObject
@property (nonatomic, readonly) NSString *key;          // the item's id
@property (nonatomic, readonly) SFIItem *item;
@property (nonatomic, readonly) SFIOfflineState state;
@property (nonatomic, readonly) double progress;        // 0...1 while loading
@property (nonatomic, readonly, nullable) NSString *failure;
@property (nonatomic, readonly, nullable) AVURLAsset *asset;   // when done
@property (nonatomic, readonly) long long bytes;        // on disk, when done
@end

@interface SFIOffline : NSObject
+ (instancetype)shared;
@property (nonatomic, readonly) NSArray *videos;        // SFIOfflineVideo, newest first
- (nullable SFIOfflineVideo *)videoFor:(SFIItem *)item;
- (void)add:(SFIItem *)item;                            // start (or retry a failed one)
- (void)remove:(SFIOfflineVideo *)video;
// the app is in front: check the TV for copies that are waiting
- (void)resume;
// the system woke the app for the background session
- (void)handleBackgroundEvents:(NSString *)identifier done:(void (^)(void))done;
@end

NS_ASSUME_NONNULL_END
