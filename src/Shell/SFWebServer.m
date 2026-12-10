#import "SFWebServer+Private.h"
#import "SFWebIOSApp.h"
#import "SFTailnetNode.h"
#import "SFWebStreams.h"
#import "SFWebImages.h"
#import "SFWebTV.h"
#import "SFStore.h"
#import "SFJSON.h"
#import "SFWebErrors.h"
#import "SFRest.h"

NSString *const SFWebServerStatusDidChangeNotification = @"SFWebServerStatusDidChange";
const NSInteger SFWebAPIVersion = 1;
const NSInteger SFWebAPIMinVersion = 1;

static NSString *const kProvenKey = @"web.node.proven";   // SFStore: when a device first came through the node

void SFWebReply(SFHTTPExchange *x, NSInteger status, id object) {
    dispatch_async(x.queue, ^{ [x respondJSON:status object:object]; });
}

@implementation SFWebAddress
+ (instancetype)name:(NSString *)fullName short:(NSString *)shortName port:(uint16_t)port {
    if (!fullName.length) return nil;
    SFWebAddress *a = [self new];
    a->_fullName = [fullName copy];
    a->_shortName = [shortName.length ? shortName : [fullName componentsSeparatedByString:@"."].firstObject copy];
    a->_port = port;
    return a;
}
- (NSString *)origin { return _port == 443 ? [@"https://" stringByAppendingString:_fullName] : [NSString stringWithFormat:@"https://%@:%u", _fullName, _port]; }
- (NSString *)hostPort { return [NSString stringWithFormat:@"%@:%u", _fullName, _port]; }
- (BOOL)isEqual:(SFWebAddress *)o { return [o isKindOfClass:[SFWebAddress class]] && [o.fullName isEqualToString:_fullName] && o.port == _port; }
- (NSUInteger)hash { return _fullName.hash ^ _port; }
@end

@implementation SFWebServer {
    BOOL _started, _proven;
}
@synthesize queue = _queue;

+ (instancetype)shared {
    static SFWebServer *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [SFWebServer new]; });
    return s;
}

// The real app always; a dev instance with SOFA_WEB_PORT (the old address: SOFA_WEB_LOOPBACK,
// SOFA_WEB_CERT + SOFA_WEB_KEY) and/or SOFA_NODE=1 (a node of its own: SFTailnetNode).
- (void)startWithHost:(id<SFPlayerHost>)host {
    BOOL node = !SFDevMode || [SFDevEnv(@"SOFA_NODE") isEqualToString:@"1"];
    if (_started || (SFDevMode && !SFDevEnv(@"SOFA_WEB_PORT") && !node)) return;
    _started = YES;
    [SFWebTV shared].host = host;
    _queue = dispatch_queue_create("sofa.web", DISPATCH_QUEUE_SERIAL);
    _proven = [[SFStore shared] setting:kProvenKey].length > 0;
    self.devLoopback = SFDevEnv(@"SOFA_WEB_LOOPBACK") != nil;
    self.devCert = SFDevEnv(@"SOFA_WEB_CERT"); self.devKey = SFDevEnv(@"SOFA_WEB_KEY");
    if (node) [self startNode];
    if (!SFDevMode || SFDevEnv(@"SOFA_WEB_PORT")) [self startOldAddress];
}

#pragma mark Names

- (BOOL)nodeProven { @synchronized (self) { return _proven; } }

- (void)noteProvenBy:(NSString *)device {
    @synchronized (self) { if (_proven) return; _proven = YES; }
    SFMain(^{
        [[SFStore shared] setSetting:[NSString stringWithFormat:@"%lld", (long long)[[NSDate date] timeIntervalSince1970]] forKey:kProvenKey];
        SFLog(@"web: %@ reached Sofa through its own node - from now on every link and the old address name %@", device, self.nodeAddress.fullName);
        [self statusChanged];
    });
}

- (SFWebAddress *)currentAddress {
    SFWebAddress *node = self.nodeAddress, *old = self.oldAddress;
    return node && (self.nodeProven || !old) ? node : old;
}

- (void)statusChanged {
    SFWebAddress *a = [self currentAddress];
    NSString *p = a ? nil : (self.nodeProblem ?: self.oldProblem ?: @"Die sichere Verbindung wird vorbereitet …");
    if (p && ![p isEqualToString:_problem ?: @""]) SFLog(@"web: %@", p);
    _problem = [p copy];
    [[NSNotificationCenter defaultCenter] postNotificationName:SFWebServerStatusDidChangeNotification object:self];
}

- (NSString *)shortName { return [self currentAddress].shortName; }
- (NSString *)fullName { return [self currentAddress].fullName; }
- (uint16_t)port { return [self currentAddress].port; }
- (BOOL)standardPorts { return [self currentAddress].port == 443; }
- (NSString *)installURL { SFWebAddress *a = [self currentAddress]; return a ? [a.origin stringByAppendingString:@"/"] : nil; }

#pragma mark Requests (server queue)

- (void)handle:(SFHTTPExchange *)x via:(SFWebVia)via {
    SFHTTPRequest *r = x.request;
    x.extraHeaders = @{@"X-Content-Type-Options": @"nosniff", @"Referrer-Policy": @"no-referrer"};
    NSArray *parts = r.pathParts;
    NSString *first = parts.firstObject ?: @"";
    if (via == SFWebViaNode && !self.nodeProven) {   // whether the owner's devices get through the node
        [[SFWebAccess shared] check:r.peer done:^(SFWebVerdict verdict, SFWebPeer *peer, NSString *text) {
            if (verdict == SFWebAllowed) [self noteProvenBy:peer.name];
        }];
    }
    if (!r.secure) { [self plain:x via:via]; return; }
    if ([first isEqualToString:@"m"] && parts.count >= 3) {   // a stream's capability path
        [SFRest noteDeviceUse];   // a device plays: the engine behind the stream at full speed
        [[SFWebStreams shared] serve:x stream:parts[1] rest:[parts subarrayWithRange:NSMakeRange(2, parts.count - 2)]];
        return;
    }
    if ([first isEqualToString:@"img"] && parts.count == 2) { [self image:x signature:parts[1]]; return; }
    if (via == SFWebViaOld && [self oldAddressRequest:x]) return;
    if (parts.count == 0 || [first isEqualToString:@"ios"]) {   // the install page of the iOS app, its manifest, its package
        if (![r.method isEqualToString:@"GET"] && ![r.method isEqualToString:@"HEAD"]) { [x respondJSON:405 object:SFWebError(SFWebErrMethodNotAllowed, @"Nur GET.")]; return; }
        NSString *type = nil;
        NSString *origin = [self originFor:r via:via];
        NSData *d = [SFWebIOSApp file:[parts componentsJoinedByString:@"/"] origin:origin type:&type];
        if (d) [x respond:200 type:type body:d];
        else [x respondJSON:404 object:SFWebError(SFWebErrNotFound, @"Nicht gefunden.")];
        return;
    }
    if ([first isEqualToString:@"api"]) {
        NSArray *rest = [parts subarrayWithRange:NSMakeRange(1, parts.count - 1)];
        // every route lives under /api/v<n>/ (docs/api.md "Versions")
        NSString *v = rest.firstObject;
        BOOL versioned = v.length > 1 && [v hasPrefix:@"v"] && [[v substringFromIndex:1] rangeOfCharacterFromSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]].location == NSNotFound;
        NSInteger n = versioned ? [v substringFromIndex:1].integerValue : 0;
        if (!versioned) { [x respondJSON:404 object:SFWebError(SFWebErrNotFound, @"Nicht gefunden.")]; return; }
        if (n < SFWebAPIMinVersion || n > SFWebAPIVersion) {
            [x respondJSON:404 object:SFWebError(SFWebErrUnsupportedVersion, @"Diese Sofa-Version kennt diese Schnittstelle nicht – bitte Sofa oder die App aktualisieren.")];
            return;
        }
        rest = [rest subarrayWithRange:NSMakeRange(1, rest.count - 1)];
        [[SFWebAccess shared] check:r.peer done:^(SFWebVerdict verdict, SFWebPeer *peer, NSString *text) {
            if (via == SFWebViaOld && verdict == SFWebAllowed) [self noteOldAddressUsedBy:peer.name];
            if (verdict == SFWebAllowed) [SFRest noteDeviceUse];   // the engine answers it at full speed (SFRest)
            [self api:x parts:rest address:[self addressFor:via] verdict:verdict peer:peer text:text];
        }];
        return;
    }
    [x respondJSON:404 object:SFWebError(SFWebErrNotFound, @"Nicht gefunden.")];
}

// The port the client addressed, from its Host header: a browser leaves a standard port out of Host.
// Links keep what the client typed (":7443" or nothing). nil: none named.
static NSString *AddressedPort(SFHTTPRequest *r) {
    NSString *host = [r header:@"host"] ?: @"";
    NSRange colon = [host rangeOfString:@":" options:NSBackwardsSearch];
    if (colon.location == NSNotFound || [host hasSuffix:@"]"]) return nil;   // (an IPv6 literal's colons are inside [])
    NSString *p = [host substringFromIndex:colon.location + 1];
    NSInteger n = p.integerValue;
    if (n <= 0 || n > 65535 || [p rangeOfCharacterFromSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]].location != NSNotFound) return nil;
    return n == 443 || n == 80 ? nil : [NSString stringWithFormat:@":%ld", (long)n];
}

// https://<name>[:port] for links in an answer: the node's own; on the old address its name with the
// port the client addressed - or the node once it is proven.
- (NSString *)originFor:(SFHTTPRequest *)r via:(SFWebVia)via {
    SFWebAddress *node = self.nodeAddress, *old = self.oldAddress;
    if (via == SFWebViaNode || (node && self.nodeProven)) return node.origin;
    return old ? [NSString stringWithFormat:@"https://%@%@", old.fullName, AddressedPort(r) ?: @""] : nil;
}

// The address a client is to keep, for /discover and /hello: the node on the node; on the old address
// the old one until the node is proven.
- (SFWebAddress *)addressFor:(SFWebVia)via {
    return via == SFWebViaNode ? self.nodeAddress : [self currentAddress];
}

// Plain HTTP: what teaches a client the full name (the certificate's) after the user typed the short
// one - the app's discover (JSON); anything else goes to https (Safari: "sofa/" -> the install page).
// Only the name is said, which the redirect to https says anyway.
- (void)plain:(SFHTTPExchange *)x via:(SFWebVia)via {
    SFHTTPRequest *r = x.request;
    SFWebAddress *a = [self addressFor:via];
    x.extraHeaders = @{@"X-Content-Type-Options": @"nosniff", @"Referrer-Policy": @"no-referrer", @"Cache-Control": @"no-store"};
    if ([r.pathParts.firstObject isEqualToString:@"discover"] && r.pathParts.count == 1) {
        if (![r.method isEqualToString:@"GET"] && ![r.method isEqualToString:@"HEAD"]) { [x respondJSON:405 object:SFWebError(SFWebErrMethodNotAllowed, @"Nur GET.")]; return; }
        if (!a) { [x respondJSON:503 object:SFWebError(SFWebErrNotReady, @"Die sichere Verbindung wird noch vorbereitet.")]; return; }
        [x respondJSON:200 object:@{@"name": @"Sofa", @"host": a.fullName, @"port": @(a.port), @"api": @{@"version": @(SFWebAPIVersion), @"min": @(SFWebAPIMinVersion)}}];
        return;
    }
    NSString *origin = [self originFor:r via:via];
    if (!origin) { [x respond:400 type:@"text/plain; charset=utf-8" body:[@"Nur über HTTPS erreichbar." dataUsingEncoding:NSUTF8StringEncoding]]; return; }
    NSString *path = [@"/" stringByAppendingString:[r.pathParts componentsJoinedByString:@"/"]];
    [x begin:308 headers:@{@"Location": [origin stringByAppendingString:path], @"Content-Length": @"0"}];
    [x finish];
}

// /img/<signature>?u=<source>&w=<px>: a picture this server handed out, cached by the client
- (void)image:(SFHTTPExchange *)x signature:(NSString *)sig {
    NSString *src = x.request.query[@"u"];
    if (![SFWebImages signature:sig matches:src]) { [x respondJSON:403 object:SFWebError(SFWebErrBadSignature, @"Unbekanntes Bild.")]; return; }
    NSUInteger w = (NSUInteger)MAX(0, [x.request.query[@"w"] integerValue]);
    [SFWebImages imageFor:src width:w done:^(NSData *data, NSString *mime) {
        dispatch_async(x.queue, ^{
            if (!data) { [x respondJSON:404 object:SFWebError(SFWebErrNoPicture, @"Das Bild ist nicht verfügbar.")]; return; }
            [x begin:200 headers:@{@"Content-Type": mime, @"Content-Length": [NSString stringWithFormat:@"%lu", (unsigned long)data.length],
                                   @"Cache-Control": @"private, max-age=86400", @"Content-Security-Policy": @"sandbox"}];
            if (![x.request.method isEqualToString:@"HEAD"]) [x write:data done:nil];
            [x finish];
        });
    }];
}
@end
