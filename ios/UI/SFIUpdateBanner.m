#import "SFIUpdateBanner.h"
#import "SFITheme.h"

static const CGFloat kInset = 14, kMaxWidth = 520, kGap = 10;

@implementation SFIUpdateBanner

- (instancetype)initWithSymbol:(NSString *)symbol title:(NSString *)title detail:(NSString *)detail action:(NSString *)action {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    SFITheme *theme = SFITheme.home;   // Sofa's own notice: the home theme, whichever app is in front
    self.translatesAutoresizingMaskIntoConstraints = NO;
    self.backgroundColor = theme.surface;
    self.layer.cornerRadius = 16;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.borderWidth = 1 / UIScreen.mainScreen.scale;
    self.layer.borderColor = [theme.text colorWithAlphaComponent:0.12].CGColor;
    self.layer.shadowColor = UIColor.blackColor.CGColor;
    self.layer.shadowOpacity = 0.35;
    self.layer.shadowRadius = 14;
    self.layer.shadowOffset = CGSizeMake(0, 6);

    UIImageSymbolConfiguration *big = [UIImageSymbolConfiguration configurationWithPointSize:26 weight:UIImageSymbolWeightSemibold];
    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol withConfiguration:big]];
    icon.tintColor = theme.accent;
    icon.contentMode = UIViewContentModeCenter;
    [icon setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [icon setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

    UILabel *t = [UILabel new], *d = [UILabel new];
    t.text = title;
    t.font = [theme font:SFIFaceBold size:15 style:UIFontTextStyleSubheadline];
    t.adjustsFontForContentSizeCategory = YES;
    t.textColor = theme.text;
    t.numberOfLines = 0;
    d.text = detail;
    d.font = [theme font:SFIFaceRegular size:13 style:UIFontTextStyleFootnote];
    d.adjustsFontForContentSizeCategory = YES;
    d.textColor = theme.textDim;
    d.numberOfLines = 0;
    UIStackView *texts = [[UIStackView alloc] initWithArrangedSubviews:@[t, d]];
    texts.axis = UILayoutConstraintAxisVertical;
    texts.spacing = 2;

    NSMutableArray *row = [@[icon, texts] mutableCopy];
    __weak SFIUpdateBanner *me = self;
    if (action) {
        UIButtonConfiguration *c = [UIButtonConfiguration filledButtonConfiguration];
        c.title = action;
        c.baseBackgroundColor = theme.accent;
        c.baseForegroundColor = theme.accentText;
        c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        c.contentInsets = NSDirectionalEdgeInsetsMake(7, 14, 7, 14);
        c.titleTextAttributesTransformer = ^NSDictionary *(NSDictionary *a) {
            NSMutableDictionary *m = [a mutableCopy];
            m[NSFontAttributeName] = [theme font:SFIFaceBold size:14 style:UIFontTextStyleSubheadline];
            return m;
        };
        UIButton *b = [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(UIAction *x) { SFIUpdateBanner *s = me; if (s.onAction) s.onAction(); }]];
        [b setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [b setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [row addObject:b];
    }
    UIButtonConfiguration *xc = [UIButtonConfiguration plainButtonConfiguration];
    xc.image = [UIImage systemImageNamed:@"xmark.circle.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightRegular]];
    xc.baseForegroundColor = theme.textDim;
    xc.contentInsets = NSDirectionalEdgeInsetsMake(6, 4, 6, 0);
    UIButton *close = [UIButton buttonWithConfiguration:xc primaryAction:[UIAction actionWithHandler:^(UIAction *x) {
        SFIUpdateBanner *s = me;
        void (^closed)(void) = s.onClose;
        [s hide];
        if (closed) closed();
    }]];
    close.accessibilityLabel = @"Schließen";
    [close setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [row addObject:close];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:row];
    stack.axis = UILayoutConstraintAxisHorizontal;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = kGap;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:kInset],
        [stack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-kInset + 4],
        [stack.topAnchor constraintEqualToAnchor:self.topAnchor constant:12],
        [stack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-12],
        [icon.widthAnchor constraintEqualToConstant:32],
    ]];
    self.accessibilityLabel = [NSString stringWithFormat:@"%@. %@", title, detail];
    return self;
}

- (void)showIn:(UIView *)view above:(UIView *)bar {
    [view addSubview:self];
    NSLayoutConstraint *wide = [self.widthAnchor constraintEqualToAnchor:view.safeAreaLayoutGuide.widthAnchor constant:-2 * 12];
    wide.priority = UILayoutPriorityDefaultHigh;   // a phone: the width less the margins; wider: at most kMaxWidth
    [NSLayoutConstraint activateConstraints:@[
        wide,
        [self.widthAnchor constraintLessThanOrEqualToConstant:kMaxWidth],
        [self.centerXAnchor constraintEqualToAnchor:view.safeAreaLayoutGuide.centerXAnchor],
        [self.bottomAnchor constraintEqualToAnchor:bar ? bar.topAnchor : view.safeAreaLayoutGuide.bottomAnchor constant:-12],
    ]];
    [view layoutIfNeeded];
    self.alpha = 0;
    self.transform = CGAffineTransformMakeTranslation(0, 24);
    [UIView animateWithDuration:0.45 delay:0 usingSpringWithDamping:0.85 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction
                     animations:^{ self.alpha = 1; self.transform = CGAffineTransformIdentity; } completion:nil];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, self.accessibilityLabel);
}

- (void)hide {
    if (!self.superview) return;
    [UIView animateWithDuration:0.2 animations:^{ self.alpha = 0; self.transform = CGAffineTransformMakeTranslation(0, 12); }
                     completion:^(BOOL done) { [self removeFromSuperview]; }];
}

@end
