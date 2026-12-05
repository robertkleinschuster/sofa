# Streaming to the iOS app

How Sofa plays an item on the web API's client - the iOS app (`ios/`, AVPlayer, Apple's HLS) - while
the TV plays something else. The API itself (routes, errors, stream lifetimes, the client rule
"play again on 404/410") is docs/api.md and `api/openapi.yaml`; this page is what happens behind
`POST /api/v1/play`. Designed 2026-11-25/26 for the PWA (removed 2026-12-05) and reduced to Apple's HLS
codecs since.

```
iPhone (AVPlayer)                 the iMac (Sofa.app)
┌──────────────────┐ tailnet, TLS ┌───────────────────────────────────────────────────────────┐
│ /api/v1/play     │ ───────────► │ SFWebServer :7443 ── SFWebStreams (capability /m/<id>/…)  │
│ /m/<id>/…  (HLS) │  JSON+media  │   ├─ relay of the loopback routes (SFLoopbackClient)      │
└──────────────────┘              │   │    ├─ SFMediaProxy  (mediatheks, the media store)      │
                                  │   │    └─ SFYTEngine /s/<sid>/… (the engine's Firefox page) │
                                  │   ├─ SFWebHLS: a DASH pair as HLS byte ranges             │
                                  │   └─ the segmenter (SFWebTranscode): HLS made on demand    │
                                  └───────────────────────────────────────────────────────────┘
```

Every byte goes through Sofa's own local routes - the media proxy and its store, the YouTube engine's
sessions, a download's file - never from the client to a source. The client gets a capability path
`/m/<stream>/…` (128-bit random) that serves only that stream (docs/api.md "Streams").

## Formats

Every play names the codecs the client decodes, best first (`formats`, docs/api.md "Playing: formats"):
Apple's HLS sample entries `av01 hvc1 avc1 mp4a`. The iOS app sends the ones its chip decodes in
hardware (`ios/Player/SFIFormats.m`): AV1 on A17 Pro / M3 and later, HEVC, then H.264 and AAC, which
every device has. Another codec is refused (400 `bad_request`); without a list, H.264 + AAC.

### Which codec

The viewer's line is narrow, so the video goes over it in **the most efficient codec the client decodes
and this Mac encodes**: AV1 before H.264 (`SFWebTranscode+Plan`: AV1 < HEVC ~ VP9 < H.264 in bytes for
the same picture; HEVC isn't encoded here, see "Encoders"). A source already as efficient as that, and
playable by the client, is copied; a less efficient one is encoded. So an AV1 iPhone gets AV1 from every
source on demand - YouTube's own AV1, a mediathek's H.264 file or ORF's HLS re-encoded, a stored
YouTube video's VP9 re-encoded; an iPhone without AV1 gets HEVC/H.264 as the source has it, else H.264.
Lives are the exception (below). Per source:

- **A DASH pair of fragmented MP4 in the client's codecs** (YouTube's session, below): served as an HLS
  presentation with byte ranges (`SFWebHLS`) - no conversion.
- **One MP4 file of the client's codecs** (a mediathek's, online or downloaded): served as the file
  (`kind: file`, Range) - except for a client decoding AV1: its video is **re-encoded into AV1** by the
  segmenter, the audio copied (`segmented: "libsvtav1+copy"`) - less than half the bytes over the
  viewer's line. As the file when that can't be (no AV1 encoder, another device's playback encodes).
- **An HLS presentation on demand** (ORF's, online or downloaded) for a client decoding AV1: the best
  variant up to 720 lines (the media proxy's root asked with `?height=720`; a downloaded item has its one
  variant) and its default audio rendition through the segmenter - video into AV1, audio into AAC (an
  ADTS track isn't copyable into MP4): `"libsvtav1+aac"`. Else the playlist as it is.
- **Anything else that is stored** (a downloaded YouTube video's VP9/AV1 + Opus WebM, a local MKV):
  through the **segmenter** - each track **copied** where the client decodes its codec and no more
  efficient one is to be had, else **encoded** (video by the rule above: a VP9 into AV1 for an AV1
  client, else H.264; audio AAC-LC stereo 48 kHz).
- **Lives** stay as they are (the segmenter makes VOD playlists only). DRM items are refused (403 `drm`).
- An online file whose source answers with an error (a depublished item, a failing server) is not
  handed out: 502 `upstream` (2026-12-01: a player called the dead source a format it can't play). A
  404/410 of a source's API is its answer, never covered by a stale cache (`SFNet`).

When the segmenter can't (no encoder for the client's formats, another device's playback encodes):
the app's own client format if it has one (YouTube: the online session), else 415 with `not_playable`
("Dieses Video lässt sich auf diesem Gerät nicht abspielen.") or `encoder_busy`.

## YouTube sessions

`SFApp resolveForWebClient:formats:done:` - YouTube's engine opens a session like the TV's, from the
same Firefox page, identity, BotGuard and pacing (NOTES.md "YouTube client goals") - only the format is
the client's: of its `formats`, those YouTube offers in fragmented MP4 (`SFYTWebClientCodecs`: AV1,
H.264; AAC - YouTube has no HEVC) - the biggest picture first up to 1080p (720p when the Mac runs hot),
the client's order among equal ones. Two playbacks at once are two sessions of one page (the engine keeps up to four), like two tabs of
one browser - one client, no second identity. The session's tracks are buffer of the item in the media
store; the item's own format (downloads) stays the TV's.

The tracks are byte-identical DASH files (docs/youtube-engine.md); Sofa reads their init (ftyp, moov,
sidx - only the header ranges, which the engine has after its first SABR answer) and writes an HLS
master with the audio as its own rendition and one media playlist per track whose segments are the
sidx's subsegments as byte ranges (`SFWebHLS`, codecs from the `avcC`/`av1C`/`esds` boxes). Every byte
the player reads is a Range request relayed to `/s/<sid>/video|audio`, so the media store keeps it.
The client's reports (`playing/paused/ended/closed`, position) reach the engine's view reporting
(`SFApp playback:reports:`), as youtube.com's player would report. A copy complete in the media store
plays from there through the segmenter; the online session only when that can't be.

## The TV

"Auf dem Fernseher abspielen" (`POST /api/v1/tv/play`, `SFWebTV`): the item opens in the TV's own
player through the shell's player host (`SFPlayerHost`), exactly as when chosen with the remote -
`SFPlayerScreen` resumes from the stored position (or from `at`: a playback handed over), keeps history
and marks, autoplays as always; the screen wakes as for the phone remote.
- Something else playing there (playing, paused or loading) is not replaced unasked: 409 `tv_busy`
  naming it; the client asks and sends again with `replace`. The same video already playing plays on.
  A failed or finished player is replaced without asking.
- **One player per video and person**: before the TV opens it, the device's own streams of that item
  end (`SFWebStreams endItem:device:`) - no second YouTube session for a video moved to the TV.
- Sofa's status (`SFWebStatus`, `GET /api/v1/status?since=<gen>`): one long poll for the TV's player and
  the downloads on their way. It answers at once when the client's generation is not the current one (a
  new launch has a new prefix), else on a change of the TV's player or a download (coalesced 0.25 s), at
  the latest after 25 s (3 s while a download runs).

Position reports go to the same store as the TV's (`SFStore savePosition:`, the same watched rule);
the TV's pages reload on `SFLibraryDidChangeNotification`, posted when something they list changed (the
first report, ended, closed, watched) - not on every periodic report.

## Pictures

`img` fields are signed paths `/img/<HMAC>?u=<source>&w=<px>` (`SFWebImages`): the same path the TV's
tiles load through (`SFImageCache`: its disk cache, a source's own client such as YouTube's engine, local
files, SVG, WebP), encoded at the size the client shows them (JPEG, PNG where there is transparency).
The key is persistent (`<data>/web/image.key`, 0600): picture URLs a client cached stay valid across
restarts. Handed out only in allowed answers - the route is no open proxy and reads no file it was not
given.

## The segmenter

User 2026-11-26: "das Format on the fly transkodieren" - a stored item always plays from the store.
In Sofa's process, on the FFmpeg libraries libmpv already uses (bundled in `Contents/Frameworks`;
MacPorts' FFmpeg is built with VideoToolbox, AudioToolbox, x264 and SVT-AV1; Sofa links them itself,
Makefile). Library modules:
- `SFAVInput` - one track through libavformat (a file or a local route), every blocking read bounded
  by a deadline and cancellable; `SFAVProbe` - codecs (`SFAVHLSCodec`), size, rate, duration, the
  container's keyframe index; `SFAVInputPool` - open inputs kept for the next job.
- `SFSegmentTrack` (`SFSegmentCopy`, `SFSegmentVideo`, `SFSegmentAudio`), `SFSegmentJob` - one run from
  a segment on: fragmented MP4 into memory, the init once, one fragment per segment.
- `SFWebTranscode` (+Plan: what is copied/encoded, the caps, the segments; the session: playlist,
  on-demand jobs, pacing, cache, one encoder at a time), `SFWebStreams+Transcode`.

Routes of a segmented stream: `/m/<stream>/index.m3u8` (VOD media playlist, `EXT-X-MAP` + `EXT-X-START`
at the resume position, so AVPlayer begins there instead of loading segment 0 first), `init.mp4`,
`s/<n>.m4s`.

**HLS fMP4, muxed.** One media playlist, video and audio in the same fragments. Timestamps are the
source's + 10 s (MP4 fragments carry no negative decode times; the first packets of a source may have
them - B-frames, Opus pre-skip); every fragment's `tfdt` is its first packet's (`frag_discont`, no edit
list, the muxer told not to shift), so segments of different jobs line up exactly and the init is
byte-identical across jobs (a job whose init differs fails the session - the client plays again).
HEVC is written as `hvc1` (what Apple's players read; FFmpeg's default is `hev1`).

**Timelines.** A file's timestamps are its timeline (MP4 edit lists, Opus pre-skip included). A
broadcast container's (HLS, MPEG-TS) don't start at 0 by design (ORF: 0.02 s, ffmpeg's muxer 1.4 s, a
channel's clock): there the timeline starts at the video's first timestamp (`SFAVProbe originUs`), and a
separate audio rendition - on the same clock (RFC 8216) - is placed by the same origin. FFmpeg's HLS
demuxer drops a non-video stream's packets before a seek target measured on that playlist's own
baseline (an audio rendition started 257 ms late): audio is sought 10 s earlier and cut to the exact
start by the track. A full-range source (`yuvj420p`, Tagesschau) is converted into TV range through
swscale's frame API.

**Seeking.** Nothing is made ahead of need. Encoded video has segments of a fixed number of frames (4 s:
120 at 30 fps; 4.004 s at 29.97); copied video's start at the keyframes the container names (WebM cues -
read at a first seek when they sit at the end -, an MP4's sync samples, a fragmented MP4's `sidx`), at
least 4 s apart. A cached segment is answered from memory; one at or just past the running job's front
(2 segments) waits for it; anything else starts a new job there (the old one stops): it seeks the source
to the keyframe before, decodes and drops what comes before the segment's start, encodes from exactly
there. A job makes at most 4 segments beyond the furthest one asked for, then waits; nobody asking for
45 s stops it (a later request starts one again); closing the stream stops it and drops its segments.
Segments are kept in memory (48 MB per stream, the ones furthest from the player go first); a stream
waiting paused past 10 minutes drops them. Jobs run on a thread of their own at low priority. A request
waits at most 60 s - or until the player gives it up (it closes the connection). No waiting request is
left without a job: once the running job has no one waiting in its reach, a job starts for the newest
request still waiting (2026-11-28: a player asked for a seek's segment and, a few ms later, for one
ahead of the old position; that late request's job replaced the seek's, which then waited ~30 s).

**Start time.** Every job logs its start (`transcode: job from segment N: video open .. ms, audio .. ms,
first segment .. ms later`). The probe's open inputs serve the first job, a job's inputs the next one (a
seek) - only inputs none of whose reads or seeks failed or were cut off: opening ORF's two tracks again
took ~1 s, now ~45 ms. After a seek the video's packets up to the last keyframe at or before the start are
read, not decoded. Measured 2026-11-27, first segment after the init: BR MP4 2.2 s (seek 2.6 s), ORF
~1.8-2.5 s (seek 4.2-5.5 s: the source's 5 MB segment before the target comes first, ~1.8 s). ORF's
1080p variant re-encoded into 720p at 2.06x real time with 7.5 MB segments - the 720p variant (2.65x,
5 MB) is taken instead. What remains is encoding: SVT-AV1 needs 0.2 s to start and 1.4 s for 4 s of
720p50; shorter segments would cost data (2 s: +13 %, 1 s: +40 %).

### Encoders

Measured on this Mac (i5-2500S, HD 3000; 2026-11-26/27). H.264: the GPU's VideoToolbox
(`h264_videotoolbox`, `allow_sw 0` - Apple's software path is no better than x264), then x264; AV1:
SVT-AV1 (`libsvtav1`, the only AV1 encoder). Each is tried once with a small frame when the first
conversion needs it; one that breaks in a job is struck off until Sofa restarts and the stream is
planned again with the next. Dev instances narrow the choice with `SOFA_TRANSCODE_ENCODERS=libx264|none`.

- **VideoToolbox on 10.9**: refuses frames with colour tags (-12917) - sent untagged (H.264's default
  for HD is BT.709); ignores forced keyframes but keeps its key interval exactly, so frames are made
  constant-rate (the nearest decoded frame per slot) and every segment has exactly `gop` frames; budgets
  its bit rate from timestamp 0 (a job at 40 min made a 4x first segment) - its clock starts at 0 per job;
  refuses sessions below 640 px on the longer side (-8973: x264 takes those); takes one session at a time
  - a seek's new job waits for the cancelled job's session to close (a process-wide slot, at most 15 s,
  plus a few re-tries of the open); its rate control averages over the whole run and ignores `maxrate`
  (a stored track, 6.2 Mbit/s target: ~1 Mbit/s segments, then 13, 27, 20 and 12 Mbit/s when the picture
  got busy, 5.5 Mbit/s over the first minute).
- **Speed** (VP9 1080p60 source + Opus -> AAC, real stored YouTube tracks): VideoToolbox 1080p30 1.95x
  real time with 1.2 cores busy (~0.6 of a core at playback pace), first segment 2.7 s after a seek; x264
  veryfast + zerolatency (no lookahead/B-frames; with lookahead only 1.6x) 1.9x with 3.15 cores (~1.65 at
  playback pace). VideoToolbox 1080p60 only 1.17x - too tight. Quality at ~5.5 Mbit/s 1080p30: VMAF 94.9
  VideoToolbox, 89.3 x264. Decoding the VP9 itself: ~15x real time.
- **H.264 caps** (from the real-time margin): at most 1080 lines and the pixel rate of 1080p30 - a faster
  source keeps its size and loses every second frame (1080p60 -> 1080p30, 720p60 stays); ~0.1 bit per
  pixel (1080p30 6 Mbit/s, 720p30 2.8 Mbit/s, within 1.5-8 Mbit/s); x264 constant quality (CRF 21) under
  the same ceiling. 10-bit (VP9.2 HDR) becomes 8 bit without tone mapping.
- **AV1** (20 s of Das Erste's 720p50 H.264 broadcast, 3.7 Mbit/s): preset 10 without lookahead 2.65x
  real time with every core busy, ~1.1 Mbit/s at VMAF 92.6 (preset 12: 3.0x, VMAF 92.0); 1080p50 only
  1.48x - too tight next to the TV's playback, so at most **720 lines**. Constant quality (CRF 35) under
  a ceiling of ~0.05 bit per pixel (720p50 2.3 Mbit/s), closed GOPs. FFmpeg's SVT-AV1 wrapper forces no
  keyframes, but SVT keeps its intra period exactly from a job's first frame - each job starts at a
  segment boundary, so every segment opens with a keyframe. A BR mediathek file (720p50, 3.2 Mbit/s +
  250 kbit/s AAC): 1.26 Mbit/s video at VMAF 90.6, the stream 56 % smaller, a 4 s segment in ~1.9 s.
  ORF (720p50 HLS, 4.2 Mbit/s + 192 kbit/s AAC): ~2x real time, a seek 20 minutes in delivered its first
  segment after 5.5-7.5 s. Memory: ~285 MB while it encodes.
- **HEVC** is never encoded: the HD 3000 has no HEVC encoder, x265 ultrafast managed 1080p50 at 0.71x.
- **One encoding session at a time**: a second device's play while one encodes (asked within 45 s) gets
  the app's client format or `encoder_busy`; the same device's new play takes the encoder over. Copying
  has no limit.

Not done: audio beyond stereo is downmixed; subtitles of stored items are not offered to the client.

## Tests

`tools/test-web` (in test-all) drives dev instances of the Example app with local media: the DASH pair
by byte ranges (7), the media proxy (9), the TV (12), downloads (13), and the segmenter (14-16) checked
with ffprobe - codecs, a keyframe opening every segment at its place, continuity, audio with video, a
seek's job on the source's timeline, the idle stop, one encoder at a time, the fallbacks (no encoder,
x264 only), a stored AV1 track copied for an AV1 client, AV1 re-encoding of a file and of an HLS
presentation. `tools/test-api` checks the contract, including the session's codecs following the
client's order (the Example app's client format: `SOFA_EXAMPLE_CLIENT_VIDEO/_AUDIO`, `_AV1`).
