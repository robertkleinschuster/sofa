#import "SFTailnetNode.h"
#import "SFTailnet.h"
#import "SFJSON.h"
#include <tailscale.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <arpa/inet.h>

NSString *const SFTailnetNodeDidChangeNotification = @"SFTailnetNodeDidChange";

static NSString *const kHostname = @"sofa";
static NSString *const kTags = @"tag:sofa";
static const NSTimeInterval kMaintainEvery = 60;   // status, a new key file, the key's removal
static const NSTimeInterval kWatchStarting = 3;    // while it comes up: its state, so Sofa serves at once
static const NSTimeInterval kRetryLogin = 300;     // a refused key is tried again this often

@interface SFTailnetNode ()
@property (atomic) BOOL running;
@end

@implementation SFTailnetNode {
    dispatch_queue_t _q;       // every libtailscale call but accept: one at a time (its error text is per node)
    tailscale _ts;             // the running node (_q); 0 = none
    NSString *_dir, *_keyFile, *_control, *_hostname, *_tagList, *_startedKey;
    NSDate *_startedAt;        // (_q)
    NSTimer *_timer;
    NSUInteger _quickRounds;   // status rounds left at the quick cadence after a start
    BOOL _maintaining;         // a round runs (main thread)
}

+ (instancetype)shared {
    static SFTailnetNode *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [SFTailnetNode new]; });
    return s;
}

- (void)start {
    if (_timer || _q) return;
    _enabled = !SFDevMode || [SFDevEnv(@"SOFA_NODE") isEqualToString:@"1"];
    if (!_enabled) return;
    _q = dispatch_queue_create("sofa.node", DISPATCH_QUEUE_SERIAL);
    _dir = SFDevEnv(@"SOFA_NODE_DIR") ?: [SFAppSupportDir() stringByAppendingPathComponent:@"node"];
    _keyFile = SFDevEnv(@"SOFA_NODE_KEY") ?: [NSHomeDirectory() stringByAppendingPathComponent:@".config/sofa/authkey"];
    _control = SFDevEnv(@"SOFA_NODE_CONTROL");
    _hostname = SFDevEnv(@"SOFA_NODE_NAME") ?: (SFDevMode ? [@"sofa-dev-" stringByAppendingString:SFDevInstanceName() ?: @"view"] : kHostname);
    _tagList = SFDevEnv(@"SOFA_NODE_TAGS") ?: kTags;
    _state = @"NoState";
    tailscale_set_no_logs_no_support();   // like the Mac's tailscaled: no log upload to Tailscale
    [self maintain];
    _timer = [NSTimer scheduledTimerWithTimeInterval:kMaintainEvery target:self selector:@selector(maintain) userInfo:nil repeats:YES];
}

// The key file's content ("" when there is none). Never logged.
static NSString *ReadKey(NSString *file, NSString **why) {
    NSError *e = nil;
    NSString *k = [NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:&e];
    if (!k && ![e.domain isEqualToString:NSCocoaErrorDomain]) *why = e.localizedDescription;
    else if (!k && e.code != NSFileReadNoSuchFileError) *why = e.localizedDescription;
    return [k stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
}

static NSString *ErrorText(tailscale ts) {
    char buf[512] = {0};
    tailscale_errmsg(ts, buf, sizeof buf);
    return buf[0] ? @(buf) : @"unknown error";
}

// One instance per state: a second Sofa (or a dev instance pointed at it) never runs the same node.
static BOOL LockDir(NSString *dir) {
    static int fd = -1;
    if (fd >= 0) return YES;
    int f = open([dir stringByAppendingPathComponent:@"sofa.lock"].fileSystemRepresentation, O_RDWR | O_CREAT | O_CLOEXEC, 0600);
    if (f < 0 || flock(f, LOCK_EX | LOCK_NB) != 0) { if (f >= 0) close(f); return NO; }
    fd = f;
    return YES;
}

// Runs on _q: a node with `key` ("" = none: the login link), its listeners come from the web server.
- (NSString *)startNode:(NSString *)key {
    if (_ts) { tailscale_close(_ts); _ts = 0; }
    [[NSFileManager defaultManager] createDirectoryAtPath:_dir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions: @0700} error:nil];
    if (!LockDir(_dir)) return @"another Sofa runs this node (its state is locked)";
    tailscale ts = tailscale_new();
    if (tailscale_set_dir(ts, _dir.fileSystemRepresentation) || tailscale_set_hostname(ts, _hostname.UTF8String)
        || tailscale_set_advertise_tags(ts, _tagList.UTF8String) || tailscale_set_ephemeral(ts, 0)
        || tailscale_set_logfd(ts, -1)   // the backend's own log is verbose; Sofa logs what matters
        || (key.length && tailscale_set_authkey(ts, key.UTF8String))
        || (_control.length && tailscale_set_control_url(ts, _control.UTF8String))) {
        NSString *why = ErrorText(ts);
        tailscale_close(ts);
        return why;
    }
    if (tailscale_start(ts) != 0) {
        NSString *why = ErrorText(ts);
        tailscale_close(ts);
        return [@"start: " stringByAppendingString:why];
    }
    _ts = ts;
    _startedKey = key;
    _startedAt = [NSDate date];
    return nil;
}

// Every minute: start the node (again, when a key arrives while it isn't in, or a refused key's
// retry is due), take its status, remove the key once the node is in.
- (void)maintain {
    if (_maintaining) return;
    _maintaining = YES;
    NSString *keyFile = _keyFile;
    BOOL wasRunning = self.running;
    SFBackground(^{
        NSString *keyWhy = nil;
        NSString *key = ReadKey(keyFile, &keyWhy);
        dispatch_async(self->_q, ^{
            NSString *failure = nil;
            BOOL started = NO;
            NSTimeInterval since = self->_startedAt ? -[self->_startedAt timeIntervalSinceNow] : INFINITY;
            if (!self->_ts) { failure = [self startNode:key]; started = !failure; }
            else if (!wasRunning && key.length && ![key isEqualToString:self->_startedKey ?: @""]) {
                SFLog(@"node: an auth key arrived - starting the node with it");
                failure = [self startNode:key]; started = !failure;
            } else if (!wasRunning && key.length && since >= kRetryLogin) { failure = [self startNode:key]; started = !failure; }
            NSDictionary *st = self->_ts ? [self statusOnQueue] : nil;
            SFMain(^{
                self->_maintaining = NO;
                if (keyWhy) SFLog(@"node: auth key %@: %@", keyFile, keyWhy);
                if (started) { self->_generation++; self->_quickRounds = 40; }
                [self take:st failure:failure key:key.length > 0 keyFile:keyFile started:started];
                // coming up (login, the first netmap): asked again soon - for two minutes at most
                if (!self.running && self->_quickRounds > 0) {
                    self->_quickRounds--;
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kWatchStarting * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self maintain]; });
                }
            });
        });
    });
}

// _q: the node's status (with peers) as JSON; nil on failure
- (NSDictionary *)statusOnQueue {
    char *json = NULL;
    if (!_ts || tailscale_status_json(_ts, &json) != 0 || !json) return nil;
    NSData *d = [NSData dataWithBytesNoCopy:json length:strlen(json) freeWhenDone:YES];
    return dict([NSJSONSerialization JSONObjectWithData:d options:0 error:nil]);
}

- (NSDictionary *)statusJSON {
    if (!_q) return nil;
    __block NSDictionary *st = nil;
    dispatch_sync(_q, ^{ st = [self statusOnQueue]; });
    return [str(st[@"BackendState"]) isEqualToString:@"Running"] ? st : nil;
}

static NSString *Joined(NSArray *a) { return [a componentsJoinedByString:@"; "] ?: @""; }

// Main thread: the new status, what changed is logged, node.json written (tools/sofa-node status).
- (void)take:(NSDictionary *)st failure:(NSString *)failure key:(BOOL)haveKey keyFile:(NSString *)keyFile started:(BOOL)started {
    NSDictionary *me = dict(st[@"Self"]);
    NSString *dns = str(me[@"DNSName"]);
    if ([dns hasSuffix:@"."]) dns = [dns substringToIndex:dns.length - 1];
    NSString *state = str(st[@"BackendState"]) ?: @"NoState", *authURL = str(st[@"AuthURL"]).length ? st[@"AuthURL"] : nil;
    NSArray *health = arr(st[@"Health"]) ?: @[], *ips = arr(me[@"TailscaleIPs"]) ?: @[], *tags = arr(me[@"Tags"]) ?: @[];
    NSString *cert = str(arr(st[@"CertDomains"]).firstObject);
    BOOL wasRunning = self.running;
    NSString *oldAuth = _authURL, *oldHealth = Joined(_health), *oldError = _error;
    _state = state; _authURL = authURL; _health = health; _ips = ips; _tags = tags;
    _name = dns.length ? dns : nil; _certDomain = cert.length ? cert : nil;
    self.running = [state isEqualToString:@"Running"] && _name.length > 0;
    _error = failure ?: (st || !_ts ? nil : @"no status");
    if (_error && ![_error isEqualToString:oldError ?: @""]) SFLog(@"node: %@", _error);
    if (authURL && ![authURL isEqualToString:oldAuth ?: @""])
        SFLog(@"node: not logged in - put an auth key into %@, or open %@", keyFile, authURL);
    if (![Joined(health) isEqualToString:oldHealth] && health.count) SFLog(@"node: %@", Joined(health));
    if (self.running && !wasRunning)
        SFLog(@"node: %@ is in the tailnet (%@; tags %@)", _name, [ips componentsJoinedByString:@", "], [tags componentsJoinedByString:@", "] ?: @"none");
    if (!self.running && wasRunning) SFLog(@"node: left the tailnet (%@)", state);
    if (self.running && haveKey) {
        if ([[NSFileManager defaultManager] removeItemAtPath:keyFile error:nil]) SFLog(@"node: logged in - removed the auth key %@", keyFile);
    }
    [self writeStatus];
    [[NSNotificationCenter defaultCenter] postNotificationName:SFTailnetNodeDidChangeNotification object:self];
}

- (NSString *)problem {
    if (!_enabled || self.running) return nil;
    if (_authURL) return @"Sofa ist noch nicht im Tailnet angemeldet: Auf dem Mac fehlt der Tailscale-Schlüssel für Sofa (~/.config/sofa/authkey).";
    if ([_state isEqualToString:@"NeedsMachineAuth"]) return @"Sofa wartet darauf, in der Tailscale-Verwaltung bestätigt zu werden.";
    if (_error) return @"Sofas Tailscale-Knoten startet nicht – Details im Protokoll.";
    return @"Sofa verbindet sich mit dem Tailnet …";
}

// <data>/node.json: what `tools/sofa-node status` shows
- (void)writeStatus {
    NSMutableDictionary *j = [@{@"state": _state ?: @"NoState", @"updated": @((long long)[[NSDate date] timeIntervalSince1970])} mutableCopy];
    if (_name) j[@"name"] = _name;
    if (_certDomain) j[@"certDomain"] = _certDomain;
    if (_authURL) j[@"authURL"] = _authURL;
    if (_error) j[@"error"] = _error;
    if (_ips.count) j[@"ips"] = _ips;
    if (_tags.count) j[@"tags"] = _tags;
    if (_health.count) j[@"health"] = _health;
    NSData *d = [NSJSONSerialization dataWithJSONObject:j options:NSJSONWritingPrettyPrinted error:nil];
    NSString *path = [SFAppSupportDir() stringByAppendingPathComponent:@"node.json"];
    SFBackground(^{ [d writeToFile:path atomically:YES]; chmod(path.fileSystemRepresentation, 0600); });
}

- (void)listen:(uint16_t)port done:(void (^)(int, NSString *))done {
    if (!_q) { done(-1, @"the node is off"); return; }
    dispatch_async(_q, ^{
        int fd = -1;
        NSString *failure = nil;
        tailscale_listener l = -1;
        if (!self->_ts) failure = @"the node is not started";
        else if (tailscale_listen(self->_ts, "tcp", [NSString stringWithFormat:@":%u", port].UTF8String, &l) != 0) failure = ErrorText(self->_ts);
        else fd = l;
        SFMain(^{ done(fd, failure); });
    });
}

- (BOOL)fetchCertificateFor:(NSString *)domain cert:(NSString *)certPath key:(NSString *)keyPath error:(NSString **)why {
    if (!_q) { if (why) *why = @"the node is off"; return NO; }
    __block char *cert = NULL, *key = NULL;
    __block NSString *failure = nil;
    dispatch_sync(_q, ^{
        if (!self->_ts) failure = @"the node is not started";
        else if (tailscale_cert_pair(self->_ts, domain.UTF8String, &cert, &key) != 0) failure = ErrorText(self->_ts);
    });
    if (failure) { if (why) *why = failure; return NO; }
    NSData *c = [NSData dataWithBytesNoCopy:cert length:strlen(cert) freeWhenDone:YES];
    NSData *k = [NSData dataWithBytesNoCopy:key length:strlen(key) freeWhenDone:YES];
    NSString *tmpCert = [certPath stringByAppendingString:@".new"], *tmpKey = [keyPath stringByAppendingString:@".new"];
    // the key never readable by others, not even for a moment
    int kfd = open(tmpKey.fileSystemRepresentation, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600);
    BOOL ok = kfd >= 0 && write(kfd, k.bytes, k.length) == (ssize_t)k.length;
    if (kfd >= 0) close(kfd);
    ok = ok && [c writeToFile:tmpCert atomically:NO]
        && rename(tmpKey.fileSystemRepresentation, keyPath.fileSystemRepresentation) == 0
        && rename(tmpCert.fileSystemRepresentation, certPath.fileSystemRepresentation) == 0;
    if (!ok) {
        if (why) *why = [NSString stringWithFormat:@"could not write the certificate (%s)", strerror(errno)];
        unlink(tmpKey.fileSystemRepresentation); unlink(tmpCert.fileSystemRepresentation);
    }
    return ok;
}

@end

int SFTailnetNodeAccept(int listener, NSString *__autoreleasing *peer, BOOL *gone) {
    tailscale_conn c = -1;
    if (tailscale_accept(listener, &c) != 0) {
        // EBADF: the listener is no node's anymore; a closed socketpair: its node stopped
        struct stat sb;
        char probe;
        ssize_t n = recv(listener, &probe, 1, MSG_PEEK | MSG_DONTWAIT);
        if (fstat(listener, &sb) != 0 || n == 0) *gone = YES;
        return -1;
    }
    char buf[64] = {0};
    if (tailscale_getremoteaddr(listener, c, buf, sizeof buf) != 0) { close(c); return -1; }
    // libtailscale writes an IPv6 address in brackets
    NSString *addr = [@(buf) stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"[]"]];
    struct sockaddr_storage ss = {0};
    struct sockaddr_in *v4 = (struct sockaddr_in *)&ss;
    struct sockaddr_in6 *v6 = (struct sockaddr_in6 *)&ss;
    if (inet_pton(AF_INET, addr.UTF8String, &v4->sin_addr) == 1) { v4->sin_family = AF_INET; v4->sin_len = sizeof *v4; }
    else if (inet_pton(AF_INET6, addr.UTF8String, &v6->sin6_addr) == 1) { v6->sin6_family = AF_INET6; v6->sin6_len = sizeof *v6; }
    if (!SFIsTailnetAddress((struct sockaddr *)&ss)) { close(c); return -1; }   // only the tailnet reaches a node; never trusted blindly
    *peer = addr;
    return c;
}
