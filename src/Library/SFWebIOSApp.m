#import "SFWebIOSApp.h"

static NSString *Dir(void) { return [SFAppSupportDir() stringByAppendingPathComponent:@"ios"]; }

// the published build: app.json's fields, checked (an .ipa next to it)
static NSDictionary *Published(void) {
    NSData *d = [NSData dataWithContentsOfFile:[Dir() stringByAppendingPathComponent:@"app.json"]];
    NSDictionary *j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
    if (![j isKindOfClass:[NSDictionary class]]) return nil;
    for (NSString *k in @[@"bundle", @"version", @"build"]) if (![j[k] isKindOfClass:[NSString class]] || ![j[k] length]) return nil;
    NSCharacterSet *bad = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789."] invertedSet];
    if ([j[@"build"] rangeOfCharacterFromSet:bad].location != NSNotFound || [j[@"version"] rangeOfCharacterFromSet:bad].location != NSNotFound) return nil;
    if (![[NSFileManager defaultManager] isReadableFileAtPath:[Dir() stringByAppendingPathComponent:@"Sofa.ipa"]]) return nil;
    // the dev portal's page of the app (tools/ios publish, when a portal is configured): installs go there
    NSURL *portal = [j[@"portal"] isKindOfClass:[NSString class]] ? [NSURL URLWithString:j[@"portal"]] : nil;
    if (j[@"portal"] && !([portal.scheme isEqualToString:@"https"] && portal.host.length)) {
        NSMutableDictionary *m = [j mutableCopy];
        [m removeObjectForKey:@"portal"];
        return m;
    }
    return j;
}

// a URL as a query value: everything but RFC 3986's unreserved characters encoded
static NSCharacterSet *Unreserved(void) {
    return [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
}

// a URL inside an HTML attribute
static NSString *HTMLEscape(NSString *s) {
    return [[[s stringByReplacingOccurrencesOfString:@"&" withString:@"&amp;"] stringByReplacingOccurrencesOfString:@"\"" withString:@"&quot;"]
            stringByReplacingOccurrencesOfString:@"<" withString:@"&lt;"];
}

static NSString *Page(NSDictionary *app, NSString *install, NSString *open) {
    NSString *body = app
        ? [NSString stringWithFormat:
            @"<p>Die App für iPhone und iPad – Version %@ (%@).</p>"
            @"<a class=\"button\" href=\"%@\">Sofa installieren</a>"
            @"<h2>Beim ersten Mal</h2><ol>"
            @"<li>„Sofa installieren“ tippen und bestätigen – die App erscheint auf dem Home-Bildschirm.</li>"
            @"<li>Einstellungen → Datenschutz &amp; Sicherheit → <b>Entwicklermodus</b> einschalten. Das iPhone startet neu; danach „Aktivieren“ bestätigen.</li>"
            @"<li>Zurück auf dieser Seite „Sofa öffnen“ tippen – die App verbindet sich mit diesem Mac. Einen Code braucht es nicht: "
            @"Sofa erkennt dein Gerät an Tailscale.</li></ol>"
            @"<a class=\"button secondary\" href=\"%@\">Sofa öffnen</a>"
            @"<p class=\"note\">%@</p>",
            app[@"version"], app[@"build"], HTMLEscape(app[@"portal"] ?: install), open,
            app[@"portal"] ? @"Installiert wird über das Entwicklerportal. Neue Versionen meldet die App selbst."
                           : @"Eine neue Version installierst du genauso: hier erneut auf „Sofa installieren“ tippen."]
        : @"<p>Auf diesem Sofa ist noch keine iOS-App bereitgestellt.</p>";
    NSString *html = [NSString stringWithFormat:
        @"<!doctype html><html lang=\"de\"><head><meta charset=\"utf-8\">"
        @"<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"><title>Sofa für iPhone</title><style>"
        @"body{margin:0;padding:32px 20px;background:#14161c;color:#f2f3f5;font:17px/1.45 -apple-system,system-ui,sans-serif}"
        @"main{max-width:560px;margin:0 auto}h1{font-size:30px;margin:0 0 8px}h2{font-size:19px;margin:32px 0 8px}"
        @"p,li{color:#c4c7cf}ol{padding-left:22px}li{margin:6px 0}b{color:#f2f3f5}.note{font-size:15px}"
        @".button{display:block;margin:24px 0;padding:15px;border-radius:14px;background:#f2f3f5;color:#14161c;"
        @"text-align:center;font-weight:600;text-decoration:none}.secondary{background:#2a2e38;color:#f2f3f5}</style></head><body><main><h1>Sofa</h1>%@</main></body></html>", body];
    return html;
}

// the app's link to this Sofa (docs/api.md "Finding Sofa"): sofa://connect?host=<full name>&port=<port>
static NSString *OpenLink(NSString *origin) {
    NSURL *u = [NSURL URLWithString:origin];
    if (!u.host.length) return nil;
    NSNumber *port = u.port ?: @([u.scheme isEqualToString:@"http"] ? 80 : 443);
    return [NSString stringWithFormat:@"sofa://connect?host=%@&port=%@",
            [u.host stringByAddingPercentEncodingWithAllowedCharacters:Unreserved()], port];
}

@implementation SFWebIOSApp

+ (NSData *)file:(NSString *)path origin:(NSString *)origin type:(NSString **)type {
    NSDictionary *app = Published();
    NSString *base = [origin stringByAppendingString:@"/ios/"];
    if (path.length == 0) {
        NSString *manifest = [base stringByAppendingString:@"manifest.plist"];
        NSString *install = manifest ? [@"itms-services://?action=download-manifest&url=" stringByAppendingString:
            [manifest stringByAddingPercentEncodingWithAllowedCharacters:Unreserved()]] : nil;
        NSString *open = OpenLink(origin);
        *type = @"text/html; charset=utf-8";
        return [Page(install && open ? app : nil, install, open) dataUsingEncoding:NSUTF8StringEncoding];
    }
    if (!app) return nil;
    NSString *ipa = [NSString stringWithFormat:@"ios/Sofa-%@.ipa", app[@"build"]];   // the build in the name: no stale cache
    if ([path isEqualToString:ipa]) {
        *type = @"application/octet-stream";
        return [NSData dataWithContentsOfFile:[Dir() stringByAppendingPathComponent:@"Sofa.ipa"] options:NSDataReadingMappedIfSafe error:nil];
    }
    if (![path isEqualToString:@"ios/manifest.plist"] || !base) return nil;
    NSDictionary *m = @{@"items": @[@{
        @"assets": @[@{@"kind": @"software-package", @"url": [base stringByAppendingString:[ipa substringFromIndex:4]]}],
        @"metadata": @{@"bundle-identifier": app[@"bundle"], @"bundle-version": app[@"version"], @"kind": @"software", @"title": @"Sofa"}}]};
    *type = @"application/xml";
    return [NSPropertyListSerialization dataWithPropertyList:m format:NSPropertyListXMLFormat_v1_0 options:0 error:nil];
}

@end
