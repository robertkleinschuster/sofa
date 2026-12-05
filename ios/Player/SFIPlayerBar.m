#import "SFIPlayerBar.h"
#import "SFIPlayback.h"
#import "SFIVideoSurface.h"
#import "SFITheme.h"

@implementation SFIPlayerBar {
    UIView *_thumb;                 // hosts the surface
    UILabel *_title, *_sub;
    UIButton *_play, *_close;
    UIActivityIndicatorView *_spinner;
}

+ (CGFloat)height { return 56; }

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _thumb = [UIView new];
        _thumb.backgroundColor = UIColor.blackColor;
        _thumb.layer.cornerRadius = 6;
        _thumb.clipsToBounds = YES;
        _thumb.userInteractionEnabled = NO;
        _title = [UILabel new];
        _title.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        _title.textColor = SFITheme.home.text;
        _sub = [UILabel new];
        _sub.font = [UIFont systemFontOfSize:12];
        _sub.textColor = SFITheme.home.textDim;
        SFIPlayback *p = SFIPlayback.shared;
        _play = [self button:@"pause.fill" action:^{ [p toggle]; }];
        _close = [self button:@"xmark" action:^{ [p close]; }];
        _close.accessibilityLabel = @"Wiedergabe beenden";
        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        _spinner.color = SFITheme.home.text;
        _spinner.hidesWhenStopped = YES;
        _spinner.userInteractionEnabled = NO;
        for (UIView *v in @[_thumb, _title, _sub, _play, _close, _spinner]) [self addSubview:v];
        [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(open)]];
        // VoiceOver: the bar is one button that opens the player; play/pause and close stay separate
        self.accessibilityTraits = UIAccessibilityTraitButton;
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserver:self selector:@selector(update) name:SFIPlaybackChanged object:nil];
        [self update];
    }
    return self;
}

- (UIButton *)button:(NSString *)symbol action:(void (^)(void))action {
    UIButtonConfiguration *c = [UIButtonConfiguration plainButtonConfiguration];
    c.image = [UIImage systemImageNamed:symbol];
    c.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightSemibold];
    c.baseForegroundColor = SFITheme.home.text;
    c.contentInsets = NSDirectionalEdgeInsetsZero;
    return [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(UIAction *a) { action(); }]];
}

- (void)open {
    if (self.onOpen) self.onOpen();
}

- (BOOL)accessibilityActivate { [self open]; return YES; }

- (void)update {
    SFIPlayback *p = SFIPlayback.shared;
    _title.text = p.item.title;
    _sub.text = p.state == SFIPlaybackFailed ? @"Wiedergabe fehlgeschlagen" : (p.item.channel ?: p.item.sub);
    BOOL waiting = p.state == SFIPlaybackLoading || p.state == SFIPlaybackBuffering;
    if (waiting) [_spinner startAnimating]; else [_spinner stopAnimating];
    _play.hidden = waiting;
    BOOL playing = p.wantsToPlay;
    UIButtonConfiguration *c = _play.configuration;
    c.image = [UIImage systemImageNamed:p.state == SFIPlaybackFailed ? @"arrow.clockwise" : playing ? @"pause.fill" : @"play.fill"];
    _play.configuration = c;
    _play.accessibilityLabel = p.state == SFIPlaybackFailed ? @"Erneut versuchen" : playing ? @"Pause" : @"Abspielen";
    self.accessibilityLabel = [NSString stringWithFormat:@"%@, Player öffnen", p.item.title ?: @"Wiedergabe"];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) [SFIVideoSurface.shared claim:_thumb];
    else [SFIVideoSurface.shared unclaim:_thumb];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = self.bounds.size.height, w = self.bounds.size.width;
    CGFloat th = MIN(h - 12, 40), tw = round(th * 16 / 9), pad = MAX(8, (h - th) / 2 + 2);
    _thumb.frame = CGRectMake(pad, (h - th) / 2, tw, th);
    SFIVideoSurface *surface = SFIVideoSurface.shared;
    if (surface.superview == _thumb) surface.frame = _thumb.bounds;
    CGFloat b = 40;
    _close.frame = CGRectMake(w - b - 4, (h - b) / 2, b, b);
    _play.frame = CGRectMake(CGRectGetMinX(_close.frame) - b, (h - b) / 2, b, b);
    _spinner.center = _play.center;
    CGFloat tx = CGRectGetMaxX(_thumb.frame) + 10, tw2 = MAX(0, CGRectGetMinX(_play.frame) - tx - 4);
    BOOL two = _sub.text.length > 0 && h >= 44;
    _sub.hidden = !two;
    _title.frame = CGRectMake(tx, two ? h / 2 - 18 : (h - 20) / 2, tw2, 20);
    _sub.frame = CGRectMake(tx, h / 2 + 1, tw2, 16);
}

@end
