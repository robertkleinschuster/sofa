#import "SFIUpdates.h"
#import "DPProvision.h"
#import "SFIUpdateBanner.h"
#import "SFIPlayback.h"
#import "SFIConnection.h"
#import "SFIActions.h"

NSNotificationName const SFIUpdatesChanged = @"SFIUpdatesChanged";

@implementation SFIUpdates {
    DPNotice *_notice;
    __weak UIWindow *_window;
    SFIUpdateBanner *_banner;
    DPNoticeKind _shown;          // what the banner shows (None: no banner)
    NSString *_shownBuild;        // the update it offers
}

+ (instancetype)shared {
    static SFIUpdates *u;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ u = [self new]; });
    return u;
}

- (instancetype)init {
    if ((self = [super init])) {
        NSDictionary *info = NSBundle.mainBundle.infoDictionary;
        _installedVersion = [info[@"CFBundleShortVersionString"] copy] ?: @"";
        _installedBuild = [info[@"CFBundleVersion"] copy] ?: @"";
        NSString *portal = info[@"DevPortalURL"];
        _check = [[DPUpdateCheck alloc] initWithPortal:[portal isKindOfClass:NSString.class] ? [NSURL URLWithString:portal] : nil
                                                bundle:NSBundle.mainBundle.bundleIdentifier ?: @"" installedBuild:_installedBuild];
        _expiry = [DPProvision expirationOfEmbeddedProfile];
        _notice = [DPNotice new];
        __weak SFIUpdates *me = self;
        _check.changed = ^{ [me changed]; };
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserver:self selector:@selector(refresh) name:SFIPlaybackChanged object:nil];
        // a new root (connected, another Mac): the banner moves onto it once it is in place
        [nc addObserver:self selector:@selector(rootMayChange) name:SFIConnectionChanged object:nil];
        if (_check.state == DPUpdateOff) NSLog(@"sofa: updates: no portal configured");
    }
    return self;
}

- (BOOL)expiresSoon { return [_notice expiresSoon:_expiry now:[NSDate date]]; }

- (void)attachToWindow:(UIWindow *)window {
    _window = window;
    [self refresh];
}

- (void)setActive:(BOOL)active {
    _active = active;
    _check.active = active;
    if (active) { [_check check]; [self refresh]; }   // time passes in the background: the expiry too
}

- (void)changed {
    [self refresh];
    [NSNotificationCenter.defaultCenter postNotificationName:SFIUpdatesChanged object:self];
}

- (void)rootMayChange {
    dispatch_async(dispatch_get_main_queue(), ^{ [self refresh]; });
}

#pragma mark The notice

- (DPRelease *)update {
    return _check.state == DPUpdateAvailable ? _check.published : nil;
}

- (void)refresh {
    DPRelease *update = [self update];
    BOOL busy = SFIPlayback.shared.state != SFIPlaybackNone;
    DPNoticeKind kind = [_notice noticeFor:update expiry:_expiry now:[NSDate date] busy:busy];
    UIViewController *root = _window.rootViewController;
    BOOL same = kind == _shown && (kind != DPNoticeUpdate || [_shownBuild isEqualToString:update.build]);
    if (same && (kind == DPNoticeNone || _banner.superview == root.view)) return;
    [self hideBanner];
    _shown = kind;
    _shownBuild = update.build;
    if (kind == DPNoticeNone || !root.isViewLoaded) return;
    _banner = kind == DPNoticeUpdate ? [self updateBanner:update] : [self expiryBanner];
    [_banner showIn:root.view above:[root isKindOfClass:UITabBarController.class] ? ((UITabBarController *)root).tabBar : nil];
}

- (void)hideBanner {
    [_banner hide];
    _banner = nil;
}

- (SFIUpdateBanner *)updateBanner:(DPRelease *)update {
    NSString *detail = [NSString stringWithFormat:@"Version %@ – Safari öffnet kurz die Installation.", [self versionText:update.version build:update.build]];
    SFIUpdateBanner *b = [[SFIUpdateBanner alloc] initWithSymbol:@"arrow.down.app.fill" title:@"Neue Version verfügbar" detail:detail action:@"Aktualisieren"];
    __weak SFIUpdates *me = self;
    b.onAction = ^{ SFIUpdates *s = me; [s installFrom:s->_window.rootViewController]; };
    b.onClose = ^{ [me dismiss:DPNoticeUpdate release:update]; };
    return b;
}

- (SFIUpdateBanner *)expiryBanner {
    NSString *detail = [NSString stringWithFormat:@"%@ Auf dem Mac muss eine neue Version veröffentlicht werden.", [self expiryText] ?: @""];
    SFIUpdateBanner *b = [[SFIUpdateBanner alloc] initWithSymbol:@"clock.badge.exclamationmark" title:@"Die App läuft bald ab" detail:detail action:nil];
    __weak SFIUpdates *me = self;
    b.onClose = ^{ [me dismiss:DPNoticeExpiry release:nil]; };
    return b;
}

- (void)dismiss:(DPNoticeKind)kind release:(DPRelease *)release {
    [_notice dismiss:kind release:release now:[NSDate date]];
    [self refresh];
}

#pragma mark Installing

- (void)installFrom:(UIViewController *)from {
    DPRelease *update = [self update];
    if (!update) return;
    if (SFIPlayback.shared.state == SFIPlaybackNone) { [self open:update from:from]; return; }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Jetzt aktualisieren?"
        message:@"Safari öffnet kurz die Installation. Danach wird die App ersetzt – die Wiedergabe endet." preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Abbrechen" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Aktualisieren" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self open:update from:from]; }]];
    [from presentViewController:a animated:YES completion:nil];
}

// the portal's install page in Safari (DPRelease installURLs: x-safari-https://, whatever the default
// browser - Firefox or Chrome don't hand the redirect to iOS's installer; then the https page, then the
// itms link): Safari comes to the front and follows the redirect to iOS's installer, which asks the
// viewer and installs over the app (same bundle id: the data stays) - with Sofa in the background, so
// the update doesn't wait for it (opening the itms link from here does)
- (void)open:(DPRelease *)update from:(UIViewController *)from {
    DPOpenInOrder(update.installURLs, ^(NSURL *url, void (^opened)(BOOL)) {
        [UIApplication.sharedApplication openURL:url options:@{} completionHandler:^(BOOL ok) {
            NSLog(@"sofa: updates: %@ %@ for build %@", ok ? @"opened" : @"could not open", url, update.build);
            opened(ok);
        }];
    }, ^(NSURL *opened) {
        if (!opened) [SFIActions tell:@"Die Installation ließ sich nicht starten. Bitte später erneut versuchen." from:from];
    });
}

#pragma mark Texts

- (NSString *)versionText:(NSString *)version build:(NSString *)build {
    return [NSString stringWithFormat:@"%@ (%@)", version, build];
}

- (NSString *)expiryText {
    if (!self.expiresSoon) return nil;
    NSInteger days = [DPProvision daysFrom:[NSDate date] until:_expiry];
    if (days <= 0) return @"Die App läuft heute ab.";
    if (days == 1) return @"Die App läuft morgen ab.";
    return [NSString stringWithFormat:@"Die App läuft in %ld Tagen ab.", (long)days];
}

@end
