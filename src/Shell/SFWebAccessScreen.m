#import "SFWebAccessScreen.h"
#import "SFWebServer.h"
#import "SFWebAccess.h"
#import "SFWebDevices.h"
#import "SFLayers.h"
#import "SFMenuScreen.h"
#import "SFQRCode.h"
#import "SFTailnetNode.h"

static const CGFloat kQRSide = 460;   // design units: modules of ~10 units (3 mm on a 27" screen) - a phone reads it from a few metres

@implementation SFWebAccessScreen {
    SFLabel *_title, *_steps, *_address, *_hint, *_access, *_devices, *_node, *_qrCaption;
    CALayer *_qrCard, *_qr;
    NSString *_qrLink;     // what the QR code says now
    NSInteger _qrModules;  // its size in modules (0 = none)
}

- (instancetype)initWithTheme:(SFTheme *)theme {
    if ((self = [super initWithTheme:theme])) {
        self.layer.backgroundColor = theme.background.CGColor;
        _title = [SFLabel labelWithFont:[theme bold:64] color:theme.text];
        _title.text = @"Sofa auf dem iPhone";
        _steps = [SFLabel labelWithFont:[theme regular:34] color:theme.textDim];
        _steps.lineSpacing = U(10);
        _steps.maxLines = 0;
        _address = [SFLabel labelWithFont:[theme bold:110] color:theme.text];
        _hint = [SFLabel labelWithFont:[theme regular:26] color:theme.textDim];
        _hint.maxLines = 0;
        _access = [SFLabel labelWithFont:[theme medium:34] color:theme.text];
        _access.maxLines = 0;
        _devices = [SFLabel labelWithFont:[theme medium:30] color:theme.accent];
        _devices.maxLines = 0;
        _node = [SFLabel labelWithFont:[theme regular:26] color:theme.textDim];
        _node.maxLines = 0;
        // the QR code: dark on white whatever the theme (cameras read dark modules on light), on a card
        // with the theme's corner; scaled up module by module without smoothing (sharp edges)
        _qrCard = [CALayer layer]; _qrCard.backgroundColor = [NSColor whiteColor].CGColor;
        _qr = [CALayer layer]; _qr.magnificationFilter = kCAFilterNearest; _qr.minificationFilter = kCAFilterNearest;
        [_qrCard addSublayer:_qr];
        _qrCaption = [SFLabel labelWithFont:[theme medium:30] color:theme.text];
        _qrCaption.text = @"Oder mit der iPhone-Kamera scannen";
        for (CALayer *l in @[_title, _steps, _address, _hint, _access, _devices, _node, _qrCard, _qrCaption]) [self.layer addSublayer:l];
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:self selector:@selector(update) name:SFWebAccessDidChangeNotification object:nil];
        [nc addObserver:self selector:@selector(update) name:SFWebDevicesDidChangeNotification object:nil];
        [nc addObserver:self selector:@selector(update) name:SFWebIdentityDidChangeNotification object:nil];
        [nc addObserver:self selector:@selector(update) name:SFWebServerStatusDidChangeNotification object:nil];
        [nc addObserver:self selector:@selector(update) name:SFTailnetNodeDidChangeNotification object:nil];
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
        _steps.text = @"Die Installationsseite ist gerade nicht erreichbar.";
        _address.text = @"–";
        _hint.text = w.problem ?: @"Die sichere Verbindung wird vorbereitet …";
    } else {
        _steps.text = @"1.  Am iPhone Tailscale verbinden – mit demselben Konto\n2.  In Safari diese Adresse öffnen:";
        _address.text = w.standardPorts ? [w.shortName stringByAppendingString:@"/"] : [NSString stringWithFormat:@"%@:%u", w.shortName, w.port];
        _hint.text = @"3.  „Sofa installieren“ tippen. Beim ersten Mal fragt das iPhone nach dem Entwicklermodus (Einstellungen → Datenschutz & Sicherheit). Danach findet die App Sofa von selbst – ohne Code.";
    }
    NSString *owner = a.owner;
    _access.text = owner ? [NSString stringWithFormat:@"Zugang: die Geräte von %@", owner]
                         : @"Zugang: noch nicht festgelegt – OK drücken und auswählen, wessen Geräte Sofa benutzen dürfen.";
    NSMutableArray *names = [NSMutableArray new];
    for (SFWebDevice *d in [[SFWebDevices shared] devices]) if (names.count < 6) [names addObject:d.name];
    _devices.text = names.count ? [NSString stringWithFormat:@"Zuletzt benutzt von: %@\nOK drücken: Zugang und Geräte", [names componentsJoinedByString:@", "]] : @"Noch kein Gerät hat Sofa benutzt.";
    // Sofa's own tailnet node: in, or what is missing (docs/api.md "Finding Sofa")
    SFTailnetNode *node = [SFTailnetNode shared];
    _node.text = !node.enabled ? @"" : node.running
        ? [NSString stringWithFormat:@"Tailscale: Sofa ist im Tailnet als „%@“ (%@)", [node.name componentsSeparatedByString:@"."].firstObject,
           [node.ips.firstObject description] ?: @"–"]
        : [@"Tailscale: " stringByAppendingString:node.problem ?: @"–"];
    [self updateQR:ready ? w.installURL : nil];
    if (self.size.width > 0) [self layoutForSize:self.size];
}

- (void)updateQR:(NSString *)link {
    SFNoAnimate(^{ self->_qrCard.hidden = self->_qrCaption.hidden = !link; });
    if (!link || [link isEqualToString:_qrLink]) return;
    _qrLink = link;
    SFQRCode *qr = [SFQRCode codeForText:link ecc:SFQRECCMedium];
    _qrModules = qr.size;
    CGImageRef img = [qr newImageWithQuietZone:0 dark:[NSColor blackColor].CGColor light:[NSColor whiteColor].CGColor];
    SFNoAnimate(^{ self->_qr.contents = (__bridge id)img; });
    if (img) CGImageRelease(img);
}

// Two columns: the steps and the address on the left; the QR code (with the quiet zone the standard
// asks for: 4 modules of white) on the right; access and devices below both. Every module a whole
// number of pixels: sharp on the screen, whatever scales the layer.
- (void)layoutForSize:(CGSize)size {
    [super layoutForSize:size];
    SFNoAnimate(^{
        CGFloat x = U(160), top = U(130), full = size.width - 2 * x, side = U(kQRSide), qrX = size.width - x - side;
        BOOL qr = !self->_qrCard.hidden;
        self->_qrCard.frame = CGRectMake(qrX, top + U(16), side, side);
        self->_qrCard.cornerRadius = U(MAX(8, self.theme.corner));
        CGFloat module = self->_qrModules ? floor(side / (self->_qrModules + 8)) : 0, inner = module * self->_qrModules;
        self->_qr.frame = CGRectMake(round((side - inner) / 2), round((side - inner) / 2), inner, inner);
        [self->_qrCaption sizeToFitWidth:side];
        self->_qrCaption.position = CGPointMake(qrX + (side - self->_qrCaption.bounds.size.width) / 2, top + U(16) + side + U(20));
        CGFloat right = top + U(16) + side + U(20) + self->_qrCaption.bounds.size.height + U(36);
        CGFloat w = qr ? qrX - U(100) - x : full, y = top;
        self->_title.position = CGPointMake(x, y); [self->_title sizeToFitWidth:w]; y += self->_title.bounds.size.height + U(40);
        self->_steps.position = CGPointMake(x, y); [self->_steps sizeToFitWidth:w]; y += self->_steps.bounds.size.height + U(24);
        self->_address.position = CGPointMake(x, y); [self->_address sizeToFitWidth:w]; y += self->_address.bounds.size.height + U(24);
        self->_hint.position = CGPointMake(x, y); [self->_hint sizeToFitWidth:w]; y += self->_hint.bounds.size.height + U(36);
        y = MAX(y, right);
        self->_access.position = CGPointMake(x, y); [self->_access sizeToFitWidth:full]; y += self->_access.bounds.size.height + U(16);
        self->_devices.position = CGPointMake(x, y); [self->_devices sizeToFitWidth:full]; y += self->_devices.bounds.size.height + U(16);
        self->_node.position = CGPointMake(x, y); [self->_node sizeToFitWidth:full];
    });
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

- (BOOL)handleKey:(SFKey)key {
    if (key == SFKeySelect || key == SFKeySelectHold) { [self showAccess]; return YES; }
    return NO;   // Menu -> back (navigator)
}
@end
