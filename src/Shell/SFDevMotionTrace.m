#import "SFDevMotionTrace.h"
#import "SFMotionAudit.h"
#import "SFCore.h"
#import "SFTile.h"

// One layer's course: its samples, and the layer itself (held for the trace's few seconds, to name it).
@interface SFMotionTrack : NSObject
@property (nonatomic, strong) CALayer *layer;
@property (nonatomic, strong) NSMutableData *samples;   // SFMotionSample
@property (nonatomic, strong) NSArray *events;
@end
@implementation SFMotionTrack
@end

// The running trace (one at a time).
static NSMutableArray *gKeys;   // "right@102" - keys sent while it runs
static NSTimeInterval gStart;

void SFDevMotionTraceNoteKey(NSString *key) {
    if (gKeys) [gKeys addObject:[NSString stringWithFormat:@"%@@%.0f", key, ([NSDate timeIntervalSinceReferenceDate] - gStart) * 1000]];
}

// Who a layer is, for a person reading the log: the tile it belongs to, its class and name, a label's text.
static NSString *SFMotionWho(CALayer *l) {
    NSMutableString *who = [NSMutableString new];
    for (CALayer *a = l; a; a = a.superlayer) {
        if ([a isKindOfClass:[SFTileLayer class]]) { [who appendFormat:@"tile '%@' > ", ((SFTileLayer *)a).item.title ?: @"-"]; break; }
    }
    [who appendString:NSStringFromClass([l class])];
    if (l.name.length) [who appendFormat:@" %@", l.name];
    NSString *text = [l isKindOfClass:[SFLabel class]] ? ((SFLabel *)l).text : nil;
    if (text.length) [who appendFormat:@" '%@'", [text substringToIndex:MIN((NSUInteger)40, text.length)]];
    [who appendFormat:@" %.0fx%.0f", l.bounds.size.width, l.bounds.size.height];
    return who;
}

// A carrier draws nothing of its own (no picture, colour, border or shadow): only what it carries is
// seen - its own moves are not (a strip changing its coordinates at once, SFMotion rule 3).
static BOOL SFDrawsSomething(CALayer *p) {
    if (p.contents || p.borderWidth > 0 || p.shadowOpacity > 0) return YES;
    if (p.backgroundColor && CGColorGetAlpha(p.backgroundColor) > 0) return YES;
    return [p isKindOfClass:[CAShapeLayer class]] || [p isKindOfClass:[CAGradientLayer class]] || [p isKindOfClass:[CATextLayer class]];
}

// The render server crossfades this layer now: a CATransition, or a picture crossfading in (an
// animation of its contents - the presentation tree reports either end of it meanwhile).
static BOOL SFCrossfading(CALayer *model) {
    for (NSString *k in model.animationKeys) {
        CAAnimation *a = [model animationForKey:k];
        if ([a isKindOfClass:[CATransition class]]) return YES;
        if ([a isKindOfClass:[CAPropertyAnimation class]] && [((CAPropertyAnimation *)a).keyPath isEqualToString:@"contents"]) return YES;
    }
    return NO;
}

typedef struct {
    double t;
    __unsafe_unretained CALayer *rootPres;
    __unsafe_unretained NSMapTable *tracks;
    __unsafe_unretained NSHashTable *seen;
    __unsafe_unretained NSMutableSet *pictures;
} SFMotionPass;

static void SFMotionSampleTree(SFMotionPass *p, CALayer *pres, float parentAlpha, BOOL transition) {
    CALayer *model = pres.modelLayer;
    float alpha = pres.hidden ? 0 : parentAlpha * pres.opacity;
    transition = transition || (model && SFCrossfading(model));
    CGRect frame = [pres convertRect:pres.bounds toLayer:p->rootPres];
    if (model && (frame.size.width >= 12 || frame.size.height >= 12) && SFDrawsSomething(pres)) {
        SFMotionTrack *tr = [p->tracks objectForKey:model];
        if (!tr) { tr = [SFMotionTrack new]; tr.layer = model; tr.samples = [NSMutableData new]; [p->tracks setObject:tr forKey:model]; }
        id pic = pres.contents;
        if (pic) [p->pictures addObject:pic];   // held: a freed picture's address taken by the next would read as the same one
        SFMotionSample s = { p->t, alpha, frame, (__bridge const void *)pic, transition };
        [tr.samples appendBytes:&s length:sizeof s];
        [p->seen addObject:model];
    }
    for (CALayer *sub in pres.sublayers) SFMotionSampleTree(p, sub, alpha, transition);
}

void SFDevMotionTrace(CALayer *root, NSString *label, NSTimeInterval seconds) {
    if (gKeys) { SFLog(@"motion: %@ not started - a trace runs", label); return; }   // one at a time: they share the clock
    NSMapTable *tracks = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory];
    NSMutableSet *pictures = [NSMutableSet new];
    gStart = [NSDate timeIntervalSinceReferenceDate];
    gKeys = [NSMutableArray new];
    __block NSUInteger frames = 0;
    void (^finish)(void) = ^{
        for (SFMotionTrack *tr in tracks.objectEnumerator) tr.events = SFMotionAudit(tr.samples.bytes, tr.samples.length / sizeof(SFMotionSample));
        // one event seen on many layers at once (a row fading: its tiles and their parts) is one event,
        // named by the first layer it was found on that the others are not inside of
        NSMutableDictionary *where = [NSMutableDictionary new];   // event -> layers
        NSMutableArray *order = [NSMutableArray new];
        for (SFMotionTrack *tr in tracks.objectEnumerator) for (NSString *e in tr.events) {
            if (!where[e]) { where[e] = [NSMutableArray new]; [order addObject:e]; }
            [where[e] addObject:tr.layer];
        }
        NSUInteger blink = 0, flash = 0, jump = 0, lines = 0;
        for (NSString *e in order) {
            NSArray *layers = where[e];
            CALayer *top = layers.firstObject;
            for (CALayer *l in layers) for (CALayer *a = top.superlayer; a; a = a.superlayer) if (a == l) { top = l; break; }
            if ([e hasPrefix:@"blink"]) blink++; else if ([e hasPrefix:@"flash"]) flash++; else jump++;
            if (lines++ < 40) SFLog(@"motion: %@ - %@%@", e, SFMotionWho(top), layers.count > 1 ? [NSString stringWithFormat:@" (and %lu more)", (unsigned long)layers.count - 1] : @"");
        }
        SFLog(@"motion: %@ - %lu frames, %lu layers, %lu blink, %lu flash, %lu jump; keys %@", label, (unsigned long)frames,
              (unsigned long)tracks.count, (unsigned long)blink, (unsigned long)flash, (unsigned long)jump,
              gKeys.count ? [gKeys componentsJoinedByString:@" "] : @"-");
        gKeys = nil;
        [pictures removeAllObjects];
    };
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    void (^tick)(void) = ^{
        CALayer *rootPres = root.presentationLayer ?: root;
        NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
        SFMotionPass p = { [NSDate timeIntervalSinceReferenceDate] - gStart, rootPres, tracks, seen, pictures };
        SFMotionSampleTree(&p, rootPres, 1, NO);
        // a layer that left the tree shows nothing - not a blink unless it comes back (the same layer)
        for (SFMotionTrack *tr in tracks.objectEnumerator) {
            if ([seen containsObject:tr.layer]) continue;
            SFMotionSample last = ((const SFMotionSample *)tr.samples.bytes)[tr.samples.length / sizeof(SFMotionSample) - 1];
            SFMotionSample gone = { p.t, 0, last.frame, NULL, NO };
            [tr.samples appendBytes:&gone length:sizeof gone];
        }
        frames++;
        if (p.t >= seconds) { dispatch_source_cancel(timer); dispatch_source_set_event_handler(timer, ^{}); finish(); }   // an empty handler lets go of this block (10.9: NULL traps)
    };
    dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, NSEC_PER_SEC / 60, NSEC_PER_MSEC);
    dispatch_source_set_event_handler(timer, tick);
    dispatch_resume(timer);
}
