#import "SFMPVCore.h"
#import "SFModel.h"
#import "SFSettings.h"

// The core: created, configured and initialized off the main thread - mpv_create/mpv_initialize
// took ~220 ms of main-thread time per player open (hitch monitor 2026-11-08, once the first
// frame's render had left the main thread). NULL if mpv cannot start.
mpv_handle *SFMPVCreateCore(void) {
    mpv_handle *mpv = mpv_create();
    if (!mpv) return NULL;
    const char *opts[][2] = {
        {"vo", "libmpv"}, {"hwdec", "no"},   // videotoolbox hwaccel fails on 10.9 (measured 2026-11-04)
        {"ao", "coreaudio"}, {"audio-client-name", "Sofa"},   // (dev tests: SOFA_AUDIO_OUT, below)
        {"ytdl", "no"}, {"input-default-bindings", "no"}, {"input-vo-keyboard", "no"}, {"osc", "no"},
        {"terminal", "no"}, {"msg-level", "all=warn"}, {"keep-open", "yes"}, {"idle", "yes"},
        // cache-secs must be explicit: cache=yes otherwise overrides the readahead limit.
        // Earlier media is in the persistent store; keep no second backwards packet cache in RAM.
        {"cache", "yes"}, {"cache-secs", "30"}, {"demuxer-max-bytes", "200MiB"},
        {"demuxer-readahead-secs", "30"}, {"demuxer-max-back-bytes", "0"},
        {"network-timeout", "20"}, {"hr-seek", "yes"}, {"sub-auto", "no"}, {"sid", "no"},
        // the start time from the first cluster: a WebM start at the resume position made mpv read
        // media at 0 first - on a streamed track a whole fetch (5-6 s each for video and audio,
        // 2026-11-07); YouTube's and the media libraries' files start at 0
        {"demuxer-mkv-probe-start-time", "no"},
        // nor the first video packets (still-image check): with the engine serving the first
        // Cluster ID, opening reads nothing past the headers - option of our mpv overlay port
        // (patch-mkv-probe-image.diff); the start point's media is all a resumed start fetches
        {"demuxer-mkv-probe-image", "no"},
    };
    for (size_t i = 0; i < sizeof opts / sizeof opts[0]; i++) mpv_set_option_string(mpv, opts[i][0], opts[i][1]);
    // dev test instances: no audio device (tools/lib/dev-instance.sh sets "null" - mpv's output
    // that keeps the clock in real time); the real app always plays on the system's output
    const char *ao = SFDevMode ? getenv("SOFA_AUDIO_OUT") : NULL;
    if (ao && *ao) mpv_set_option_string(mpv, "ao", ao);
    // Deliberately without TLS certificate verification (ffmpeg default tls_verify=0, user decision
    // 2026-11-04): pure media data, an outdated CA bundle on the frozen 10.9 must never break
    // playback. Code (updater) is still loaded with verification.
    int r = mpv_initialize(mpv);
    if (r < 0) { SFLog(@"mpv: init: %s", mpv_error_string(r)); mpv_terminate_destroy(mpv); return NULL; }
    mpv_observe_property(mpv, kPropTime, "time-pos", MPV_FORMAT_DOUBLE);
    mpv_observe_property(mpv, kPropDuration, "duration", MPV_FORMAT_DOUBLE);
    mpv_observe_property(mpv, kPropPause, "pause", MPV_FORMAT_FLAG);
    mpv_observe_property(mpv, kPropCacheWait, "paused-for-cache", MPV_FORMAT_FLAG);
    mpv_observe_property(mpv, kPropEOF, "eof-reached", MPV_FORMAT_FLAG);
    mpv_observe_property(mpv, kPropCacheTime, "demuxer-cache-time", MPV_FORMAT_DOUBLE);
    mpv_observe_property(mpv, kPropTracks, "track-list", MPV_FORMAT_NODE);
    mpv_observe_property(mpv, kPropVOConfigured, "vo-configured", MPV_FORMAT_FLAG);
    mpv_observe_property(mpv, kPropWidth, "dwidth", MPV_FORMAT_INT64);
    mpv_observe_property(mpv, kPropHeight, "dheight", MPV_FORMAT_INT64);
    // mpvDebugDemux (diagnosis switch, SFSettings.h): what the demuxers read and why, into the log
    BOOL demuxDebug = SFDiagnosisEnabled(@"mpvDebugDemux");
    if (demuxDebug) mpv_set_option_string(mpv, "msg-level", "all=warn,demux=debug,mkv=debug,cplayer=v,stream=v");
    mpv_request_log_messages(mpv, demuxDebug ? "debug" : "warn");   // mpv warnings/errors into the Sofa log
    return mpv;
}
