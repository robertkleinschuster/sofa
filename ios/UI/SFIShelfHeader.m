#import "SFIShelfHeader.h"

@implementation SFIShelfHeader {
    UILabel *_label;
}

+ (UIFont *)font:(SFITheme *)t { return [t type:SFITypeShelf]; }

+ (CGFloat)heightFor:(SFITheme *)theme { return ceil([self font:theme].lineHeight) + 10; }

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _label = [UILabel new];
        _label.accessibilityTraits = UIAccessibilityTraitHeader;
        [self addSubview:_label];
    }
    return self;
}

- (void)setText:(NSString *)text theme:(SFITheme *)theme {
    _label.text = [theme headerText:text ?: @""];
    _label.font = [SFIShelfHeader font:theme];
    _label.textColor = theme.text;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = ceil(_label.font.lineHeight);
    _label.frame = CGRectMake(0, 0, self.bounds.size.width, h);   // the tiles below after the space
}

@end
