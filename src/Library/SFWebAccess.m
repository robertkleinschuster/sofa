#import "SFWebAccess.h"
#import "SFTailnet.h"
#import "SFSettings.h"
#import "SFStore.h"
#import "SFJSON.h"

NSString *const SFWebAccessDidChangeNotification = @"SFWebAccessDidChangeNotification";
static NSString *const kDevicesSetting = @"web.devices";   // SFStore: the devices that used Sofa (JSON)
static const NSTimeInterval kKnownFor = 300;               // an address's identity, asked again after
static const NSTimeInterval kUnknownFor = 30;              // no tailnet device there: asked again after
static const NSTimeInterval kSeenEvery = 60;               // a device's "seen" written at most this often
static const NSUInteger kMaxDevices = 30;

@interface SFWebPeer ()
@property (nonatomic, copy) NSString *node, *name, *login;
@property (nonatomic) BOOL tagged;
@property (nonatomic) NSTimeInterval seen;
@end
@implementation SFWebPeer
+ (instancetype)fromJSON:(NSDictionary *)j {
    NSString *node = str(j[@"node"]);
    if (!node.length) return nil;
    SFWebPeer *p = [SFWebPeer new];
    p.node = node; p.name = str(j[@"name"]) ?: node; p.login = str(j[@"login"]) ?: @"";
    p.tagged = [num(j[@"tagged"]) boolValue]; p.seen = [num(j[@"seen"]) doubleValue];
    return p;
}
- (NSDictionary *)json { return @{@"node": _node, @"name": _name, @"login": _login, @"seen": @(_seen)}; }
@end

@implementation SFWebAccess {
    dispatch_queue_t _q;              // the lookups (the CLI blocks) and the cache
    NSMutableDictionary *_cache;      // address -> @[peer or NSNull, NSDate asked]
    NSMutableArray *_devices;         // SFWebPeer (main thread)
    NSArray *_people;
    NSDictionary *_testPeers;         // a dev instance's fixed identities (tools/test-api): address -> peer JSON
}

+ (instancetype)shared {
    static SFWebAccess *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [SFWebAccess new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _q = dispatch_queue_create("sofa.web.access", DISPATCH_QUEUE_SERIAL);
        _cache = [NSMutableDictionary new];
        _devices = [NSMutableArray new];
        for (id j in arr([NSJSONSerialization JSONObjectWithData:[[[SFStore shared] setting:kDevicesSetting] dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data] options:0 error:nil])) {
            SFWebPeer *p = [SFWebPeer fromJSON:dict(j)];
            if (p) [_devices addObject:p];
        }
        // a dev instance (tests): who is behind which address, and the tailnet's people - no Tailscale
        NSString *peers = SFDevMode ? SFDevEnv(@"SOFA_WEB_TEST_PEERS") : nil;
        if (peers) {
            _testPeers = dict([NSJSONSerialization JSONObjectWithData:[peers dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil]) ?: @{};
            _people = [SFDevEnv(@"SOFA_WEB_TEST_PEOPLE") componentsSeparatedByString:@","] ?: @[];
        } else _people = @[];
        [self refresh];
    }
    return self;
}

- (NSArray *)people { return _people; }
- (BOOL)ownerChosen { return SFWebOwner() != nil; }
- (NSString *)owner {
    NSString *chosen = SFWebOwner();
    if (chosen) return chosen;
    return _people.count == 1 ? _people.firstObject : nil;
}

- (void)chooseOwner:(NSString *)login {
    SFSetWebOwner(login);
    SFLog(@"web: access for the devices of %@", self.owner ?: @"(not settled)");
    [[NSNotificationCenter defaultCenter] postNotificationName:SFWebAccessDidChangeNotification object:self];
}

- (void)refresh {
    if (_testPeers) return;
    __weak SFWebAccess *ws = self;
    SFBackground(^{
        NSArray *people = arr([SFTailnet status][@"people"]);
        if (!people) return;   // Tailscale not answering: the last known stay
        SFMain(^{
            SFWebAccess *s = ws;
            if (!s || [people isEqualToArray:s->_people]) return;
            s->_people = people;
            [[NSNotificationCenter defaultCenter] postNotificationName:SFWebAccessDidChangeNotification object:s];
        });
    });
}

- (void)identify:(NSString *)address done:(void (^)(SFWebPeer *, NSString *))done {
    dispatch_async(_q, ^{
        NSArray *hit = self->_cache[address ?: @""];
        NSTimeInterval age = hit ? -[(NSDate *)hit[1] timeIntervalSinceNow] : INFINITY;
        SFWebPeer *peer = hit && hit[0] != [NSNull null] ? hit[0] : nil;
        if (!hit || age > (peer ? kKnownFor : kUnknownFor)) {
            NSDictionary *j = self->_testPeers ? dict(self->_testPeers[address ?: @""]) : [SFTailnet whois:address];
            peer = [SFWebPeer fromJSON:j];
            self->_cache[address ?: @""] = @[peer ?: [NSNull null], [NSDate date]];
        }
        SFMain(^{ [self decide:peer done:done]; });
    });
}

- (void)decide:(SFWebPeer *)peer done:(void (^)(SFWebPeer *, NSString *))done {
    NSString *owner = self.owner;
    if (!peer) { done(nil, @"Sofa kennt dieses Gerät nicht – es muss mit Tailscale im selben Netz sein."); return; }
    if (peer.tagged) { done(nil, [NSString stringWithFormat:@"„%@“ gehört keiner Person (ein Tailscale-Tag) – Sofa ist für persönliche Geräte.", peer.name]); return; }
    if (!owner) { [self refresh]; done(nil, @"Am Fernseher festlegen, wessen Geräte Sofa benutzen dürfen: Einstellungen → Sofa auf dem iPhone."); return; }
    if (![peer.login isEqualToString:owner]) { done(nil, [NSString stringWithFormat:@"„%@“ gehört nicht %@ – Sofa ist nur für dessen Geräte.", peer.name, owner]); return; }
    [self saw:peer];
    done(peer, nil);
}

// the TV's list: the device first, its "seen" now (written at most once a minute per device)
- (void)saw:(SFWebPeer *)peer {
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    SFWebPeer *known = nil;
    for (SFWebPeer *p in _devices) if ([p.node isEqualToString:peer.node]) known = p;
    if (known && now - known.seen < kSeenEvery && [known.name isEqualToString:peer.name]) return;
    SFWebPeer *p = known ?: [SFWebPeer fromJSON:@{@"node": peer.node}];
    p.name = peer.name; p.login = peer.login; p.seen = now;
    [_devices removeObject:p];
    [_devices insertObject:p atIndex:0];
    while (_devices.count > kMaxDevices) [_devices removeLastObject];
    [self saveDevices];
    if (!known) SFLog(@"web: a new device: %@ (%@)", p.name, p.node);
}

- (void)saveDevices {
    NSMutableArray *out = [NSMutableArray new];
    for (SFWebPeer *p in _devices) [out addObject:p.json];
    NSData *d = [NSJSONSerialization dataWithJSONObject:out options:0 error:nil];
    [[SFStore shared] setSetting:[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] forKey:kDevicesSetting];
    [[NSNotificationCenter defaultCenter] postNotificationName:SFWebAccessDidChangeNotification object:self];
}

- (NSArray *)devices { return [_devices copy]; }
- (void)forgetDevices { [_devices removeAllObjects]; [self saveDevices]; }

@end
