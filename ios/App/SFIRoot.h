// SFIRoot - Sofa once connected: the tabs (Start, Suche, Wiedergabe, Fernseher, Downloads), each with its
// own navigation stack; Einstellungen behind the gear on Start. The playback goes on across the tabs: a
// chosen video opens the Wiedergabe tab, elsewhere the bar above the tabs shows it (SFIPlayerBar). Only
// the player turns to landscape on a phone.
#import <UIKit/UIKit.h>

@interface SFIRoot : UITabBarController
// start, search, player, tv, downloads or settings (tools/test-ios: -SofaTab)
- (void)showTab:(NSString *)name;
// an app's start page on Start, as a tap on its tile opens it (tools/test-ios: -SofaApp)
- (void)showApp:(NSString *)appID;
@end
