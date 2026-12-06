// SFIModel - the API's answers as objects (api/openapi.yaml: Item, Shelf, Page, Stream, Status, ...).
// Parsed defensively: a field of the wrong type is absent; unknown fields are ignored (docs/api.md).
// Foundation only (Core layer).

#import "SFICompat.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SFIItemKind) { SFIItemVideo, SFIItemLive, SFIItemFolder, SFIItemAction };
typedef NS_ENUM(NSInteger, SFITileStyle) { SFITileLandscape, SFITilePoster, SFITileCircle, SFITileApp, SFITileWide, SFITileButton };

@interface SFIBroadcast : NSObject
@property (nonatomic, readonly) NSString *title;
@property (nonatomic, readonly, nullable) NSString *subtitle;
@property (nonatomic, readonly) NSDate *start, *end;
@end

@interface SFIDownload : NSObject
@property (nonatomic, readonly) NSString *state;     // none queued running done failed
@property (nonatomic, readonly) double progress;     // 0...1
@property (nonatomic, readonly) BOOL kept, gone;
@property (nonatomic, readonly, nullable) NSString *failure;
@end

// What a tile shows; `kind` decides what a tap does (video/live play, folder opens a page, action an app)
@interface SFIItem : NSObject
+ (nullable instancetype)itemWithJSON:(id)json;
@property (nonatomic, readonly) SFIItemKind kind;
@property (nonatomic, readonly, nullable) NSString *itemID, *title, *sub, *plot, *channel, *source, *station, *theme, *badge;
@property (nonatomic, readonly, nullable) NSString *img, *imgFallback, *backdrop, *channelImg, *logoImg, *heroTitle, *heroMeta;
@property (nonatomic, readonly, nullable) NSString *showRef, *page, *open, *arg, *chip, *tint;
@property (nonatomic, readonly) SFITileStyle style;
@property (nonatomic, readonly) BOOL hasStyle, drm, fit, watched, later, following, mark;
@property (nonatomic, readonly) BOOL followable;   // `following` is present: one can follow it (or stop)
@property (nonatomic, readonly) double duration, progress;   // seconds; 0...1
@property (nonatomic, readonly, nullable) NSDate *date;
@property (nonatomic, readonly, nullable) SFIDownload *dl;
@property (nonatomic, readonly, nullable) SFIBroadcast *now, *next;
// the stored item (`d`): sent back unchanged to play, mark, send to the TV
@property (nonatomic, readonly, nullable) NSDictionary *stored;
@property (nonatomic, readonly) NSDictionary *json;
@end

@interface SFIShelf : NSObject
+ (nullable instancetype)shelfWithJSON:(id)json;
@property (nonatomic, readonly, nullable) NSString *title;
@property (nonatomic, readonly) BOOL grid;                 // layout grid, else a rail
@property (nonatomic, readonly) SFITileStyle style;
@property (nonatomic, readonly) NSArray *items;            // SFIItem
@property (nonatomic, readonly, nullable) NSString *more;  // the handle for GET /more/{handle}
- (void)appendItems:(NSArray *)items more:(BOOL)more;
// the tiles of this item (same id) take its new state; their positions
- (NSIndexSet *)replaceItem:(SFIItem *)item;
@end

@interface SFIPage : NSObject
+ (nullable instancetype)pageWithJSON:(id)json;
@property (nonatomic, readonly, nullable) NSString *title, *subtitle, *theme, *backdrop, *empty;
@property (nonatomic, readonly) NSArray *shelves;          // SFIShelf
@end

// The answer of POST /play
@interface SFIStream : NSObject
+ (nullable instancetype)streamWithJSON:(id)json;
@property (nonatomic, readonly) NSString *streamID, *url, *title;
@property (nonatomic, readonly) BOOL hls, live;
@property (nonatomic, readonly) double start, duration;
@property (nonatomic, readonly) NSArray *endCards;        // SFIEndCard (SFIEndCards.h): the creator's end screen
@end

// What the TV plays (Status.tv, TvAnswer.tv)
@interface SFITvState : NSObject
+ (nullable instancetype)stateWithJSON:(id)json;
@property (nonatomic, readonly) SFIItem *item;
@property (nonatomic, readonly) NSString *state;           // playing paused buffering ended failed
@property (nonatomic, readonly) double position, duration;
@property (nonatomic, readonly) BOOL live;
@end

// JSON helpers: the value when it has the type, else nil
NSString *_Nullable SFIStr(id _Nullable v);
NSNumber *_Nullable SFINum(id _Nullable v);
NSDictionary *_Nullable SFIDict(id _Nullable v);
NSArray *_Nullable SFIArr(id _Nullable v);
SFITileStyle SFITileStyleFrom(NSString *_Nullable s, BOOL *_Nullable known);

NS_ASSUME_NONNULL_END
