// SFGuideScreen - a page that guides through connecting something from the couch (a phone to
// YouTube, an iPhone to Sofa): a title, numbered steps, the one thing to type in large (a code, an
// address), a hint and status lines; with a link, a QR code beside the steps. A code that expires
// shows how long it is still valid (a bar and "Gültig noch m:ss"). OK (also held) runs okAction -
// the screen's options. A screen sets what it says; the layout, type and colours are the theme's.
#import "SFScreen.h"

typedef NS_ENUM(NSInteger, SFGuideLineLook) {
    SFGuideLinePlain,    // a statement (who has access)
    SFGuideLineAccent,   // what is connected now, what OK does
    SFGuideLineQuiet,    // background (the network's state)
};

@interface SFGuideLine : NSObject
@property (nonatomic, copy, readonly) NSString *text;
@property (nonatomic, readonly) SFGuideLineLook look;
+ (instancetype)line:(NSString *)text look:(SFGuideLineLook)look;
@end

@interface SFGuideScreen : SFScreen
@property (nonatomic, copy) NSString *heading;   // "Mit dem Handy verbinden"
@property (nonatomic, copy) NSString *steps;     // "1.  …\n2.  …"
@property (nonatomic, copy) NSString *value;     // the code or address, in large type
@property (nonatomic, copy) NSString *hint;      // below it
@property (nonatomic, copy) NSArray *lines;      // SFGuideLine, below everything (full width)
@property (nonatomic, copy) NSString *qrLink;    // nil: no QR code
@property (nonatomic, copy) NSString *qrCaption;
@property (nonatomic, copy) dispatch_block_t okAction;
// The value is valid until `until` of `lifetime` seconds (nil: no validity shown). `expiring` runs
// once when 10 s are left - time to fetch the next one.
- (void)setValidUntil:(NSDate *)until lifetime:(NSTimeInterval)lifetime;
@property (nonatomic, copy) dispatch_block_t expiring;
@end
