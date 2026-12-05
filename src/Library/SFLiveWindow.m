#import "SFLiveWindow.h"

@interface SFLiveSegment : NSObject
@property (nonatomic, strong) NSData *data;
@property (nonatomic) double seconds;
@property (nonatomic) NSUInteger number, map;   // map: its init section
@property (nonatomic) BOOL discontinuity;   // its rendition differs from the one before it
@end
@implementation SFLiveSegment
@end

@implementation SFLiveWindow {
    NSUInteger _listed, _kept, _discontinuitiesGone;
    double _target;
    NSMutableArray *_segments;        // SFLiveSegment, ascending, the kept ones
    NSMutableDictionary *_inits;      // number -> NSData
    NSUInteger _nextInit;
    NSInteger _lastInit;              // the init of the last segment added (-1: none yet)
}

- (instancetype)initWithListed:(NSUInteger)listed target:(double)target {
    if ((self = [super init])) {
        _listed = MAX(1, listed);
        // RFC 8216 6.2.2: a segment taken off the playlist stays available for its own length plus the
        // longest playlist that listed it - the listed ones, and as many again (and one) behind them
        _kept = _listed * 2 + 1;
        _target = MAX(1, target);
        _segments = [NSMutableArray new];
        _inits = [NSMutableDictionary new];
        _lastInit = -1;
    }
    return self;
}

- (NSUInteger)addInit:(NSData *)init {
    NSUInteger k = _nextInit++;
    _inits[@(k)] = init ?: [NSData data];
    return k;
}

- (void)addSegment:(NSData *)data seconds:(double)seconds {
    SFLiveSegment *s = [SFLiveSegment new];
    s.data = data ?: [NSData data]; s.seconds = MAX(seconds, 0.001); s.number = _nextNumber++;
    s.map = _nextInit ? _nextInit - 1 : 0;
    s.discontinuity = _lastInit >= 0 && _lastInit != (NSInteger)s.map;
    _lastInit = (NSInteger)s.map;
    [_segments addObject:s];
    // the target never shrinks (RFC 8216 4.3.3.1: every EXTINF rounded is at most it)
    _target = MAX(_target, round(s.seconds));
    while (_segments.count > _kept) {
        if ([_segments.firstObject discontinuity]) _discontinuitiesGone++;
        [_segments removeObjectAtIndex:0];
    }
    NSMutableSet *used = [NSMutableSet setWithObject:@(_nextInit ? _nextInit - 1 : 0)];
    for (SFLiveSegment *k in _segments) [used addObject:@(k.map)];
    for (NSNumber *k in _inits.allKeys) if (![used containsObject:k]) [_inits removeObjectForKey:k];
}

- (void)dropSegments {
    for (SFLiveSegment *s in _segments) if (s.discontinuity) _discontinuitiesGone++;
    [_segments removeAllObjects];
    for (NSNumber *k in _inits.allKeys) if (k.unsignedIntegerValue + 1 != _nextInit) [_inits removeObjectForKey:k];
}

- (NSArray *)listedSegments {
    NSUInteger n = MIN(_listed, _segments.count);
    return [_segments subarrayWithRange:NSMakeRange(_segments.count - n, n)];
}

- (NSUInteger)listedCount { return MIN(_listed, _segments.count); }

- (SFLiveSegment *)find:(NSUInteger)n {
    SFLiveSegment *first = _segments.firstObject;
    if (!first || n < first.number || n >= _nextNumber) return nil;
    return _segments[n - first.number];
}

- (NSData *)segment:(NSUInteger)n { return [self find:n].data; }
- (BOOL)isGone:(NSUInteger)n { return n < _nextNumber && ![self find:n]; }
- (NSData *)mapSection:(NSUInteger)k { return _inits[@(k)]; }

- (NSUInteger)bytes {
    NSUInteger b = 0;
    for (SFLiveSegment *s in _segments) b += s.data.length;
    for (NSData *d in _inits.allValues) b += d.length;
    return b;
}

- (NSString *)playlist {
    NSArray *list = [self listedSegments];
    SFLiveSegment *first = list.firstObject;
    if (!first) return nil;
    // discontinuities before the first listed segment (RFC 8216 4.3.3.3; a tag of its own stays with it)
    NSUInteger before = _discontinuitiesGone;
    for (SFLiveSegment *s in _segments) { if (s == first) break; if (s.discontinuity) before++; }
    NSMutableString *p = [NSMutableString stringWithFormat:@"#EXTM3U\n#EXT-X-VERSION:7\n#EXT-X-TARGETDURATION:%d\n"
                          "#EXT-X-MEDIA-SEQUENCE:%lu\n#EXT-X-DISCONTINUITY-SEQUENCE:%lu\n#EXT-X-INDEPENDENT-SEGMENTS\n",
                          (int)_target, (unsigned long)first.number, (unsigned long)before];
    NSInteger init = -1;
    for (SFLiveSegment *s in list) {
        if (s.discontinuity) [p appendString:@"#EXT-X-DISCONTINUITY\n"];
        if ((NSInteger)s.map != init) { [p appendFormat:@"#EXT-X-MAP:URI=\"init/%lu.mp4\"\n", (unsigned long)s.map]; init = (NSInteger)s.map; }
        [p appendFormat:@"#EXTINF:%.3f,\ns/%lu.m4s\n", s.seconds, (unsigned long)s.number];
    }
    if (_ended) [p appendString:@"#EXT-X-ENDLIST\n"];
    return p;
}
@end
