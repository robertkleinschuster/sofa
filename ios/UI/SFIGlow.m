#import "SFIGlow.h"
#import "SFIImages.h"

@implementation SFIGlow {
    UIImageView *_picture;
    UIVisualEffectView *_blur;
    CAGradientLayer *_fade;
    NSString *_shown;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.clipsToBounds = YES;
        _picture = [UIImageView new];
        _picture.contentMode = UIViewContentModeScaleAspectFill;
        _picture.alpha = 0;
        [self addSubview:_picture];
        _blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThickMaterialDark]];
        [self addSubview:_blur];
        _fade = [CAGradientLayer layer];   // the whole glow runs out into what is behind it
        _fade.colors = @[(id)UIColor.blackColor.CGColor, (id)[UIColor colorWithWhite:0 alpha:0.6].CGColor, (id)UIColor.clearColor.CGColor];
        _fade.locations = @[@0, @0.55, @1];
        self.layer.mask = _fade;
    }
    return self;
}

- (void)showPicture:(NSString *)path {
    if (path == _shown || [path isEqualToString:_shown]) return;
    _shown = path;
    if (!path) { [UIView animateWithDuration:0.4 animations:^{ self->_picture.alpha = 0; }]; return; }
    __weak SFIGlow *me = self;
    // small: it is blurred anyway
    [[SFIImages shared] load:path size:CGSizeMake(160, 90) done:^(UIImage *image) {
        SFIGlow *s = me;
        if (!s || !image || ![s->_shown isEqualToString:path]) return;
        [UIView transitionWithView:s->_picture duration:0.5 options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction
                        animations:^{ s->_picture.image = image; s->_picture.alpha = 0.9; } completion:nil];
    }];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _picture.frame = CGRectInset(self.bounds, -40, -40);
    _blur.frame = self.bounds;
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _fade.frame = self.bounds;
    [CATransaction commit];
}

@end
