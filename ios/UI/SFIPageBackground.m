#import "SFIPageBackground.h"

@implementation SFIPageBackground

+ (Class)layerClass { return CAGradientLayer.class; }

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        CAGradientLayer *g = (CAGradientLayer *)self.layer;
        g.startPoint = CGPointMake(0.5, 0);
        g.endPoint = CGPointMake(0.5, 0.7);
        self.userInteractionEnabled = NO;
        self.theme = SFITheme.home;
    }
    return self;
}

- (void)setTheme:(SFITheme *)theme {
    _theme = theme;
    CAGradientLayer *g = (CAGradientLayer *)self.layer;
    g.colors = @[(id)theme.backgroundTop.CGColor, (id)theme.background.CGColor];
    self.backgroundColor = theme.background;
}

@end
