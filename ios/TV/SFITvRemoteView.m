#import "SFITvRemoteView.h"
#import "SFITheme.h"

static const NSTimeInterval kHold = 0.55;     // a press this long is the remote's "halten"
static const CGFloat kSwipe = 28;             // a move this far across the pad is a swipe, not a tap

// An element VoiceOver (and tools/ios-remote's "touch by label") can press
@interface SFIRemoteElement : UIAccessibilityElement
@property (nonatomic, copy) void (^press)(void);
@end
@implementation SFIRemoteElement
- (BOOL)accessibilityActivate { if (self.press) self.press(); return YES; }
@end

#pragma mark - The click pad

@interface SFITvPad : UIView
@property (nonatomic, copy) void (^onKey)(NSString *key);
@end

@implementation SFITvPad {
    UIView *_ok;
    UILabel *_okLabel;
    NSDictionary *_arrows;            // key -> UIImageView
    CGPoint _start;
    NSString *_zone;                  // what the touch is on (an arrow or select)
    BOOL _moved, _held;
    NSTimer *_holdTimer;
    UIImpactFeedbackGenerator *_feel;
    NSArray *_elements;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        SFITheme *home = SFITheme.home;
        _feel = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        self.backgroundColor = home.surface;
        self.layer.borderWidth = 1;
        self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.06].CGColor;
        NSMutableDictionary *arrows = [NSMutableDictionary dictionary];
        for (NSString *k in @[@"up", @"down", @"left", @"right"]) {
            UIImageView *v = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:[@"chevron." stringByAppendingString:k]
                withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightSemibold]]];
            v.tintColor = home.textDim;
            [self addSubview:v];
            arrows[k] = v;
        }
        _arrows = arrows;
        _ok = [UIView new];
        _ok.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
        _ok.userInteractionEnabled = NO;
        _okLabel = [UILabel new];
        _okLabel.text = @"OK";
        _okLabel.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
        _okLabel.textColor = home.text;
        _okLabel.textAlignment = NSTextAlignmentCenter;
        [_ok addSubview:_okLabel];
        [self addSubview:_ok];
        self.isAccessibilityElement = NO;
        self.multipleTouchEnabled = NO;
    }
    return self;
}

- (void)send:(NSString *)key {
    [_feel impactOccurred];
    if (self.onKey) self.onKey(key);
}

- (NSArray *)accessibilityElements {
    if (_elements) return _elements;
    NSMutableArray *a = [NSMutableArray array];
    NSDictionary *names = @{@"up": @"Hoch", @"down": @"Runter", @"left": @"Links", @"right": @"Rechts", @"select": @"OK", @"selecthold": @"OK halten"};
    __weak SFITvPad *me = self;
    for (NSString *k in @[@"up", @"left", @"select", @"right", @"down", @"selecthold"]) {
        SFIRemoteElement *e = [[SFIRemoteElement alloc] initWithAccessibilityContainer:self];
        e.accessibilityLabel = names[k];
        e.accessibilityTraits = UIAccessibilityTraitButton;
        if ([k isEqualToString:@"selecthold"]) e.accessibilityHint = @"Die Optionen am Fernseher.";
        e.press = ^{ [me send:k]; };
        [a addObject:e];
    }
    _elements = a;
    [self placeElements];
    return _elements;
}

- (void)placeElements {
    if (!_elements) return;
    CGRect b = self.bounds;
    CGFloat d = b.size.width, t = d * 0.3;
    NSArray *frames = @[[NSValue valueWithCGRect:CGRectMake(t, 0, d - 2 * t, t)], [NSValue valueWithCGRect:CGRectMake(0, t, t, d - 2 * t)],
                        [NSValue valueWithCGRect:_ok.frame], [NSValue valueWithCGRect:CGRectMake(d - t, t, t, d - 2 * t)],
                        [NSValue valueWithCGRect:CGRectMake(t, d - t, d - 2 * t, t)], [NSValue valueWithCGRect:CGRectInset(_ok.frame, 10, 10)]];
    for (NSUInteger i = 0; i < _elements.count; i++) [_elements[i] setAccessibilityFrameInContainerSpace:[frames[i] CGRectValue]];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat d = self.bounds.size.width, c = d / 2, o = round(d * 0.36);
    self.layer.cornerRadius = c;
    _ok.frame = CGRectMake(c - o / 2, c - o / 2, o, o);
    _ok.layer.cornerRadius = o / 2;
    _okLabel.frame = _ok.bounds;
    CGFloat e = round(d * 0.13);
    NSDictionary *centres = @{@"up": [NSValue valueWithCGPoint:CGPointMake(c, e)], @"down": [NSValue valueWithCGPoint:CGPointMake(c, d - e)],
                              @"left": [NSValue valueWithCGPoint:CGPointMake(e, c)], @"right": [NSValue valueWithCGPoint:CGPointMake(d - e, c)]};
    [_arrows enumerateKeysAndObjectsUsingBlock:^(NSString *k, UIImageView *v, BOOL *stop) { v.center = [centres[k] CGPointValue]; }];
    [self placeElements];
}

// the middle is OK; the ring around it the arrow of its quarter
- (NSString *)zoneAt:(CGPoint)p {
    CGFloat c = self.bounds.size.width / 2, dx = p.x - c, dy = p.y - c;
    if (hypot(dx, dy) <= _ok.bounds.size.width / 2 + 6) return @"select";
    return fabs(dx) > fabs(dy) ? (dx > 0 ? @"right" : @"left") : (dy > 0 ? @"down" : @"up");
}

- (void)light:(NSString *)zone on:(BOOL)on {
    [UIView animateWithDuration:on ? 0.08 : 0.25 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{
        if ([zone isEqualToString:@"select"]) {
            self->_ok.backgroundColor = [UIColor colorWithWhite:1 alpha:on ? 0.2 : 0.08];
            self->_ok.transform = on ? CGAffineTransformMakeScale(0.96, 0.96) : CGAffineTransformIdentity;
        } else {
            UIImageView *v = self->_arrows[zone];
            v.tintColor = on ? SFITheme.home.text : SFITheme.home.textDim;
            v.transform = on ? CGAffineTransformMakeScale(1.25, 1.25) : CGAffineTransformIdentity;
        }
    } completion:nil];
}

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    _start = [touches.anyObject locationInView:self];
    _zone = [self zoneAt:_start];
    _moved = _held = NO;
    [_feel prepare];
    [self light:_zone on:YES];
    if ([_zone isEqualToString:@"select"]) {
        __weak SFITvPad *me = self;
        _holdTimer = [NSTimer scheduledTimerWithTimeInterval:kHold repeats:NO block:^(NSTimer *t) { [me holdOK]; }];
    }
}

- (void)holdOK {
    if (_moved) return;
    _held = YES;
    [self send:@"selecthold"];
}

- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event {
    CGPoint p = [touches.anyObject locationInView:self];
    if (_moved || hypot(p.x - _start.x, p.y - _start.y) < kSwipe || _held) return;
    _moved = YES;   // a swipe: the arrow of its direction, at once (as a swipe on the Siri Remote)
    [_holdTimer invalidate];
    [self light:_zone on:NO];
    CGFloat dx = p.x - _start.x, dy = p.y - _start.y;
    NSString *k = fabs(dx) > fabs(dy) ? (dx > 0 ? @"right" : @"left") : (dy > 0 ? @"down" : @"up");
    [self light:k on:YES];
    [self send:k];
    _zone = k;
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    [_holdTimer invalidate];
    [self light:_zone on:NO];
    if (!_moved && !_held) [self send:_zone];
}

- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event {
    [_holdTimer invalidate];
    [self light:_zone on:NO];
}

@end

#pragma mark - The remote

@implementation SFITvRemoteView {
    SFITvPad *_pad;
    UIButton *_menu, *_play, *_down, *_up;
    UIView *_volume;
    UIImageView *_speaker;
    UILabel *_hint;
    UIImpactFeedbackGenerator *_feel;
}

- (UIButton *)round:(NSString *)symbol title:(NSString *)title label:(NSString *)label key:(NSString *)key hold:(NSString *)hold {
    UIButtonConfiguration *c = [UIButtonConfiguration filledButtonConfiguration];
    c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    c.baseBackgroundColor = SFITheme.home.surface;
    c.baseForegroundColor = SFITheme.home.text;
    if (symbol) {
        c.image = [UIImage systemImageNamed:symbol];
        c.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightSemibold];
    }
    if (title) {
        c.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightBold]}];
    }
    c.contentInsets = NSDirectionalEdgeInsetsZero;
    __weak SFITvRemoteView *me = self;
    UIButton *b = [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(UIAction *a) { [me send:key]; }]];
    b.accessibilityLabel = label;
    if (hold) {   // holding: the remote's own "halten" (instead of the press)
        UILongPressGestureRecognizer *g = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(held:)];
        g.minimumPressDuration = kHold;
        g.cancelsTouchesInView = YES;
        b.accessibilityHint = [hold isEqualToString:@"menuhold"] ? @"Halten: das Schnellmenü am Fernseher." : nil;
        [b addGestureRecognizer:g];
    }
    [self addSubview:b];
    return b;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _feel = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        _pad = [SFITvPad new];
        __weak SFITvRemoteView *me = self;
        _pad.onKey = ^(NSString *key) { SFITvRemoteView *s = me; if (s.onKey) s.onKey(key); };
        [self addSubview:_pad];
        _menu = [self round:nil title:@"MENU" label:@"MENU" key:@"menu" hold:@"menuhold"];
        _play = [self round:@"playpause.fill" title:nil label:@"Abspielen/Pause" key:@"play" hold:nil];
        _volume = [UIView new];
        _volume.backgroundColor = SFITheme.home.surface;
        [self addSubview:_volume];
        _speaker = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"speaker.wave.2.fill"
            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightSemibold]]];
        _speaker.tintColor = SFITheme.home.textDim;
        _speaker.isAccessibilityElement = NO;
        [_volume addSubview:_speaker];
        _down = [self round:@"minus" title:nil label:@"Leiser" key:@"volumedown" hold:nil];
        _up = [self round:@"plus" title:nil label:@"Lauter" key:@"volumeup" hold:nil];
        for (UIButton *b in @[_down, _up]) {
            UIButtonConfiguration *c = b.configuration;
            c.baseBackgroundColor = UIColor.clearColor;
            b.configuration = c;
        }
        _hint = [UILabel new];
        _hint.font = [SFITheme.home type:SFITypeTileLine];
        _hint.textColor = SFITheme.home.textDim;
        _hint.textAlignment = NSTextAlignmentCenter;
        _hint.numberOfLines = 0;
        _hint.text = @"Tippen oder wischen zum Bewegen\nOK halten: Optionen · MENU halten: Schnellmenü";
        [self addSubview:_hint];
    }
    return self;
}

- (void)send:(NSString *)key {
    [_feel impactOccurred];
    if (self.onKey) self.onKey(key);
}

- (void)held:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    [self send:@"menuhold"];
}

- (CGFloat)padSize:(CGFloat)w { return MIN(w - 48, 260); }

- (CGFloat)heightForWidth:(CGFloat)w {
    CGFloat hh = [_hint sizeThatFits:CGSizeMake(w - 16, CGFLOAT_MAX)].height;
    return [self padSize:w] + 26 + 60 + 18 + hh + 4;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, p = [self padSize:w];
    _pad.frame = CGRectMake(round((w - p) / 2), 0, p, p);
    CGFloat y = p + 26, b = 60, vw = 150;
    // MENU and Play/Pause under the pad's left half, the volume under its right - as on the remote
    CGFloat row = b + 14 + b + 22 + vw, x = round((w - row) / 2);
    _menu.frame = CGRectMake(x, y, b, b);
    _play.frame = CGRectMake(x + b + 14, y, b, b);
    _volume.frame = CGRectMake(x + 2 * b + 36, y, vw, b);
    _volume.layer.cornerRadius = b / 2;
    _speaker.center = CGPointMake(vw / 2, b / 2);
    _down.frame = CGRectMake(CGRectGetMinX(_volume.frame), y, b, b);
    _up.frame = CGRectMake(CGRectGetMaxX(_volume.frame) - b, y, b, b);
    CGFloat hh = [_hint sizeThatFits:CGSizeMake(w - 16, CGFLOAT_MAX)].height;
    _hint.frame = CGRectMake(8, y + b + 18, w - 16, hh);
}

@end
