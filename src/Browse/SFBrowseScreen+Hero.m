// SFBrowseScreen - hero and backdrop: the large info area and picture of the focused item.
#import "SFBrowseScreen+Private.h"

@implementation SFBrowseScreen (Hero)

#pragma mark Hero / Backdrop

// A page without a hero: the item's TV-sized picture, else the page's own (a show's fanart); the
// tile picture stands in when the big one fails to load.
- (void)followBackdropTo:(SFItem *)it {
    [_backdrop follow:it.backdrop ?: _page.backdrop fallback:it.backdrop && it.image.length ? it.image : nil];
}

- (void)buildHero:(CGSize)size {
    SFTheme *t = self.theme;
    _hero = [CALayer layer];
    _hero.frame = CGRectMake(0, 0, size.width, U(560));
    _hero.zPosition = 20;
    _heroTitle = [SFLabel labelWithFont:[t bold:58] color:t.text];
    _heroTitle.maxLines = 2;
    _heroMeta = [SFLabel labelWithFont:[t medium:26] color:t.textDim];
    _heroPlot = [SFLabel labelWithFont:[t regular:27] color:t.textDim];
    _heroPlot.maxLines = 3;
    _heroPlot.lineSpacing = U(4);
    for (SFLabel *l in @[_heroTitle, _heroMeta, _heroPlot]) { l.shadow = !t.light; [_hero addSublayer:l]; }
    [self.layer addSublayer:_hero];
}

// The hero follows the focus once it rests a moment (kHeroSettle): fast navigation draws no text per
// step. Its text is drawn off the main thread; text, sizes and positions change together once drawn,
// in a crossfade. A slow draw (colour emoji at hero size) must not leave the last item's text up:
// past kHeroSlowDraw the old text fades out, the new one fades in when it is ready. Only the latest
// step touches the hero - an earlier one finishing late leaves it to the latest, so fast navigation
// never fades it out and in again in between.
static const NSTimeInterval kHeroSettle = 0.12, kHeroSlowDraw = 0.1;

- (void)updateHeroFor:(SFItem *)it {
    NSUInteger seq = ++_heroSeq;
    // every app's backdrop is the TV-sized version of the same picture; the tile picture stands in
    [_backdrop follow:it.backdrop ?: it.image ?: _page.backdrop fallback:it.image];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kHeroSettle * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (seq != self->_heroSeq) return;
        CGFloat w = self.size.width * (self.overlay ? 0.6 : 0.5);
        NSString *title = it.heroTitle ?: it.title ?: self->_page.title;
        NSMutableArray *meta = [NSMutableArray new];
        if (it.channel.length && ![it.channel isEqualToString:it.title]) [meta addObject:it.channel];
        // a live stream's date is when its page was set up - meaningless; its subtitle (what is on now) says more
        if (it.date && it.kind != SFItemLive) [meta addObject:SFFormatDateShort(it.date)];
        if (it.duration > 0) [meta addObject:SFFormatDuration(it.duration)];
        if (!meta.count && it.subtitle.length) [meta addObject:it.subtitle];
        if (it.heroMeta.length) { [meta removeAllObjects]; [meta addObject:it.heroMeta]; }
        // live channel with a programme: what runs now, its time, what comes next, its description
        SFBroadcast *now = it.kind == SFItemLive ? [it broadcastAt:[NSDate date]] : nil;
        NSString *plotText = it.plot;
        if (now) {
            SFBroadcast *next = [it broadcastAfter:now];
            [meta removeAllObjects];
            [meta addObject:now.title];
            [meta addObject:[NSString stringWithFormat:@"%@ – %@", SFFormatClock(now.start), SFFormatClock(now.end)]];
            if (next) [meta addObject:[@"Danach: " stringByAppendingString:next.title]];
            plotText = now.plot.length ? now.plot : now.subtitle.length ? now.subtitle : it.plot;
        }
        NSString *metaText = [meta componentsJoinedByString:@"  ·  "];
        NSString *plot = [plotText stringByReplacingOccurrencesOfString:@"\n" withString:@" "] ?: @"";
        SFLabel *tl = self->_heroTitle, *ml = self->_heroMeta, *pl = self->_heroPlot;
        SFLabelLook *titleLook = [tl lookForText:title maxLines:tl.maxLines width:w];
        SFLabelLook *metaLook = [ml lookForText:metaText maxLines:ml.maxLines width:w];
        CGFloat h1 = titleLook.size.height, h2 = metaLook.size.height;
        // fit the plot lines to the space available down to the shelves
        CGFloat y = self.overlay ? U(120) : U(190);   // overlay: no logo row above
        CGFloat avail = self->_contentTop - U(40) - (y + h1 + h2 + U(26));
        // first line incl. descender/shadow padding, each further line only its line height
        CGFloat lh = [pl heightForText:plot maxLines:1 width:w];
        CGFloat step = MAX(1, [pl heightForText:plot maxLines:2 width:w] - lh);
        NSInteger fit = avail < lh ? 0 : 1 + (NSInteger)floor((avail - lh) / step);
        NSInteger lines = MAX(0, MIN(self.heroPlotLines > 0 ? self.heroPlotLines : 3, fit));
        SFLabelLook *plotLook = [pl lookForText:plot maxLines:MAX(1, lines) width:w];
        NSString *before = [NSString stringWithFormat:@"%@|%@|%@", tl.text, ml.text, pl.text];
        NSString *after = [NSString stringWithFormat:@"%@|%@|%@", title, metaText, plot];
        BOOL changed = ![before isEqualToString:after];
        __block BOOL applied = NO;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kHeroSlowDraw * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!applied && seq == self->_heroSeq && changed) SFFadeOpacity(self->_hero, 0, SFMotionQuick);
        });
        [SFLabelLook render:@[titleLook, metaLook, plotLook] done:^{
            applied = YES;
            if (seq != self->_heroSeq) return;   // a newer step shows its own
            SFNoAnimate(^{
                [tl applyLook:titleLook];
                [ml applyLook:metaLook];
                [pl applyLook:plotLook];
                pl.hidden = lines == 0;
                tl.position = CGPointMake(U(96), y);
                ml.position = CGPointMake(U(96), y + h1 + U(10));
                pl.position = CGPointMake(U(96), y + h1 + h2 + U(26));
            });
            // faded out meanwhile (a slow draw, now or in a step before): back in; else a crossfade -
            // only when it says something new: a page rebuilt with more data keeps its hero still
            if (self->_hero.opacity < 1) SFFadeOpacity(self->_hero, 1, SFMotionFocus);
            else if (changed) {
                CATransition *tr = [CATransition animation];
                tr.type = kCATransitionFade; tr.duration = SFMotionFocus;
                tr.timingFunction = SFMotionCurve();
                [self->_hero addAnimation:tr forKey:@"crossfade"];
            }
        }];
    });
}
@end
