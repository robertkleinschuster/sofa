// SFWebServer (OldAddress) - Sofa at the Mac's own tailnet address, as before its own node (docs/api.md
// "Moving to Sofa's own node"): port 7443 on the Mac's tailnet addresses, and 443/80 when SofaPorts
// hands them over (tools/standard-ports); the certificate of the Mac's MagicDNS name through its
// Tailscale (`tailscale cert`). Kept while clients move: app builds from before the node keep this
// address. Once a device of the owner reached the node (nodeProven), every link names the node: here
// the install page and plain HTTP redirect there, hello's `address` names it (new builds move), and
// the API answers on for older builds - each device still using this address is logged (hourly, "old
// address"). Dropping it (the criterion: docs/api.md) = deleting this file, SofaPorts, tools/standard-ports.
#import "SFWebServer+Private.h"
#include <sys/un.h>
#import "SFTailnet.h"
#import "SFJSON.h"

static const uint16_t kPort = 7443;
static const NSTimeInterval kCertCheck = 86400;
static const NSTimeInterval kRenewBefore = 30 * 86400;
static const NSTimeInterval kListenRetry = 10;
static const NSTimeInterval kStandardRetry = 60;   // SofaPorts not (yet) there: asked again
static const NSTimeInterval kCertRetry = 600;      // Tailscale not up yet, a failed issue
static const NSTimeInterval kOldUseLogEvery = 3600;

// A connection to a tailnet address from a tailnet address (a dev instance: loopback to loopback too);
// who the device is decides SFWebAccess, per request
static BOOL Admitted(const struct sockaddr *local, const struct sockaddr *peer, BOOL loopback) {
    if (SFIsTailnetAddress(local)) return SFIsTailnetAddress(peer);
    return loopback && SFIsLoopbackAddress(local) && SFIsLoopbackAddress(peer);
}

@implementation SFWebServer (OldAddress)

- (void)startOldAddress {
    self.oldTLS = [SFTLS new];
    if (self.devCert && self.devKey) {   // a dev instance's own certificate: no tailnet
        NSError *e = nil;
        if (![self.oldTLS loadCertificate:self.devCert key:self.devKey error:&e]) SFLog(@"web: %@", e.localizedDescription);
        self.oldAddress = [SFWebAddress name:self.oldTLS.subjectName short:nil port:[self oldPort]];
        [self statusChanged];
    } else {
        [self checkOldCertificate];
        [NSTimer scheduledTimerWithTimeInterval:kCertCheck target:self selector:@selector(checkOldCertificate) userInfo:nil repeats:YES];
    }
    [self listenOnOldAddress];
}

- (uint16_t)oldPort { return SFDevMode ? (uint16_t)SFDevEnv(@"SOFA_WEB_PORT").intValue : kPort; }

- (SFLocalHTTP *)oldServer:(BOOL)standard {
    __weak SFWebServer *ws = self;
    return [[SFLocalHTTP alloc] initWithName:@"web" queue:self.queue maxBody:256 * 1024 handler:^(SFHTTPExchange *x) { [ws handle:x via:SFWebViaOld]; }];
}

- (void)listenOnOldAddress {
    __weak SFWebServer *ws = self;
    SFLocalHTTP *h = [self oldServer:NO];
    BOOL loopback = self.devLoopback;
    BOOL ok = [h startOnAllAddresses:[self oldPort] security:self.oldTLS accept:^BOOL(const struct sockaddr *local, const struct sockaddr *peer) {
        return Admitted(local, peer, loopback);
    }];
    if (ok) {
        self.oldServer = h;
        SFLog(@"web: listening on port %u (tailnet%@)", h.port, loopback ? @" + loopback" : @"");
        [self listenOnStandardPorts];
        return;
    }
    // the port is still taken (the Sofa before an update): again shortly
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kListenRetry * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [ws listenOnOldAddress]; });
}

// The standard ports (443, 80): sockets launchd opened as root for SofaPorts (tools/standard-ports),
// handed over through its Unix socket; none when it isn't installed. Each is served as the own port.
static NSArray *StandardSockets(void) {
    NSString *path = [SFSharedCacheDir() stringByAppendingPathComponent:@"ports.sock"];
    struct sockaddr_un sa = {0};
    if (path.length >= sizeof sa.sun_path) return @[];
    sa.sun_family = AF_UNIX;
    strlcpy(sa.sun_path, path.fileSystemRepresentation, sizeof sa.sun_path);
    int s = socket(AF_UNIX, SOCK_STREAM, 0);
    if (s < 0) return @[];
    if (connect(s, (struct sockaddr *)&sa, sizeof sa) != 0) { close(s); return @[]; }
    char count = 0, control[CMSG_SPACE(sizeof(int) * 8)];
    struct iovec iov = { &count, 1 };
    struct msghdr m = {0};
    m.msg_iov = &iov; m.msg_iovlen = 1; m.msg_control = control; m.msg_controllen = sizeof control;
    ssize_t got = recvmsg(s, &m, 0);
    close(s);
    NSMutableArray *fds = [NSMutableArray array];
    for (struct cmsghdr *c = got > 0 ? CMSG_FIRSTHDR(&m) : NULL; c; c = CMSG_NXTHDR(&m, c)) {
        if (c->cmsg_level != SOL_SOCKET || c->cmsg_type != SCM_RIGHTS) continue;
        size_t n = (c->cmsg_len - CMSG_LEN(0)) / sizeof(int);
        int *p = (int *)CMSG_DATA(c);
        for (size_t i = 0; i < n; i++) [fds addObject:@(p[i])];
    }
    return fds;
}

- (void)listenOnStandardPorts {
    if (SFDevMode || self.oldStandard.count) return;   // a dev instance has its own port only
    NSMutableArray *servers = [NSMutableArray array];
    NSMutableArray *ports = [NSMutableArray array];
    __weak SFWebServer *ws = self;
    BOOL loopback = self.devLoopback;
    for (NSNumber *fd in StandardSockets()) {
        SFLocalHTTP *h = [self oldServer:YES];
        if (![h startOnSocket:fd.intValue security:self.oldTLS accept:^BOOL(const struct sockaddr *local, const struct sockaddr *peer) {
            return Admitted(local, peer, loopback);
        }]) continue;
        [servers addObject:h];
        if (![ports containsObject:@(h.port)]) [ports addObject:@(h.port)];
    }
    self.oldStandard = servers;
    if (servers.count) {
        SFLog(@"web: listening on the standard ports %@ too (SofaPorts)", [ports componentsJoinedByString:@", "]);
        [self updateOldAddress:self.oldAddress.fullName short:self.oldAddress.shortName];
    }
    else dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kStandardRetry * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [ws listenOnStandardPorts]; });
}

- (void)updateOldAddress:(NSString *)full short:(NSString *)shortName {
    self.oldAddress = [SFWebAddress name:full short:shortName port:self.oldStandard.count ? 443 : [self oldPort]];
    [self statusChanged];
}

// The tailnet's certificate for the Mac's name: renewed by tailscaled within its last 30 days (it
// answers with its cached one before), loaded into the running server
- (void)checkOldCertificate {
    NSString *dir = [SFAppSupportDir() stringByAppendingPathComponent:@"web"];
    NSString *cert = [dir stringByAppendingPathComponent:@"tailnet.crt"], *key = [dir stringByAppendingPathComponent:@"tailnet.key"];
    SFTLS *tls = self.oldTLS;
    __weak SFWebServer *ws = self;
    SFBackground(^{
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions: @0700} error:nil];
        NSDictionary *st = [SFTailnet hostStatus];
        NSString *domain = str(st[@"certDomain"]), *dns = str(st[@"dnsName"]), *problem = nil, *why = nil;
        if (![SFTailnet cliPath]) problem = @"Tailscale ist auf diesem Mac nicht installiert.";
        else if (!st) problem = @"Tailscale läuft gerade nicht oder ist nicht angemeldet.";
        else if (!domain) problem = @"Im Tailnet sind HTTPS-Zertifikate nicht eingeschaltet (Tailscale-Verwaltung: DNS → HTTPS Certificates).";
        if (!problem) {
            NSDate *expires = [SFTLS expiryOfCertificate:cert];
            BOOL due = !expires || [expires timeIntervalSinceNow] < kRenewBefore;
            if (due && ![SFTailnet fetchCertificateFor:domain cert:cert key:key error:&why]) {
                if (!expires || [expires timeIntervalSinceNow] <= 0) problem = @"Das Zertifikat für die sichere Verbindung ließ sich nicht holen.";
                SFLog(@"web: certificate for the tailnet name not renewed: %@", why);
            } else if (due) SFLog(@"web: certificate renewed (valid until %@)", [SFTLS expiryOfCertificate:cert]);
        }
        NSError *e = nil;
        if (!problem && ![tls loadCertificate:cert key:key error:&e]) problem = @"Das Zertifikat für die sichere Verbindung ist unbrauchbar.";
        if (e) SFLog(@"web: %@", e.localizedDescription);
        SFMain(^{
            SFWebServer *me = ws;
            if (!me) return;
            me.oldProblem = problem;
            if (problem) {
                [me statusChanged];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kCertRetry * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [ws checkOldCertificate]; });
            } else [me updateOldAddress:domain short:[dns componentsSeparatedByString:@"."].firstObject ?: domain];
        });
    });
}

#pragma mark Moving clients (server queue)

- (BOOL)oldAddressRequest:(SFHTTPExchange *)x {
    SFHTTPRequest *r = x.request;
    SFWebAddress *node = self.nodeAddress;
    if (!node || !self.nodeProven || r.pathParts.count) return NO;
    // the install page: at the node now (its manifest and package stay here for links already handed out)
    [x begin:308 headers:@{@"Location": [node.origin stringByAppendingString:@"/"], @"Content-Length": @"0"}];
    [x finish];
    return YES;
}

// Any thread. Once the node is proven: who still comes to the old address, at most hourly per device -
// the criterion for dropping it is that nobody does any more.
- (void)noteOldAddressUsedBy:(NSString *)device {
    if (!self.nodeProven || !device.length) return;
    static NSMutableDictionary *last;
    @synchronized ([SFWebServer class]) {
        if (!last) last = [NSMutableDictionary new];
        NSDate *t = last[device];
        if (t && -[t timeIntervalSinceNow] < kOldUseLogEvery) return;
        last[device] = [NSDate date];
    }
    SFLog(@"web: %@ still uses the old address %@ (an app build from before the node)", device, self.oldAddress.fullName ?: @"?");
}

@end
