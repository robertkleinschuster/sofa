#import "SFLiveTranscode.h"
#import "SFLiveWindow.h"
#import "SFLivePace.h"
#import "SFSegmentJob.h"
#import "SFSegmentTrack.h"
#import "SFAVInput.h"
#import "SFCore.h"
#import "SFWebErrors.h"

// The window (docs/streaming.md "Lives"): six 4-s segments listed (24 s - RFC 8216 6.3.3 wants at least
// three target durations; a player starts three from the end), a playlist answered once three are there
static const NSUInteger kListed = 6;
static const NSUInteger kHoldBack = 3;
static const NSUInteger kAhead = 2;            // a request this far beyond the newest segment waits for it
static const NSTimeInterval kWait = 60;        // a request waits at most this long
static const NSUInteger kLogEvery = 15;        // a running job's pace in the log once a minute
// a job nobody asked anything of for this long stops (dev instances: SOFA_TRANSCODE_IDLE, as on demand)
static NSTimeInterval IdleStop(void) { return SFDevSeconds(@"SOFA_TRANSCODE_IDLE", 45); }

typedef NS_ENUM(NSInteger, SFLiveWant) { SFLiveWantPlaylist = -1, SFLiveWantFirst = -2 };

@interface SFLiveWaiter : NSObject
@property (nonatomic) NSInteger want;          // a segment, or SFLiveWant
@property (nonatomic, copy) void (^done)(NSData *data, NSInteger status);
@end
@implementation SFLiveWaiter
@end

@implementation SFLiveTranscode {
    NSArray *_renditions;              // SFSegmentPlan, best first
    NSUInteger _step;                  // the rendition now
    NSString *_stream, *_device;
    dispatch_queue_t _q;               // the session's state
    SFLiveWindow *_window;
    SFSegmentJob *_job;
    SFLivePace *_pace;
    NSMutableArray *_waiters;
    int64_t _endUs;                    // where the last segment made ends (µs of the timeline)
    NSInteger _nextStep;               // >= 0: the running job gives way to this rendition when it ends
    NSString *_failed;
    BOOL _closed, _encoding;
    BOOL _idle, _again;                // the job stops for want of requests; asked again meanwhile
    volatile NSTimeInterval _lastUsed; // the last request (read by the job's thread and the encoder slot)
}

+ (instancetype)sessionWithRenditions:(NSArray *)renditions stream:(NSString *)streamID device:(NSString *)device
                                error:(NSString **)why {
    if (!renditions.count) return nil;
    SFLiveTranscode *s = [SFLiveTranscode new];
    s->_renditions = [renditions copy]; s->_stream = [streamID copy]; s->_device = [device copy];
    s->_window = [[SFLiveWindow alloc] initWithListed:kListed target:[renditions.firstObject segment]];
    if ([renditions.firstObject videoMode] != SFSegmentModeEncode) return s;
    if (![SFEncoderSlot take:s why:why]) return nil;   // one encoding session at a time
    s->_encoding = YES;
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _q = dispatch_queue_create("sofa.live", DISPATCH_QUEUE_SERIAL);
        _waiters = [NSMutableArray new];
        _nextStep = -1;
        _lastUsed = [NSDate timeIntervalSinceReferenceDate];
    }
    return self;
}

- (NSString *)holderDevice { return _device; }
- (NSString *)holderStream { return _stream; }
// (read without the queue: a stale answer only delays a refusal by one check)
- (BOOL)isIdle { return _closed || !_encoding || [NSDate timeIntervalSinceReferenceDate] - _lastUsed > IdleStop(); }
- (NSString *)sid { return [_stream substringToIndex:6]; }

+ (NSString *)modeOf:(SFSegmentPlan *)p {
    NSString *v = p.videoMode == SFSegmentModeCopy ? @"copy" : p.encoder;
    NSString *a = p.audioMode == SFSegmentModeCopy ? @"copy" : p.audioMode == SFSegmentModeEncode ? @"aac" : @"none";
    return [NSString stringWithFormat:@"%@+%@", v, a];
}

- (NSString *)mode {
    __block NSUInteger step;
    dispatch_sync(_q, ^{ step = self->_step; });
    return [SFLiveTranscode modeOf:_renditions[step]];
}

#pragma mark Requests

- (void)startWithDone:(void (^)(NSString *))done {
    dispatch_async(_q, ^{
        [self startJobFrom:0];
        [self wait:SFLiveWantFirst done:^(NSData *data, NSInteger status) {
            NSString *failure = data ? nil : self->_failed ?: [NSString stringWithFormat:@"no first segment (%ld)", (long)status];
            SFMain(^{ done(failure); });
        }];
    });
}

- (void)servePlaylist:(SFHTTPExchange *)x {
    dispatch_async(_q, ^{
        [self used];
        void (^respond)(NSData *, NSInteger) = [self responder:x type:@"application/vnd.apple.mpegurl"];
        [self wait:SFLiveWantPlaylist done:^(NSData *data, NSInteger status) {
            // the time is up before three segments: what there is (a player waits less well than a playlist)
            NSString *p = data || status == 504 ? self->_window.playlist : nil;
            if (p) respond([p dataUsingEncoding:NSUTF8StringEncoding], 200); else respond(nil, status);
        }];
    });
}

- (void)serveInit:(NSUInteger)k to:(SFHTTPExchange *)x {
    dispatch_async(_q, ^{
        [self used];
        NSData *d = self->_closed ? nil : [self->_window mapSection:k];
        [self responder:x type:@"video/mp4"](d, self->_closed ? 410 : 404);
    });
}

- (void)serveSegment:(NSUInteger)n to:(SFHTTPExchange *)x {
    dispatch_async(_q, ^{
        [self used];
        void (^respond)(NSData *, NSInteger) = [self responder:x type:@"video/mp4"];
        if ([self->_window isGone:n] || n >= self->_window.nextNumber + kAhead) { respond(nil, self->_closed ? 410 : 404); return; }
        SFLiveWaiter *w = [self wait:(NSInteger)n done:respond];
        if (!w) return;
        __weak SFLiveTranscode *weakSelf = self;
        dispatch_queue_t q = self->_q;
        x.onClose = ^{ dispatch_async(q, ^{ [weakSelf drop:w]; }); };   // the player gave it up
    });
}

// On _q: a request - the job runs again if it stopped while nobody asked (idle): at once, or as soon as
// the stopping one has ended (its inputs closed)
- (void)used {
    _lastUsed = [NSDate timeIntervalSinceReferenceDate];
    if (_closed || _failed || _window.ended || _nextStep >= 0 || _again || (_job && !_idle)) return;
    SFLog(@"live: stream %@ asked again - its job runs from the live end", [self sid]);
    if (_job) _again = YES; else [self startJobFrom:_endUs];
}

- (void (^)(NSData *, NSInteger))responder:(SFHTTPExchange *)x type:(NSString *)type {
    return ^(NSData *data, NSInteger status) {
        dispatch_async(x.queue, ^{
            if (data) [x respond:200 type:type body:data];
            else [x respondJSON:status object:status == 410 ? SFWebError(SFWebErrStreamGone, @"Diese Wiedergabe ist beendet.")
                                         : status == 504 ? SFWebError(SFWebErrTimeout, @"Dieser Abschnitt ist noch nicht fertig.")
                                         : status == 404 ? SFWebError(SFWebErrNotFound, @"Diesen Abschnitt gibt es nicht.")
                                         : SFWebError(SFWebErrUpstream, @"Dieser Abschnitt ist nicht verfügbar.")];
        });
    };
}

// On _q: what a waiter wants, if it is there (nil: not yet)
- (NSData *)have:(NSInteger)want {
    if (want == SFLiveWantPlaylist) return _window.listedCount >= kHoldBack || (_window.ended && _window.listedCount) ? [NSData data] : nil;
    if (want == SFLiveWantFirst) return _window.nextNumber ? [NSData data] : nil;
    return [_window segment:(NSUInteger)want];
}

// On _q: answered at once from what is there (nil), else when the job delivers it (or ends, or the time is up)
- (SFLiveWaiter *)wait:(NSInteger)want done:(void (^)(NSData *, NSInteger))done {
    NSData *have = [self have:want];
    if (have) { done(have, 200); return nil; }
    if (_closed) { done(nil, 410); return nil; }
    if (_failed) { done(nil, 503); return nil; }
    if (_window.ended) { done(nil, 404); return nil; }
    SFLiveWaiter *w = [SFLiveWaiter new];
    w.want = want; w.done = done;
    [_waiters addObject:w];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kWait * NSEC_PER_SEC)), _q, ^{
        if (![self->_waiters containsObject:w]) return;
        [self->_waiters removeObject:w];
        SFLog(@"live: stream %@ - %@ not ready in %.0f s", [self sid], want >= 0 ? [NSString stringWithFormat:@"segment %ld", (long)want] : @"the playlist", kWait);
        w.done(nil, 504);
    });
    return w;
}

- (void)drop:(SFLiveWaiter *)w { [_waiters removeObject:w]; }

// On _q: every waiter whose want is there now; all of them with `status` when nothing more will come
- (void)answerWaiters:(NSInteger)status {
    for (SFLiveWaiter *w in [_waiters copy]) {
        NSData *d = [self have:w.want];
        if (!d && !status) continue;
        [_waiters removeObject:w];
        w.done(d, d ? 200 : status);
    }
}

#pragma mark The job

// On _q: the current rendition's job from `fromUs` on (µs of the timeline; where its source begins, if later)
- (void)startJobFrom:(int64_t)fromUs {
    SFSegmentPlan *plan = _renditions[_step];
    _idle = _again = NO;
    SFSegmentJob *job = [[SFSegmentJob alloc] initWithPlan:plan liveFrom:fromUs number:_window.nextNumber];
    _job = job;
    _pace = [[SFLivePace alloc] initWithSegment:plan.segment];
    __weak SFLiveTranscode *weakSelf = self;
    __weak SFSegmentJob *weakJob = job;
    dispatch_queue_t q = _q;
    job.onInit = ^(NSData *init) { dispatch_sync(q, ^{ [weakSelf job:weakJob madeInit:init]; }); };
    job.onSegment = ^BOOL(NSUInteger n, NSData *data) {
        __block BOOL goOn = NO;
        dispatch_sync(q, ^{ goOn = [weakSelf job:weakJob made:data]; });
        return goOn;
    };
    job.onEnd = ^(NSString *failure) { dispatch_async(q, ^{ [weakSelf job:weakJob ended:failure]; }); };
    SFLog(@"live: stream %@ job from segment %lu at %.1f s (%@)", [self sid], (unsigned long)_window.nextNumber, fromUs / 1e6,
          [SFLiveTranscode modeOf:plan]);
    [job start];
}

- (void)job:(SFSegmentJob *)job madeInit:(NSData *)init {
    if (!job || job != _job || _closed) return;
    [_window addInit:init];   // a new rendition (or a new job): its segments open with a discontinuity
}

// On _q (the job's thread waits): the segment into the window; whether the job goes on
- (BOOL)job:(SFSegmentJob *)job made:(NSData *)data {
    if (!job || job != _job || _closed) return NO;
    [_window addSegment:data seconds:job.madeSeconds];
    _endUs = job.madeEndUs;
    BOOL behind = [_pace madeSeconds:job.madeSeconds cost:job.madeCost];
    NSUInteger made = job.next - job.first;
    if (made == 1 || made % kLogEvery == 0 || behind)
        SFLog(@"live: stream %@ segment %lu: %.2f s made in %.2f s of work (%.2fx real time), %.1f s behind", [self sid],
              (unsigned long)(_window.nextNumber - 1), job.madeSeconds, job.madeCost, _pace.speed, _pace.behind);
    [self answerWaiters:0];
    if ([NSDate timeIntervalSinceReferenceDate] - _lastUsed > IdleStop()) {
        SFLog(@"live: stream %@ idle - its job stops at segment %lu", [self sid], (unsigned long)_window.nextNumber);
        _idle = YES;
        return NO;
    }
    if (behind && _step + 1 < _renditions.count) {
        _nextStep = (NSInteger)_step + 1;
        SFLog(@"live: stream %@ - %@ falls behind real time (%.1f s): %@ takes over", [self sid],
              [SFLiveTranscode modeOf:_renditions[_step]], _pace.behind, [SFLiveTranscode modeOf:_renditions[(NSUInteger)_nextStep]]);
        return NO;
    }
    return YES;
}

- (void)job:(SFSegmentJob *)job ended:(NSString *)failure {
    if (_closed) {   // what its tracks left there goes too
        if (job == _job || !_job) SFLog(@"live: stream %@ - its job ended (closed)", [self sid]);
        for (SFSegmentPlan *p in _renditions) [p.inputs drain];
        return;
    }
    if (!job || job != _job) return;
    _job = nil;
    SFSegmentPlan *plan = _renditions[_step];
    if (job.finished && !failure) {   // the source ended (an event's stream)
        SFLog(@"live: stream %@ - the source ended", [self sid]);
        _window.ended = YES;
        [self answerWaiters:404];
        return;
    }
    if (failure) {
        SFLog(@"live: stream %@ job failed: %@", [self sid], failure);
        if (plan.videoMode == SFSegmentModeEncode && ([failure rangeOfString:@"encode"].location != NSNotFound || [failure rangeOfString:plan.encoder].location != NSNotFound))
            [SFSegmentVideo encoderFailed:plan.encoder];
        [plan.inputs drain];
        if (_step + 1 >= _renditions.count || !_window.nextNumber) {   // nothing left to try (or it never started: the source as it is)
            _failed = failure;
            [self answerWaiters:503];
            return;
        }
        _nextStep = (NSInteger)_step + 1;
    }
    if (_nextStep >= 0) {   // the next rendition goes on where this one ended (its inputs, as they are)
        _step = (NSUInteger)_nextStep;
        _nextStep = -1;
        if (_encoding && [_renditions[_step] videoMode] != SFSegmentModeEncode) { _encoding = NO; [SFEncoderSlot leave:self]; }
        [self startJobFrom:_endUs];
        return;
    }
    // stopped while idle: its inputs would be stale; the next request starts it again from the live end
    [plan.inputs drain];
    _idle = NO;
    if (_again) [self startJobFrom:_endUs];
}

- (void)dropSegments {
    dispatch_async(_q, ^{
        if (self->_closed || self->_job) return;
        SFLog(@"live: stream %@ waits - its %.1f MB of segments dropped", [self sid], self->_window.bytes / 1e6);
        [self->_window dropSegments];
    });
}

- (void)close {
    dispatch_async(_q, ^{
        if (self->_closed) return;
        self->_closed = YES;
        [self->_job cancel];
        self->_job = nil;
        for (SFSegmentPlan *p in self->_renditions) [p.inputs drain];
        [self->_window dropSegments];
        [self answerWaiters:410];
    });
    _encoding = NO;
    [SFEncoderSlot leave:self];
}
@end
