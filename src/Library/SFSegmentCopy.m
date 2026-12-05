// SFSegmentCopy - a track whose codec the client plays: its packets as they are, only cut at the
// segment boundaries (video: at the keyframe that starts a segment) and shifted by SFSegmentOffsetUs.
// AAC in ADTS (an MPEG-TS's, packed audio's - a broadcaster's HLS) is copied too: FFmpeg's aac_adtstoasc
// makes the MP4's AudioSpecificConfig from the first header and strips the headers - copying costs
// ~0.1 % of a core where encoding took 3.4 % (40 s of Das Erste's 128 kbit/s AAC, measured 2026-12-05).
#import "SFSegmentTrack.h"
#include <libavcodec/bsf.h>

static const int64_t kSlackUs = 2000;   // timestamps of one instant may differ by rounding between tracks/index

@implementation SFAVPacket {
    AVPacket *_packet;
}
+ (instancetype)taking:(AVPacket *)packet {
    SFAVPacket *p = [SFAVPacket new];
    p->_packet = av_packet_alloc();
    av_packet_move_ref(p->_packet, packet);
    return p;
}
- (AVPacket *)packet { return _packet; }
- (void)dealloc { av_packet_free(&_packet); }
@end

@implementation SFSegmentCopy {
    int64_t _originUs;
    NSString *_url;
    enum AVMediaType _type;
    NSTimeInterval _timeout;
    SFAVInput *_in;
    SFAVPacket *_pending;    // read past the last boundary: the next segment's first packet
    int64_t _startUs, _offset, _lastDuration, _startedUs;
    BOOL _skipping, _cancelled;
    AVBSFContext *_bsf;      // ADTS -> AudioSpecificConfig (an AAC track without its config)
    AVCodecParameters *_par; // ... the track's parameters with that config
    NSMutableArray *_primed; // read (and filtered) at the start for the config: handed out first
}

- (instancetype)initWithURL:(NSString *)url type:(enum AVMediaType)type timeout:(NSTimeInterval)seconds {
    if ((self = [super init])) { _url = [url copy]; _type = type; _timeout = seconds; }
    return self;
}

@synthesize originUs = _originUs, inputs = _inputs;
- (void)dealloc { [_inputs keep:_in url:_url]; av_bsf_free(&_bsf); avcodec_parameters_free(&_par); }   // the input whole: the next job goes on with it
- (const AVCodecParameters *)parameters { return _par ?: _in.stream->codecpar; }
- (AVRational)timeBase { return _in.stream->time_base; }
- (int64_t)waitedUs { return _in.waitedUs; }
- (int64_t)startedUs { return _startedUs; }
- (void)cancel { _cancelled = YES; [_in cancel]; }

- (BOOL)startAt:(int64_t)us error:(NSString **)why {
    if (!_in && !(_in = _inputs ? [_inputs open:_url type:_type timeout:_timeout error:why]
                                 : [SFAVInput open:_url type:_type timeout:_timeout error:why])) return NO;
    if (_cancelled) [_in cancel];
    _in.originUs = _originUs;
    _offset = av_rescale_q(SFSegmentOffsetUs - _originUs, AV_TIME_BASE_Q, _in.stream->time_base);
    _pending = nil;
    _startUs = us;
    _skipping = YES;
    _startedUs = us;
    if (![_in seek:us]) { if (why) *why = @"seek failed"; return NO; }
    if (_type == AVMEDIA_TYPE_VIDEO) return [self toKeyframe:why];
    const AVCodecParameters *par = _in.stream->codecpar;
    if (par->codec_id == AV_CODEC_ID_AAC && par->extradata_size == 0 && ![self adtsToConfig:why]) return NO;
    return YES;
}

// Video: on to its first keyframe at or after the start (kept as the first packet) - where it starts
- (BOOL)toKeyframe:(NSString **)why {
    AVPacket *pkt = av_packet_alloc();
    for (;;) {
        int r = [_in read:pkt];
        if (r == AVERROR_EOF) break;
        if (r < 0) { if (why) *why = [NSString stringWithFormat:@"read: %s", av_err2str(r)]; av_packet_free(&pkt); return NO; }
        int64_t t = [self timeOf:pkt];
        if (t == AV_NOPTS_VALUE || !(pkt->flags & AV_PKT_FLAG_KEY) || t < _startUs - kSlackUs) { av_packet_unref(pkt); continue; }
        _pending = [SFAVPacket taking:pkt];
        _startedUs = MAX(t, _startUs);
        _skipping = NO;
        break;
    }
    av_packet_free(&pkt);
    return YES;
}

// An ADTS stream: the filter, and its first packet read so that the config is there before the muxer opens
// (the filter hands it out as the packet's new extradata)
- (BOOL)adtsToConfig:(NSString **)why {
    av_bsf_free(&_bsf);
    avcodec_parameters_free(&_par);
    const AVBitStreamFilter *f = av_bsf_get_by_name("aac_adtstoasc");
    if (!f || av_bsf_alloc(f, &_bsf) < 0) { if (why) *why = @"no aac_adtstoasc"; return NO; }
    avcodec_parameters_copy(_bsf->par_in, _in.stream->codecpar);
    _bsf->time_base_in = _in.stream->time_base;
    if (av_bsf_init(_bsf) < 0) { if (why) *why = @"aac_adtstoasc"; return NO; }
    _primed = [NSMutableArray new];
    AVPacket *pkt = av_packet_alloc();
    int r = [self nextPacket:pkt];
    size_t size = 0;
    const uint8_t *config = r == 0 ? av_packet_get_side_data(pkt, AV_PKT_DATA_NEW_EXTRADATA, &size) : NULL;
    if (config && size > 0 && (_par = avcodec_parameters_alloc()) && avcodec_parameters_copy(_par, _bsf->par_out) >= 0) {
        av_freep(&_par->extradata);
        if ((_par->extradata = av_mallocz(size + AV_INPUT_BUFFER_PADDING_SIZE))) { memcpy(_par->extradata, config, size); _par->extradata_size = (int)size; }
    }
    if (r == 0) { av_packet_side_data_free(&pkt->side_data, &pkt->side_data_elems); [_primed addObject:[SFAVPacket taking:pkt]]; }
    av_packet_free(&pkt);
    if (r < 0 || !_par || _par->extradata_size <= 0) {
        if (why) *why = r < 0 ? [NSString stringWithFormat:@"read: %s", av_err2str(r)] : @"AAC without ADTS headers";
        avcodec_parameters_free(&_par);
        return NO;
    }
    return YES;
}

// The source's next packet - through the filter when there is one (one packet in, one out)
- (int)nextPacket:(AVPacket *)pkt {
    if (_primed.count) { av_packet_move_ref(pkt, [_primed.firstObject packet]); [_primed removeObjectAtIndex:0]; return 0; }
    for (;;) {
        int r = [_in read:pkt];
        if (r < 0 || !_bsf) return r;
        if ((r = av_bsf_send_packet(_bsf, pkt)) < 0) { av_packet_unref(pkt); return r; }
        r = av_bsf_receive_packet(_bsf, pkt);
        if (r != AVERROR(EAGAIN)) return r;
    }
}

- (int64_t)timeOf:(AVPacket *)p { return [_in microseconds:p->pts != AV_NOPTS_VALUE ? p->pts : p->dts]; }

- (NSArray *)packetsUntil:(int64_t)endUs eof:(BOOL *)eof error:(NSString **)why {
    NSMutableArray *out = [NSMutableArray new];
    BOOL video = _type == AVMEDIA_TYPE_VIDEO;
    *eof = NO;
    AVPacket *pkt = av_packet_alloc();
    for (;;) {
        SFAVPacket *p = _pending;
        _pending = nil;
        if (!p) {
            int r = [self nextPacket:pkt];
            if (r == AVERROR_EOF) { *eof = YES; break; }
            if (r < 0) { if (why) *why = [NSString stringWithFormat:@"read: %s", av_err2str(r)]; av_packet_free(&pkt); return nil; }
            p = [SFAVPacket taking:pkt];
        }
        AVPacket *q = p.packet;
        int64_t t = [self timeOf:q], dur = [_in durationMicroseconds:q->duration];
        BOOL key = (q->flags & AV_PKT_FLAG_KEY) != 0;
        if (t == AV_NOPTS_VALUE) continue;   // no time: no place in a segment
        if (_skipping) {   // after a seek: from the keyframe at the start / the audio around it
            if (video ? !(key && t >= _startUs - kSlackUs) : t + MAX(dur, 0) <= _startUs) continue;
            _skipping = NO;
        }
        if (out.count && (video ? (key && t >= endUs - kSlackUs) : t >= endUs)) { _pending = p; break; }
        if (q->dts == AV_NOPTS_VALUE) q->dts = q->pts;
        if (q->pts == AV_NOPTS_VALUE) q->pts = q->dts;
        [out addObject:p];
    }
    av_packet_free(&pkt);
    // durations from the next packet where the container gave none; shifted onto the output timeline
    for (NSUInteger i = 0; i < out.count; i++) {
        AVPacket *q = [out[i] packet];
        AVPacket *next = i + 1 < out.count ? [out[i + 1] packet] : _pending.packet;
        if (q->duration <= 0) q->duration = next && next->dts != AV_NOPTS_VALUE && next->dts > q->dts ? next->dts - q->dts : _lastDuration;
        if (q->duration > 0) _lastDuration = q->duration;
        q->pts += _offset; q->dts += _offset;
    }
    return out;
}
@end
