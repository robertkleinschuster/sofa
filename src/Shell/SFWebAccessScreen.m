#import "SFWebAccessScreen.h"
#import "SFWebServer.h"
#import "SFWebAccess.h"
#import "SFWebDevices.h"
#import "SFMenuScreen.h"
#import "SFTailnetNode.h"

@implementation SFWebAccessScreen

- (instancetype)initWithTheme:(SFTheme *)theme {
    if ((self = [super initWithTheme:theme])) {
        self.heading = @"Sofa auf dem iPhone";
        self.qrCaption = @"Oder mit der iPhone-Kamera scannen";
        __weak SFWebAccessScreen *ws = self;
        self.okAction = ^{ [ws showAccess]; };
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        for (NSString *n in @[SFWebAccessDidChangeNotification, SFWebDevicesDidChangeNotification, SFWebIdentityDidChangeNotification,
                              SFWebServerStatusDidChangeNotification, SFTailnetNodeDidChangeNotification])
            [nc addObserver:self selector:@selector(update) name:n object:nil];
    }
    return self;
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }

- (void)willAppear {
    [super willAppear];
    [[SFWebIdentity shared] refresh:^(BOOL ok) {}];   // the tailnet's people now (SFWebIdentityDidChange)
    [self update];
}

- (void)update {
    SFWebServer *w = [SFWebServer shared];
    SFWebAccess *a = [SFWebAccess shared];
    BOOL ready = !w.problem && w.shortName && w.installURL;
    if (!ready) {
        self.steps = @"Die Installationsseite ist gerade nicht erreichbar.";
        self.value = nil;
        self.hint = w.problem ?: @"Die sichere Verbindung wird vorbereitet …";
    } else {
        self.steps = @"1.  Am iPhone Tailscale verbinden – mit demselben Konto\n2.  In Safari diese Adresse öffnen:";
        self.value = w.standardPorts ? [w.shortName stringByAppendingString:@"/"] : [NSString stringWithFormat:@"%@:%u", w.shortName, w.port];
        self.hint = @"3.  „Sofa installieren“ tippen. Beim ersten Mal fragt das iPhone nach dem Entwicklermodus (Einstellungen → Datenschutz & Sicherheit). Danach findet die App Sofa von selbst – ohne Code.";
    }
    self.qrLink = ready ? w.installURL : nil;
    NSString *owner = a.owner;
    NSString *access = owner ? [NSString stringWithFormat:@"Zugang: die Geräte von %@", owner]
                             : @"Zugang: noch nicht festgelegt – OK drücken und auswählen, wessen Geräte Sofa benutzen dürfen.";
    NSMutableArray *names = [NSMutableArray new];
    for (SFWebDevice *d in [[SFWebDevices shared] devices]) if (names.count < 6) [names addObject:d.name];
    NSString *devices = names.count ? [NSString stringWithFormat:@"Zuletzt benutzt von: %@\nOK drücken: Zugang und Geräte", [names componentsJoinedByString:@", "]] : @"Noch kein Gerät hat Sofa benutzt.";
    // Sofa's own tailnet node: in, or what is missing (docs/api.md "Finding Sofa")
    SFTailnetNode *node = [SFTailnetNode shared];
    NSString *net = !node.enabled ? @"" : node.running
        ? [NSString stringWithFormat:@"Tailscale: Sofa ist im Tailnet als „%@“ (%@)", [node.name componentsSeparatedByString:@"."].firstObject,
           [node.ips.firstObject description] ?: @"–"]
        : [@"Tailscale: " stringByAppendingString:node.problem ?: @"–"];
    self.lines = @[[SFGuideLine line:access look:SFGuideLinePlain], [SFGuideLine line:devices look:SFGuideLineAccent],
                   [SFGuideLine line:net look:SFGuideLineQuiet]];
}

// OK: whose devices may (the tailnet's people), and forgetting the list of devices
- (void)showAccess {
    SFNavigator *nav = self.navigator;
    SFTheme *t = self.theme;
    SFWebAccess *a = [SFWebAccess shared];
    SFWebDevices *devices = [SFWebDevices shared];
    NSArray *people = [SFWebIdentity shared].people;
    NSMutableArray *opts = [NSMutableArray new];
    for (NSString *login in people) {
        SFMenuOption *o = [SFMenuOption option:[NSString stringWithFormat:@"Die Geräte von %@", login] action:^{
            [a chooseOwner:login];
            [nav toast:[NSString stringWithFormat:@"Zugang für die Geräte von %@", login]];
        }];
        o.detail = [login isEqualToString:a.owner] ? @"gewählt" : nil;
        [opts addObject:o];
    }
    if (!people.count) [opts addObject:[SFMenuOption option:@"Tailscale nennt gerade niemanden" action:^{ [[SFWebIdentity shared] refresh:^(BOOL ok) {}]; }]];
    if ([devices devices].count) {
        NSDateFormatter *f = [NSDateFormatter new];
        f.dateFormat = @"d.M. HH:mm";
        for (SFWebDevice *p in [devices devices]) {
            SFMenuOption *o = [SFMenuOption option:p.name action:^{
                [nav toast:@"Ein Gerät sperren: in der Tailscale-Verwaltung entfernen"];
            }];
            o.detail = [NSString stringWithFormat:@"zuletzt %@", [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:p.seen]]];
            [opts addObject:o];
        }
        [opts addObject:[SFMenuOption option:@"Liste leeren" action:^{ [devices forget]; [nav toast:@"Liste geleert"]; }]];
    }
    [nav push:[[SFMenuScreen alloc] initWithTitle:@"Zugang"
                                         subtitle:@"Sofa vertraut Tailscale: es weiß, wem jedes Gerät gehört. Ein Gerät sperrt man in der Tailscale-Verwaltung."
                                          options:opts theme:t]];
}

@end
