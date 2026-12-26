#import "SFWebAmbient.h"
#import "SFAmbientColor.h"
#import "SFFrameSampler.h"
#import "SFWebTV.h"
#import "SFPlayerScreen.h"
#import "SFRest.h"
#import "SFRoomLight.h"
#import <IOKit/graphics/IOGraphicsLib.h>
#import <ApplicationServices/ApplicationServices.h>
#import <QuartzCore/QuartzCore.h>

static NSTimeInterval Now(void) { return CACurrentMediaTime(); }   // monotonic

static const NSTimeInterval kWait = 25;          // a quiet long poll answers after this (docs/api.md)
static const NSTimeInterval kActive = 60;        // measuring goes on this long after a client's last request
static const NSTimeInterval kMinGap = 2;         // between two generations at least (Zigbee)
static const NSTimeInterval kScreenEvery = 2;    // the display's brightness, read this often while active
static const double kVisible = 0.05;             // a picture change a viewer sees (SFAmbientDistance)
static const double kScreenVisible = 0.03;       // a change of the display's brightness that counts
static const NSTimeInterval kRoomTau = 10;       // the room's light, smoothed over about this long
static const double kRoomVisible = 0.2;          // ... and a change of a fifth of it counts
static const double kRoomVisibleMin = 3;         // ... but never less than this many lux
static const NSUInteger kMaxWaiting = 16;        // waiting clients; the oldest is answered early beyond that

// What an answer says - kept as published, compared with what is now
@interface SFAmbientSnapshot : NSObject
@property (nonatomic, copy) NSString *state;
@property (nonatomic) SFAmbientPicture picture;
@property (nonatomic, strong) NSNumber *screen;   // nil = not readable
@property (nonatomic, strong) NSNumber *room;     // lux, smoothed; nil = no sensor
@end
@implementation SFAmbientSnapshot
@end

@interface SFAmbientWaiter : NSObject
@property (nonatomic, strong) SFHTTPExchange *exchange;
@property (nonatomic) BOOL answered;
@end
@implementation SFAmbientWaiter
@end

// The display's brightness 0-1: 0 while it is off, nil when it can't be read (no backlight to ask)
static NSNumber *ScreenBrightness(void) {
    if ([SFRest screenAsleep]) return @0;
    float b = 0;
    io_service_t s = CGDisplayIOServicePort(CGMainDisplayID());
    if (!s || IODisplayGetFloatParameter(s, kNilOptions, CFSTR(kIODisplayBrightnessKey), &b) != kIOReturnSuccess || !isfinite(b)) return nil;
    return @(round(fmax(0, fmin(1, b)) * 1000) / 1000);
}

// The room's light as answered: whole lux below 100, then two significant digits (a sensor's precision)
static NSNumber *RoomRounded(NSNumber *lux) {
    if (!lux) return nil;
    double v = lux.doubleValue;
    if (v < 100) return @(round(v));
    double unit = pow(10, floor(log10(v)) - 1);
    return @(round(v / unit) * unit);
}

static NSString *AmbientState(NSDictionary *tv) {
    NSString *s = tv[@"state"];
    return [@[@"playing", @"paused", @"buffering"] containsObject:s ?: @""] ? s : @"idle";
}

@implementation SFWebAmbient {
    NSString *_launch;
    NSUInteger _n;
    NSMutableArray *_waiting;          // SFAmbientWaiter, oldest first
    SFAmbientSnapshot *_published;     // what the current generation says; nil before the first
    NSTimeInterval _publishedAt, _askedAt;
    NSString *_state;
    NSNumber *_screen;
    NSNumber *_room;                   // smoothed lux; nil = none
    NSTimeInterval _roomAt;
    SFAmbientFilter _filter;           // main thread
    BOOL _sampling, _considerPending, _pictureLogged;
    NSTimer *_screenTimer;
    dispatch_queue_t _screenQueue;
    BOOL _screenReading;
}

+ (instancetype)shared {
    static SFWebAmbient *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [SFWebAmbient new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _launch = [[[NSUUID UUID] UUIDString] substringToIndex:8].lowercaseString;
        _waiting = [NSMutableArray new];
        _state = @"idle";
        _screenQueue = dispatch_queue_create("sofa.ambient-screen", DISPATCH_QUEUE_SERIAL);
        SFAmbientFilterReset(&_filter);
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(playerChanged) name:SFPlayerStateNotification object:nil];
    }
    return self;
}

- (NSString *)generation { return [NSString stringWithFormat:@"%@-%lu", _launch, (unsigned long)_n]; }
- (BOOL)active { return _askedAt > 0 && Now() - _askedAt < kActive; }

- (SFAmbientSnapshot *)now {
    SFAmbientSnapshot *s = [SFAmbientSnapshot new];
    s.state = _state;
    s.picture = [_state isEqualToString:@"idle"] ? (SFAmbientPicture){0} : _filter.value;
    s.screen = _screen;
    s.room = _room;
    return s;
}

- (void)answer:(SFHTTPExchange *)x since:(NSString *)since {
    BOOL wasActive = [self active];
    _askedAt = Now();
    if (!wasActive) {   // measuring starts: what is now, before anyone is answered
        _screen = ScreenBrightness();
        __block NSNumber *lux;
        dispatch_sync(_screenQueue, ^{ lux = SFRoomLux(); });
        _room = lux; _roomAt = Now();   // smoothing starts from what is now
        _state = AmbientState([[SFWebTV shared] state]);
        [self startScreenTimer];
    }
    [self updateSampling];
    if (!_published) [self publish]; else if (!wasActive) [self consider];
    if (![since isEqualToString:[self generation]]) { [self reply:x]; return; }
    SFAmbientWaiter *w = [SFAmbientWaiter new];
    w.exchange = x;
    [_waiting addObject:w];
    while (_waiting.count > kMaxWaiting) { SFAmbientWaiter *old = _waiting[0]; [_waiting removeObjectAtIndex:0]; [self settle:old]; }
    __weak SFWebAmbient *ws = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kWait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SFWebAmbient *me = ws;
        if (!me || w.answered) return;
        [me->_waiting removeObjectIdenticalTo:w];
        [me settle:w];
    });
}

- (void)settle:(SFAmbientWaiter *)w {
    if (w.answered) return;
    w.answered = YES;
    [self reply:w.exchange];
}

- (void)reply:(SFHTTPExchange *)x {
    SFAmbientSnapshot *s = _published;
    SFAmbientPicture p = s.picture;
    id color = [NSNull null], luma = [NSNull null];
    if (p.valid) {
        color = @[@((int)lround(p.r * 255)), @((int)lround(p.g * 255)), @((int)lround(p.b * 255))];
        luma = @(round(p.luma * 1000) / 1000);
    }
    NSDictionary *a = @{@"gen": [self generation], @"state": s.state ?: @"idle", @"color": color, @"luma": luma,
                        @"screen": s.screen ?: [NSNull null], @"room": RoomRounded(s.room) ?: [NSNull null]};
    dispatch_async(x.queue, ^{ [x respondJSON:200 object:a]; });
}

// --- what changes

- (void)playerChanged {
    NSString *st = AmbientState([[SFWebTV shared] state]);
    if ([st isEqualToString:_state]) return;
    if ([st isEqualToString:@"idle"]) SFAmbientFilterReset(&_filter);   // the next video starts from its own picture
    _state = st;
    [self updateSampling];
    [self consider];
}

- (void)updateSampling {
    BOOL want = [self active] && [_state isEqualToString:@"playing"];
    if (want == _sampling) return;
    _sampling = want;
    if (!want) { SFFrameSamplerSetHandler(nil); SFLog(@"ambient: sampling stopped"); return; }
    _pictureLogged = NO;
    __weak SFWebAmbient *ws = self;
    SFFrameSamplerSetHandler(^(NSData *rgba) {   // the sampler's background queue: measure there
        SFAmbientPicture p = SFAmbientMeasure(rgba.bytes, SFFrameSampleWidth, SFFrameSampleHeight);
        NSTimeInterval t = Now();
        dispatch_async(dispatch_get_main_queue(), ^{ [ws picture:p at:t]; });
    });
    SFLog(@"ambient: sampling the TV's picture");
}

- (void)picture:(SFAmbientPicture)p at:(NSTimeInterval)t {
    if (!_sampling) return;
    if (!_pictureLogged && p.valid) {   // one line per sampling phase: the GPU path works, what it saw
        _pictureLogged = YES;
        SFLog(@"ambient: first picture rgb(%d,%d,%d) luma %.2f", (int)lround(p.r * 255), (int)lround(p.g * 255), (int)lround(p.b * 255), p.luma);
    }
    SFAmbientFilterFeed(&_filter, p, t);
    [self consider];
}

- (void)startScreenTimer {
    if (_screenTimer) return;
    _screenTimer = [NSTimer scheduledTimerWithTimeInterval:kScreenEvery target:self selector:@selector(screenTick) userInfo:nil repeats:YES];
    _screenTimer.tolerance = 0.5;
}

- (void)screenTick {
    if (![self active]) {   // nobody asks any more: everything stops
        [_screenTimer invalidate]; _screenTimer = nil;
        [self updateSampling];
        return;
    }
    if (_screenReading) return;
    _screenReading = YES;
    dispatch_async(_screenQueue, ^{   // IOKit, off the main thread
        NSNumber *b = ScreenBrightness(), *lux = SFRoomLux();
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_screenReading = NO;
            self->_screen = b;
            [self roomRead:lux];
            [self consider];
        });
    });
}

// An exponential mean over about kRoomTau: a lamp switched on shows within seconds, a person
// passing the sensor does not
- (void)roomRead:(NSNumber *)lux {
    NSTimeInterval now = Now(), dt = now - _roomAt;
    _roomAt = now;
    if (!lux || !_room) { _room = lux; return; }
    double a = 1 - exp(-fmax(0, dt) / kRoomTau);
    _room = @(_room.doubleValue + (lux.doubleValue - _room.doubleValue) * a);
}

- (BOOL)visiblyDifferent:(SFAmbientSnapshot *)a from:(SFAmbientSnapshot *)b {
    if (![a.state isEqualToString:b.state]) return YES;
    if (!a.screen != !b.screen) return YES;
    if (a.screen && fabs(a.screen.doubleValue - b.screen.doubleValue) >= kScreenVisible) return YES;
    if (!a.room != !b.room) return YES;
    if (a.room && fabs(a.room.doubleValue - b.room.doubleValue) >= fmax(kRoomVisibleMin, kRoomVisible * b.room.doubleValue)) return YES;
    return SFAmbientDistance(a.picture, b.picture) >= kVisible;
}

// A new generation when what is now looks different from what was said - not sooner than kMinGap after
// the last one (then at that moment, with what is now by then)
- (void)consider {
    if (!_published || _considerPending) return;
    SFAmbientSnapshot *now = [self now];
    if (![self visiblyDifferent:now from:_published]) return;
    NSTimeInterval wait = _publishedAt + kMinGap - Now();
    if (wait <= 0) { [self publish]; return; }
    _considerPending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self->_considerPending = NO;
        [self consider];
    });
}

- (void)publish {
    if (_published) _n++;
    _published = [self now];
    _publishedAt = Now();
    NSArray *all = [_waiting copy];
    [_waiting removeAllObjects];
    for (SFAmbientWaiter *w in all) [self settle:w];
}
@end
