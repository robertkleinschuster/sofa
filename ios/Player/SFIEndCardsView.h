// SFIEndCardsView - the creator's end screen over the picture (Core/SFIEndCards, the stream's endCards;
// the TV's SFPlayerScreen+Endscreen): each element at the creator's place over the video itself (the
// letterboxing left out), shown in its own time window - also while paused, gone again after a seek back.
// Video and playlist: the thumbnail with the title (a playlist with its list mark); channel: the
// channel's circle; follow: the circle with „Folgen“ / „Gefolgt“. A tap opens it (`onOpen`); while the
// player's controls are up the tiles step back (they would cover them) - a tap on the picture swaps.
// Touches outside the tiles go through to the controls. The time is looked at four times a second only
// while there are cards, the view is in a window and it plays (no work otherwise; seeks are told).
#import <UIKit/UIKit.h>
#import "SFIEndCards.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFIEndCardsView : UIView
@property (nonatomic, copy, nullable) void (^onOpen)(SFIEndCard *card);
@property (nonatomic, copy, nullable) void (^onShownChanged)(BOOL shown);   // a tile is up (or none any more)
@property (nonatomic) BOOL controlsShown;                                    // the tiles step back meanwhile
@property (nonatomic, readonly) BOOL shown;
// the follow state after a tap (the card's item says the state when the stream opened)
- (void)setFollowing:(BOOL)following forCard:(SFIEndCard *)card;
- (BOOL)followingOf:(SFIEndCard *)card;
@end

NS_ASSUME_NONNULL_END
