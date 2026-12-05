// SFWebServer (Node) - Sofa served on its own tailnet node (SFTailnetNode, docs/api.md "Finding Sofa"):
// ports 443 (TLS with the node's certificate) and 80 (plain: discover, else the redirect to https), on
// the node's addresses only. Listeners belong to one start of the node: when it starts again, they end
// and are opened anew; one that ends otherwise is opened again shortly (self-healing).
#import "SFWebServer+Private.h"
#import "SFTailnetNode.h"

static const NSTimeInterval kCertCheck = 86400;   // the node renews within its last 30 days; Sofa picks it up
static const NSTimeInterval kCertRetry = 600;     // a failed certificate (the tailnet's HTTPS off, ACME)
static const NSTimeInterval kListenRetry = 10;
static const uint16_t kPorts[] = {443, 80};

@implementation SFWebServer (Node)

- (void)startNode {
    self.nodeTLS = [SFTLS new];
    if (self.devCert && self.devKey) {   // a dev instance's own certificate (tests: no tailnet's)
        NSError *e = nil;
        if (![self.nodeTLS loadCertificate:self.devCert key:self.devKey error:&e]) SFLog(@"web: %@", e.localizedDescription);
    }
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(nodeChanged) name:SFTailnetNodeDidChangeNotification object:nil];
    [NSTimer scheduledTimerWithTimeInterval:kCertCheck target:self selector:@selector(checkNodeCertificate) userInfo:nil repeats:YES];
    [[SFTailnetNode shared] start];
}

// main thread: the node started (again), came in or left
- (void)nodeChanged {
    SFTailnetNode *node = [SFTailnetNode shared];
    if (node.generation != self.nodeGeneration) {
        self.nodeGeneration = node.generation;
        [self listenOnNode];
    }
    if (node.running && !self.nodeTLS.ready) [self checkNodeCertificate];
    [self updateNodeAddress];
}

- (void)updateNodeAddress {
    SFTailnetNode *node = [SFTailnetNode shared];
    NSString *full = self.devCert ? self.nodeTLS.subjectName : node.certDomain;
    BOOL serving = node.running && self.nodeTLS.ready && self.nodeServers.count == sizeof kPorts / sizeof kPorts[0];
    SFWebAddress *a = serving ? [SFWebAddress name:full short:[node.name componentsSeparatedByString:@"."].firstObject port:443] : nil;
    NSString *problem = node.problem;
    if (!problem && node.running && !node.certDomain && !self.devCert)
        problem = @"Im Tailnet sind HTTPS-Zertifikate nicht eingeschaltet (Tailscale-Verwaltung: DNS → HTTPS Certificates).";
    if (!problem && !serving) problem = @"Sofas Adresse im Tailnet wird vorbereitet …";
    BOOL same = (a == self.nodeAddress || [a isEqual:self.nodeAddress]) && [problem ?: @"" isEqualToString:self.nodeProblem ?: @""];
    if (a && ![a isEqual:self.nodeAddress]) SFLog(@"web: serving on Sofa's own node at %@ (443, 80)", a.fullName);
    self.nodeAddress = a;
    self.nodeProblem = problem;
    if (!same) [self statusChanged];
}

// The node's listeners for its current start; the earlier ones ended with it.
- (void)listenOnNode {
    for (SFLocalHTTP *h in self.nodeServers) [h stop];
    self.nodeServers = @[];
    NSUInteger generation = self.nodeGeneration;
    __weak SFWebServer *ws = self;
    for (size_t i = 0; i < sizeof kPorts / sizeof kPorts[0]; i++) {
        uint16_t port = kPorts[i];
        [[SFTailnetNode shared] listen:port done:^(int fd, NSString *why) {
            SFWebServer *me = ws;
            if (!me || generation != me.nodeGeneration) { if (fd >= 0) close(fd); return; }   // a later start listens itself
            if (fd < 0) { SFLog(@"web: cannot listen on the node's port %u: %@", port, why); [me relistenOnNodeLater:generation]; return; }
            SFLocalHTTP *h = [[SFLocalHTTP alloc] initWithName:@"web" queue:me.queue maxBody:256 * 1024 handler:^(SFHTTPExchange *x) { [ws handle:x via:SFWebViaNode]; }];
            [h startOnListener:fd port:port security:me.nodeTLS acceptor:^int(int listener, NSString *__autoreleasing *peer, BOOL *gone) {
                return SFTailnetNodeAccept(listener, peer, gone);
            } ended:^{
                SFMain(^{ [ws nodeListenerEnded:generation]; });
            }];
            me.nodeServers = [me.nodeServers arrayByAddingObject:h];
            [me updateNodeAddress];
        }];
    }
}

// A listener ended while its node runs on (not a restart): all of them again, shortly
- (void)nodeListenerEnded:(NSUInteger)generation {
    if (generation != self.nodeGeneration) return;   // the node started again: nodeChanged listens
    SFLog(@"web: a listener on the node ended - listening again");
    [self relistenOnNodeLater:generation];
}

- (void)relistenOnNodeLater:(NSUInteger)generation {
    __weak SFWebServer *ws = self;
    for (SFLocalHTTP *h in self.nodeServers) [h stop];
    self.nodeServers = @[];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kListenRetry * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SFWebServer *me = ws;
        if (me && generation == me.nodeGeneration) [me listenOnNode];
    });
}

// The node's certificate (its MagicDNS name, Let's Encrypt): fetched from the node - which keeps and
// renews it - into <data>/web/node.crt + node.key, loaded into the running server (from the next
// connection on). Daily, and when the node came in without one.
- (void)checkNodeCertificate {
    SFTailnetNode *node = [SFTailnetNode shared];
    if (self.devCert || self.nodeCertBusy || !node.running || !node.certDomain) return;
    self.nodeCertBusy = YES;
    NSString *domain = node.certDomain;
    NSString *dir = [SFAppSupportDir() stringByAppendingPathComponent:@"web"];
    NSString *cert = [dir stringByAppendingPathComponent:@"node.crt"], *key = [dir stringByAppendingPathComponent:@"node.key"];
    SFTLS *tls = self.nodeTLS;
    __weak SFWebServer *ws = self;
    SFBackground(^{
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions: @0700} error:nil];
        NSDate *before = tls.expires;
        NSString *why = nil;
        NSError *e = nil;
        BOOL ok = [node fetchCertificateFor:domain cert:cert key:key error:&why] && [tls loadCertificate:cert key:key error:&e];
        if (!ok) SFLog(@"web: the node's certificate for %@: %@", domain, why ?: e.localizedDescription);
        else if (![tls.expires isEqualToDate:before]) SFLog(@"web: the node's certificate for %@ (valid until %@)", domain, tls.expires);
        SFMain(^{
            SFWebServer *me = ws;
            if (!me) return;
            me.nodeCertBusy = NO;
            if (!ok) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kCertRetry * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [ws checkNodeCertificate]; });
            [me updateNodeAddress];
        });
    });
}

@end
