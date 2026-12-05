#import "SFIStateView.h"

static const NSTimeInterval kSpinnerDelay = 0.3;

@implementation SFIStateView {
    UIActivityIndicatorView *_spinner;
    UILabel *_message;
    UIButton *_retryButton;
    NSUInteger _generation;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
        _message = [UILabel new];
        _message.numberOfLines = 0;
        _message.textAlignment = NSTextAlignmentCenter;
        _retryButton = [UIButton buttonWithConfiguration:[UIButtonConfiguration filledButtonConfiguration]
                                           primaryAction:[UIAction actionWithHandler:^(UIAction *a) { if (self.retry) self.retry(); }]];
        for (UIView *v in @[_spinner, _message, _retryButton]) [self addSubview:v];
        self.theme = SFITheme.home;
        self.hidden = YES;
    }
    return self;
}

// the page's ground stays visible behind it (SFIPageBackground): the state view only says what is
- (void)setTheme:(SFITheme *)theme {
    _theme = theme;
    _spinner.color = theme.textDim;
    _message.font = [theme type:SFITypeBody];
    _message.textColor = theme.textDim;
    UIButtonConfiguration *c = [UIButtonConfiguration filledButtonConfiguration];
    c.title = @"Erneut versuchen";
    c.baseBackgroundColor = theme.surface;
    c.baseForegroundColor = theme.text;
    c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    _retryButton.configuration = c;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    CGFloat w = MIN(b.size.width - 48, 420);
    CGSize m = [_message sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)];
    CGFloat y = b.size.height * 0.4;
    _spinner.center = CGPointMake(CGRectGetMidX(b), y);
    _message.frame = CGRectMake((b.size.width - w) / 2, y - m.height / 2, w, m.height);
    CGSize r = [_retryButton sizeThatFits:CGSizeMake(w, 50)];
    _retryButton.frame = CGRectMake((b.size.width - r.width) / 2, CGRectGetMaxY(_message.frame) + 18, r.width, MAX(r.height, 44));
}

- (void)show:(NSString *)message spinner:(BOOL)spinner retry:(BOOL)retry {
    NSUInteger g = ++_generation;
    self.hidden = NO;
    _message.text = message;
    _message.hidden = message == nil;
    _retryButton.hidden = !retry;
    [_spinner stopAnimating];
    if (spinner) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kSpinnerDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (g == self->_generation && !self.hidden) [self->_spinner startAnimating];
    });
    [self setNeedsLayout];
}

- (void)showLoading { [self show:nil spinner:YES retry:NO]; }
- (void)showError:(NSString *)message { [self show:message spinner:NO retry:YES]; }
- (void)showEmpty:(NSString *)message { [self show:message spinner:NO retry:NO]; }
- (void)hide { _generation++; [_spinner stopAnimating]; self.hidden = YES; }

@end
