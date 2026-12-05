// SFIInfo - what the paired Sofa offers (GET /info): its apps (and which have a search), the themes'
// tokens, this device's name and the Mac's short name. Loaded once per pairing, kept in memory.
#import "SFICompat.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFIApp : NSObject
@property (nonatomic, readonly) NSString *appID, *name, *summary;
@property (nonatomic, readonly) BOOL search;
@property (nonatomic, readonly) BOOL channels;   // its shows are channels (YouTube): „Zum Kanal“
@property (nonatomic, readonly, nullable) NSString *searchPlaceholder;
@end

@interface SFIInfo : NSObject
+ (instancetype)shared;
@property (nonatomic, readonly) NSArray *apps;              // SFIApp
@property (nonatomic, readonly) NSDictionary *themes;       // name -> the Theme JSON
@property (nonatomic, readonly, nullable) NSString *device, *host;
@property (nonatomic, readonly) BOOL loaded;
- (void)load:(void (^)(NSError *_Nullable error))done;      // answers at once when loaded
- (nullable SFIApp *)app:(nullable NSString *)appID;
@end

NS_ASSUME_NONNULL_END
