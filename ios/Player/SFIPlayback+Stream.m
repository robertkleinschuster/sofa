// SFIPlayback - Sofa's side of a playback: POST /play with the device's formats, the stream's start
// (Sofa's resume) or a given position, the reports to POST /stream/<id> (playing, paused, buffering,
// ended, closed, failed with the player's words), and a stream that is gone (404/410) played again and
// sought to where it was (docs/api.md "Client rule").
#import "SFIPlayback+Private.h"
#import "SFIFormats.h"

@implementation SFIPlayback (Stream)

- (void)openAt:(double)at {
    SFIAPI *api = _api;
    if (!api) { [self setFailure:@"Keine Verbindung zu Sofa."]; return; }
    _loading = YES;
    _stream = nil;
    _reported = nil;
    if (at >= 0) _resumeAt = at;
    [self update];
    NSUInteger session = _session;
    __weak SFIPlayback *me = self;
    [api post:@"play" body:@{@"item": self.item.stored ?: @{}, @"formats": SFIFormats.preferred} done:^(id json, NSError *error) {
        SFIStream *stream = error ? nil : [SFIStream streamWithJSON:json];
        SFIPlayback *s = me;
        if (!s || s->_session != session) {   // closed, handed over or another item since: not wanted
            if (stream) [api post:[@"stream/" stringByAppendingString:stream.streamID] body:@{@"state": @"closed"} done:^(id j, NSError *e) {}];
            return;
        }
        s->_loading = NO;
        if (!stream) { [s setFailure:error ? [SFIAPI messageOf:error] : @"Sofa hat keinen Stream geschickt."]; return; }
        s->_stream = stream;
        s->_played = NO;
        double from = s->_resumeAt >= 0 ? s->_resumeAt : stream.start;
        s->_resumeAt = -1;
        AVPlayerItem *pi = [AVPlayerItem playerItemWithURL:[api urlForPath:stream.url]];
        [s startItem:pi at:stream.live ? -1 : from];
    }];
}

- (void)report:(NSString *)state {
    if (!_stream || [state isEqualToString:_reported]) return;
    [self send:state error:nil];
}

- (void)reportFailure:(NSString *)error { [self send:@"failed" error:error]; }

- (void)send:(NSString *)state error:(NSString *)error {
    SFIAPI *api = _api;
    if (!_stream || !api) return;
    _reported = state;
    NSMutableDictionary *r = [@{@"state": state, @"position": @(self.position)} mutableCopy];
    if (self.duration > 0) r[@"duration"] = @(self.duration);
    if (error) r[@"error"] = error.length > 300 ? [error substringToIndex:300] : error;
    NSUInteger session = _session;
    SFIStream *stream = _stream;
    __weak SFIPlayback *me = self;
    [api post:[@"stream/" stringByAppendingString:stream.streamID] body:r done:^(id json, NSError *e) {
        SFIPlayback *s = me;
        if (!s || s->_session != session || s->_stream != stream) return;
        // the stream is gone (ended after a long pause): play again where it was, while the viewer plays
        BOOL gone = [[SFIAPI codeOf:e] isEqualToString:SFIStreamGone] || [e.userInfo[SFIErrorStatusKey] integerValue] == 404;
        if (gone && [state isEqualToString:@"playing"]) [s replay];
    }];
}

- (void)closeStream {
    if (!_stream) return;
    [self send:@"closed" error:nil];
    _stream = nil;
}

// a stream that failed after it played: play again from where it was (the stream may be gone) - once;
// a failure of that replay (or before it played) is shown
- (void)itemFailed:(NSError *)error {
    if (!self.item || _loading || self.failure || self.handedOver) return;   // handed over: its stream is gone on purpose
    if (self.offline) { [self setFailure:@"Dieses Video lässt sich nicht mehr abspielen. Lade es erneut herunter."]; return; }
    [self reportFailure:[NSString stringWithFormat:@"%@ %ld: %@", error.domain, (long)error.code, error.localizedDescription]];
    if (_played && !_replaying) { [self replay]; return; }
    [self setFailure:@"Dieses Video lässt sich auf diesem Gerät nicht abspielen."];
}

- (void)replay {
    _replaying = YES;
    double at = self.position;
    [self unobserve];   // the failed item's further failures (status, end) are the same one
    _stream = nil;      // gone: no "closed" for it
    [self openAt:self.live ? -1 : at];
}

@end
