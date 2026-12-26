# Sofa's web API

The API of Sofa's clients besides the TV: the iOS app (`ios/`, docs/ios.md), which it is shaped for, and
the Android app (`android/`, docs/android.md). This page is the prose; the contract is **`api/openapi.yaml`** (OpenAPI 3.1): every route, request, answer and error
code. Answers as Sofa really gives them: `api/examples/` (recorded by `tools/test-api`, scrubbed).

## How the contract is kept

- **Change order:** the spec first, then the server (`SFWebServer+API`, `SFWebStreams`, ...), then the
  clients. Additive changes keep the API version and add a `features` entry; a breaking change is a new
  version (`/api/v2/...`) while the old one is still served for a while (`api.min`).
- **`tools/test-api`** (part of `tools/test-all`) drives a dev instance (Example app, local media, a
  throwaway certificate on loopback) through every operation - the right calls and the wrong ones that
  have a documented answer - and validates every request and answer against the spec with its own
  strict validator (`tools/lib/api/`, strict TypeScript, no packages: a YAML subset reader and a JSON
  Schema 2020-12 validator that refuses keywords it doesn't implement). During the test objects are
  **closed**: a field the spec doesn't name fails it (clients themselves ignore unknown fields). It also
  fails when an operation is never called, when an error code is missing from the spec or from
  `SFWebErrors.m`, and it checks its own validator first (`selftest.ts`). It records the answers into
  `api/examples/<operation>.<status>.json` - deterministic: git shows a diff only when the API changed.
- Coverage: every operation; the documented statuses a healthy dev instance doesn't give (server
  faults such as 500/502/503) are listed by the test.

## Versions and features

Every route is under `/api/v1/`. `GET /api/v1/hello` answers `{name, version, allowed, device | refusal,
address, api: {version, min}, features: [...]}`:
- a client built for API version N works while `api.min <= N <= api.version`; otherwise it asks the
  user to update (the app, or Sofa);
- it asks for **features**, never for Sofa's version: `error-codes`, `client-identity`, `discover`,
  `formats`, `session-formats`, `paused-streams`, `persistent-images`, `tv`, `tv-seek`, `downloads`, `status`,
  `address` (hello names where Sofa is to be used: "Moving to Sofa's own node"), `end-cards` (the play
  answer's `endCards`: "End cards"), `tv-remote` (`POST /tv/remote`: "The TV"), `ambient`
  (`GET /tv/ambient`: "The TV's picture as light").
  Unknown features are ignored.

An unknown version (`/api/v7/...`) answers 404 `unsupported_version`.

## Errors

Every error answer is `{error, code}`: `error` German, for the viewer (show it as it is); `code` a stable
machine-readable reason (`SFWebErrors.h`, the spec's `ErrorCode`) - branch on it, never on the text.
Codes are never renamed or reused; new ones may appear within a version, so an unknown code is handled
by its HTTP status. Important ones for a client: `not_allowed` (403: this device may not - show
`hello`'s `refusal`), `not_ready` (503: not yet - ask again shortly, keep the state), `page_gone` (410: load the start page again),
`stream_gone` (410: play again), `tv_busy` (409: ask, then send with `replace`), `not_seekable` (409: the TV plays live), `encoder_busy`,
`not_playable`, `drm`, `upstream` (502: the source failed - from play: an online video whose source
answers with an error, e.g. depublished; Sofa checks before handing out a stream).

## Finding Sofa

Sofa is a device of the tailnet of its own: its **own Tailscale node** (`SFTailnetNode`: Tailscale in
userspace inside Sofa, the overlay port `devel/libtailscale`), named `sofa`, tagged `tag:sofa`. It serves
the node's addresses only, on the standard ports: **443** (TLS with the certificate of the node's full
MagicDNS name - Let's Encrypt through the coordination server: trusted by every platform, no exception)
and **80** (plain HTTP: `discover`, else a redirect to https). "sofa/" in Safari is the install page. A
device needs Tailscale; the tailnet policy decides who reaches the node (the owner's devices), Sofa then
decides who may use it ("Access"). The full name:

1. **From the install page.** The page that installs the app (`https://<full name>/`) opens it with
   `sofa://connect?host=<full name>&port=<port>` (its "Sofa öffnen" button): the app keeps the host.
2. **Typing the short name** ("sofa"): `GET http://<short>/discover` (plain HTTP, tailnet only,
   `no-store`) → `{name: "Sofa", host, port, api}`. Then `https://<host>:<port>`. (A Sofa from before
   its node answers on port 7443 - the app asks there second.)

The node logs in once with an auth key (`~/.config/sofa/authkey`, `tools/sofa-node key`: not reusable,
pre-approved; the node tags itself, the user owns `tag:sofa`), deletes the file once it is in and keeps
its state in `<data>/node` (one Sofa at a time). A refused key is tried again every 5 minutes. Without a
key the node offers a login link (the log, `tools/sofa-node status`); the TV's "Sofa auf dem iPhone" says
what is missing. Nothing Sofa fetches (sources, YouTube, updates) goes through the node - it only listens.

## Moving to Sofa's own node

Before its node, Sofa answered at the Mac's own tailnet name ("imac": port 7443, and 443/80 through the
LaunchDaemon `de.sofa.ports`, `tools/standard-ports`), and app builds from then keep that host. During
the move Sofa serves both (`SFWebServer+OldAddress`, the Mac's Tailscale read-only for that address's
name and certificate):
- Until a device of the owner has reached Sofa through the node, the old address names itself (its
  `discover`, hello's `address`, the TV, the install page).
- The first allowed device that comes through the node proves that the tailnet lets the owner's devices
  in there (`web: … reached Sofa through its own node`, stored). From then on everything names the node:
  the TV ("sofa/", the QR code); at the old address `discover`, hello's `address`, the install page (308)
  and plain HTTP (308). The API keeps answering there for app builds from before the node.
- **App builds knowing `address`** connect to the address hello names and keep it once its hello says
  allowed (docs/ios.md "Connecting") - no action needed.
- **Dropping the old address**: once every device runs such a build - the log names each device still
  using the old address, at most hourly (`grep "old address" ~/Library/Logs/Sofa.log`); none for two weeks
  - delete `SFWebServer+OldAddress.m` (and its uses), `SFTailnet`'s host part, `ports/SofaPorts.c`,
  `tools/standard-ports` (after `tools/standard-ports uninstall`), and the iOS app's 7443 discover port.

## Access

No pairing, no token, no header. The tailnet knows every client: Sofa reads its node's status (one
snapshot names every device the node sees by its addresses: stable id, name, owner's login, tags, shared
in or not; until the node is in, the Mac's `tailscale status`) and admits the **untagged devices of one person** - the owner (`SFWebAccess`, `SFWebIdentity`):
- the owner is settled once and kept: the tailnet's only person when Sofa first sees the tailnet (the
  logins owning untagged devices of this tailnet - a tagged device belongs to no person, a device shared
  in from another tailnet to none of its people), or the one chosen on the TV (Einstellungen → Sofa auf
  dem iPhone → OK). Who joins the tailnet later changes nothing;
- any other device gets 403 `not_allowed` on every route but `hello`, whose `refusal` says why (German);
- **not yet known is no "no"**: while Sofa can't tell (Tailscale not answering, the first snapshot not
  taken) every route, `hello` included, answers 503 `not_ready` - the client keeps its state and asks
  again shortly, it never shows that as a refusal;
- a device is blocked by removing it from the tailnet (Tailscale's admin) - nothing to revoke at Sofa;
- a snapshot answers for 5 minutes; an address it lacks asks for a fresh one (a device that just
  joined), at most one attempt every 10 s, one at a time. Connections are accepted only from tailnet
  addresses (the node passes each connection's peer address; the old address: to the Mac's tailnet
  addresses only). The node is tagged, so it is nobody's device and no person of its own. The devices that used Sofa are listed on the TV (name, last seen).
Media (`/m/<stream>/...`) and pictures (`/img/<signature>`) are capability URLs handed out only in
allowed answers - players fetch them without any header.

What the iOS app needs: ATS passes HTTPS with a public certificate by default; `/discover` is plain
HTTP (`NSAllowsLocalNetworking` covers the tailnet's names). Background playback: `UIBackgroundModes`
`audio` + an `AVAudioSession` of category `.playback`. HTTP clients: the status long poll
(`GET /status?since=`) answers within 25 s - a read timeout of at least 40 s; segment requests of a
converted stream may wait up to 60 s.

## Playing: formats

`POST /api/v1/play {item, formats}` - `formats` lists the codecs the client decodes in fragmented MP4,
**in its order of preference** - Apple's HLS codecs `av01 hvc1 avc1 mp4a`; any other codec is refused
(400 `bad_request`). Without it: `avc1, mp4a`. The iOS app sends what it decodes in hardware, best first
(`ios/Player/SFIFormats.m`): `[av01, hvc1, avc1, mp4a]` on an iPhone with an AV1 decoder (15 Pro
and later), `[hvc1, avc1, mp4a]` before.

Sofa uses the list twice (docs/streaming.md "Formats"). Stored items: tracks the client decodes are
served as they are (copied into HLS segments), the rest is converted to H.264/AAC (the segmenter). A
single file (a mediathek's MP4, online or stored) for a client listing `av01`: its video is re-encoded
into AV1 (720p at most, the audio copied - `segmented: "libsvtav1+copy"`), and so is an HLS presentation
on demand (ORF: one variant and its audio rendition, its AAC copied - `"libsvtav1+copy"`) and a **live
channel** (Sofa's own live HLS: a sliding window, `live: true`, `"libsvtav1+copy"`; docs/streaming.md
"Lives"); else served as it is. A live channel's playlist may carry `EXT-X-DISCONTINUITY` with a new
`EXT-X-MAP` (the encoder gave way to a lower frame rate or to the channel's own H.264) - Apple's player
follows it; a client needs nothing for it. Apps with a session format of their own: **YouTube** opens the online session in the client's
codecs (`SFApp resolveForWebClient:formats:done:` → the engine's `vcodecs`/`acodecs`): AV1 or H.264 +
AAC, fragmented MP4 read by byte ranges; the biggest picture first (up to 1080p), the client's order
among equal ones. It is the same engine page, identity and pacing as every other session (NOTES.md
"YouTube client goals"): only the format of the one session differs, no extra session or client.

## Streams

The play answer's `url` is a capability URL (`/m/<stream>/...`, no header: players can't send one).
Report the player's state to `POST /stream/<stream>` (`playing/paused/buffering/ended/closed`, position,
duration): it is how the TV learns the progress, and `closed` ends the stream. Report `buffering` when
the player waits for media while it should play, and `playing` once it plays (on its `playing` event):
Sofa logs how long the viewer waited - the first picture after the play request, each stall after it.
Report `failed` with `error` (the player's own words: its error code, the HLS library's error) when the
player gives up - Sofa logs it at once, so a failure the viewer saw is in the log next to the stream's
requests; nothing is saved, the stream stays for a retry or the `closed` that follows.

A stream ends:
- when the client says `closed`;
- after **10 minutes** neither read nor reported (the client is gone: a killed app);
- **4 hours after a `paused` report** (background play, Picture in Picture, a phone put away for a
  meal or a call: a paused viewer is not gone). Why 4 h: it covers an evening's interruption, and a
  pause longer than that is a forgotten one - iOS suspends and later ends a backgrounded app without a
  word, so no client can be trusted to say `closed`. A waiting stream holds little: no conversion job
  runs (they stop after 45 s), its converted segments are dropped once it is unused past 10 minutes, and
  only its small record stays;
- when its app session ends (YouTube's engine closes a session unused for 10 minutes, as on the TV);
- when the device opens a fourth stream (its oldest ends).

**Client rule:** any 404/410 on a stream URL (or a media error after a pause) means *play the item
again* - `POST /play` with the same item, then seek to the position the player had; there is no
"resume a stream" call.

## The TV

- `POST /tv/play {item, at?, fromStart?, replace?}` opens the item in the TV's own player (resume,
  history, marks as with the remote). Another video there is replaced only with `replace` (409 `tv_busy`
  first: ask). `at` hands a playback over from the device at its position; the device's own streams of
  the item end (one player per video and person).
- `POST /tv/control {action}`: `play`, `pause`, `stop` (leaves the player as MENU does: the TV keeps
  the position) and, feature `tv-seek`, `seek` with `position` (seconds from the start, clamped short of
  the end; the player's own seek, as the remote's). Its answer's `tv` already has the new position. A
  live programme can't be sought: 409 `not_seekable`.
- `POST /tv/remote {key}` (feature `tv-remote`): a button of the TV's remote pressed on the device - `up`,
  `down`, `left`, `right`, `select` (OK), `menu`, `play` (Play/Pause), `selecthold` (OK held: options),
  `menuhold` (MENU held: the quick menu) - taken exactly as the Apple Remote's press wherever the TV is
  (pages, menus, keyboard, player; it wakes the screen and comes to the front as for the remote), and
  `volumeup` / `volumedown` (a 1/16 step with the TV's indicator; a dev instance only simulates it). The
  phone's remote (docs/ios.md "The TV") makes the TV usable without the Apple Remote.
- `GET /status?since=` answers at every change of the TV's player - play, pause, buffering, a seek, a new
  video - and at the latest after 25 s. `tv.position` is the position when the answer was made; while
  `tv.state` is `playing` it advances in real time. A client showing a moving position (a scrubber)
  counts on from the answer's arrival instead of polling faster: between answers the TV plays steadily.
- **Continuing on the other screen** (the iOS app, docs/ios.md "Continuity"): to the TV - pause here,
  `tv/play` with `at` (then this device's stream is ended); from the TV - play the status's `tv.item`
  here at its position (counted on), then `tv/control stop`: the mirror of the TV taking a video from
  the device, so one player per video and person, and the TV keeps the position in its history.

## The TV's picture as light

`GET /tv/ambient?since=` (feature `ambient`) is for a lamp behind the TV that follows the picture
(Home Assistant driving a one-zone light strip): `{gen, state, color, luma, screen, room}` - the TV
player's state (`playing`, `paused`, `buffering`, `idle`), the picture's defining colour (sRGB 0-255), its
mean brightness, the brightness of the iMac's display (0 while it is off) and the room's light in lux
(for the lamp when nothing plays), long-polled as `/status`.

- **What is measured.** Vivid areas weigh far more than grey ones, so a picture with a red coat in a
  grey street gives red, an all-grey one grey; black bars (letterbox, pillarbox, also those inside a
  broadcast) are left out of colour and brightness. The colour keeps the picture's brightness - a light
  takes its hue from `color` and its level from `luma` and `screen`.
- **The room.** `room` is the iMac's ambient light sensor in lux, converted as the sensor's driver
  itself does (`SFRoomLight`: a raw channel / 2^14, exactly the driver's own lux value - read from the
  channels, which follow the light at once, while the driver's value moves only by fifths), smoothed
  over about 10 s - a lamp switched on shows within seconds, someone passing the sensor
  does not - and answered also while idle. A new answer when it changes by about a fifth, at least 3 lux.
- **Pace.** Made for Zigbee: a new answer only at a clearly visible change and at most every 2 s.
  Small drifts are smoothed, a short cut or flash (under 3/4 s) is passed over, a real scene change
  is answered within about a second; pausing keeps the last picture's values, `idle` clears them.
- **Cost.** Sofa measures only while a client asks (until 60 s after its last request) and the TV
  plays. The picture is reduced on the GPU (to 64x36, on the video's own render thread) and read back
  asynchronously four times a second; the analysis runs on a background queue - neither the main
  thread nor the video's frames wait for it (`SFFrameSampler`, `SFAmbientColor`, `SFWebAmbient`).

## End cards

A video's creator may place elements over its last seconds (YouTube's end screen: other videos, a
playlist, channels, a subscribe button). The TV shows them over its picture (`SFPlayerScreen+Endscreen`);
the play answer carries them as `endCards` (feature `end-cards`, `SFWebEndCards`) so a client shows the
same: each with its place over the picture itself (`left`, `top`, `width` as fractions, `aspectRatio`;
`channel`/`follow` are circles), its time window (`start`, `end` in seconds; no `end`: until the video
ends) and `item` - what a tap opens, exactly as a tile's tap: a `video` item plays, a `playlist`
folder opens its page (`page`), a `channel` folder its show page (its `id`), `follow` follows or stops
(`POST /state` with `follow`; `item.following` is the state when the stream was opened). Elements no
app of this Sofa can open are left out, as on the TV. Lives have none.

## Pictures

`img`-like fields are signed paths (`/img/<HMAC>?u=...&w=`), handed out only in authenticated answers.
The signing key is persistent (`<data>/web/image.key`, mode 0600, 256 random bits; an older Sofa's
setting is migrated once): picture URLs a client cached stay valid across Sofa restarts and updates.
A 403 `bad_signature` (a different Sofa, the data folder replaced) means: reload the page.
