// SFIPlayerScreen - the player tab: the picture (SFIVideoSurface) with Sofa's own controls on top and the
// creator's end cards over its last seconds (SFIEndCardsView), below it the channel, the title, "Endet
// um", the actions and the description (SFIPlayerInfoView) over the picture's glow. Turned to landscape
// (or with the full screen button) the picture fills the screen, the tab bar and status bar go. With
// nothing to play: SFIPlayerIdleView. Playback goes on when another tab is chosen (the bar above the tabs).
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SFIPlayerScreen : UIViewController
@property (nonatomic, copy, nullable) void (^onClose)(void);   // the playback ended by the viewer
// a page to open from here (an end card's playlist or channel, the channel): the root shows it on Start,
// the playback goes on in the bar above the tabs - `open` gets the screen to push from
@property (nonatomic, copy, nullable) void (^onBrowse)(void (^_Nullable open)(UIViewController *from));
@property (nonatomic, readonly) BOOL fullScreen;
@end

NS_ASSUME_NONNULL_END
