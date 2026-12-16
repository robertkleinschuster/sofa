// SFBrowseScreen - rows: building them from the page, keeping unchanged ones, their tiles and
// which of them exist as layers.
#import "SFBrowseScreen+Private.h"

@implementation SFBrowseScreen (Rows)

#pragma mark Rows

// A row of a rebuilt page with the same identity (shelf title, style, layout, first index) is the
// same row: it keeps its layer, its scroll position and every tile whose look did not change.
static NSString *SFRowIdentity(SFRow *r) {
    return [NSString stringWithFormat:@"%@|%d|%d|%lu", r.title ?: @"", (int)r.style, r.rail, (unsigned long)r.firstIndex];
}

// Where the focus is: the shelf by title and the item, with the position as the fallback.
- (SFFocusMemory *)focusMemory {
    if (_row >= (NSInteger)_rows.count) return nil;
    SFFocusMemory *m = [SFFocusMemory new];
    SFRow *r = _rows[_row];
    m.row = _row; m.index = r.firstIndex + r.focusCol;   // index in the shelf (grid: across rows)
    m.shelfTitle = r.title ?: [self shelfTitleForRow:r];
    SFItem *it = [self focusedItem];
    m.itemKey = it.identifier ?: it.title;
    m.header = _headerFocus;
    return m;
}

// The row and column the remembered focus has on the new rows: the same item in the same shelf;
// gone (e.g. removed from "Später ansehen"): the same position in that shelf (= the next element);
// the shelf gone entirely: the row that moved up. No memory: the page's own start (its focusShelf).
- (void)resolveFocus:(SFFocusMemory *)m row:(NSInteger *)row col:(NSInteger *)col {
    *row = 0; *col = 0;
    if (!m) {
        for (NSUInteger i = 0; i < _rows.count && _page.focusShelf; i++) if ([_rows[i] shelf] == _page.focusShelf) { *row = i; break; }
        return;
    }
    for (NSUInteger i = 0; i < _rows.count && m.shelfTitle; i++) {
        SFRow *r = _rows[i];
        if (![[self shelfTitleForRow:r] isEqualToString:m.shelfTitle]) continue;
        for (NSUInteger c = 0; c < r.items.count; c++) {
            SFItem *it = r.items[c];
            if ([(it.identifier ?: it.title) isEqualToString:m.itemKey]) { *row = i; *col = c; return; }
        }
    }
    NSInteger target = -1, c = 0;
    for (NSUInteger i = 0; i < _rows.count && m.shelfTitle; i++) {   // grid row that now contains the old index (else the shelf's last one)
        SFRow *r = _rows[i];
        if (![[self shelfTitleForRow:r] isEqualToString:m.shelfTitle]) continue;
        target = i; c = m.index - (NSInteger)r.firstIndex;
        if (m.index < (NSInteger)(r.firstIndex + r.items.count)) break;
    }
    if (target < 0) {   // shelf gone entirely: the row that moved up, at its own position
        target = MIN(m.row, (NSInteger)_rows.count - 1);
        c = [_rows[target] focusCol];
    }
    *row = target; *col = MAX(0, c);   // focusRow clamps the column itself
}

// Where a layer is on screen along one axis, in its carrier's coordinates: its own shown position
// plus its carrier's (a tile on its strip, a row on the content).
static CGFloat SFShown(CALayer *l, BOOL x) {
    CGPoint p = ((CALayer *)(l.presentationLayer ?: l)).position;
    return x ? p.x : p.y;
}

// The tiles of `old` (the same row on the page before) that still show an item of `r` take that
// item's column (placed there by settleRebuilt:); the others are returned in `gone`.
- (NSArray *)adoptedTilesOf:(SFRow *)old into:(SFRow *)r gone:(NSMutableArray *)gone {
    NSMutableDictionary *byLook = [NSMutableDictionary new];   // look key -> tiles (an item may appear twice)
    for (SFTileLayer *tl in old.tiles.allValues) {
        NSString *k = SFTileLookKey(tl.item);
        if (!byLook[k]) byLook[k] = [NSMutableArray new];
        [byLook[k] addObject:tl];
    }
    r.tiles = [NSMutableDictionary new];
    NSMutableArray *kept = [NSMutableArray new];
    for (NSUInteger c = 0; c < r.items.count && byLook.count; c++) {
        NSString *k = SFTileLookKey(r.items[c]);
        NSMutableArray *same = byLook[k];
        if (!same.count) continue;
        SFTileLayer *tl = same.firstObject;
        [same removeObjectAtIndex:0];
        if (!same.count) [byLook removeObjectForKey:k];
        [tl adoptItem:r.items[c]];
        r.tiles[@(c)] = tl;
        [kept addObject:tl];
    }
    for (NSArray *rest in byLook.allValues) [gone addObjectsFromArray:rest];
    return kept;
}

// After a rebuild every carrier stands where the new page wants it (at once: the content's scroll,
// a strip's offset); what stays moves on screen from where it was shown, what went fades out there,
// what came fades in where it belongs (SFMotion rules 3 and 5). A strip that jumped one column
// while its tiles slid back made the focused tile leap aside and return (2026-12-16, motion trace).
- (void)settleRebuilt:(NSArray *)rows kept:(NSArray *)kept gone:(NSArray *)gone fresh:(NSArray *)fresh shown:(NSMapTable *)shown {
    for (SFRow *r in rows) {   // a row: from its place on screen (content coordinates)
        CGPoint to = CGPointMake(0, r.y), from = CGPointMake(0, [[shown objectForKey:r.layer] doubleValue] + self->_scrollY);
        SFMotionFromTo(r.layer, @"position", [NSValue valueWithPoint:NSPointFromCGPoint(from)], [NSValue valueWithPoint:NSPointFromCGPoint(to)], SFMotionMove);
    }
    for (SFTileLayer *tl in kept) {   // a tile: from its place on screen (strip coordinates)
        CGFloat stripX = tl.superlayer.position.x;
        CGPoint to = tl.position, from = CGPointMake([[shown objectForKey:tl] doubleValue] - stripX, to.y);
        SFMotionFromTo(tl, @"position", [NSValue valueWithPoint:NSPointFromCGPoint(from)], [NSValue valueWithPoint:NSPointFromCGPoint(to)], SFMotionMove);
    }
    for (CALayer *l in gone) {
        NSNumber *at = [shown objectForKey:l];
        BOOL tile = [l isKindOfClass:[SFTileLayer class]];
        if (at) SFMotionSet(l, @"position", [NSValue valueWithPoint:tile ? NSMakePoint(at.doubleValue - l.superlayer.position.x, l.position.y)
                                                                     : NSMakePoint(0, at.doubleValue + self->_scrollY)]);
        SFFadeOpacity(l, 0, SFMotionMove);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((SFMotionMove + SFMotionSettle) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            SFNoAnimate(^{ [l removeFromSuperlayer]; });
        });
    }
    for (CALayer *l in fresh) SFFadeInNew(l, SFMotionMove);
}

// A page rebuilt with new data (details, recommendations or episodes arriving, a download done, a
// portion appended) keeps what did not change: rows keep their layers, tiles whose look did not
// change stay (their texts are not drawn again, their pictures not shown again), the hero stays.
// Tearing everything down blinked the whole page at every update - the player's info panel builds
// up in three steps (user 2026-11-07). The focus goes straight to where it belongs: on the way
// through the page's first row the backdrop faded out and back in at every Home refresh, and rows
// near the top were built (their pictures loaded) while the focused ones deep down were torn down
// and built again (2026-12-05). Then everything settles from where it was on screen (settleRebuilt:).
- (void)buildRowsFocusing:(SFFocusMemory *)memory {
    NSTimeInterval t0 = [NSDate timeIntervalSinceReferenceDate];
    // where rows and tiles are on screen now (a row: its y on screen; a tile: its x on its row)
    NSMapTable *shown = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory];
    CGFloat contentY = SFShown(_content, NO);
    NSMutableDictionary *keep = [NSMutableDictionary new];   // identity -> materialized rows of the old page
    for (SFRow *r in _rows) {
        if (!r.layer) continue;
        [shown setObject:@(contentY + SFShown(r.layer, NO)) forKey:r.layer];
        CGFloat stripX = SFShown(r.strip, YES);
        for (SFTileLayer *tl in r.tiles.allValues) [shown setObject:@(stripX + SFShown(tl, YES)) forKey:tl];
        NSString *k = SFRowIdentity(r);
        if (!keep[k]) keep[k] = [NSMutableArray new];
        [keep[k] addObject:r];
    }
    SFRow *was = _row < (NSInteger)_rows.count ? _rows[_row] : nil;
    SFTileLayer *wasFocused = _headerFocus ? nil : was.tiles[@(was.focusCol)];
    CGSize size = self.size;
    BOOL heroFits = _hero && self.showsHero && _hero.bounds.size.width == size.width;
    SFNoAnimate(^{
        [self->_rows removeAllObjects];
        [self->_empty removeFromSuperlayer]; self->_empty = nil;
        if (!heroFits) { [self->_hero removeFromSuperlayer]; self->_hero = nil; }
    });
    [self layOutRowsForSize:size];
    NSMutableArray *keptRows = [NSMutableArray new], *keptTiles = [NSMutableArray new], *gone = [NSMutableArray new], *fresh = [NSMutableArray new];
    NSMutableSet *keptLayers = [NSMutableSet new];
    for (SFRow *r in _rows) {
        NSMutableArray *same = keep[SFRowIdentity(r)];
        SFRow *old = same.firstObject;
        if (!old) continue;
        [same removeObjectAtIndex:0];
        [keptLayers addObject:old.layer];
        [keptRows addObject:r];
        r.layer = old.layer; r.strip = old.strip;
        r.focusCol = MIN(old.focusCol, (NSInteger)r.items.count - 1);
        r.scrollCol = 0;   // the farthest it can scroll now (fewer items: not past the end)
        r.scrollCol = MIN(old.scrollCol, [self scrollColForRow:r col:(NSInteger)r.items.count - 1]);
        NSArray *adopted = [self adoptedTilesOf:old into:r gone:gone];
        [keptTiles addObjectsFromArray:adopted];
        // the new places, at once (settleRebuilt: moves each there from the screen)
        SFNoAnimate(^{
            r.layer.position = CGPointMake(0, r.y);
            for (NSNumber *c in r.tiles) { SFTileLayer *tl = r.tiles[c]; tl.position = CGPointMake([self xForCol:c.integerValue inRow:r] + tl.bounds.size.width / 2, 0); }
        });
        SFMoveLayer(r.strip, CGPointMake(-[self scrollOffsetForRow:r col:r.scrollCol], r.titleHeight), 0);
        [self updateTilesInRow:r];
        for (SFTileLayer *tl in r.tiles.allValues) if (![adopted containsObject:tl]) [fresh addObject:tl];   // came into a row that stays
    }
    for (NSArray *rows in keep.allValues) for (SFRow *r in rows) [gone addObject:r.layer];
    BOOL rebuilt = keptLayers.count + gone.count > 0;   // an earlier page had built rows
    if (!_rows.count) {
        SFTheme *t = self.theme;
        _empty = [SFLabel labelWithFont:[t regular:32] color:t.textDim];
        _empty.text = _page.emptyText ?: @"Hier gibt es noch nichts.";
        _empty.alignment = NSCenterTextAlignment;
        _empty.maxLines = 3;
        CGFloat h = [_empty sizeToFitWidth:U(1200)];
        _empty.position = CGPointMake((size.width - U(1200)) / 2, (size.height - h) / 2);
        [self.layer addSublayer:_empty];
        if (self.showsHero) [self updateHeroFor:nil];
        SFMoveLayer(_content, CGPointMake(0, -_scrollY), 0);   // where the rows that go are placed from (a scroll may still run)
        [self settleRebuilt:@[] kept:@[] gone:gone fresh:rebuilt ? @[_empty] : @[] shown:shown];
        return;
    }
    NSInteger row, col;
    [self resolveFocus:memory row:&row col:&col];
    _row = row;   // the focus never passes a tile on its way: a kept focused tile stays as it is
    if (memory.header && _searchPill) {   // "Suche" keeps the focus: the rows only take their place
        SFRow *r = _rows[row];
        r.focusCol = MAX(0, MIN(col, (NSInteger)r.items.count - 1));
        [self scrollToRow:r animated:NO];
        if (self.showsHero) [self updateHeroFor:SFSearchTile(self.searchSource)];
    } else {   // (focusRow: takes the focus from "Suche" if it had it)
        _pinTop = !memory && row > 0;   // start focus below the first row: that row stays visible
        [self focusRow:row col:col animated:NO];
        _pinTop = NO;
    }
    SFRow *nr = _headerFocus ? nil : _rows[_row];
    if (wasFocused && wasFocused != nr.tiles[@(nr.focusCol)]) wasFocused.focused = NO;   // a kept tile that lost the focus
    if (!rebuilt) return;   // a page's first rows: its entrance shows them
    NSUInteger tiles = 0, liveKept = 0;
    NSMutableArray *freshNames = [NSMutableArray new];
    for (SFRow *r in _rows) {   // rows on screen now: kept or built anew (rows off screen get none yet)
        if (!r.layer) continue;
        tiles += r.tiles.count;
        if ([keptLayers containsObject:r.layer]) { liveKept++; continue; }
        [fresh addObject:r.layer];
        [freshNames addObject:[NSString stringWithFormat:@"%@#%lu", r.title ?: @"-", (unsigned long)r.firstIndex]];
    }
    [self settleRebuilt:keptRows kept:keptTiles gone:gone fresh:fresh shown:shown];
    SFLog(@"rows: rebuilt %@ in %.0f ms - %lu kept, %lu new (%@) - tiles %lu kept, %lu new", _page.title ?: @"(Start)",
          ([NSDate timeIntervalSinceReferenceDate] - t0) * 1000, (unsigned long)liveKept, (unsigned long)freshNames.count,
          [freshNames componentsJoinedByString:@", "], (unsigned long)keptTiles.count, (unsigned long)(tiles - MIN(tiles, keptTiles.count)));
}

// The row models of the page (no layers): rails and grid lines top down.
- (void)layOutRowsForSize:(CGSize)size {
    SFTheme *t = self.theme;
    CGFloat left = U(96), avail = size.width - 2 * left;
    CGFloat y = U(150);
    if (self.showsHero) {
        if (!_hero) [self buildHero:size];
        y = self.overlay ? U(590) : U(560);   // overlay: no logo row -> room for more description
    }
    _contentTop = y;
    NSUInteger si = 0;
    for (SFShelf *sh in _page.shelves) {
        if (!sh.items.count) { si++; continue; }
        SFTileMetrics m = SFMetricsForStyle(sh.style);
        CGFloat tileH = U(m.imageHeight) + (m.textHeight ? U(14) + U(m.textHeight) : 0);
        CGFloat titleH = sh.title.length ? U(58) : 0;
        if (sh.layout == SFShelfRail) {
            SFRow *r = [SFRow new];
            r.shelf = si; r.items = sh.items; r.style = sh.style; r.rail = YES;
            r.title = sh.title; r.titleHeight = titleH;
            r.y = y; r.height = titleH + tileH;
            if (sh.style == SFTileStyleButton) {   // pills sized to their label (long channel names, track names); overlay: compact, the whole action row fits
                NSMutableArray *ws = [NSMutableArray new];
                for (SFItem *it in sh.items) [ws addObject:@(SFButtonTileWidth(it, t, self.overlay ? U(250) : 0))];
                r.widths = ws;
            }
            if (sh.focusIndex > 0 && sh.focusIndex < sh.items.count) {
                r.focusCol = sh.focusIndex;
                r.scrollCol = [self scrollColForRow:r col:r.focusCol];
            }
            [_rows addObject:r];
            y += r.height + U(64);
        } else {
            CGFloat step = U(m.width) + U(m.gap);
            NSUInteger per = MAX(1, (NSUInteger)floor((avail + U(m.gap)) / step));
            for (NSUInteger i = 0; i < sh.items.count; i += per) {
                SFRow *r = [SFRow new];
                r.shelf = si; r.style = sh.style; r.rail = NO;
                r.items = [sh.items subarrayWithRange:NSMakeRange(i, MIN(per, sh.items.count - i))];
                r.firstIndex = i;
                r.title = i == 0 ? sh.title : nil;
                r.titleHeight = i == 0 ? titleH : 0;
                r.y = y; r.height = r.titleHeight + tileH;
                [_rows addObject:r];
                y += r.height + U(58);   // room for the downward-moving titles of the enlarged focus tile
            }
            y += U(12);
        }
        si++;
    }
}

- (void)materializeRow:(SFRow *)r {
    if (r.layer) return;
    SFTheme *t = self.theme;
    CALayer *rl = [CALayer layer];
    rl.anchorPoint = CGPointZero;
    rl.frame = CGRectMake(0, r.y, self.size.width, r.height);
    if (r.title.length) {
        SFLabel *tl = [SFLabel labelWithFont:[t bold:31] color:t.text];
        tl.text = t.uppercaseHeaders ? r.title.uppercaseString : r.title;
        [tl sizeToFitWidth:self.size.width - U(192)];
        tl.position = CGPointMake(U(96), 0);
        [rl addSublayer:tl];
    }
    CALayer *strip = [CALayer layer];
    strip.anchorPoint = CGPointZero;
    strip.frame = CGRectMake(0, r.titleHeight, self.size.width, r.height - r.titleHeight);
    [rl addSublayer:strip];
    if (r.rail && r.scrollCol > 0) strip.position = CGPointMake(-[self scrollOffsetForRow:r col:r.scrollCol], r.titleHeight);
    r.layer = rl; r.strip = strip;
    r.tiles = [NSMutableDictionary new];
    SFNoAnimate(^{ [self->_content addSublayer:rl]; });
    [self updateTilesInRow:r];
}

- (CGFloat)xForCol:(NSInteger)c inRow:(SFRow *)r {
    SFTileMetrics m = SFMetricsForStyle(r.style);
    if (r.widths) {
        CGFloat x = U(96);
        for (NSInteger k = 0; k < c && k < (NSInteger)r.widths.count; k++) x += [r.widths[k] doubleValue] + U(m.gap);
        return x;
    }
    return U(96) + c * (U(m.width) + U(m.gap));
}
- (CGFloat)widthForCol:(NSInteger)c inRow:(SFRow *)r {
    if (r.widths && c >= 0 && c < (NSInteger)r.widths.count) return [r.widths[c] doubleValue];
    return U(SFMetricsForStyle(r.style).width);
}
// Horizontal shift of a rail's strip when column sc is the first visible one
- (CGFloat)scrollOffsetForRow:(SFRow *)r col:(NSInteger)sc { return [self xForCol:sc inRow:r] - U(96); }

// First visible column so that col is visible: focus stays in column 1 while possible (one tile of
// context to the left), the row never scrolls past its end.
- (NSInteger)scrollColForRow:(SFRow *)r col:(NSInteger)col {
    NSInteger n = (NSInteger)r.items.count;
    CGFloat avail = self.size.width - U(192);
    if (r.widths) {   // variable widths: smallest shift that shows col fully, at most to the row's end
        CGFloat total = [self xForCol:n - 1 inRow:r] + [self widthForCol:n - 1 inRow:r] - U(96);
        if (total <= avail) return 0;
        NSInteger sc = MIN(r.scrollCol, MAX(0, col - 1));
        while (sc < col && [self xForCol:col inRow:r] + [self widthForCol:col inRow:r] - [self xForCol:sc inRow:r] > avail) sc++;
        return sc;
    }
    SFTileMetrics m = SFMetricsForStyle(r.style);
    CGFloat step = U(m.width) + U(m.gap);
    NSInteger fit = MAX(1, (NSInteger)floor((avail + U(m.gap)) / step));
    NSInteger maxScroll = MAX(0, n - fit);
    NSInteger sc = MIN(maxScroll, MAX(0, col - 1));
    if (col >= r.scrollCol + 1 && col < r.scrollCol + fit - 1 && r.scrollCol <= maxScroll) sc = r.scrollCol;
    if (col < r.scrollCol + 1) sc = MAX(0, col - 1);
    if (col > r.scrollCol + fit - 2) sc = MIN(maxScroll, col - fit + 2);
    return sc;
}

- (void)updateTilesInRow:(SFRow *)r {
    if (!r.layer) return;
    SFTileMetrics m = SFMetricsForStyle(r.style);
    CGFloat step = U(m.width) + U(m.gap);
    NSInteger visible = (NSInteger)ceil(self.size.width / step) + 1;
    NSInteger from = MAX(0, r.scrollCol - 2), to = MIN((NSInteger)r.items.count - 1, r.scrollCol + visible + 2);
    if (r.widths) { from = 0; to = (NSInteger)r.items.count - 1; }   // button rows are short
    // remove outside
    for (NSNumber *k in r.tiles.allKeys) {
        NSInteger c = k.integerValue;
        if (c < from - 4 || c > to + 4) {
            SFNoAnimate(^{ [r.tiles[k] removeFromSuperlayer]; });
            [r.tiles removeObjectForKey:k];
        }
    }
    for (NSInteger c = from; c <= to; c++) {
        if (r.tiles[@(c)]) continue;
        SFTileLayer *tl = [[SFTileLayer alloc] initWithItem:r.items[c] style:r.style theme:self.theme width:r.widths ? [self widthForCol:c inRow:r] : 0];
        SFNoAnimate(^{
            tl.position = CGPointMake([self xForCol:c inRow:r] + tl.bounds.size.width / 2, 0);
            [r.strip addSublayer:tl];
        });
        [tl loadImage];
        r.tiles[@(c)] = tl;
    }
}

// Rows within half a screen of the visible area exist as layers. A row on screen is built at
// once; one off screen waits until the motion has stopped: built in the same transaction as the
// scroll, its tiles' pictures arrived mid-animation as new textures - first visits to rows ran
// at 29-41 fps (frame meter 2026-11-07).
static const NSTimeInterval kBuildAheadDelay = SFMotionScroll + 0.06;   // once the row move has run
// A shelf with more to load: once the focus is within six tiles of a rail's end or two lines of a
// grid's, its next portion - appended at the end, the page rebuilt keeping the focus (rows that did
// not change keep their layers: nothing shown moves).
- (void)loadMoreNear:(SFRow *)r col:(NSInteger)col {
    SFShelf *sh = r.shelf < _page.shelves.count ? _page.shelves[r.shelf] : nil;
    if (!sh.moreLoader || [_loadingMore containsObject:sh]) return;
    NSUInteger ahead = r.rail ? 6 : 2 * MAX((NSUInteger)1, r.items.count);
    if (r.firstIndex + col + ahead < sh.items.count) return;
    if (!_loadingMore) _loadingMore = [NSMutableSet new];
    [_loadingMore addObject:sh];
    SFPage *page = _page;
    __weak SFBrowseScreen *ws = self;
    sh.moreLoader(^(NSArray *items, BOOL more) {
        dispatch_async(dispatch_get_main_queue(), ^{   // never inside the focus change that asked
            if (!more) sh.moreLoader = nil;
            SFBrowseScreen *s = ws;
            if (!s) return;
            [s->_loadingMore removeObject:sh];
            if (s->_page != page) return;   // reloaded meanwhile: the new page has its own shelves
            NSMutableSet *have = [NSMutableSet new];
            for (SFItem *i in sh.items) if (i.identifier) [have addObject:i.identifier];
            NSMutableArray *add = [NSMutableArray new];
            for (SFItem *i in items) if (!i.identifier || ![have containsObject:i.identifier]) [add addObject:i];
            SFLog(@"rows: %@ +%lu%@", sh.title ?: @"-", (unsigned long)add.count, more ? @"" : @" (complete)");
            if (!add.count) return;
            sh.items = [sh.items arrayByAddingObjectsFromArray:add];
            [s setPage:page keepFocus:YES];
        });
    });
}

- (void)updateVisibleRows { [self updateVisibleRowsAhead:NO]; }
- (void)buildRowsAhead { [self updateVisibleRowsAhead:YES]; }

- (void)updateVisibleRowsAhead:(BOOL)ahead {
    CGFloat h = self.size.height, top = _scrollY - h * 0.5, bottom = _scrollY + h * 1.5;
    BOOL deferred = NO;
    for (SFRow *r in _rows) {
        BOOL vis = r.y + r.height >= top && r.y <= bottom;
        BOOL onScreen = r.y + r.height >= _scrollY && r.y <= _scrollY + h;
        if (vis && !r.layer) {
            if (onScreen || ahead) [self materializeRow:r]; else deferred = YES;
        } else if (!vis && r.layer) {
            SFNoAnimate(^{ [r.layer removeFromSuperlayer]; });
            r.layer = nil; r.strip = nil; r.tiles = nil;
        }
    }
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(buildRowsAhead) object:nil];
    if (deferred) [self performSelector:@selector(buildRowsAhead) withObject:nil afterDelay:kBuildAheadDelay];
}
@end
