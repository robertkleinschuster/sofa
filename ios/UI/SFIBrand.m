#import "SFIBrand.h"
#import "SFIImages.h"

static const CGFloat kUnit = 0.5;                     // points per TV design unit (the header is the TV's at half size)
static const CGSize kLogoBox = {420 * kUnit, 66 * kUnit};

@implementation SFIBrand {
    CGSize _size;
}

// the logos known: logoImg -> its picture, or NSNull (failed: the wordmark is shown)
static NSMutableDictionary *gLogos;
static NSMutableDictionary *gWaiting;   // logoImg -> blocks

+ (void)prepare:(SFITheme *)theme done:(void (^)(void))done {
    NSString *path = theme.logoImg;
    if (!gLogos) { gLogos = [NSMutableDictionary dictionary]; gWaiting = [NSMutableDictionary dictionary]; }
    if (!path || gLogos[path]) { done(); return; }
    NSMutableArray *w = gWaiting[path];
    if (w) { [w addObject:[done copy]]; return; }
    gWaiting[path] = [NSMutableArray arrayWithObject:[done copy]];
    [[SFIImages shared] load:path size:kLogoBox fit:YES done:^(UIImage *img) {
        gLogos[path] = img ?: (id)NSNull.null;
        NSArray *blocks = gWaiting[path];
        [gWaiting removeObjectForKey:path];
        for (void (^b)(void) in blocks) b();
    }];
}

- (instancetype)initWithTheme:(SFITheme *)theme {
    if ((self = [super initWithFrame:CGRectZero])) {
        UIImage *logo = theme.logoImg ? gLogos[theme.logoImg] : nil;
        if ([logo isKindOfClass:UIImage.class]) [self logo:logo];
        else [self wordmark:theme];
        self.frame = CGRectMake(0, 0, _size.width, _size.height);
        self.isAccessibilityElement = YES;
        self.accessibilityLabel = theme.wordmark;
        self.accessibilityTraits = UIAccessibilityTraitHeader;
    }
    return self;
}

// a squarer logo higher, a wide one lower, at most 420 units wide (the TV's header)
- (void)logo:(UIImage *)logo {
    CGFloat aspect = logo.size.width / MAX(logo.size.height, 1);
    CGFloat h = (aspect < 2.5 ? 66 : 50) * kUnit, w = h * aspect;
    if (w > kLogoBox.width) { w = kLogoBox.width; h = w / aspect; }
    UIImageView *v = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, round(w), round(h))];
    v.image = logo;
    v.contentMode = UIViewContentModeScaleAspectFit;
    [self addSubview:v];
    _size = v.bounds.size;
}

- (void)wordmark:(SFITheme *)theme {
    CGFloat x = 0, h = 44 * kUnit;
    UIView *mark = nil;
    switch (theme.headerMark) {
        case SFIHeaderMarkPlayPill: {
            mark = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 52 * kUnit, 38 * kUnit)];
            mark.layer.cornerRadius = 10 * kUnit;
            CAShapeLayer *tri = [CAShapeLayer layer];
            UIBezierPath *p = [UIBezierPath bezierPath];
            [p moveToPoint:CGPointMake(20 * kUnit, 10 * kUnit)];
            [p addLineToPoint:CGPointMake(36 * kUnit, 19 * kUnit)];
            [p addLineToPoint:CGPointMake(20 * kUnit, 28 * kUnit)];
            [p closePath];
            tri.path = p.CGPath;
            tri.fillColor = UIColor.whiteColor.CGColor;
            [mark.layer addSublayer:tri];
            break;
        }
        case SFIHeaderMarkBar: mark = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8 * kUnit, 42 * kUnit)]; break;
        case SFIHeaderMarkDot:
            mark = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 44 * kUnit, 44 * kUnit)];
            mark.layer.cornerRadius = 22 * kUnit;
            break;
        case SFIHeaderMarkNone: break;
    }
    UILabel *word = [UILabel new];
    word.text = theme.wordmark;
    word.font = [theme font:SFIFaceWordmark size:46 * kUnit];
    word.textColor = theme.wordmarkColor;
    [word sizeToFit];
    h = MAX(h, ceil(word.bounds.size.height));
    if (mark) {
        mark.backgroundColor = theme.headerMarkColor;
        mark.center = CGPointMake(mark.bounds.size.width / 2, h / 2);
        [self addSubview:mark];
        x = mark.bounds.size.width + (theme.headerMark == SFIHeaderMarkPlayPill ? 12 : 16) * kUnit;
    }
    word.frame = CGRectMake(x, round((h - word.bounds.size.height) / 2), ceil(word.bounds.size.width), ceil(word.bounds.size.height));
    [self addSubview:word];
    _size = CGSizeMake(CGRectGetMaxX(word.frame), h);
}

- (CGSize)intrinsicContentSize { return _size; }
- (CGSize)sizeThatFits:(CGSize)size { return _size; }

@end
