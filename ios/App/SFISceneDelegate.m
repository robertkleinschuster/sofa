#import "SFISceneDelegate.h"
#import "SFIAccount.h"
#import "SFIRoot.h"
#import "SFIPairScreen.h"
#import "SFIStatus.h"
#import "SFIOffline.h"

@implementation SFISceneDelegate

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.tintColor = UIColor.whiteColor;
    [self showRoot];
    [self.window makeKeyAndVisible];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(showRoot) name:SFIAccountChanged object:nil];
    for (NSUserActivity *a in options.userActivities) [self openURL:a.webpageURL];
    for (UIOpenURLContext *c in options.URLContexts) [self openURL:c.URL];
}

// the status long poll only while the app is in front (docs/api.md)
- (void)sceneDidBecomeActive:(UIScene *)scene { SFIStatus.shared.active = YES; [SFIOffline.shared resume]; }
- (void)sceneWillResignActive:(UIScene *)scene { SFIStatus.shared.active = NO; }

- (void)scene:(UIScene *)scene continueUserActivity:(NSUserActivity *)activity { [self openURL:activity.webpageURL]; }
- (void)scene:(UIScene *)scene openURLContexts:(NSSet<UIOpenURLContext *> *)contexts {
    for (UIOpenURLContext *c in contexts) [self openURL:c.URL];
}

// the root for the account's state: Sofa when paired, else pairing
- (void)showRoot {
    BOOL paired = SFIAccount.shared.paired;
    UIViewController *now = self.window.rootViewController;
    if (paired && [now isKindOfClass:SFIRoot.class]) return;
    if (!paired && [now isKindOfClass:SFIPairScreen.class]) return;
    UIViewController *next = paired ? [SFIRoot new] : [SFIPairScreen new];
    if (!now) { self.window.rootViewController = next; return; }
    [UIView transitionWithView:self.window duration:0.3 options:UIViewAnimationOptionTransitionCrossDissolve
                    animations:^{ self.window.rootViewController = next; } completion:nil];
}

// a pairing link (the TV's QR code, opened by the camera): pair with it
- (void)openURL:(NSURL *)url {
    SFIPairingLink *link = url ? [SFIPairingLink linkFromURL:url] : nil;
    if (!link) return;
    if (SFIAccount.shared.paired) [SFIAccount.shared forgetTellingSofa:NO];
    [self showRoot];
    [(SFIPairScreen *)self.window.rootViewController pairWith:link];
}

@end
