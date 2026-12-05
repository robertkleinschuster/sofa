// SFIShelvesView - a page's shelves of tiles: one section per shelf, a rail scrolls sideways, a grid
// wraps; a rail near its end appends what GET /more/{handle} has (appended at the end - nothing jumps).
// Used by every screen that shows a Page (start page, app pages, folders, shows, search results), in the
// page's theme on its ground (SFIPageBackground); the tiles' geometry is the TV's (SFIMetrics).
#import <UIKit/UIKit.h>
#import "SFIModel.h"
#import "SFITheme.h"

NS_ASSUME_NONNULL_BEGIN

@interface SFIShelvesView : UICollectionView
- (instancetype)initWithFrame:(CGRect)frame NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(CGRect)frame collectionViewLayout:(UICollectionViewLayout *)layout NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

// the page's theme (its tiles, headers and ground); set before the page
@property (nonatomic, strong) SFITheme *theme;
@property (nonatomic, strong, nullable) SFIPage *page;           // setting it reloads
// the page's own title above its shelves (SFIPageHeader) - a page below an app's start
@property (nonatomic) BOOL showsTitle;
// items whose state changed (a mark, a download's progress): their tiles redrawn in place - nothing moves
- (void)updateItems:(NSArray *)items;
@property (nonatomic, copy, nullable) void (^select)(SFIItem *item, UIView *tile);
// a long press: the item's actions (Später ansehen, gesehen, ...) as a menu
@property (nonatomic, copy, nullable) UIMenu *_Nullable (^menu)(SFIItem *item);
@end

NS_ASSUME_NONNULL_END
