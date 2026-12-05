// SFIPlayerScreen - the player tab: the picture (SFIVideoSurface) with Sofa's own controls on top, below
// it the title, "Endet um", "Auf dem Fernseher fortsetzen" and the description. Turned to landscape (or
// with the full screen button) the picture fills the screen, the tab bar and status bar go. With nothing
// to play: SFIPlayerIdleView. Playback goes on when another tab is chosen (the bar above the tabs).
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface SFIPlayerScreen : UIViewController
@property (nonatomic, copy, nullable) void (^onClose)(void);   // the playback ended by the viewer
@property (nonatomic, readonly) BOOL fullScreen;
@end

NS_ASSUME_NONNULL_END
