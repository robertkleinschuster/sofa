# YouTube engine in Firefox — target design (2026-11-06)

Replaces the Node sidecar (`docs/sofa-yt.md`). Goals and the decision: NOTES.md "YouTube client
goals" and "Architecture rule" (built as if from scratch). In short: every request to YouTube comes
from one real browser; Sofa needs two runtimes, itself and Firefox. Node is only used at build time.

## Processes

```
Sofa.app (ObjC)                                      Xvfb (own display, 1920x1080, -terminate)
├─ UI, library, downloads, follows                   └─ Firefox 153 ESR (firefox-x11), engine profile,
├─ SFYTEngine: lifecycle + API (main thread)              started as a user starts it (no remote agent)
│   ├─ SFYTBrowser: Xvfb + Firefox, profile setup        └─ one tab on https://www.youtube.com/
│   ├─ SFYTChannel: WebSocket /engine/ws  ◄─────────────     extension youtube-engine@sofa:
│   └─ +Media: /s/<sid>/... for mpv                      bridge.js ↔ page.js (the engine:
├─ SFLocalHTTP: loopback server (127.0.0.1, free port)       youtubei.js web build, SABR, BotGuard in the
├─ libmpv                                                    real DOM, sessions, pacing)
└─ SFYTBreaker: the bot-check pause file (written on the engine's `block` events)
```

- **Firefox is the identity.** Its own user agent, TLS (NSS), HTTP/2/3 and cookies; the profile
  keeps them (`<Application Support>/Sofa/youtube-engine/profile`; dev instances have their own).
  No header, cookie or TLS emulation is left.
- **The page is a real youtube.com document**, the engine runs in it (same-origin requests, like
  YouTube's own player). The extension injects it - not WebDriver: YouTube refuses a browser under
  remote control (measured below).
- **Sofa owns the local plumbing.** mpv reads `http://127.0.0.1:<port>/s/<sid>/<track>`
  from Sofa's loopback server, which pulls the bytes from the page (`read`, 1 MB pieces, as the
  reader consumes them; a reader that goes away stops the reading).
- **Lifecycle.** Started early by the real app (dev instances on first use, never with
  `SOFA_OFFLINE`). Ready = the youtube.com page reported `ready`, its ytcfg is there
  (`health().onYouTube`) and `start()` answered; then waiting calls go out. A page reload or a
  browser exit loses every session (`SFYTEngineSessionsLostNotification`: the player reopens);
  failed runs restart after a backoff (5 s doubling to 10 min; reset after 5 min of healthy run).
- **Hand-over across Sofa restarts.** An update (`_exit` after the save) or a crash leaves the
  browser running: the next Sofa takes it over (`profile-processes.json`: Firefox and Xvfb alive by
  name, the installed extension this build's on the same channel) and asks the loaded page
  `health` + `start` (409 = already started) - the same document, no new BotGuard attestation, no
  youtube.com load. The extension's bridge finds the new Sofa by itself (same port and token,
  reconnecting every <= 2 s). A changed extension build is not taken over (Firefox would update it
  into the loaded page: two engines) - that start ends the old browser and starts anew. Sessions of
  the earlier Sofa are not carried over (its player reopens after the update anyway).
- **No orphans.** Sofa ends browser and display when it quits (`SFApp` `stop`). However else it
  ends (crash, kill -9, the update's `_exit`), a watcher (`SFYTWatcher`: `/bin/sh` reading a pipe
  only Sofa holds) sees the pipe close and ends them after the hand-over grace (3 min; at once in
  dev instances and tests, which never take a browser over) unless the next Sofa ended the watcher
  first; it kills a pid only while it still runs that executable. Xvfb also ends with its last
  client (`-terminate`), and a launch that does not take over ends whatever
  `profile-processes.json` records and still runs (checked by name). Firefox can't watch for
  itself while it hangs; the kernel's pipe close needs nothing from it.
  Children are spawned with a clean signal mask (a GCD thread's blocked mask made them ignore
  SIGTERM).

## Engine API (page side, `sofaEngine` in `web/engine.ts`)

Called over the channel (below): `{id, method, args}` dispatched by `web/protocol.ts`; the page's
`connect()` gets the channel's send function (offline tests inject the same bundle over BiDi,
`web/bidi-main.ts`). Every call answers a `Reply`: `{ok: true, value}` or `{ok: false, status,
body}` - the status and JSON body the node sidecar answered over HTTP, so Sofa's handling stays
the same.

| Call | Node sidecar (HTTP) | Value |
|---|---|---|
| `start({base, block, maxPlayerRequests?, budgetWindowS?, aheadLowS?, aheadHighS?, debug?})` | process start | `{userAgent}`; 412 off youtube.com |
| `open({v, bg, maxHeight, lang, start, prefetch, vcodecs?, acodecs?})` | `GET /open` | `VodAnswer`/`LiveAnswer`/`OpenFailure`, URLs under `base`; `vcodecs`/`acodecs` (a browser session, docs/api.md "Formats"): the only codecs allowed, in the client's order - picture size and fps first, that order among equal ones |
| `read(sid, track, offset, maxBytes)` | Range GET on a track | `{total, mimeType, data: bytes}` (at most 8 MB); waits for SABR like a reader |
| `playlist(sid)` | `GET /s/<sid>/live.m3u8` | HLS media playlist (local segment URLs) |
| `segment(sid, n)` | (mpv fetched googlevideo itself) | `{mimeType, data: bytes}`: one live segment |
| `subtitles(sid, key)` | `GET /s/<sid>/subs/<key>.vtt` | WebVTT text |
| `status(sid)` | `GET /s/<sid>/status` | diagnostics |
| `close(sid)` | `GET /close` | closed or not |
| `innertube(endpoint, body, {bg})` | `POST /yt/<endpoint>` | raw InnerTube JSON |
| `suggest(q)` | `GET /suggest` | suggestions |
| `availability(v)` | (libcurl oEmbed in Sofa) | oEmbed HTTP status: 200 online, 400/404 gone, else unknown |
| `image(url)` | (NSURLSession in Sofa) | `{mimeType, data: bytes}`: a picture of i.ytimg.com / yt3.ggpht.com / yt3.googleusercontent.com, the page's fetch (status of the host on failure) |
| `loungeRequest(method, url, body)` | (libcurl in Sofa) | `{status, data: bytes}`: a request to www.youtube.com/api/lounge (docs/youtube-lounge.md) |
| `loungePoll(id, url)` | (libcurl in Sofa) | `true`; the bind channel's bytes follow as `lounge {id, data}` events, then `lounge {id, end, status, error?}` (status 0 = cut off); a new poll ends the earlier |
| `report(sid, state)` | (none - the web player's own pings) | `{state: playing\|paused\|buffering\|ended, position, lactMs}` or `{state: closed}` from Sofa's player (SFYTViewReport): the view's stats pings (below); false = not reported |
| `block(state)` | (breaker file) | Sofa's breaker file changed |
| `health()` | `GET /health` | libraries, user agent, origin, on youtube.com, engine counters |

Events over the channel (objects; bytes stay bytes): `ready {userAgent, url}` once per document the
preload runs in (Sofa matches the URL; a transient initial document reports `url: ""`), `log {line}`,
`block {state}` when a bot check opens the breaker or a success closes it - Sofa writes the file.

The bot-check pause stays Sofa's file (`SFYTBreaker`): the engine's breaker keeps its state in memory,
seeded by `start({block})` and `block()`, and reports every change.

## Module mapping (res/sofa-yt)

| Module | Role |
|---|---|
| `lib/engine.ts`, `lib/engineapi.ts` | the core: session registry, open/read/close, subtitles, InnerTube, suggestions, health; its interface (options, answers, `EngineError`) in `engineapi.ts` |
| `lib/pump.ts` | SABR pump factory (pre-minted video-bound token per video, renewal on rejection, reload path) |
| `lib/session.ts` (scheduling), `track.ts` (a track, a run), `sessiontypes.ts` (shapes, tuning), `vfile.ts`, `mediaindex.ts`, `formats.ts`, `sabrpump.ts`, `hls.ts`, `subs.ts`, `ytraw.ts`, `json.ts`, `errors.ts`, `bytes.ts`, `timers.ts`, `log.ts` | runtime-neutral, shared |
| `lib/youtube.ts` (the identity, /player), `playerinfo.ts` (what an answer says, `YouTubeError`), `budget.ts`, `webpo.ts`, `botguard.ts`, `breaker.ts`, `store.ts` | runtime-neutral; the environment comes in as `SessionFactory`, `AttestEnv`, `BlockStore`, `StateStore` |
| `web/engine.ts`, `web/page.ts`, `web/pagesession.ts`, `web/pagebotguard.ts` | browser: API object, page ytcfg, youtubei.js web build with the page's context, BotGuard in the document; state in the profile's localStorage (`WebStorageStore`) |

## Build and dependencies

- `res/sofa-yt/web/engine.ts` is the bundle entry; `esbuild-wasm` (exact pin, devDependency, runs
  on 10.9 - the native esbuild needs macOS 10.15) writes `build/sofa-yt-web/engine.js`.
- Port: `firefox-x11` in `depends_lib`; `nodejs26` moves to `depends_build`.
- Tests: the module unit tests keep running under Node against the same modules; a Firefox test
  injects the bundle as Sofa does (preload script + channel) into a local page (offline).

## First contact with youtube.com (measured 2026-11-06, `SOFA_YT_LIVE=1 SOFA_YT_FILES=live-engine.test.ts`)

Works in the page: the engine injects and starts, youtubei.js' session takes the page's context
(`browser=Firefox/153.0`), BotGuard attests in the real document (~1 s), the player request
answers, SABR streams from the page (62 s of 1080p VP9 + Opus). No consent page in this profile.

Measured walls and their fixes:

- Trusted Types: youtube.com enforces `require-trusted-types-for 'script'`; `script.src = string`
  and `new Function(string)` are blocked and raise a `securitypolicyviolation` the page can report.
  A policy of the engine's own is allowed: `web/trusted.ts` (interpreter URL limited to
  www.google.com, player code); the engine logs every violation (`csp:` lines), the live test
  requires none.
- `fetch` must not be called with another `this` in the browser: SabrStream gets a wrapper.
- Headless screen 1366x768 by default: `MOZ_HEADLESS_WIDTH/HEIGHT` = the TV's 1920x1080.

Open - **stream protection rejects the engine's PO token** (`sps=3` after ~60 s, also after a fresh
attestation), as it does the jsdom sidecar's. What BotGuard sees of this browser differs from a
user's Firefox in two measured points:

- `navigator.webdriver === true` while the remote agent (BiDi) runs - Firefox hardwires it
  (`Navigator::Webdriver()`), no pref changes it (`dom.webdriver.enabled` measured: no effect).
- No WebGL in headless mode (`getContext('webgl')` is null).

A/B with YouTube's own player in the same browser (`live-player.test.ts`, nothing injected): after
answering the EU consent dialog (a fresh profile has no `SOCS` cookie; the dialog pauses the
player) it plays, buffers exactly 60.0 s, then fails with "Ein Fehler ist aufgetreten". The engine
behaves exactly like YouTube's player - **the browser environment is refused, not the engine**.
Also measured: no `VISITOR_INFO1_LIVE` cookie in this profile, before or after consent ("Alle
ablehnen").

Ruled out, each measured with YouTube's own player (2026-11-06; one-off experiments, not kept):

| Environment | webdriver | WebGL | Result |
|---|---|---|---|
| headless | true | none | stops at 60.0 s |
| headless | false (experiment) | none | stops at 60.0 s |
| Xvfb display, GPU process | true | WebGL 1+2 (Mesa softpipe, "Generic Renderer") | stops at 60.0 s |
| Xvfb display, GPU process | false (experiment) | WebGL 1+2 | stops at 60.0 s |

WebGL on a display needed: the `xorg-server-xvfb` overlay port (Xvfb alone; the 10.9 X server port
builds Xquartz, which switches Xvfb off), Mesa found under its macOS names (Firefox asks for
`libGL.so.1`, Xvfb for `swrast_dri.so` - measured with temporary links, a port patch each if this
route is kept), and the GPU process on (the firefox-x11 port's remote-X defaults turn it off, and
Firefox disables WebGL without it). Those defaults (30 Hz, reduced motion, no animations, fission
off) are visible to pages and must be reset in the engine's profile.

**The deciding signal is remote control** (measured 2026-11-06, control pairs):

| Firefox on Xvfb, same profile, same IP | Result |
|---|---|
| remote agent (WebDriver BiDi) running | stops at 60.0 s - 6 of 6 runs, also with `webdriver` reported `false` and with `remote.prefs.recommended=false` |
| started normally, no remote agent | plays on (2:15 from 0:00; 2:20 from 5:00), screenshots of the display |
| another device behind the same IP (user) | plays on |

So YouTube recognises a browser under remote control - not by `navigator.webdriver` alone, not by
the agent's recommended prefs - and its stream protection then refuses after 60 s. Consequence for
the design: **the engine is not driven over WebDriver BiDi/Marionette** but through a WebExtension
(below). BiDi stays for offline tests only.

**Measured through the extension** (`live-extension.test.ts`, 2026-11-06, no remote agent, Xvfb):
`sps=1` - stream protection accepts the engine's token; 110 s of 1080p VP9 + Opus in one SABR run,
14 MB in 12 s, no CSP violation.

## Document lifetime (2026-11-20)

The engine's page must not stay open indefinitely. On 2026-11-20, a nearly three-day-old
production document repeatedly reached SPS 3 and stalled at 60 s on two videos, even after
renewing its BotGuard minter. A fresh document with the installed engine and the production
browser preferences accepted the same video (SPS 1, video 103 s / audio 100 s). The stale
page state is implicated; the exact server-side rejection criterion is not observable.

Sofa now refreshes the document after six hours at the next idle memory check. `health.pageAgeS`
comes from the document's performance clock, so a Sofa update taking over Firefox does not reset
its age. `refresh()` checks sessions and pending engine calls again in the page. Sofa queues new
callers during the refresh, protects an open player (including a long pause), and handles the new
document through its normal readiness and Lounge reconnect paths. Cookies, browser and display
remain alive. A missing replacement page has the existing 90 s readiness deadline.

Regression coverage: `unit-page-refresh.test.ts` checks an open in flight, a paused/session owner,
a pending image request and rejection of work in a departing page. `live-extension.test.ts`
requires both audio and video beyond 100 s, no rejected token, refusal to refresh an active
stream, then a real idle reload and reconnection. The separately fetched `/att/get` challenge
experiment failed stream protection and is not part of the fix; the page's own attestation stays.

## Refused documents (2026-11-23)

The age refresh alone did not hold: a player left paused with the screen off blocked it for 22 h,
the document reached two days, and stream protection refused its token for 11 minutes (every
stream stalled at the 60 s it grants without one). Two layers now:

- **Signal, not age.** `sabrpump.ts` reports SPS 3 through `sabrPumps({ onTokenRejected })`; the
  page sends a `tokenRejected` event; `SFYTEngine+Refresh.m` reloads the document with
  `refresh(true)`, which skips the idle checks. The reload goes through the normal path (calls
  failed, `SessionsLost` posted); a playing player reopens at its position in the new document.
  At most one such reload per 15 min (each document is a new attestation); a refusal of a fresh
  document is logged and counted (`yt-engine.token-refused-fresh`) instead of looping.
- **A pause does not pin the document.** The age refresh waits for a playing player or a pause
  under 30 min only. A paused player whose session service goes away marks it and reopens on
  play (`SFPlayerScreen+Engine.m`, `sessionServiceLost`), so no reopen happens in the dark.

Coverage: `unit-page-refresh.test.ts` (forced reload under a session and a pending request, once);
live dev check with the `yttokenrefused` dev command (paused, playing, within the gap).

## Expired sessions (2026-11-23)

The engine closes a session after its idle timeout, also under a long-paused player. A call on
it answers 404 with `gone: <sid>`; `SFYTEngine` posts `SFYTEngineSessionsLostNotification` with
`userInfo @{sid}` (without it: every session, a page reload). `SFYouTubeApp playback:lostIn:`
matches it to the open stream; the player reopens right away, or on play when paused. Before, mpv
reconnected to 404s and finally took the failed read for the end of the video.

## Players that read in pieces (2026-11-28)

A player of the web API's HLS byte ranges (docs/streaming.md; first seen with the PWA's MediaSource
player) asks for one byte range per segment and pauses while it appends it. Between two requests the
track's demand lingers (`LINGER_MS`, 20 s); a lingering demand now keeps the run that feeds it,
paced like a reader (`HIGH_MS`/`LOW_MS`), but never starts one - the next request asks for its own position. Before, the run was stopped after
`GRACE_MS` (1 s) and every range started a new SABR run: 12 a minute hit the start limit, and
the stream stalled 25 s (`pump starts throttled`). mpv reads the same way in 1 MiB requests with
ms gaps and is unaffected. Coverage: `unit-session.test.ts` (one segment per request, pauses
between: at most one paced restart over ten segments; the old code started ten runs).

## Audio recovery (2026-11-20)

`session.ts` measures advancing media separately for each track. The 20 s pump watchdog uses
the driver's progress; audio arrivals cannot hide a stuck video driver, and duplicate/init
segments do not count as progress. A live audio reader missing media for 8 s without audio
progress may start a dedicated audio-only pump instead of waiting on its combined video/audio
pump until the HTTP response's 25 s deadline. The grace starts no earlier than the reader's
last progress and the pump's last audio progress (or start), so a new seek gets its own grace.
Buffered readers, prefetch hints, lingering closed requests and init reads do not trigger rescue.

Dedicated audio pumps take precedence on later scheduling passes, avoiding repeated replacements
by the older combined run. The existing concurrency cap, start throttle, error backoff and
unneeded-pump cleanup apply. A recovery start is logged; HTTP timeout diagnostics include the
requested track's idle time alongside the pump's overall idle time. Buffer sizes are unchanged.
Offline regressions: `tests/sofa-yt/unit-audio-recovery.test.ts` (including delivery to `serve()`).

## Playback reporting

A view of Sofa's player reports itself as youtube.com's player does (`lib/report.ts`, page side
`web/pagereport.ts`), modelled on captures of the real player (2026-11-07, Firefox 153, fresh
profile): `stats/playback` + `ptracking` when it first plays; `stats/watchtime` on the player
response's flush slots (`videostatsScheduledFlushWalltimeSeconds` 10/20/30 - measured ~2 s earlier
from the player's start - then every `videostatsDefaultFlushIntervalSeconds`), at a pause or the end
(`state=paused`, the pending slot as `rti`, no `rtn`) and on leaving (`pe=1`, then `final=1`);
`stats/qoe` (streamingstats) ~1 s after the start, after ~10 s, every 30 s, at the end and on leaving.
Same parameters and order as the player (base URL params it does not set appended, empty ones
dropped, `euri` bare), sent to www.youtube.com (not the base's s.youtube.com) with body
`session_token=<XSRF_TOKEN>` - XHR (form) for playback/watchtime, fetch for qoe (text) and ptracking
(GET). From the page: `cl` = the player script's build (`cl:(N).toString()` in base.js, not
PAGE_CL), `fexp` = the watch player's `serializedExperimentIds` ("v1", ids >= 1e8 first, deltas),
`hl` from the player script's locale path, the client fields from INNERTUBE_CONTEXT. Sofa reports
state changes and every 10 s while playing; `lact` = ms since the last remote key press; segments
(`st`/`et`) as lists across seeks; a rebuffer keeps the segment open. One cpn per view (the SABR
session's). Not sent: `stats/atr` (a BotGuard attestation; its challenge is not in the player
response - source unknown) and qoe's `ctmp`/`vfs`/`afs` details (counters of the player's internal
state). Local copies, lives and downloads report nothing.

## Channel: Sofa <-> engine (WebExtension, no remote control)

```
Sofa loopback server  <-- one WebSocket (token) -->  bridge.js       (content script, isolated world)
                                                           |  MessagePort (private, handed over at document_start)
                                                       page.js         (content script, page world: the engine)
```

- `extension/manifest.json` (MV2, id `youtube-engine@sofa`, no background page): content scripts
  on www.youtube.com at `document_start` - `page.js` in the page's world (the engine, no global),
  `bridge.js` isolated; the bridge holds the WebSocket to Sofa for the life of the document. The
  page sees none of it: the isolated world's objects are not the page's, an MV2 content script's
  connection is exempt from the page's CSP (no violation, no report), and a WebSocket has no
  resource-timing entry (all checked offline by `unit-channel.test.ts` against a page with
  `connect-src 'self'`, its own WebSocket constructor and a resource-timing scan).
- Why no background (2026-12-09): until then a persistent MV2 background held the socket and the
  bridge reached it over a `runtime.Port`. Every extension message between a content script and a
  background crosses the parent process as a `StructuredCloneHolder` that only the parent's
  garbage collections free - and the parent, with no page of its own, collects rarely. With media
  on that hop the parent kept the relayed bytes: Firefox's memory report showed 305 MB of
  `explicit/dom/structured-clone-holder/Port/youtube-engine@sofa/sendPortMessage` after 600 MB of
  reads, and the browser grew by ~25 MB per minute of playback until the 3000 MB limit restarted
  it mid-video (2026-12-08, a 70-minute video). Offline repro (SABR-like streamed POSTs into the
  page plus 1 MB reads over the channel, 600 MB at 4 MB/s): browser group RSS +684 MB with the
  relay, +73 MB with the bridge's own socket; the parent's live heap 1.0 GB vs 0.34 GB.
  (An MV3 event page had been no option either: Firefox stops it after 30 s without extension
  events, `extensions.background.idle.timeout`, 2026-11-07.)
- Memory watchdog (`SFYTEngine checkMemory`, every 5 min): restarts the browser above 3000 MB, or
  above 2200 MB (1800 MB hot) after two idle checks. Since 2026-12-09 the figure is the memory the
  browser's processes really use (top's MEM, `SFYTTopMemory.h`), not their resident size: the
  firefox-x11 build uses the system malloc, which keeps freed pages resident, and RSS counts the
  shared libxul code once per process (1297 MB resident vs 803 MB in use). The log keeps both.
- Protocol (`web/protocol.ts`): commands `{id, method, args}` from Sofa, answers `{id, value|error}`,
  events (`ready`, `log`, `block`, `consent`, `lounge`). One WebSocket (RFC 6455, `SFWebSocket`) to
  `ws://127.0.0.1:<port>/engine/ws?token=`, held by the bridge while its page lives
  (reconnect 250 ms doubling to 2 s; the newest connection wins, Sofa closes an older one). Sofa ->
  extension: a text message, a JSON array of commands (queued while no connection). Extension ->
  Sofa: `{answers, events}` batched per task - JSON text, or, when a value carries bytes (media,
  pictures, lounge data), binary: u32 BE length + that JSON, then per block u32 BE length + bytes,
  `{"$blob": n}` in the JSON in its place (`encodeUpload` / `SFYTChannelDecodeBinary`; no base64 -
  it cost 132 ms per 8 MB in Sofa). The bridge forwards commands under ids of its own, so an
  answer reaches only the connection that asked (a restarted Sofa counts from 1 again); answers
  pending at a disconnect are dropped, events (newest 500) wait for the next connection. Messages up
  to 16 MB; the page's MessagePort carries the values structured, bytes as Uint8Array.
- Profile setup (Sofa, like `tests/sofa-yt/enginehost.ts`): the extension unpacked with
  `config.json` ({port, token} - the same on every start: the last port again, the token kept in
  `youtube-engine/channel.json`; a changed extension is an update to Firefox, which re-injects the
  content scripts into the loaded page, a second engine at every start, 2026-11-07), a proxy file `extensions/youtube-engine@sofa`, prefs
  `xpinstall.signatures.required=false` (ESR) and `extensions.autoDisableScopes=0`.

Prefs (`SFYTBrowser.m`): the extension's (above); the firefox-x11 port's remote-X defaults that a
page can see go back to stock Firefox (frame rate, reduced motion, animations, autoplay, WebGL with
the GPU process, fission); no first-run pages or prompts; `intl.accept_languages` the TV's;
`media.volume_scale` 0. Sofa uses one preallocated spare content process
(`dom.ipc.processPrelaunch.fission.number=1`) instead of the desktop default three; active-process
limits, fission and WebGL stay as above. This targets idle reserve overhead for the single tab.

Lives (HLS): the engine serves the media playlist with local segment URLs
(`/s/<sid>/seg/<n>.<ext>`, one stable number per upstream URL, the extension kept for ffmpeg) and
fetches each segment itself (`segment(sid, n)`) - every googlevideo request is the browser's.
The engine adds no headers of its own (a custom one made googlevideo refuse the CORS preflight).

## Still open

- The EU consent dialog, implemented 2026-11-07, not yet seen live: a fresh profile gets an overlay
  on www.youtube.com itself (`ytd-consent-bump-v2-lightbox`, no redirect). `web/consent.ts` finds
  the accept button by its command (`saveConsentAction`; reject is `disablePersonalizationAction`),
  not its localised label, and reports its settled, uncovered rect in screen pixels (`consent`
  event). SFYTEngine reads for 2.5-5.5 s, then SFYTPointer clicks on the Xvfb display through
  XTest - a trusted event, where a page-script click is `isTrusted=false`. Accept, not reject:
  an accepting profile keeps a lasting visitor identity (user decision 2026-11-07).
- Release: make-release bundles Firefox, Xvfb (+ xkbcomp, xkb data, misc fonts) and Mesa (libGL,
  DRI drivers) into Contents/Runtime, relinked to `@loader_path`; SFYTBrowser finds them through
  `SFRuntimePath` and passes Xvfb its paths explicitly (`-xkbdir`, `-xkbbindir` - an
  xorg-server-xvfb overlay patch - and `-fp`), Mesa via `LIBGL_DRIVERS_PATH`. test-release runs
  both with /opt/local denied and probes fonts and WebGL. Missing: firefox-x11 still dlopens
  libGL by its MacPorts path, so a bundle has no WebGL - make-release refuses until the port
  opens it relative to the firefox binary (rebuild pending).
