// SFIEndCards - a stream's end cards (api/openapi.yaml `EndCard`, Stream.endCards): the elements a
// creator placed over the last seconds of a video (YouTube's end screen) - where they sit over the
// picture, when they show, and what a tap opens (`item`, as a tile's tap). Foundation only (Core layer,
// unit-tested): geometry in plain numbers, the view draws them (Player/SFIEndCardsView).
#import "SFICompat.h"
#import "SFIModel.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SFIEndCardKind) { SFIEndCardVideo, SFIEndCardPlaylist, SFIEndCardChannel, SFIEndCardFollow };

// A rectangle in a view's points (Core has no CGRect on the Mac's 10.9 SDK for the tests)
typedef struct { double x, y, w, h; } SFIBox;
// Where an aspect-fitted picture of w×h lies in `bounds` (as AVPlayerLayer's resize-aspect draws it);
// an unknown size (0) counts as 16:9
SFIBox SFIAspectFit(double w, double h, SFIBox bounds);

@interface SFIEndCard : NSObject
+ (nullable instancetype)cardWithJSON:(id)json;
+ (NSArray *)cardsWithJSON:(nullable id)json;           // SFIEndCard; an element that doesn't parse is left out
@property (nonatomic, readonly) SFIEndCardKind kind;
@property (nonatomic, readonly) SFIItem *item;           // what a tap opens (follow: the channel, `following` then)
@property (nonatomic, readonly, nullable) NSString *title, *img;
@property (nonatomic, readonly) double left, top, width, aspectRatio, start, end;   // end 0: until the video ends
@property (nonatomic, readonly) BOOL round;               // a channel's circle (channel, follow)
- (BOOL)shownAt:(double)position;
// its place over the picture (`picture`: where the video is drawn); a round one is a circle of its width
- (SFIBox)boxIn:(SFIBox)picture;
@end

NS_ASSUME_NONNULL_END
