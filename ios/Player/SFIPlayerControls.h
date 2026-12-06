// SFIPlayerControls - the player's own controls over the picture (SFIPlayback): the title, close, AirPlay,
// Picture in Picture, full screen and "Auf dem Fernseher fortsetzen" at the top; −10 s, play/pause and
// +10 s in the middle; the scrubber with the times at the bottom. They show while paused, loading or
// failed and fade out 3.5 s after the last touch while it plays; a tap shows or hides them, a double tap
// on the left or right half skips 10 s. A failure shows its words and "Erneut versuchen".
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SFIPlayerControls : UIView
@property (nonatomic) BOOL fullScreen;                   // landscape: the title and the TV button at the top
@property (nonatomic, copy, nullable) void (^onClose)(void);
@property (nonatomic, copy, nullable) void (^onFullScreen)(void);   // toggle
@property (nonatomic, copy, nullable) void (^onToTV)(void);
// the creator's end cards are up (SFIEndCardsView): the picture is theirs - the controls go after a while
// also while paused or ended, and a tap swaps between them and the cards
@property (nonatomic) BOOL yieldsToEndCards;
@property (nonatomic, copy, nullable) void (^onShownChanged)(BOOL shown);
@property (nonatomic, readonly) BOOL shown;
- (void)show;                                            // the controls now (and hide later while playing)
@end

NS_ASSUME_NONNULL_END
