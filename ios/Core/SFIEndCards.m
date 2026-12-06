#import "SFIEndCards.h"

SFIBox SFIAspectFit(double w, double h, SFIBox b) {
    if (!(w > 0 && h > 0)) { w = 16; h = 9; }
    double s = MIN(b.w / w, b.h / h);
    double fw = round(w * s), fh = round(h * s);
    return (SFIBox){b.x + round((b.w - fw) / 2), b.y + round((b.h - fh) / 2), fw, fh};
}

@implementation SFIEndCard

+ (instancetype)cardWithJSON:(id)json {
    NSDictionary *d = SFIDict(json);
    NSDictionary *kinds = @{@"video": @(SFIEndCardVideo), @"playlist": @(SFIEndCardPlaylist), @"channel": @(SFIEndCardChannel), @"follow": @(SFIEndCardFollow)};
    NSNumber *kind = SFIStr(d[@"kind"]) ? kinds[d[@"kind"]] : nil;
    SFIItem *item = [SFIItem itemWithJSON:d[@"item"]];
    NSNumber *left = SFINum(d[@"left"]), *top = SFINum(d[@"top"]), *width = SFINum(d[@"width"]), *ratio = SFINum(d[@"aspectRatio"]);
    if (!kind || !item || !left || !top || !(width.doubleValue > 0) || !(ratio.doubleValue > 0)) return nil;
    SFIEndCard *c = [self new];
    c->_kind = (SFIEndCardKind)kind.integerValue;
    c->_item = item;
    c->_title = SFIStr(d[@"title"]) ?: item.title;
    c->_img = SFIStr(d[@"img"]) ?: item.img;
    c->_left = MAX(0, MIN(1, left.doubleValue)); c->_top = MAX(0, MIN(1, top.doubleValue));
    c->_width = MIN(1, width.doubleValue); c->_aspectRatio = ratio.doubleValue;
    c->_start = MAX(0, SFINum(d[@"start"]).doubleValue);
    c->_end = MAX(0, SFINum(d[@"end"]).doubleValue);
    return c;
}

+ (NSArray *)cardsWithJSON:(id)json {
    NSMutableArray *out = [NSMutableArray array];
    for (id x in SFIArr(json)) { SFIEndCard *c = [self cardWithJSON:x]; if (c) [out addObject:c]; }
    return out;
}

- (BOOL)round { return _kind == SFIEndCardChannel || _kind == SFIEndCardFollow; }

- (BOOL)shownAt:(double)position { return position >= _start && (_end <= 0 || position < _end); }

- (SFIBox)boxIn:(SFIBox)p {
    double w = round(_width * p.w);
    double h = self.round ? w : round(w / _aspectRatio);
    return (SFIBox){p.x + round(_left * p.w), p.y + round(_top * p.h), w, h};
}

@end
