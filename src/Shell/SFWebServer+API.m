// SFWebServer - the JSON routes of the web API (docs/api.md, api/openapi.yaml). Main thread: the same
// modules the TV's screens use (SFHome's pages, the apps, SFStore, SFWatchLater, SFFollows,
// SFDownloads, the TV's player through SFWebTV).
#import "SFWebServer+Private.h"
#import "SFHome.h"
#import "SFApp.h"
#import "SFStore.h"
#import "SFWatchLater.h"
#import "SFFollows.h"
#import "SFSearch.h"
#import "SFLibrary.h"
#import "SFUpdater.h"
#import "SFWebAccess.h"
#import "SFLogo.h"
#import "SFWebImages.h"
#import "SFWebItems.h"
#import "SFWebStreams.h"
#import "SFWebTV.h"
#import "SFWebStatus.h"
#import "SFWebAmbient.h"
#import "SFDownloads.h"
#import "SFJSON.h"
#import "SFWebErrors.h"

static const NSTimeInterval kPageTimeout = 45;

// What this Sofa offers within the API version (`hello`; docs/api.md "Versions", api/openapi.yaml
// `Feature`): a client asks for a feature, never for a Sofa version.
static NSArray *Features(void) {
    return @[@"error-codes", @"discover", @"formats", @"session-formats", @"paused-streams",
             @"persistent-images", @"tv", @"tv-seek", @"downloads", @"status", @"address", @"end-cards", @"tv-remote", @"ambient"];
}

// The components the TV draws: its tokens are device RGB (SFHex), put on the screen unconverted. A
// calibrated conversion shifted them by the Mac's display profile (the Example app's #a68bff became
// rgba(148,113,255)) - the phone mirrors the TV's colours, so it gets the TV's numbers.
static NSString *CSSColor(NSColor *c) {
    NSColor *x = [c colorUsingColorSpaceName:NSDeviceRGBColorSpace];
    if (!x) return nil;
    return [NSString stringWithFormat:@"rgba(%d,%d,%d,%.3g)", (int)round(x.redComponent * 255), (int)round(x.greenComponent * 255),
            (int)round(x.blueComponent * 255), x.alphaComponent];
}

static NSDictionary *ThemeJSON(SFTheme *t) {
    NSMutableDictionary *d = [NSMutableDictionary new];
    NSDictionary *colors = @{@"background": t.background ?: [NSNull null], @"backgroundTop": t.backgroundTop ?: [NSNull null],
                             @"surface": t.surface ?: [NSNull null], @"text": t.text ?: [NSNull null], @"textDim": t.textDim ?: [NSNull null],
                             @"accent": t.accent ?: [NSNull null], @"accentText": t.accentText ?: [NSNull null], @"focus": t.focus ?: [NSNull null],
                             @"focusText": t.focusText ?: [NSNull null], @"progress": t.progressColor ?: [NSNull null],
                             @"seekBar": t.seekBarColor ?: [NSNull null], @"wordmarkColor": t.wordmarkColor ?: [NSNull null],
                             @"headerMarkColor": t.headerMarkColor ?: [NSNull null]};
    [colors enumerateKeysAndObjectsUsingBlock:^(NSString *k, id c, BOOL *stop) { NSString *s = c == [NSNull null] ? nil : CSSColor(c); if (s) d[k] = s; }];
    d[@"fonts"] = @{@"regular": t.fontRegular ?: @"", @"medium": t.fontMedium ?: @"", @"bold": t.fontBold ?: @"", @"wordmark": t.fontWordmark ?: t.fontBold ?: @""};
    d[@"corner"] = @(t.corner);
    d[@"light"] = @(t.light);
    d[@"uppercaseHeaders"] = @(t.uppercaseHeaders);
    if (t.wordmark) d[@"wordmark"] = t.wordmark;
    NSString *logo = [SFWebImages pathFor:SFLogoFile(t.logo, t.logoVariant)];
    if (logo) d[@"logoImg"] = logo;
    d[@"headerMark"] = @[@"none", @"playPill", @"bar", @"dot"][MIN((NSUInteger)t.headerMark, 3u)];
    return d;
}

// A page loader's first answer (some answer again with fresher data - the TV takes each; the client
// asks again when it wants), bounded in time
static void RunLoader(SFPageLoader loader, SFHTTPExchange *x) {
    if (!loader) { SFWebReply(x, 410, SFWebError(SFWebErrPageGone, @"Diese Seite ist nicht mehr da – bitte neu laden.")); return; }
    __block BOOL answered = NO;
    loader(^(SFPage *page, NSError *e) {
        SFMain(^{
            if (answered) return;
            answered = YES;
            if (!page) SFWebReply(x, 502, SFWebError(SFWebErrUpstream, e.localizedDescription ?: @"Der Inhalt konnte gerade nicht geladen werden."));
            else SFWebReply(x, 200, [SFWebItems page:page]);
        });
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kPageTimeout * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (answered) return;
        answered = YES;
        SFWebReply(x, 504, SFWebError(SFWebErrTimeout, @"Der Inhalt antwortet gerade nicht."));
    });
}

@implementation SFWebServer (API)

- (void)api:(SFHTTPExchange *)x parts:(NSArray *)parts address:(SFWebAddress *)address verdict:(SFWebVerdict)verdict
       peer:(SFWebPeer *)peer text:(NSString *)text {
    SFHTTPRequest *r = x.request;
    NSString *what = parts.firstObject ?: @"", *m = r.method;
    BOOL get = [m isEqualToString:@"GET"], post = [m isEqualToString:@"POST"];
    NSDictionary *body = post ? dict([NSJSONSerialization JSONObjectWithData:r.body options:0 error:nil]) : nil;
    NSString *device = peer.node;
    // Sofa can't tell yet who the device is or who may (Tailscale, the owner): no answer yet, ask again
    if (verdict == SFWebUndecided) { SFWebReply(x, 503, SFWebError(SFWebErrNotReady, text)); return; }
    if ([what isEqualToString:@"hello"] && get) {   // also for a device that may not: why not
        NSMutableDictionary *h = [@{@"name": @"Sofa", @"version": [SFUpdater shared].installedVersion ?: @"", @"allowed": peer ? @YES : @NO,
                                    @"api": @{@"version": @(SFWebAPIVersion), @"min": @(SFWebAPIMinVersion)}, @"features": Features()} mutableCopy];
        if (peer) h[@"device"] = peer.name; else h[@"refusal"] = text ?: @"";
        if (address) h[@"address"] = address.hostPort;   // where to use Sofa: a client elsewhere moves there
        SFWebReply(x, 200, h);
        return;
    }
    if (verdict != SFWebAllowed || !peer) { SFWebReply(x, 403, SFWebError(SFWebErrNotAllowed, text ?: @"Dieses Gerät darf Sofa nicht benutzen.")); return; }
    if ([what isEqualToString:@"info"] && get) { [self info:x peer:peer host:address.shortName]; return; }
    if ([what isEqualToString:@"home"] && get) { RunLoader([SFHome homeLoader], x); return; }
    if ([what isEqualToString:@"app"] && get && parts.count == 2) {
        SFPageLoader loader = [SFHome appLoader:parts[1]];
        if (loader) RunLoader(loader, x); else SFWebReply(x, 404, SFWebError(SFWebErrNotFound, @"Diese App gibt es hier nicht."));
        return;
    }
    if ([what isEqualToString:@"page"] && get && parts.count == 2) { RunLoader([SFWebItems pageLoaderForHandle:parts[1]], x); return; }
    if ([what isEqualToString:@"more"] && get && parts.count == 2) { [self more:parts[1] to:x]; return; }
    if ([what isEqualToString:@"show"] && get) {
        NSString *ref = r.query[@"ref"];
        if (ref && [SFAppRegistry isShowRef:ref]) RunLoader(SFShowPageLoader(ref, r.query[@"title"]), x);
        else SFWebReply(x, 404, SFWebError(SFWebErrNotFound, @"Diese Sendung gibt es hier nicht."));
        return;
    }
    if ([what isEqualToString:@"search"] && get) { [self search:x]; return; }
    if ([what isEqualToString:@"suggest"] && get) { [self suggest:x]; return; }
    if ([what isEqualToString:@"play"] && post) {
        SFItem *item = [SFWebItems itemFromClient:dict(body[@"item"])];
        if (!item) { SFWebReply(x, 400, SFWebError(SFWebErrUnknownItem, @"Unbekanntes Video.")); return; }
        // the codecs the client decodes, in its order of preference
        NSArray *formats = SFWebStreamFormats(body[@"formats"]);
        if (!formats) { SFWebReply(x, 400, SFWebError(SFWebErrBadRequest, @"Unbekanntes Videoformat.")); return; }
        [[SFWebStreams shared] play:item device:device formats:formats done:^(NSDictionary *answer, NSInteger status, NSString *code, NSString *message) {
            SFWebReply(x, status, answer ?: SFWebError(code, message ?: @"Das Video ließ sich nicht abspielen."));
        }];
        return;
    }
    if ([what isEqualToString:@"stream"] && post && parts.count == 2) {
        NSInteger st = [[SFWebStreams shared] report:parts[1] device:device state:body ?: @{}];
        SFWebReply(x, st, st == 200 ? @{@"ok": @YES} : SFWebStreamReportError(st));
        return;
    }
    if ([what isEqualToString:@"state"] && post) { [self state:body to:x]; return; }
    if ([what isEqualToString:@"status"] && get) { [[SFWebStatus shared] answer:x since:r.query[@"since"] ?: @""]; return; }
    if ([what isEqualToString:@"tv"] && get && parts.count == 2 && [parts[1] isEqualToString:@"ambient"]) {
        [[SFWebAmbient shared] answer:x since:r.query[@"since"] ?: @""];
        return;
    }
    if ([what isEqualToString:@"tv"] && post && parts.count == 2) { [self tv:parts[1] body:body device:device to:x]; return; }
    SFWebReply(x, 404, SFWebError(SFWebErrNotFound, @"Nicht gefunden."));
}

- (void)info:(SFHTTPExchange *)x peer:(SFWebPeer *)peer host:(NSString *)host {
    NSMutableArray *apps = [NSMutableArray new];
    NSMutableDictionary *themes = [@{@"home": ThemeJSON([SFTheme themeNamed:@"home"])} mutableCopy];
    for (Class<SFApp> a in [SFAppRegistry apps]) {
        NSString *ident = [a appIdentifier];
        themes[ident] = ThemeJSON([SFTheme themeNamed:ident]);
        NSMutableDictionary *d = [@{@"id": ident, @"name": [a appName], @"summary": [a appSummary] ?: @"",
                                    @"search": @(SFHasSearch(ident)), @"channels": @(SFSourceShowsAreChannels(ident))} mutableCopy];
        if ([a respondsToSelector:@selector(searchPlaceholder)]) d[@"searchPlaceholder"] = [a searchPlaceholder];
        [apps addObject:d];
    }
    SFWebReply(x, 200, @{@"apps": apps, @"themes": themes, @"device": peer.name ?: @"", @"host": host ?: @""});
}

- (void)more:(NSString *)handle to:(SFHTTPExchange *)x {
    void (^more)(void (^)(NSArray *, BOOL)) = [SFWebItems moreLoaderForHandle:handle];
    if (!more) { SFWebReply(x, 410, SFWebError(SFWebErrPageGone, @"Diese Liste ist nicht mehr da – bitte neu laden.")); return; }
    __block BOOL answered = NO;
    more(^(NSArray *items, BOOL further) {
        SFMain(^{
            if (answered) return;
            answered = YES;
            SFWebReply(x, 200, @{@"items": [SFWebItems items:items ?: @[]], @"more": @(further)});
        });
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kPageTimeout * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!answered) { answered = YES; SFWebReply(x, 504, SFWebError(SFWebErrTimeout, @"Die Liste antwortet gerade nicht.")); }
    });
}

- (void)search:(SFHTTPExchange *)x {
    NSString *source = x.request.query[@"app"], *q = [x.request.query[@"q"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    Class<SFApp> app = source ? [SFAppRegistry appNamed:source] : nil;
    if (!app || ![app respondsToSelector:@selector(searchLoader:)]) { SFWebReply(x, 404, SFWebError(SFWebErrNoSearch, @"Hier gibt es keine Suche.")); return; }
    if (!q.length) { SFWebReply(x, 200, @{@"recent": SFRecentSearches(source) ?: @[]}); return; }
    SFAddRecentSearch(source, q);   // shared with the TV's keyboard (one household)
    RunLoader([app searchLoader:q], x);
}

- (void)suggest:(SFHTTPExchange *)x {
    NSString *source = x.request.query[@"app"], *q = x.request.query[@"q"];
    Class<SFApp> app = source ? [SFAppRegistry appNamed:source] : nil;
    if (!q.length || ![app respondsToSelector:@selector(suggestions:done:)]) { SFWebReply(x, 200, @{@"list": @[]}); return; }
    [app suggestions:q done:^(NSArray *list) { SFWebReply(x, 200, @{@"list": list ?: @[]}); }];
}

// The TV: play {item, fromStart?, at?, replace?} -> {tv}; control {action: play|pause|stop|seek, position?} -> {tv};
// remote {key} -> {ok} (a button of its remote)
- (void)tv:(NSString *)what body:(NSDictionary *)body device:(NSString *)device to:(SFHTTPExchange *)x {
    SFWebTV *tv = [SFWebTV shared];
    if ([what isEqualToString:@"play"]) {
        SFItem *item = [SFWebItems itemFromClient:dict(body[@"item"])];
        if (!item) { SFWebReply(x, 400, SFWebError(SFWebErrUnknownItem, @"Unbekanntes Video.")); return; }
        [tv play:item fromStart:[body[@"fromStart"] boolValue] at:MAX(0, [num(body[@"at"]) doubleValue]) replace:[body[@"replace"] boolValue]
          device:device done:^(NSInteger status, NSDictionary *answer) { SFWebReply(x, status, answer); }];
        return;
    }
    if ([what isEqualToString:@"remote"]) {
        NSInteger st = 200;
        NSDictionary *error = [tv press:str(body[@"key"]) ?: @"" status:&st];
        SFWebReply(x, st, error ?: @{@"ok": @YES});
        return;
    }
    if ([what isEqualToString:@"control"]) {
        NSInteger st = 200;
        NSDictionary *error = [tv control:str(body[@"action"]) ?: @"" position:num(body[@"position"]) status:&st];
        SFWebReply(x, st, error ?: @{@"tv": [tv state] ?: [NSNull null]});
        return;
    }
    SFWebReply(x, 404, SFWebError(SFWebErrNotFound, @"Nicht gefunden."));
}

// Marks on an item: {item, later?, watched?, follow?, forget?, download?, keep?} -> the item as it is
// now; a download started also says what the TV would tell ({message}: SFDownloads download:told:).
// download false cancels a waiting or running one, or deletes it (as "Download löschen" on the TV:
// asking first, for a kept one or one no longer online, is the client's - as it is the TV's menu's).
- (void)state:(NSDictionary *)body to:(SFHTTPExchange *)x {
    SFItem *item = [SFWebItems itemFromClient:dict(body[@"item"])];
    if (!item) { SFWebReply(x, 400, SFWebError(SFWebErrUnknownItem, @"Unbekannter Eintrag.")); return; }
    BOOL startDownload = num(body[@"download"]) && [body[@"download"] boolValue];
    if (startDownload && (item.kind != SFItemVideo || item.drm || !item.resolverRef)) {
        SFWebReply(x, 400, SFWebError(SFWebErrNotDownloadable, @"Dieses Video lässt sich nicht herunterladen."));
        return;
    }
    BOOL changed = NO;
    if (num(body[@"later"]) && (item.kind == SFItemVideo || item.kind == SFItemLive)) {
        if ([body[@"later"] boolValue]) [[SFWatchLater shared] add:item]; else [[SFWatchLater shared] remove:item.identifier];
    }
    if (num(body[@"watched"]) && item.kind == SFItemVideo) {
        [[SFStore shared] setWatched:[body[@"watched"] boolValue] forItem:item];
        changed = YES;
    }
    if ([body[@"forget"] boolValue]) { [[SFStore shared] removeFromContinue:item.identifier]; changed = YES; }
    if (num(body[@"follow"]) && item.kind == SFItemFolder && [[SFFollows shared] canFollow:item]) {
        if ([body[@"follow"] boolValue]) [[SFFollows shared] follow:item]; else [[SFFollows shared] unfollow:item.identifier];
    }
    SFDownloads *dl = [SFDownloads shared];
    if (num(body[@"keep"]) && item.kind == SFItemVideo && [dl stateFor:item.identifier progress:NULL] == SFDLDone)
        [dl setKept:[body[@"keep"] boolValue] forIdentifier:item.identifier];
    if (num(body[@"download"]) && !startDownload && item.kind == SFItemVideo) [dl remove:item.identifier];
    if (changed) [[NSNotificationCenter defaultCenter] postNotificationName:SFLibraryDidChangeNotification object:nil];   // the TV's pages
    if (startDownload) {
        [dl download:item told:^(NSString *message) { SFWebReply(x, 200, @{@"item": [SFWebItems item:item] ?: @{}, @"message": message ?: @""}); }];
        return;
    }
    SFWebReply(x, 200, @{@"item": [SFWebItems item:item] ?: @{}});
}
@end
