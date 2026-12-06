#import "SFWebEndCards.h"
#import "SFApp.h"
#import "SFJSON.h"
#import "SFWebItems.h"
#import "SFWebImages.h"

// the kinds of SFApp.h "endCards" (the TV's SFEndTile names them alike)
static NSString *const kVideo = @"video", *const kPlaylist = @"playlist", *const kChannel = @"channel", *const kFollow = @"follow";

static double Number(id v) { return [num(v) doubleValue]; }
static double Fraction(id v) { return MAX(0, MIN(1, Number(v))); }

@implementation SFWebEndCards

// what a tap on the element opens, as an item: nil when the client could not act on it
+ (SFItem *)targetOf:(NSString *)kind ref:(NSString *)ref title:(NSString *)title image:(NSString *)image {
    Class<SFApp> app = [SFAppRegistry appForRef:ref];
    if (!app) return nil;
    if ([kind isEqualToString:kVideo])
        return [app respondsToSelector:@selector(itemForRef:title:image:)] ? [app itemForRef:ref title:title image:image] : nil;
    SFItem *folder = [SFItem new];
    folder.kind = SFItemFolder;
    folder.identifier = ref;
    folder.title = title;
    folder.image = image;
    folder.source = [app appIdentifier];
    folder.themeName = folder.source;
    if ([kind isEqualToString:kPlaylist]) {
        if (![app respondsToSelector:@selector(listLoader:title:)]) return nil;
        folder.pageLoader = [app listLoader:ref title:title ?: @"Playlist"];
        return folder.pageLoader ? folder : nil;
    }
    if (([kind isEqualToString:kChannel] || [kind isEqualToString:kFollow]) && [SFAppRegistry isShowRef:ref]) {
        folder.style = SFTileStyleCircle;
        return folder;
    }
    return nil;
}

+ (NSArray *)cardsFrom:(id)endCards {
    if (![endCards isKindOfClass:[NSArray class]]) return nil;
    NSMutableArray *out = [NSMutableArray new];
    for (NSDictionary *e in endCards) {
        if (![e isKindOfClass:[NSDictionary class]]) continue;
        NSString *kind = str(e[@"kind"]), *ref = str(e[@"ref"]), *title = str(e[@"title"]), *image = str(e[@"image"]);
        double width = Number(e[@"width"]), ratio = Number(e[@"aspectRatio"]);
        if (!kind || !ref || !(width > 0.01) || !(ratio > 0.05)) continue;   // as the TV: no size, no tile
        SFItem *target = [self targetOf:kind ref:ref title:title image:image];
        NSDictionary *item = target ? [SFWebItems item:target] : nil;
        if (!item) continue;
        NSMutableDictionary *c = [@{@"kind": kind, @"item": item, @"left": @(Fraction(e[@"left"])), @"top": @(Fraction(e[@"top"])),
                                    @"width": @(MIN(1, width)), @"aspectRatio": @(ratio), @"start": @(MAX(0, Number(e[@"startMs"]) / 1000))} mutableCopy];
        double end = Number(e[@"endMs"]) / 1000;
        if (end > 0) c[@"end"] = @(end);
        if (title.length) c[@"title"] = title;
        NSString *img = [SFWebImages pathFor:image];
        if (img) c[@"img"] = img;
        [out addObject:c];
    }
    return out.count ? out : nil;
}

@end
