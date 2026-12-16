#import "SFPairScreen.h"
#import "SFLoungeRetry.h"
#import "SFLounge.h"
#import "SFMenuScreen.h"

static const NSTimeInterval kCodeLife = 295;   // safely below the measured 300-307 s
// No code: asked again at a human pace (SFLoungeRetry.h) - every try is a request to YouTube

@implementation SFPairScreen {
    BOOL _visible, _loading;
    NSTimeInterval _retryIn;   // after a refusal (SFPairRetryNext; a fresh visit starts over)
    NSUInteger _visit;         // a retry of an earlier visit does not run
}

- (instancetype)initWithTheme:(SFTheme *)theme {
    if ((self = [super initWithTheme:theme])) {
        self.heading = @"Mit dem Handy verbinden";
        self.steps = @"1.  YouTube-App am Handy öffnen\n2.  Profilbild → Einstellungen → „Auf Fernseher ansehen“\n3.  „Mit TV-Code verbinden“ wählen und diesen Code eingeben:";
        self.value = @"···";
        __weak SFPairScreen *ws = self;
        self.okAction = ^{ SFPairScreen *s = ws; if (s) [SFPairScreen showConnectionMenuOn:s.navigator]; };
        self.expiring = ^{ [ws loadCode]; };   // renewed seamlessly
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updatePhones) name:SFLoungeRemotesDidChangeNotification object:nil];
    }
    return self;
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }

- (void)willAppear {
    [super willAppear];
    _visible = YES;
    _retryIn = SFPairRetryFirst;
    _visit++;
    [self updatePhones];
    [self loadCode];
}

- (void)willDisappear {
    [super willDisappear];
    _visible = NO;
}

- (void)loadCode {
    if (_loading || !_visible) return;
    _loading = YES;
    __weak SFPairScreen *ws = self;
    [[SFLounge shared] fetchPairingCode:^(NSString *code, NSError *e) {
        SFPairScreen *s = ws;
        if (!s) return;
        s->_loading = NO;
        if (!s->_visible) return;
        if (code) {
            s.value = [NSString stringWithFormat:@"%@ %@ %@ %@", [code substringWithRange:NSMakeRange(0, 3)], [code substringWithRange:NSMakeRange(3, 3)],
                       [code substringWithRange:NSMakeRange(6, 3)], [code substringWithRange:NSMakeRange(9, 3)]];
            s->_retryIn = SFPairRetryFirst;
            [s setValidUntil:[NSDate dateWithTimeIntervalSinceNow:kCodeLife] lifetime:kCodeLife];
            s.hint = @"Kurz vor Ablauf erscheint automatisch ein neuer Code. Einmal verbunden, findet das Handy Sofa danach von selbst (Cast-Symbol).";
        } else {
            s.value = nil;
            [s setValidUntil:nil lifetime:kCodeLife];
            s.hint = e.localizedDescription ?: @"Kein Code verfügbar.";
            NSUInteger visit = s->_visit;
            NSTimeInterval wait = s->_retryIn;
            s->_retryIn = SFPairRetryNext(wait);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                SFPairScreen *again = ws;
                if (again && again->_visit == visit) [again loadCode];
            });
        }
    }];
}

- (void)updatePhones {
    SFLounge *l = [SFLounge shared];
    NSArray *n = l.remoteNames;
    NSString *status = l.paused ? @"Verbindung pausiert – Handys können Sofa gerade nicht steuern."
                     : n.count ? [@"Verbunden: " stringByAppendingString:[n componentsJoinedByString:@", "]] : @"";
    self.lines = @[[SFGuideLine line:status look:SFGuideLineAccent],
                   [SFGuideLine line:@"OK drücken: Verbindung pausieren, Handys trennen, Wiedergabe teilen" look:SFGuideLineAccent]];
}

// Connection settings (multi-user/privacy): pause ≠ disconnect – two separate functions.
// Reachable via the Home tile "Handy" and via this page (OK).
+ (void)showConnectionMenuOn:(SFNavigator *)nav {
    SFLounge *l = [SFLounge shared];
    SFTheme *t = [SFTheme themeNamed:@"home"];
    BOOL paused = l.paused, share = l.sharesAllPlayback;
    NSArray *names = l.remoteNames;
    NSMutableArray *opts = [NSMutableArray new];
    SFMenuOption *pause = [SFMenuOption option:paused ? @"Verbindung fortsetzen" : @"Verbindung pausieren" action:^{
        l.paused = !paused;
        [nav toast:paused ? @"Handys können Sofa wieder steuern" : @"Verbindung pausiert – Kopplung bleibt erhalten"];
    }];
    pause.detail = paused ? @"pausiert" : nil;
    [opts addObject:pause];
    SFMenuOption *shareO = [SFMenuOption option:@"Am Handy anzeigen" action:^{
        l.sharesAllPlayback = !share;
        [nav toast:!share ? @"Alles, was am Sofa läuft, ist am Handy sichtbar" : @"Nur vom Handy gestartete Videos sind am Handy sichtbar"];
    }];
    shareO.detail = share ? @"Alles" : @"Nur vom Handy";
    [opts addObject:shareO];
    if (![nav.top isKindOfClass:[SFPairScreen class]])
        [opts addObject:[SFMenuOption option:@"Neues Handy verbinden" action:^{
            dispatch_async(dispatch_get_main_queue(), ^{ [nav push:[[SFPairScreen alloc] initWithTheme:[SFTheme themeNamed:@"youtube"]]]; });
        }]];
    SFMenuOption *forget = [SFMenuOption option:@"Alle Handys trennen" action:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            SFMenuOption *no = [SFMenuOption option:@"Abbrechen" action:^{}];
            SFMenuOption *yes = [SFMenuOption option:@"Ja, alle Handys trennen" action:^{
                [l forgetAllPhones];
                [nav toast:@"Alle Handys getrennt – zum Verbinden neuen Code eingeben"];
            }];
            [nav push:[[SFMenuScreen alloc] initWithTitle:@"Alle Handys trennen?" subtitle:@"Die Handys müssen danach mit einem neuen Code verbunden werden." options:@[no, yes] theme:t]];
        });
    }];
    forget.detail = @"neuer Code nötig";
    [opts addObject:forget];
    NSString *sub = paused ? @"Pausiert – Handys können Sofa gerade nicht steuern"
                  : names.count ? [@"Verbunden: " stringByAppendingString:[names componentsJoinedByString:@", "]] : @"Gerade ist kein Handy verbunden";
    [nav push:[[SFMenuScreen alloc] initWithTitle:@"Handy" subtitle:sub options:opts theme:t]];
}

@end
