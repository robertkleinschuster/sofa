#import "SFWebIdentity.h"
#import "SFTailnet.h"
#import "SFTailnetNode.h"
#import "SFJSON.h"

NSString *const SFWebIdentityDidChangeNotification = @"SFWebIdentityDidChangeNotification";
static const NSTimeInterval kSnapshotFor = 300;   // a snapshot answers for this long
static const NSTimeInterval kFreshFor = 10;       // an address it lacks: a new one, unless it is this young;
                                                  // and the least time between two attempts

@interface SFWebPeer ()
@property (nonatomic, copy) NSString *node, *name, *login;
@property (nonatomic) BOOL tagged, shared;
@end
@implementation SFWebPeer
+ (instancetype)fromJSON:(NSDictionary *)j {
    NSString *node = str(j[@"node"]);
    if (!node.length) return nil;
    SFWebPeer *p = [SFWebPeer new];
    p.node = node; p.name = str(j[@"name"]) ?: node; p.login = str(j[@"login"]) ?: @"";
    p.tagged = [num(j[@"tagged"]) boolValue]; p.shared = [num(j[@"shared"]) boolValue];
    return p;
}
@end

@implementation SFWebIdentity {   // main thread
    NSDictionary *_peers;          // address -> peer JSON (the last snapshot)
    NSDate *_taken;                // when; nil = none yet
    NSDate *_tried;                // the last attempt (taken or not): at most one every kFreshFor
    NSMutableArray *_waiting;      // blocks waiting for the snapshot being taken; nil = none running
    BOOL _fixed;                   // a dev instance's test identities
}

+ (instancetype)shared {
    static SFWebIdentity *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [SFWebIdentity new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        NSString *peers = SFDevMode ? SFDevEnv(@"SOFA_WEB_TEST_PEERS") : nil;
        if (peers.length) {
            _fixed = YES;
            _peers = dict([NSJSONSerialization JSONObjectWithData:[peers dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil]) ?: @{};
            NSString *people = SFDevEnv(@"SOFA_WEB_TEST_PEOPLE");
            _people = people.length ? [people componentsSeparatedByString:@","] : @[];
            _taken = [NSDate distantFuture];
        }
    }
    return self;
}

- (void)lookup:(NSString *)address done:(void (^)(SFWebPeer *, SFWebLookup))done {
    void (^answer)(void) = ^{
        if (!self->_taken) { done(nil, SFWebLookupUnknown); return; }
        SFWebPeer *p = [SFWebPeer fromJSON:dict(self->_peers[address ?: @""])];
        done(p, p ? SFWebLookupFound : SFWebLookupNone);
    };
    NSTimeInterval age = _taken ? -[_taken timeIntervalSinceNow] : INFINITY;
    BOOL known = _peers[address ?: @""] != nil;
    BOOL triedNow = _tried && -[_tried timeIntervalSinceNow] < kFreshFor;
    if (_fixed || triedNow || (age < kSnapshotFor && (known || age < kFreshFor))) { answer(); return; }
    [self take:^(BOOL ok) { answer(); }];
}

- (void)refresh:(void (^)(BOOL))done {
    if (_fixed) { done(YES); return; }
    [self take:done];
}

// The tailnet as Sofa's own node sees it; while the node isn't in (it starts, or isn't logged in yet),
// as the Mac's Tailscale does (the old address) - the same devices and owners. Blocking.
- (NSDictionary *)status {
    SFTailnetNode *node = [SFTailnetNode shared];
    NSDictionary *j = node.running ? [node statusJSON] : nil;
    return j ? [SFTailnet statusFromJSON:j] : [SFTailnet hostStatus];
}

// one snapshot at a time: a request while one is taken waits for it
- (void)take:(void (^)(BOOL ok))done {
    if (_waiting) { [_waiting addObject:[done copy]]; return; }
    _waiting = [NSMutableArray arrayWithObject:[done copy]];
    _tried = [NSDate date];
    SFBackground(^{
        // a dev instance can play Tailscale not answering (tools/test-web: the API's not_ready)
        NSDictionary *st = SFDevMode && SFDevEnv(@"SOFA_WEB_TEST_TAILSCALE_DOWN").length ? nil : [self status];
        SFMain(^{
            NSArray *waiting = self->_waiting;
            self->_waiting = nil;
            if (st) {
                NSArray *people = arr(st[@"people"]) ?: @[];
                BOOL changed = ![people isEqualToArray:self->_people ?: @[]] || !self->_people;
                self->_peers = dict(st[@"peers"]) ?: @{};
                self->_people = people;
                self->_taken = [NSDate date];
                if (changed) [[NSNotificationCenter defaultCenter] postNotificationName:SFWebIdentityDidChangeNotification object:self];
            } else SFLog(@"web: Tailscale gave no status - who a device is stays open");
            for (void (^d)(BOOL) in waiting) d(st != nil);
        });
    });
}

@end
