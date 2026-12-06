#import "SFIModel.h"
#import "SFIEndCards.h"

NSString *SFIStr(id v) { return [v isKindOfClass:NSString.class] ? v : nil; }
NSNumber *SFINum(id v) { return [v isKindOfClass:NSNumber.class] ? v : nil; }
NSDictionary *SFIDict(id v) { return [v isKindOfClass:NSDictionary.class] ? v : nil; }
NSArray *SFIArr(id v) { return [v isKindOfClass:NSArray.class] ? v : nil; }

SFITileStyle SFITileStyleFrom(NSString *s, BOOL *known) {
    NSDictionary *m = @{@"landscape": @(SFITileLandscape), @"poster": @(SFITilePoster), @"circle": @(SFITileCircle),
                        @"app": @(SFITileApp), @"wide": @(SFITileWide), @"button": @(SFITileButton)};
    NSNumber *n = s ? m[s] : nil;
    if (known) *known = n != nil;
    return n ? (SFITileStyle)n.integerValue : SFITileLandscape;
}

static NSDate *SFIDate(id v) { NSNumber *n = SFINum(v); return n ? [NSDate dateWithTimeIntervalSince1970:n.doubleValue] : nil; }

@implementation SFIBroadcast
+ (instancetype)broadcastWithJSON:(id)json {
    NSDictionary *d = SFIDict(json);
    if (!SFIStr(d[@"title"]) || !SFINum(d[@"start"]) || !SFINum(d[@"end"])) return nil;
    SFIBroadcast *b = [self new];
    b->_title = d[@"title"]; b->_subtitle = SFIStr(d[@"subtitle"]);
    b->_start = SFIDate(d[@"start"]); b->_end = SFIDate(d[@"end"]);
    return b;
}
@end

@implementation SFIDownload
+ (instancetype)downloadWithJSON:(id)json {
    NSDictionary *d = SFIDict(json);
    if (!SFIStr(d[@"state"])) return nil;
    SFIDownload *x = [self new];
    x->_state = d[@"state"]; x->_progress = SFINum(d[@"progress"]).doubleValue;
    x->_kept = SFINum(d[@"kept"]).boolValue; x->_gone = SFINum(d[@"gone"]).boolValue;
    x->_failure = SFIStr(d[@"failure"]);
    return x;
}
@end

@implementation SFIItem

+ (instancetype)itemWithJSON:(id)json {
    NSDictionary *d = SFIDict(json);
    NSDictionary *kinds = @{@"video": @(SFIItemVideo), @"live": @(SFIItemLive), @"folder": @(SFIItemFolder), @"action": @(SFIItemAction)};
    NSNumber *kind = SFIStr(d[@"kind"]) ? kinds[d[@"kind"]] : nil;
    if (!kind) return nil;   // a kind this app doesn't know: no tile for it
    SFIItem *i = [self new];
    i->_json = d;
    i->_kind = (SFIItemKind)kind.integerValue;
    i->_itemID = SFIStr(d[@"id"]); i->_title = SFIStr(d[@"title"]); i->_sub = SFIStr(d[@"sub"]); i->_plot = SFIStr(d[@"plot"]);
    i->_channel = SFIStr(d[@"channel"]); i->_source = SFIStr(d[@"source"]); i->_station = SFIStr(d[@"station"]);
    i->_theme = SFIStr(d[@"theme"]); i->_badge = SFIStr(d[@"badge"]);
    i->_img = SFIStr(d[@"img"]); i->_imgFallback = SFIStr(d[@"imgFallback"]); i->_backdrop = SFIStr(d[@"backdrop"]);
    i->_channelImg = SFIStr(d[@"channelImg"]); i->_logoImg = SFIStr(d[@"logoImg"]);
    i->_heroTitle = SFIStr(d[@"heroTitle"]); i->_heroMeta = SFIStr(d[@"heroMeta"]);
    i->_showRef = SFIStr(d[@"showRef"]); i->_page = SFIStr(d[@"page"]); i->_open = SFIStr(d[@"open"]); i->_arg = SFIStr(d[@"arg"]);
    i->_chip = SFIStr(d[@"chip"]); i->_tint = SFIStr(d[@"tint"]);
    BOOL known = NO;
    i->_style = SFITileStyleFrom(SFIStr(d[@"style"]), &known);
    i->_hasStyle = known;
    i->_drm = SFINum(d[@"drm"]).boolValue; i->_fit = SFINum(d[@"fit"]).boolValue; i->_watched = SFINum(d[@"watched"]).boolValue;
    i->_later = SFINum(d[@"later"]).boolValue; i->_following = SFINum(d[@"following"]).boolValue; i->_followable = SFINum(d[@"following"]) != nil; i->_mark = SFINum(d[@"mark"]).boolValue;
    i->_duration = SFINum(d[@"duration"]).doubleValue; i->_progress = SFINum(d[@"progress"]).doubleValue;
    i->_date = SFIDate(d[@"date"]);
    i->_dl = [SFIDownload downloadWithJSON:d[@"dl"]];
    i->_now = [SFIBroadcast broadcastWithJSON:d[@"now"]]; i->_next = [SFIBroadcast broadcastWithJSON:d[@"next"]];
    i->_stored = SFIDict(d[@"d"]);
    return i;
}

static NSArray *SFIItems(id json) {
    NSMutableArray *out = [NSMutableArray array];
    for (id x in SFIArr(json)) { SFIItem *i = [SFIItem itemWithJSON:x]; if (i) [out addObject:i]; }
    return out;
}

@end

@implementation SFIShelf {
    NSMutableArray *_items;
}

+ (instancetype)shelfWithJSON:(id)json {
    NSDictionary *d = SFIDict(json);
    if (!SFIArr(d[@"items"])) return nil;
    SFIShelf *s = [self new];
    s->_title = SFIStr(d[@"title"]);
    s->_grid = [SFIStr(d[@"layout"]) isEqualToString:@"grid"];
    s->_style = SFITileStyleFrom(SFIStr(d[@"style"]), NULL);
    s->_items = [SFIItems(d[@"items"]) mutableCopy];
    s->_more = SFIStr(d[@"more"]);
    return s;
}

- (NSArray *)items { return _items; }

- (void)appendItems:(NSArray *)items more:(BOOL)more {
    [_items addObjectsFromArray:items];
    if (!more) _more = nil;
}

- (NSIndexSet *)replaceItem:(SFIItem *)item {
    NSMutableIndexSet *at = [NSMutableIndexSet indexSet];
    if (!item.itemID) return at;
    [_items enumerateObjectsUsingBlock:^(SFIItem *i, NSUInteger n, BOOL *stop) { if ([i.itemID isEqualToString:item.itemID]) [at addIndex:n]; }];
    [at enumerateIndexesUsingBlock:^(NSUInteger n, BOOL *stop) { self->_items[n] = item; }];
    return at;
}

@end

@implementation SFIPage

+ (instancetype)pageWithJSON:(id)json {
    NSDictionary *d = SFIDict(json);
    if (!SFIArr(d[@"shelves"])) return nil;
    SFIPage *p = [self new];
    p->_title = SFIStr(d[@"title"]); p->_subtitle = SFIStr(d[@"subtitle"]); p->_theme = SFIStr(d[@"theme"]);
    p->_backdrop = SFIStr(d[@"backdrop"]); p->_empty = SFIStr(d[@"empty"]);
    NSMutableArray *shelves = [NSMutableArray array];
    for (id x in d[@"shelves"]) { SFIShelf *s = [SFIShelf shelfWithJSON:x]; if (s.items.count || s.more) [shelves addObject:s]; }
    p->_shelves = shelves;
    return p;
}

@end

@implementation SFIStream

+ (instancetype)streamWithJSON:(id)json {
    NSDictionary *d = SFIDict(json);
    if (!SFIStr(d[@"stream"]) || !SFIStr(d[@"url"])) return nil;
    SFIStream *s = [self new];
    s->_streamID = d[@"stream"]; s->_url = d[@"url"]; s->_title = SFIStr(d[@"title"]) ?: @"";
    s->_hls = [SFIStr(d[@"kind"]) isEqualToString:@"hls"]; s->_live = SFINum(d[@"live"]).boolValue;
    s->_start = SFINum(d[@"start"]).doubleValue; s->_duration = SFINum(d[@"duration"]).doubleValue;
    s->_endCards = [SFIEndCard cardsWithJSON:d[@"endCards"]];
    return s;
}

@end

@implementation SFITvState

+ (instancetype)stateWithJSON:(id)json {
    NSDictionary *d = SFIDict(json);
    SFIItem *item = [SFIItem itemWithJSON:d[@"item"]];
    if (!item || !SFIStr(d[@"state"])) return nil;
    SFITvState *s = [self new];
    s->_item = item; s->_state = d[@"state"];
    s->_position = SFINum(d[@"position"]).doubleValue; s->_duration = SFINum(d[@"duration"]).doubleValue;
    s->_live = SFINum(d[@"live"]).boolValue;
    return s;
}

@end
