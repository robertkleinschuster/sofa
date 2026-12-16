#import "SFGuideScreen.h"
#import "SFLayers.h"
#import "SFQRCode.h"

static const CGFloat kQRSide = 460;     // design units: modules of ~10 units (3 mm on a 27" screen) - a phone reads it from a few metres
static const CGFloat kValueMax = 150;   // the value's type size; smaller when it would not fit on one line
static const NSTimeInterval kRenewAhead = 10;

@implementation SFGuideLine
+ (instancetype)line:(NSString *)text look:(SFGuideLineLook)look {
    SFGuideLine *l = [self new];
    l->_text = [text copy]; l->_look = look;
    return l;
}
@end

@implementation SFGuideScreen {
    SFLabel *_title, *_stepsLabel, *_valueLabel, *_hintLabel, *_qrCaptionLabel, *_countdown;
    NSMutableArray *_lineLabels;
    CALayer *_barBg, *_bar, *_qrCard, *_qr;
    NSString *_qrShown;     // what the QR code says now
    NSInteger _qrModules;   // its size in modules (0 = none)
    NSDate *_validUntil;
    NSTimeInterval _lifetime;
    BOOL _expiringSent, _layoutQueued;
    NSTimer *_second;
}

- (instancetype)initWithTheme:(SFTheme *)theme {
    if ((self = [super initWithTheme:theme])) {
        self.layer.backgroundColor = theme.background.CGColor;
        _title = [SFLabel labelWithFont:[theme bold:64] color:theme.text];
        _stepsLabel = [SFLabel labelWithFont:[theme regular:34] color:theme.textDim];
        _stepsLabel.lineSpacing = U(10); _stepsLabel.maxLines = 0;
        _valueLabel = [SFLabel labelWithFont:[theme bold:kValueMax] color:theme.text];
        _hintLabel = [SFLabel labelWithFont:[theme regular:28] color:theme.textDim];
        _hintLabel.maxLines = 0;
        _countdown = [SFLabel labelWithFont:[theme medium:34] color:theme.text];
        _barBg = [CALayer layer]; _barBg.backgroundColor = [theme.textDim colorWithAlphaComponent:0.3].CGColor;
        _bar = [CALayer layer]; _bar.backgroundColor = theme.accent.CGColor; _bar.anchorPoint = CGPointZero;
        [_barBg addSublayer:_bar];
        // the QR code: dark on white whatever the theme (cameras read dark modules on light), on a card
        // with the theme's corner; scaled up module by module without smoothing (sharp edges)
        _qrCard = [CALayer layer]; _qrCard.backgroundColor = [NSColor whiteColor].CGColor;
        _qr = [CALayer layer]; _qr.magnificationFilter = kCAFilterNearest; _qr.minificationFilter = kCAFilterNearest;
        [_qrCard addSublayer:_qr];
        _qrCaptionLabel = [SFLabel labelWithFont:[theme medium:30] color:theme.text];
        _lineLabels = [NSMutableArray new];
        SFNoAnimate(^{
            self->_barBg.hidden = YES; self->_qrCard.hidden = YES; self->_qrCaptionLabel.hidden = YES;
            for (CALayer *l in @[self->_title, self->_stepsLabel, self->_valueLabel, self->_barBg, self->_countdown, self->_hintLabel, self->_qrCard, self->_qrCaptionLabel])
                [self.layer addSublayer:l];
        });
    }
    return self;
}

- (void)dealloc { [_second invalidate]; }

#pragma mark What it says

- (void)setHeading:(NSString *)t { _heading = [t copy]; [self changed]; }
- (void)setSteps:(NSString *)t { _steps = [t copy]; [self changed]; }
- (void)setValue:(NSString *)t { _value = [t copy]; [self changed]; }
- (void)setHint:(NSString *)t { _hint = [t copy]; [self changed]; }
- (void)setLines:(NSArray *)l { _lines = [l copy]; [self changed]; }
- (void)setQrLink:(NSString *)l { _qrLink = [l copy]; [self changed]; }
- (void)setQrCaption:(NSString *)t { _qrCaption = [t copy]; [self changed]; }

- (void)setValidUntil:(NSDate *)until lifetime:(NSTimeInterval)lifetime {
    _validUntil = until; _lifetime = MAX(1, lifetime); _expiringSent = NO;
    [self tick];
}

// Changes made together are laid out once, in the next turn of the main loop.
- (void)changed {
    if (_layoutQueued) return;
    _layoutQueued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_layoutQueued = NO;
        if (self.size.width > 0) [self layoutForSize:self.size];
    });
}

#pragma mark Lifecycle

- (void)willAppear {
    [super willAppear];
    [_second invalidate];   // idempotent (an overlay in front and gone again)
    _second = [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    _second.tolerance = 0.1;
}

- (void)willDisappear {
    [super willDisappear];
    [_second invalidate]; _second = nil;
}

- (BOOL)handleKey:(SFKey)key {
    if ((key == SFKeySelect || key == SFKeySelectHold) && _okAction) { _okAction(); return YES; }
    return NO;   // MENU -> back (navigator)
}

// The validity: a bar running down and the time left; `expiring` once, kRenewAhead before the end.
- (void)tick {
    if (!_validUntil) { SFNoAnimate(^{ self->_countdown.text = @""; self->_barBg.hidden = YES; }); return; }
    NSTimeInterval left = MAX(0, [_validUntil timeIntervalSinceNow]);
    if (left <= kRenewAhead && !_expiringSent && _expiring) { _expiringSent = YES; _expiring(); }
    int s = (int)ceil(left);
    SFNoAnimate(^{
        self->_countdown.text = [NSString stringWithFormat:@"Gültig noch %d:%02d", s / 60, s % 60];
        self->_barBg.hidden = NO;
        self->_bar.frame = CGRectMake(0, 0, self->_barBg.bounds.size.width * MIN(1, left / self->_lifetime), self->_barBg.bounds.size.height);
        self->_bar.cornerRadius = self->_barBg.cornerRadius;
    });
}

#pragma mark Layout

- (void)updateQR {
    NSString *link = _qrLink.length ? _qrLink : nil;
    if (!link || [link isEqualToString:_qrShown]) return;
    _qrShown = link;
    SFQRCode *qr = [SFQRCode codeForText:link ecc:SFQRECCMedium];
    _qrModules = qr.size;
    CGImageRef img = [qr newImageWithQuietZone:0 dark:[NSColor blackColor].CGColor light:[NSColor whiteColor].CGColor];
    SFNoAnimate(^{ self->_qr.contents = (__bridge id)img; });
    if (img) CGImageRelease(img);
}

// The lines below: one label per line, in its look.
- (void)updateLineLabels {
    SFTheme *t = self.theme;
    while (_lineLabels.count > _lines.count) { [_lineLabels.lastObject removeFromSuperlayer]; [_lineLabels removeLastObject]; }
    while (_lineLabels.count < _lines.count) { SFLabel *l = [SFLabel labelWithFont:[t medium:32] color:t.text]; l.maxLines = 0; [self.layer addSublayer:l]; [_lineLabels addObject:l]; }
    [_lines enumerateObjectsUsingBlock:^(SFGuideLine *g, NSUInteger i, BOOL *stop) {
        SFLabel *l = self->_lineLabels[i];
        l.font = g.look == SFGuideLineQuiet ? [t regular:26] : [t medium:g.look == SFGuideLineAccent ? 32 : 34];
        l.color = g.look == SFGuideLineAccent ? t.accent : g.look == SFGuideLineQuiet ? t.textDim : t.text;
        l.text = g.text;
    }];
}

// The value on one line: its type as large as fits (a 12-digit code, an address).
- (void)fitValue:(CGFloat)width {
    CGFloat size = kValueMax;
    NSString *v = _value.length ? _value : @"–";
    CGFloat w = [v sizeWithAttributes:@{NSFontAttributeName: [self.theme bold:kValueMax]}].width;
    if (w > width && w > 0) size = MAX(48, floor(kValueMax * width / w / 2) * 2);   // both in pixels: the ratio scales the design size
    _valueLabel.font = [self.theme bold:size];
    _valueLabel.text = v;
}

// Steps, value, validity and hint top left; the QR code (with the quiet zone the standard asks
// for: 4 modules of white) at the right; the lines below both, full width. Every QR module a whole
// number of pixels: sharp on the screen, whatever scales the layer.
- (void)layoutForSize:(CGSize)size {
    [super layoutForSize:size];
    [self updateQR];
    [self updateLineLabels];
    SFNoAnimate(^{
        BOOL qr = self->_qrShown && self->_qrLink.length;
        self->_qrCard.hidden = !qr; self->_qrCaptionLabel.hidden = !qr || !self->_qrCaption.length;
        CGFloat x = U(160), full = size.width - 2 * x, side = U(kQRSide), qrX = size.width - x - side;
        CGFloat top = qr ? U(130) : U(170), right = top;
        if (qr) {
            self->_qrCard.frame = CGRectMake(qrX, top + U(16), side, side);
            self->_qrCard.cornerRadius = U(MAX(8, self.theme.corner));
            CGFloat module = self->_qrModules ? floor(side / (self->_qrModules + 8)) : 0, inner = module * self->_qrModules;
            self->_qr.frame = CGRectMake(round((side - inner) / 2), round((side - inner) / 2), inner, inner);
            self->_qrCaptionLabel.text = self->_qrCaption;
            [self->_qrCaptionLabel sizeToFitWidth:side];
            self->_qrCaptionLabel.position = CGPointMake(qrX + (side - self->_qrCaptionLabel.bounds.size.width) / 2, top + U(16) + side + U(20));
            right = top + U(16) + side + U(20) + self->_qrCaptionLabel.bounds.size.height + U(36);
        }
        CGFloat w = qr ? qrX - U(100) - x : full, y = top;
        self->_title.text = self->_heading;
        self->_title.position = CGPointMake(x, y); [self->_title sizeToFitWidth:w]; y += self->_title.bounds.size.height + U(44);
        self->_stepsLabel.text = self->_steps;
        self->_stepsLabel.position = CGPointMake(x, y); [self->_stepsLabel sizeToFitWidth:w]; y += self->_stepsLabel.bounds.size.height + U(30);
        [self fitValue:w];
        self->_valueLabel.position = CGPointMake(x, y); [self->_valueLabel sizeToFitWidth:w]; y += self->_valueLabel.bounds.size.height + U(20);
        if (self->_validUntil) {
            self->_barBg.frame = CGRectMake(x, y, MIN(w, U(1130)), U(8)); self->_barBg.cornerRadius = U(4);
            y += U(28);
            self->_countdown.position = CGPointMake(x, y); [self->_countdown sizeToFitWidth:w]; y += self->_countdown.bounds.size.height + U(30);
        }
        self->_hintLabel.text = self->_hint;
        self->_hintLabel.position = CGPointMake(x, y); [self->_hintLabel sizeToFitWidth:w]; y += self->_hintLabel.bounds.size.height + U(48);
        y = MAX(y, right);
        for (SFLabel *l in self->_lineLabels) {
            if (!l.text.length) { l.hidden = YES; continue; }
            l.hidden = NO;
            l.position = CGPointMake(x, y); [l sizeToFitWidth:full]; y += l.bounds.size.height + U(16);
        }
    });
    [self tick];
}
@end
