#import "DPRelease.h"

static NSString *Str(id v) { return [v isKindOfClass:[NSString class]] && [v length] ? v : nil; }

BOOL DPIsBuild(NSString *build) {
    if (![build isKindOfClass:[NSString class]] || !build.length) return NO;
    NSCharacterSet *digits = [NSCharacterSet characterSetWithCharactersInString:@"0123456789"];
    for (NSString *part in [build componentsSeparatedByString:@"."])
        if (!part.length || [part rangeOfCharacterFromSet:digits.invertedSet].location != NSNotFound) return NO;
    return YES;
}

// two digit strings as numbers of any length: leading zeros dropped, then the longer is greater
static NSComparisonResult CompareNumber(NSString *a, NSString *b) {
    NSUInteger i = 0, j = 0;
    while (i + 1 < a.length && [a characterAtIndex:i] == '0') i++;
    while (j + 1 < b.length && [b characterAtIndex:j] == '0') j++;
    a = [a substringFromIndex:i]; b = [b substringFromIndex:j];
    if (a.length != b.length) return a.length < b.length ? NSOrderedAscending : NSOrderedDescending;
    return [a compare:b options:NSLiteralSearch];
}

NSComparisonResult DPCompareBuilds(NSString *a, NSString *b) {
    NSArray *x = [a componentsSeparatedByString:@"."], *y = [b componentsSeparatedByString:@"."];
    for (NSUInteger i = 0; i < MAX(x.count, y.count); i++) {
        NSComparisonResult r = CompareNumber(i < x.count ? x[i] : @"0", i < y.count ? y[i] : @"0");
        if (r != NSOrderedSame) return r;
    }
    return NSOrderedSame;
}

NSURL *DPSafariURL(NSURL *https) {
    if (![https.scheme isEqualToString:@"https"] || !https.host.length || https.user || https.password || https.query || https.fragment) return nil;
    NSString *s = https.absoluteString;   // https://host[:port]/path - the same with the scheme replaced
    if (![s hasPrefix:@"https://"] || [s rangeOfString:@"#"].location != NSNotFound || [s rangeOfString:@"?"].location != NSNotFound) return nil;
    return [NSURL URLWithString:[@"x-safari-https://" stringByAppendingString:[s substringFromIndex:8]]];
}

static void OpenFrom(NSArray *urls, NSUInteger i, DPOpener open, void (^done)(NSURL *)) {
    if (i >= urls.count) { if (done) done(nil); return; }
    NSURL *u = urls[i];
    open(u, ^(BOOL ok) {
        if (ok) { if (done) done(u); }
        else OpenFrom(urls, i + 1, open, done);
    });
}

void DPOpenInOrder(NSArray *urls, DPOpener open, void (^done)(NSURL *)) { OpenFrom(urls, 0, open, done); }

@implementation DPRelease

+ (instancetype)releaseWithJSON:(id)json {
    if (![json isKindOfClass:[NSDictionary class]]) return nil;
    NSDictionary *d = json;
    NSString *bundle = Str(d[@"bundle"]), *version = Str(d[@"version"]), *build = Str(d[@"build"]), *install = Str(d[@"install"]);
    NSURL *installURL = install ? [NSURL URLWithString:install] : nil;
    // only iOS's installer for a manifest: the one thing the app hands to openURL
    if (!bundle || !DPIsBuild(version) || !DPIsBuild(build) || ![installURL.scheme isEqualToString:@"itms-services"]
        || ![install hasPrefix:@"itms-services://?action=download-manifest&url="]) return nil;
    DPRelease *r = [self new];
    r->_bundle = bundle;
    r->_name = Str(d[@"name"]) ?: bundle;
    r->_version = version;
    r->_build = build;
    r->_notes = Str(d[@"notes"]);
    r->_install = installURL;
    // the page: https on a host, no query or fragment (its /install is derived from it)
    NSURL *page = Str(d[@"page"]) ? [NSURL URLWithString:d[@"page"]] : nil;
    if ([page.scheme isEqualToString:@"https"] && page.host.length && !page.query && !page.fragment) {
        r->_page = page;
        NSString *s = page.absoluteString;
        if ([s hasSuffix:@"/"]) s = [s substringToIndex:s.length - 1];
        r->_installPage = [NSURL URLWithString:[s stringByAppendingString:@"/install"]];
    }
    return r;
}

- (NSURL *)installURL { return _installPage ?: _install; }

- (NSArray *)installURLs {
    NSMutableArray *a = [NSMutableArray array];
    NSURL *safari = DPSafariURL(_installPage);
    if (safari) [a addObject:safari];
    if (_installPage) [a addObject:_installPage];
    [a addObject:_install];
    return a;
}

@end
