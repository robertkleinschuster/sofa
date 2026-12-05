// SFITheme - one of Sofa's themes for UIKit (the TV's src/Framework/SFTheme): the tokens of /info
// (Core/SFIThemeTokens) as colours and fonts. Every area has its theme as on the TV - Sofa's own ("home":
// Start, Suche, Fernseher, Downloads, Einstellungen, the player) and each app's (its pages, a show of it) -
// and everything that draws a page, a tile, a header or a bar draws through it.
//
// Fonts: the API names the Mac's faces (PostScript names). iOS has the same families the themes use
// (Helvetica Neue incl. Condensed Black, Avenir Next, Gill Sans, Menlo), so the name is taken as it is;
// a face iOS lacks falls back to the system font of the role's weight (regular, medium, bold; heavy for a
// wordmark) - deliberately the system's, never another theme's. Text that is read (tile captions, shelf
// headers, texts) follows Dynamic Type up to 1.5 times its size; marks (wordmarks, badges) stay fixed.
#import <UIKit/UIKit.h>
#import "SFIThemeTokens.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SFIFace) { SFIFaceRegular, SFIFaceMedium, SFIFaceBold, SFIFaceWordmark };
// the phone's type scale in a theme's faces (Dynamic Type): a page's title, a shelf's header, running
// text, a tile's title and its line
typedef NS_ENUM(NSInteger, SFIType) { SFITypeTitle, SFITypeShelf, SFITypeBody, SFITypeTileTitle, SFITypeTileLine };

@interface SFITheme : NSObject
// the theme of that name in the Sofa in use (SFIInfo); unknown or nil -> home; before /info -> the TV's base
+ (SFITheme *)named:(nullable NSString *)name;
+ (SFITheme *)home;

@property (nonatomic, readonly) SFIThemeTokens *tokens;
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) UIColor *background, *backgroundTop, *surface, *text, *textDim;
@property (nonatomic, readonly) UIColor *accent, *accentText, *focus, *focusText;
@property (nonatomic, readonly) UIColor *progress, *seekBar, *wordmarkColor, *headerMarkColor;
@property (nonatomic, readonly) BOOL light;
@property (nonatomic, readonly) NSString *wordmark;
@property (nonatomic, readonly, nullable) NSString *logoImg;
@property (nonatomic, readonly) SFIHeaderMark headerMark;

// a face at a fixed size (marks, badges, the wordmark)
- (UIFont *)font:(SFIFace)face size:(CGFloat)points;
// a face for text that is read: `points` at the default text size, scaled like `style` (Dynamic Type)
- (UIFont *)font:(SFIFace)face size:(CGFloat)points style:(UIFontTextStyle)style;
- (UIFont *)type:(SFIType)type;
// a shelf's header as the theme writes it (some themes in capitals)
- (NSString *)headerText:(NSString *)title;
// the tile corner: the TV's (design units on a tile `tvWidth` wide) in the same proportion to this tile
- (CGFloat)cornerForWidth:(CGFloat)width tvWidth:(CGFloat)tvWidth;

@property (nonatomic, readonly) UIStatusBarStyle statusBarStyle;          // dark text on a light theme
@property (nonatomic, readonly) UIUserInterfaceStyle interfaceStyle;      // system controls (menus, refresh) match

+ (UIColor *)color:(SFIRGBA)c;
// readable text on a colour (an app tile's tint, a button's): near-black or white, as the TV's SFTextColorOn
+ (UIColor *)textOn:(UIColor *)background;
// Item.tint ("#rrggbb") -> a colour
+ (nullable UIColor *)colorFromHex:(nullable NSString *)hex;
@end

NS_ASSUME_NONNULL_END
