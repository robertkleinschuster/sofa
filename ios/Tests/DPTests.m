// DPTests - DevPortal/ on the Mac (tools/ios test): builds and how they compare, the portal's answers,
// the update check with a transport of its own (no portal needed), the profile's expiry, when a notice
// shows. SOFA_PROFILE (optional, set by tools/ios test when the signing material is there): a real
// embedded.mobileprovision, its ExpirationDate (SOFA_PROFILE_EXPIRY, seconds since 1970) read by openssl.
#import <Foundation/Foundation.h>
#import "DPRelease.h"
#import "DPUpdateCheck.h"
#import "DPProvision.h"
#import "DPNotice.h"

static int *checksP, *failuresP;
#define CHECK(cond, ...) do { (*checksP)++; if (!(cond)) { (*failuresP)++; printf("  FAIL  %s:%d: ", __FILE__, __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static NSDictionary *releaseJSON(NSString *build) {
    return @{@"bundle": @"example.app", @"name": @"Example", @"version": @"0.2", @"build": build, @"notes": [NSNull null],
             @"install": @"itms-services://?action=download-manifest&url=https%3A%2F%2Fportal.example.ts.net%3A8443%2Fapps%2Fexample.app%2Fmanifest.plist",
             @"page": @"https://portal.example.ts.net:8443/apps/example.app"};
}

static NSData *json(id o) { return [NSJSONSerialization dataWithJSONObject:o options:0 error:nil]; }

static void testBuilds(void) {
    CHECK(DPIsBuild(@"57") && DPIsBuild(@"1.2.3") && DPIsBuild(@"007"), "builds");
    CHECK(!DPIsBuild(@"") && !DPIsBuild(@"1.") && !DPIsBuild(@".1") && !DPIsBuild(@"1..2") && !DPIsBuild(@"1a") && !DPIsBuild(nil), "not builds");
    CHECK(DPCompareBuilds(@"57", @"58") == NSOrderedAscending && DPCompareBuilds(@"100", @"99") == NSOrderedDescending, "numbers, not text");
    CHECK(DPCompareBuilds(@"1.2", @"1.2.0") == NSOrderedSame && DPCompareBuilds(@"1.2", @"1.10") == NSOrderedAscending, "part by part, missing parts 0");
    CHECK(DPCompareBuilds(@"007", @"7") == NSOrderedSame && DPCompareBuilds(@"123456789012345678901", @"123456789012345678900") == NSOrderedDescending,
          "leading zeros, any length");
}

static void testSafari(void) {
    CHECK([DPSafariURL([NSURL URLWithString:@"https://apps.example.ts.net/apps/x.y/install"]).absoluteString
           isEqualToString:@"x-safari-https://apps.example.ts.net/apps/x.y/install"], "host and path");
    CHECK([DPSafariURL([NSURL URLWithString:@"https://mac.example.ts.net:8443/apps/x.y/install"]).absoluteString
           isEqualToString:@"x-safari-https://mac.example.ts.net:8443/apps/x.y/install"], "the port stays");
    CHECK([DPSafariURL([NSURL URLWithString:@"https://a.example/p%20q/install"]).absoluteString isEqualToString:@"x-safari-https://a.example/p%20q/install"],
          "the path's escapes stay");
    for (NSString *bad in @[@"http://a.example/x", @"https://a.example/x?y=1", @"https://a.example/x#y", @"https://u:p@a.example/x", @"https:///x",
                            @"itms-services://?action=download-manifest&url=x"])
        CHECK(!DPSafariURL([NSURL URLWithString:bad]), "not for %s", bad.UTF8String);
    CHECK(!DPSafariURL(nil), "nil");
    // the order: Safari's page, the page, the itms link; each only when the one before failed
    DPRelease *r = [DPRelease releaseWithJSON:releaseJSON(@"57")];
    NSArray *urls = r.installURLs;
    CHECK(urls.count == 3 && [[urls[0] scheme] isEqualToString:@"x-safari-https"] && [urls[1] isEqual:r.installPage] && [urls[2] isEqual:r.install],
          "install URLs: %s", [urls description].UTF8String);
    NSMutableArray *tried = [NSMutableArray array];
    __block NSURL *got = nil;
    DPOpenInOrder(urls, ^(NSURL *u, void (^opened)(BOOL)) { [tried addObject:u]; opened(tried.count == 2); }, ^(NSURL *u) { got = u; });
    CHECK(tried.count == 2 && [got isEqual:r.installPage], "the next when one fails");
    got = urls[0];
    DPOpenInOrder(urls, ^(NSURL *u, void (^opened)(BOOL)) { opened(NO); }, ^(NSURL *u) { got = u; });
    CHECK(got == nil, "none opened");
    NSMutableDictionary *d = [releaseJSON(@"57") mutableCopy];
    [d removeObjectForKey:@"page"];
    CHECK([[DPRelease releaseWithJSON:d].installURLs isEqualToArray:@[[DPRelease releaseWithJSON:d].install]], "no page: the itms link only");
}

static void testRelease(void) {
    DPRelease *r = [DPRelease releaseWithJSON:releaseJSON(@"57")];
    CHECK(r && [r.build isEqualToString:@"57"] && [r.version isEqualToString:@"0.2"] && [r.name isEqualToString:@"Example"] && !r.notes
          && [r.install.scheme isEqualToString:@"itms-services"] && [r.page.host isEqualToString:@"portal.example.ts.net"], "the portal's release");
    NSMutableDictionary *d = [releaseJSON(@"57") mutableCopy];
    d[@"notes"] = @"Neu: Updates in der App.";
    [d removeObjectForKey:@"name"];
    r = [DPRelease releaseWithJSON:d];
    CHECK([r.notes isEqualToString:@"Neu: Updates in der App."] && [r.name isEqualToString:@"example.app"], "notes; no name: the bundle id");
    for (NSString *k in @[@"bundle", @"version", @"build", @"install"]) {
        NSMutableDictionary *m = [releaseJSON(@"57") mutableCopy];
        [m removeObjectForKey:k];
        CHECK([DPRelease releaseWithJSON:m] == nil, "without %s: none", k.UTF8String);
    }
    d = [releaseJSON(@"57") mutableCopy];
    d[@"install"] = @"https://evil.example/x";
    CHECK([DPRelease releaseWithJSON:d] == nil, "only iOS's installer is handed to openURL");
    d = [releaseJSON(@"5x") mutableCopy];
    CHECK([DPRelease releaseWithJSON:d] == nil, "a build that isn't one");
    d = [releaseJSON(@"57") mutableCopy];
    d[@"page"] = @"http://portal/x";
    r = [DPRelease releaseWithJSON:d];
    CHECK(r.page == nil && r.installPage == nil && [r.installURL isEqual:r.install], "the page only over https; without it the itms link is opened");
    r = [DPRelease releaseWithJSON:releaseJSON(@"57")];
    CHECK([r.installPage.absoluteString isEqualToString:@"https://portal.example.ts.net:8443/apps/example.app/install"] && [r.installURL isEqual:r.installPage],
          "the install page (<page>/install) is what the app opens: %s", r.installURL.absoluteString.UTF8String);
    d = [releaseJSON(@"57") mutableCopy];
    d[@"page"] = @"https://portal.example.ts.net:8443/apps/example.app/";
    CHECK([[DPRelease releaseWithJSON:d].installPage.absoluteString isEqualToString:@"https://portal.example.ts.net:8443/apps/example.app/install"], "a page ending in /");
    for (NSString *bad in @[@"https://portal.example.ts.net/apps/x?y=1", @"https://portal.example.ts.net/apps/x#y", @"https:///apps/x", @"itms-services://x"]) {
        d[@"page"] = bad;
        r = [DPRelease releaseWithJSON:d];
        CHECK(r && !r.page && !r.installPage && [r.installURL isEqual:r.install], "no usable page (%s): the itms link", bad.UTF8String);
    }
    CHECK([DPRelease releaseWithJSON:@[@1]] == nil, "not an object");
}

static void testAnswers(void) {
    DPAnswer *a = [DPAnswer answerWithStatus:200 body:json(releaseJSON(@"57")) error:nil bundle:@"example.app"];
    CHECK(a.kind == DPAnswerPublished && [a.published.build isEqualToString:@"57"], "200: published");
    a = [DPAnswer answerWithStatus:200 body:json(releaseJSON(@"57")) error:nil bundle:@"other.app"];
    CHECK(a.kind == DPAnswerUndecided, "another bundle's release is no answer");
    a = [DPAnswer answerWithStatus:404 body:json(@{@"code": @"not_published"}) error:nil bundle:@"example.app"];
    CHECK(a.kind == DPAnswerNotPublished, "404 not_published");
    a = [DPAnswer answerWithStatus:404 body:[@"<html>" dataUsingEncoding:NSUTF8StringEncoding] error:nil bundle:@"example.app"];
    CHECK(a.kind == DPAnswerUndecided && a.message, "a 404 no portal gives decides nothing");
    a = [DPAnswer answerWithStatus:403 body:json(@{@"code": @"not_allowed", @"message": @"Nur Roberts Geräte."}) error:nil bundle:@"example.app"];
    CHECK(a.kind == DPAnswerRefused && [a.message isEqualToString:@"Nur Roberts Geräte."], "403 not_allowed with the portal's words");
    a = [DPAnswer answerWithStatus:403 body:json(@{@"code": @"not_allowed"}) error:nil bundle:@"example.app"];
    CHECK(a.kind == DPAnswerRefused && a.message.length, "403 without words: ours");
    a = [DPAnswer answerWithStatus:503 body:json(@{@"code": @"not_ready"}) error:nil bundle:@"example.app"];
    CHECK(a.kind == DPAnswerUndecided && [a.message rangeOfString:@"bereit"].location != NSNotFound, "503 not_ready decides nothing");
    a = [DPAnswer answerWithStatus:0 body:nil error:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil] bundle:@"example.app"];
    CHECK(a.kind == DPAnswerUndecided && [a.message rangeOfString:@"erreichbar"].location != NSNotFound, "the network decides nothing");
}

// a transport answering from a list, at once (the main queue, as NSURLSession's wrapper does)
static DPFetch scripted(NSMutableArray *answers, NSMutableArray *asked) {
    return ^(NSURLRequest *request, DPFetchDone done) {
        [asked addObject:request.URL.absoluteString];
        NSArray *a = answers.firstObject;
        if (answers.count > 1) [answers removeObjectAtIndex:0];
        dispatch_async(dispatch_get_main_queue(), ^{ done([a[0] integerValue], a[1] == [NSNull null] ? nil : a[1], nil); });
    };
}

static void spin(NSTimeInterval s) { [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:s]]; }

static void testCheck(void) {
    NSURL *portal = [NSURL URLWithString:@"https://portal.example.ts.net:8443/"];
    CHECK([[DPUpdateCheck alloc] initWithPortal:nil bundle:@"example.app" installedBuild:@"57"].state == DPUpdateOff, "no portal: off");
    CHECK([[DPUpdateCheck alloc] initWithPortal:[NSURL URLWithString:@"http://portal.example.ts.net/"] bundle:@"example.app" installedBuild:@"57"].state == DPUpdateOff, "only https");
    CHECK([[DPUpdateCheck alloc] initWithPortal:[NSURL URLWithString:@"https://portal.example.ts.net/x"] bundle:@"example.app" installedBuild:@"57"].state == DPUpdateOff, "a base ends in /");
    DPUpdateCheck *c = [[DPUpdateCheck alloc] initWithPortal:portal bundle:@"example.app" installedBuild:@"57"];
    CHECK(c.state == DPUpdateUnknown && [c.requestURL.absoluteString isEqualToString:@"https://portal.example.ts.net:8443/api/apps/example.app?installed=57"], "the request: %s", c.requestURL.absoluteString.UTF8String);
    NSMutableArray *asked = [NSMutableArray array];
    NSMutableArray *answers = [@[@[@200, json(releaseJSON(@"57"))], @[@200, json(releaseJSON(@"58"))], @[@503, json(@{@"code": @"not_ready"})],
                                 @[@404, json(@{@"code": @"not_published"})]] mutableCopy];
    c.fetch = scripted(answers, asked);
    __block int changes = 0;
    c.changed = ^{ changes++; };
    c.active = YES;
    [c check];
    CHECK(c.asking, "asking");
    [c check];   // one request at a time
    spin(0.1);
    CHECK(asked.count == 1 && c.state == DPUpdateCurrent && [c.published.build isEqualToString:@"57"] && !c.asking && changes >= 2, "the same build: current");
    [c check]; spin(0.1);
    CHECK(c.state == DPUpdateAvailable && [c.published.build isEqualToString:@"58"], "a newer build: available");
    [c check]; spin(0.1);
    CHECK(c.state == DPUpdateAvailable && [c.published.build isEqualToString:@"58"] && c.message, "not_ready keeps the state, says why");
    spin(1.3);   // the first retry, after 1 s
    CHECK(asked.count == 4 && c.state == DPUpdateNotPublished && !c.published, "asked again by itself: not published (%lu asked)", (unsigned long)asked.count);
    // not active: an undecided answer waits for the next check
    [answers setArray:@[@[@0, [NSNull null]]]];
    c.active = NO;
    [c check]; spin(1.3);
    CHECK(asked.count == 5 && c.state == DPUpdateNotPublished, "in the background no retry (%lu asked)", (unsigned long)asked.count);
    [answers setArray:@[@[@403, json(@{@"code": @"not_allowed", @"message": @"Nein."})]]];
    c.active = YES;
    [c check]; spin(0.1);
    CHECK(c.state == DPUpdateRefused && [c.message isEqualToString:@"Nein."], "refused, in the portal's words");
    NSMutableArray *w = [NSMutableArray array];
    for (NSUInteger i = 0; i < 12; i++) [w addObject:@([DPUpdateCheck retryDelay:i])];
    CHECK([w isEqualToArray:(@[@1, @2, @4, @8, @16, @32, @64, @128, @256, @300, @300, @300])], "retries 1, 2, 4 ... at most 300 s: %s", [w componentsJoinedByString:@" "].UTF8String);
}

// a CMS envelope as the profile file is one: DER bytes, the plist as it is, more DER (the certificates,
// the signature - which may hold anything, also "</plist>")
static NSData *profileWith(NSString *plistBody) {
    NSMutableData *d = [NSMutableData data];
    const unsigned char head[] = {0x30, 0x80, 0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x07, 0x02, 0xa0, 0x80, 0x00, 0xff};
    [d appendBytes:head length:sizeof head];
    if (plistBody) [d appendData:[[NSString stringWithFormat:@"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" "
        "\"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\">\n<dict>%@</dict>\n</plist>", plistBody] dataUsingEncoding:NSUTF8StringEncoding]];
    const unsigned char tail[] = {0xa0, 0x82, 0x01, 0x00, 0x00, 0x00};
    [d appendBytes:tail length:sizeof tail];
    [d appendData:[@"</plist>garbage" dataUsingEncoding:NSUTF8StringEncoding]];
    return d;
}

static void testProvision(void) {
    NSDate *e = [DPProvision expirationOfProfile:profileWith(@"<key>Name</key><string>Sofa Dev</string><key>ExpirationDate</key><date>2027-01-03T10:20:30Z</date>")];
    CHECK([e isEqualToDate:[NSDate dateWithTimeIntervalSince1970:1798971630]], "the plist between <?xml and </plist>: %s", e.description.UTF8String);
    CHECK([DPProvision expirationOfProfile:profileWith(nil)] == nil, "no plist: none");
    CHECK([DPProvision expirationOfProfile:profileWith(@"<key>Name</key><string>x</string>")] == nil, "no ExpirationDate: none");
    CHECK([DPProvision expirationOfProfile:profileWith(@"<key>ExpirationDate</key><string>morgen</string>")] == nil, "not a date: none");
    NSData *cut = [profileWith(@"<key>ExpirationDate</key><date>2027-01-03T10:20:30Z</date>") subdataWithRange:NSMakeRange(0, 60)];
    CHECK([DPProvision expirationOfProfile:cut] == nil && [DPProvision expirationOfProfile:nil] == nil, "cut short: none");
    NSDate *now = [NSDate dateWithTimeIntervalSince1970:1000000];
    CHECK([DPProvision daysFrom:now until:[now dateByAddingTimeInterval:86400 * 12.5]] == 12 && [DPProvision daysFrom:now until:[now dateByAddingTimeInterval:3600]] == 0
          && [DPProvision daysFrom:now until:[now dateByAddingTimeInterval:-3600]] == -1, "whole days left");
    // a real profile (tools/ios test, when the signing material is on this Mac): as openssl reads it
    NSDictionary *env = NSProcessInfo.processInfo.environment;
    if (env[@"SOFA_PROFILE"]) {
        NSDate *real = [DPProvision expirationOfProfile:[NSData dataWithContentsOfFile:env[@"SOFA_PROFILE"]]];
        CHECK(real && real.timeIntervalSince1970 == [env[@"SOFA_PROFILE_EXPIRY"] doubleValue], "the real profile's ExpirationDate: %s", real.description.UTF8String);
    }
}

static void testNotice(void) {
    DPNotice *n = [DPNotice new];
    NSDate *now = [NSDate dateWithTimeIntervalSince1970:1000000];
    NSDate *far = [now dateByAddingTimeInterval:200 * 86400], *soon = [now dateByAddingTimeInterval:12 * 86400];
    DPRelease *r58 = [DPRelease releaseWithJSON:releaseJSON(@"58")], *r59 = [DPRelease releaseWithJSON:releaseJSON(@"59")];
    CHECK([n noticeFor:nil expiry:far now:now busy:NO] == DPNoticeNone && [n noticeFor:nil expiry:nil now:now busy:NO] == DPNoticeNone, "nothing to say");
    CHECK([n noticeFor:r58 expiry:far now:now busy:YES] == DPNoticeNone, "never while busy");
    CHECK([n noticeFor:r58 expiry:far now:now busy:NO] == DPNoticeUpdate, "an update");
    [n dismiss:DPNoticeUpdate release:r58 now:now];
    CHECK([n noticeFor:r58 expiry:far now:[now dateByAddingTimeInterval:3 * 86400] busy:NO] == DPNoticeNone, "closed: not again for that build");
    CHECK([n noticeFor:r59 expiry:far now:now busy:NO] == DPNoticeUpdate, "a newer build is news");
    CHECK([n noticeFor:r58 expiry:soon now:now busy:NO] == DPNoticeNone, "an update to offer: no expiry warning beside it");
    CHECK([n noticeFor:nil expiry:soon now:now busy:YES] == DPNoticeNone && [n noticeFor:nil expiry:soon now:now busy:NO] == DPNoticeExpiry, "the profile runs out");
    CHECK([n expiresSoon:[now dateByAddingTimeInterval:30 * 86400] now:now] && ![n expiresSoon:[now dateByAddingTimeInterval:31 * 86400] now:now], "30 days");
    [n dismiss:DPNoticeExpiry release:nil now:now];
    CHECK([n noticeFor:nil expiry:soon now:[now dateByAddingTimeInterval:3600] busy:NO] == DPNoticeNone, "closed: not again that day");
    CHECK([n noticeFor:nil expiry:soon now:[now dateByAddingTimeInterval:86400 + 1] busy:NO] == DPNoticeExpiry, "a day later again");
    CHECK([[DPNotice new] noticeFor:r58 expiry:far now:now busy:NO] == DPNoticeUpdate, "a launch starts afresh");
}

void DPTestsRun(int *checks, int *failures) {
    checksP = checks; failuresP = failures;
    testBuilds();
    testRelease();
    testSafari();
    testAnswers();
    testCheck();
    testProvision();
    testNotice();
}
