#import "SFISceneDelegate.h"
#import "SFIConnection.h"
#import "SFIRoot.h"
#import "SFIConnectScreen.h"
#import "SFIStatus.h"
#import "SFIOffline.h"
#import "SFIModel.h"
#import "SFIPlayback.h"
#import "SFIActions.h"
#import "SFIUpdates.h"

@implementation SFISceneDelegate {
    NSString *_shownHost;   // the Sofa the root shows (another one gets a fresh root)
}

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.tintColor = UIColor.whiteColor;
    [self showRoot];
    [self.window makeKeyAndVisible];
    [SFIUpdates.shared attachToWindow:self.window];   // the app's own updates (docs/ios.md "Updates")
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(showRoot) name:SFIConnectionChanged object:nil];
    for (UIOpenURLContext *c in options.URLContexts) [self openURL:c.URL];
    [self testArguments];
}

// tools/test-ios launches with -SofaConnect <host:port> (a dev instance), -SofaTab <name>, -SofaApp <app id>
// (its start page, as its tile opens it) and -SofaPlay <item id> (a video of the start page, played as a
// tap on its tile does); only the launch's arguments count (NSArgumentDomain)
- (void)testArguments {
    NSDictionary *args = [NSUserDefaults.standardUserDefaults volatileDomainForName:NSArgumentDomain];
    NSString *host = SFIStr(args[@"SofaConnect"]), *tab = SFIStr(args[@"SofaTab"]), *play = SFIStr(args[@"SofaPlay"]), *app = SFIStr(args[@"SofaApp"]);
    if (host) [self connectTo:host ask:NO];
    SFIRoot *root = [self.window.rootViewController isKindOfClass:SFIRoot.class] ? (SFIRoot *)self.window.rootViewController : nil;
    if (tab) [root showTab:tab];
    if (app) [root showApp:app];
    if (play && SFIConnection.shared.usable) [SFIConnection.shared.api get:@"home" query:nil done:^(id json, NSError *error) {
        for (SFIShelf *s in [SFIPage pageWithJSON:json].shelves) for (SFIItem *i in s.items)
            if ([i.itemID isEqualToString:play]) { [SFIPlayback.shared play:i fromStart:YES]; return; }
        NSLog(@"sofa: -SofaPlay %@: not on the start page", play);
    }];
}

// the status long poll only while the app is in front (docs/api.md); coming to the front asks Sofa again
// whether this device may (the owner may have changed on the TV)
- (void)sceneDidBecomeActive:(UIScene *)scene {
    SFIStatus.shared.active = YES;
    SFIConnection.shared.active = YES;
    [SFIOffline.shared resume];
    [SFIConnection.shared check:nil];
    SFIUpdates.shared.active = YES;
}
- (void)sceneWillResignActive:(UIScene *)scene {
    SFIStatus.shared.active = NO;
    SFIConnection.shared.active = NO;
    SFIUpdates.shared.active = NO;
}

- (void)scene:(UIScene *)scene openURLContexts:(NSSet<UIOpenURLContext *> *)contexts {
    for (UIOpenURLContext *c in contexts) [self openURL:c.URL];
}

// the root for the connection: Sofa when usable (a fresh one for another Sofa), else the connect screen
// (with Sofa's refusal, if any)
- (void)showRoot {
    SFIConnection *c = SFIConnection.shared;
    BOOL usable = c.usable;
    UIViewController *now = self.window.rootViewController;
    if (usable && [now isKindOfClass:SFIRoot.class] && [_shownHost isEqualToString:c.host]) return;
    if (!usable && [now isKindOfClass:SFIConnectScreen.class]) { [(SFIConnectScreen *)now showRefusal]; return; }
    _shownHost = usable ? c.host : nil;
    UIViewController *next = usable ? [SFIRoot new] : [SFIConnectScreen new];
    if (!now) { self.window.rootViewController = next; return; }
    [UIView transitionWithView:self.window duration:0.3 options:UIViewAnimationOptionTransitionCrossDissolve
                    animations:^{ self.window.rootViewController = next; } completion:nil];
}

- (UIViewController *)top {
    UIViewController *vc = self.window.rootViewController;
    while (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed) vc = vc.presentedViewController;
    return vc;
}

// the install page's link (sofa://connect) - any app or web page can open it: only a tailnet name, and
// the Sofa in use is replaced only when the viewer says so
- (void)openURL:(NSURL *)url {
    SFIConnectLink *link = url ? [SFIConnectLink linkFromURL:url] : nil;
    if (!link) return;
    if (link.problem) {
        dispatch_async(dispatch_get_main_queue(), ^{ [SFIActions tell:link.problem from:[self top]]; });   // after the launch's root is up
        return;
    }
    [self connectTo:link.host ask:YES];
}

// the Sofa at host: on the connect screen when none is in use; else (asked first, for a link) a switch
// that keeps the Sofa in use until the new one lets this device in
- (void)connectTo:(NSString *)host ask:(BOOL)ask {
    SFIConnection *c = SFIConnection.shared;
    if (c.usable && [c.host isEqualToString:host]) return;
    if (!c.usable) {
        [self showRoot];
        [(SFIConnectScreen *)self.window.rootViewController connectTo:host];
        return;
    }
    if (!ask) { [self switchTo:host]; return; }
    NSString *to = SFIShortName(host), *from = SFIShortName(c.host);
    NSString *title = [NSString stringWithFormat:@"Zu „%@“ wechseln?", to];
    NSString *text = [NSString stringWithFormat:@"Ein Link möchte die App mit dem Sofa auf „%@“ verbinden. Zurzeit ist sie mit „%@“ verbunden.", to, from];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Wechseln" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self switchTo:host]; }]];
    dispatch_async(dispatch_get_main_queue(), ^{ [[self top] presentViewController:a animated:YES completion:nil]; });
}

- (void)switchTo:(NSString *)host {
    NSString *name = SFIShortName(host);
    __block BOOL told = NO;
    [SFIConnection.shared connectTo:host waiting:^{
        if (told) return;
        told = YES;
        [SFIActions toast:[NSString stringWithFormat:@"„%@“ prüft den Zugang …", name] from:[self top]];
    } done:^(NSError *error) {
        // allowed: SFIConnectionChanged brings the new Sofa's root
        if (error) [SFIActions tell:[NSString stringWithFormat:@"Nicht zu „%@“ gewechselt: %@", name, [SFIAPI messageOf:error]] from:[self top]];
    }];
}

@end
