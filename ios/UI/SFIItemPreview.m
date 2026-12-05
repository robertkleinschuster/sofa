#import "SFIItemPreview.h"
#import "SFITheme.h"
#import "SFIImages.h"

static const CGFloat kWidth = 340, kPad = 16;

@implementation SFIItemPreview {
    SFIItem *_item;
    UIImageView *_picture;
    UIStackView *_text;
}

- (instancetype)initWithItem:(SFIItem *)item {
    if ((self = [super initWithNibName:nil bundle:nil])) _item = item;
    return self;
}

- (UILabel *)line:(NSString *)text font:(UIFont *)font color:(UIColor *)color lines:(NSInteger)lines {
    UILabel *l = [UILabel new];
    l.text = text; l.font = font; l.textColor = color; l.numberOfLines = lines;
    return l;
}

- (NSString *)broadcast:(SFIBroadcast *)b prefix:(NSString *)prefix withEnd:(BOOL)withEnd {
    NSDateFormatter *f = [NSDateFormatter new];
    f.dateFormat = @"HH:mm";
    NSString *time = withEnd ? [NSString stringWithFormat:@"%@–%@", [f stringFromDate:b.start], [f stringFromDate:b.end]] : [f stringFromDate:b.start];
    return [NSString stringWithFormat:@"%@: %@ · %@", prefix, b.title, time];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SFITheme.home.surface;
    _picture = [UIImageView new];
    _picture.contentMode = UIViewContentModeScaleAspectFill;
    _picture.clipsToBounds = YES;
    _picture.backgroundColor = SFITheme.home.background;
    [self.view addSubview:_picture];
    NSMutableArray *lines = [NSMutableArray array];
    [lines addObject:[self line:_item.title font:[UIFont systemFontOfSize:18 weight:UIFontWeightSemibold] color:SFITheme.home.text lines:2]];
    if (_item.sub) [lines addObject:[self line:_item.sub font:[SFITheme.home type:SFITypeTileLine] color:SFITheme.home.textDim lines:2]];
    if (_item.kind == SFIItemLive && _item.now) [lines addObject:[self line:[self broadcast:_item.now prefix:@"Jetzt" withEnd:YES] font:[SFITheme.home type:SFITypeTileLine] color:SFITheme.home.text lines:2]];
    if (_item.kind == SFIItemLive && _item.next) [lines addObject:[self line:[self broadcast:_item.next prefix:@"Danach" withEnd:NO] font:[SFITheme.home type:SFITypeTileLine] color:SFITheme.home.textDim lines:1]];
    if (_item.drm) [lines addObject:[self line:@"Dieses Video ist kopiergeschützt (DRM) und lässt sich mit Sofa nicht abspielen." font:[SFITheme.home type:SFITypeTileLine] color:UIColor.systemOrangeColor lines:0]];
    if (_item.plot) [lines addObject:[self line:_item.plot font:[SFITheme.home type:SFITypeTileLine] color:SFITheme.home.textDim lines:6]];
    _text = [[UIStackView alloc] initWithArrangedSubviews:lines];
    _text.axis = UILayoutConstraintAxisVertical;
    _text.spacing = 4;
    [_text setCustomSpacing:8 afterView:lines.firstObject];
    [self.view addSubview:_text];
    NSString *img = _item.backdrop ?: _item.img ?: _item.imgFallback;
    if (img) [[SFIImages shared] load:img size:CGSizeMake(kWidth, round(kWidth * 9 / 16)) done:^(UIImage *i) { if (i) self->_picture.image = i; }];
    [self layout];
}

- (void)layout {
    CGFloat ph = round(kWidth * 9 / 16), w = kWidth - 2 * kPad;
    _picture.frame = CGRectMake(0, 0, kWidth, ph);
    CGSize t = [_text systemLayoutSizeFittingSize:CGSizeMake(w, 0) withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    _text.frame = CGRectMake(kPad, ph + 12, w, t.height);
    self.preferredContentSize = CGSizeMake(kWidth, ph + 12 + t.height + kPad);
}

@end
