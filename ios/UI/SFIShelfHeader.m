#import "SFIShelfHeader.h"
#import "SFIStyle.h"

@implementation SFIShelfHeader {
    UILabel *_label;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _label = [[UILabel alloc] initWithFrame:self.bounds];
        _label.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _label.font = SFIStyle.shelfFont;
        _label.textColor = SFIStyle.text;
        _label.accessibilityTraits = UIAccessibilityTraitHeader;
        [self addSubview:_label];
    }
    return self;
}

- (void)setText:(NSString *)text { _text = [text copy]; _label.text = text; }

@end
