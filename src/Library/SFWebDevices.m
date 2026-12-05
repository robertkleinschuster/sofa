#import "SFWebDevices.h"
#import "SFStore.h"
#import "SFJSON.h"

NSString *const SFWebDevicesDidChangeNotification = @"SFWebDevicesDidChangeNotification";
static NSString *const kSetting = @"web.devices";   // SFStore: the list (JSON)
static const NSTimeInterval kSeenEvery = 60;
static const NSUInteger kMax = 30;

@interface SFWebDevice ()
@property (nonatomic, copy) NSString *node, *name, *login;
@property (nonatomic) NSTimeInterval seen;
@end
@implementation SFWebDevice
+ (instancetype)fromJSON:(NSDictionary *)j {
    NSString *node = str(j[@"node"]);
    if (!node.length) return nil;
    SFWebDevice *d = [SFWebDevice new];
    d.node = node; d.name = str(j[@"name"]) ?: node; d.login = str(j[@"login"]) ?: @""; d.seen = [num(j[@"seen"]) doubleValue];
    return d;
}
- (NSDictionary *)json { return @{@"node": _node, @"name": _name, @"login": _login, @"seen": @(_seen)}; }
@end

@implementation SFWebDevices {
    NSMutableArray *_list;
}

+ (instancetype)shared {
    static SFWebDevices *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [SFWebDevices new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _list = [NSMutableArray new];
        NSData *d = [[[SFStore shared] setting:kSetting] dataUsingEncoding:NSUTF8StringEncoding];
        for (id j in arr(d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil)) {
            SFWebDevice *x = [SFWebDevice fromJSON:dict(j)];
            if (x) [_list addObject:x];
        }
    }
    return self;
}

- (NSArray *)devices { return [_list copy]; }

- (void)saw:(SFWebPeer *)peer {
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    SFWebDevice *known = nil;
    for (SFWebDevice *x in _list) if ([x.node isEqualToString:peer.node]) known = x;
    if (known && now - known.seen < kSeenEvery && [known.name isEqualToString:peer.name]) return;
    SFWebDevice *x = known ?: [SFWebDevice fromJSON:@{@"node": peer.node}];
    x.name = peer.name; x.login = peer.login; x.seen = now;
    [_list removeObject:x];
    [_list insertObject:x atIndex:0];
    while (_list.count > kMax) [_list removeLastObject];
    [self save];
    if (!known) SFLog(@"web: a new device: %@ (%@)", x.name, x.node);
}

- (void)forget { [_list removeAllObjects]; [self save]; }

- (void)save {
    NSMutableArray *out = [NSMutableArray new];
    for (SFWebDevice *x in _list) [out addObject:x.json];
    NSData *d = [NSJSONSerialization dataWithJSONObject:out options:0 error:nil];
    [[SFStore shared] setSetting:[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] forKey:kSetting];
    [[NSNotificationCenter defaultCenter] postNotificationName:SFWebDevicesDidChangeNotification object:self];
}

@end
