#import "SFISceneDelegate.h"
#import "SFIConnection.h"
#import "SFIRoot.h"
#import "SFIConnectScreen.h"
#import "SFIStatus.h"
#import "SFIOffline.h"
#import "SFIModel.h"
#import "SFIPlayback.h"

@implementation SFISceneDelegate

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.tintColor = UIColor.whiteColor;
    [self showRoot];
    [self.window makeKeyAndVisible];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(showRoot) name:SFIConnectionChanged object:nil];
    for (UIOpenURLContext *c in options.URLContexts) [self openURL:c.URL];
    [self testArguments];
}

// tools/test-ios launches with -SofaConnect <host:port> (a dev instance), -SofaTab <name> and -SofaPlay
// <item id> (a video of the start page, played as a tap on its tile does); only the launch's arguments
// count (NSArgumentDomain)
- (void)testArguments {
    NSDictionary *args = [NSUserDefaults.standardUserDefaults volatileDomainForName:NSArgumentDomain];
    NSString *host = SFIStr(args[@"SofaConnect"]), *tab = SFIStr(args[@"SofaTab"]), *play = SFIStr(args[@"SofaPlay"]);
    if (host) [self connectTo:host];
    if (tab && [self.window.rootViewController isKindOfClass:SFIRoot.class]) [(SFIRoot *)self.window.rootViewController showTab:tab];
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
    [SFIOffline.shared resume];
    [SFIConnection.shared check:nil];
}
- (void)sceneWillResignActive:(UIScene *)scene { SFIStatus.shared.active = NO; }

- (void)scene:(UIScene *)scene openURLContexts:(NSSet<UIOpenURLContext *> *)contexts {
    for (UIOpenURLContext *c in contexts) [self openURL:c.URL];
}

// the root for the connection: Sofa when usable, else the connect screen (with Sofa's refusal, if any)
- (void)showRoot {
    BOOL usable = SFIConnection.shared.usable;
    UIViewController *now = self.window.rootViewController;
    if (usable && [now isKindOfClass:SFIRoot.class]) return;
    if (!usable && [now isKindOfClass:SFIConnectScreen.class]) { [(SFIConnectScreen *)now showRefusal]; return; }
    UIViewController *next = usable ? [SFIRoot new] : [SFIConnectScreen new];
    if (!now) { self.window.rootViewController = next; return; }
    [UIView transitionWithView:self.window duration:0.3 options:UIViewAnimationOptionTransitionCrossDissolve
                    animations:^{ self.window.rootViewController = next; } completion:nil];
}

// the install page's link (sofa://connect): connect to that Sofa; the Sofa in use already: nothing to do
- (void)openURL:(NSURL *)url {
    SFIConnectLink *link = url ? [SFIConnectLink linkFromURL:url] : nil;
    if (link) [self connectTo:link.host];
}

- (void)connectTo:(NSString *)host {
    if (SFIConnection.shared.usable && [SFIConnection.shared.host isEqualToString:host]) return;
    if (SFIConnection.shared.usable) [SFIConnection.shared forget];
    [self showRoot];
    [(SFIConnectScreen *)self.window.rootViewController connectTo:host];
}

@end
