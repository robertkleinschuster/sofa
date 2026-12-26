# Sofa — 10-foot media center for the iMac (macOS 10.9.5)

Binding architecture and product notes. **Read before any work on Sofa, update after
every decision** (section "Decision log").

## Goal
A self-made, polished "smart TV" product instead of Kodi: native Cocoa app operated with
the Apple Remote, one area per source with its own look (YouTube, ZDF, ARD, ORF,
media.ccc.de, all Mediatheken), local downloads + streaming + own subscription engine in ONE
program. Intuitive, stable, light on resources on the iMac12,2 (i5-2500S Sandy Bridge, no
AVX2, Radeon HD 6770M, 2560x1440).

## Architecture rule (user 2026-11-06, BINDING)
Build every architecture the way it would ideally be built from scratch - fewest runtimes and
processes, one responsibility each, explicit dependencies - and migrate to it; never keep a
component only because it already exists.

## Hard rules (user requirements 2026-11-03)
1. **New, clean monolith.** No dependency on old code (Kodi add-ons
   `script.ytdlsub`, `script.mobilecast`, `~/ytdl-sub/*.py`, run.sh). The old code
   only serves as a source of ideas/features.
2. **Own subscription engine** (replaces ytdl-sub), cleanly integrated (subscribe from every
   source app, scheduling, download, retention, progress in the UI).
3. **Own scrapers** for the Mediatheken, directly against the source APIs; MediathekView
   (MServer, open source) only as a reference for endpoints — **no dependency on
   MediathekView servers** in the final state.
4. ~~yt-dlp = the only external engine~~ (superseded 2026-11-06, user: yt-dlp removed): YouTube
   runs through Sofa's own YouTube engine `res/sofa-yt` (youtubei.js + SABR, one browser
   identity) inside the bundled Firefox (docs/youtube-engine.md).
5. Apple Remote **Menu button starts Sofa** (Front Row principle) via our own helper.
6. Final state: the self-contained release DMG (GitHub releases, `tools/make-release`), built with
   the MacPorts toolchain; MacPorts is only the build machine's workbench, follow the doctrine.
7. Subtitles are NOT needed.

## YouTube client goals (user 2026-11-06, BINDING - check every YouTube change against these)
1. **No bot checks in the first place.** Sofa must not trigger "Melde dich an, damit wir sehen,
   dass du kein Bot bist" at all - preventing it ranks above reacting to it (pause/backoff is
   only the safety net). Private use; the user explicitly allows making the client
   indistinguishable from a real browser.
2. **One identity, one client.** Every request to YouTube/Google (player, BotGuard/PO token,
   InnerTube pages, SABR media, captions, thumbnails as far as possible) comes from the same
   client with the same cookies, TLS and HTTP behaviour. Mixing clients under one visitor is
   counterproductive.
3. **A real browser, long-term stable.** Target: a bundled headless Firefox (port
   `firefox-x11`, 153 ESR, built and installed) is the YouTube client. Acceptable alternative
   only if it is equally indistinguishable from a real browser without Firefox. Feasibility
   2026-11-06: BiDi headless works on 10.9 (UA "Intel Mac OS X 10.15; rv:153.0"), page->client
   37 MB/s.
   **Target architecture (built as if from scratch, user rule 2026-11-06):** two runtimes only -
   Sofa (ObjC: UI, library, libmpv, ffmpeg, the loopback HTTP server mpv/ffmpeg read from) and
   Firefox (one hidden youtube.com page running Sofa's YouTube engine: youtubei.js web build,
   googlevideo SABR, BotGuard in the real DOM - no jsdom - plus the session/pacing logic of
   today's `res/sofa-yt/lib/session.ts`). Sofa talks to the engine through its WebExtension
   (not WebDriver: YouTube refuses a browser under remote control, measured 2026-11-06) and pulls
   media bytes over that channel. **No Node at runtime**: Node/TypeScript only at build time
   (bundle the engine to one JS file; a build dependency only), the engine's unit tests stay.
   Built 2026-11-07: `SFYTEngine` (docs/youtube-engine.md); Firefox on its own Xvfb display.
4. **Human cadence.** Few requests at a viewer's pace (downloads 20-30 min apart, no bursts,
   preloads only on real focus changes); no retries into a fresh block.
5. **Dependencies explicit** (user): every library/tool Sofa uses is declared (Makefile/release
   build/package.json), never only reached through another package.
6. Until the Firefox client is installed, the interim measures stay in the installed app
   (0.3.10: node sidecar): throttling, longer breaker pause. (Fulfilled 2026-11-07: the Firefox
   engine replaced the node sidecar.)

## Technology
- Objective-C + ARC, AppKit, Core Animation (layer-hosting, redraw only on
  change), mpv/libmpv (all playback), IOKit HID, SQLite (system libsqlite3).
- Build: Apple's clang (`/opt/local/bin/clang`, port select), no Xcode/SDK needed (headers from /System).
  **Pitfalls:** (a) the 10.9 headers know no lightweight generics → no `NSArray<X*>`;
  (b) `-fobjc-arc` when LINKING requires libarclite (missing) → `-fobjc-arc` only when
  compiling, link without it (the 10.9 runtime has ARC natively); (c) no 10.10+ APIs
  (NSQualityOfService, NSVisualEffectView etc.).
- Layout in design units 1920x1080, `U()` scales (SFScale = height/1080).
- Tested 2026-11-03 (then with AVFoundation): plays local MP4, ZDF/3sat/ARD/BR/ARTE/SRF/ORF
  VOD, live streams Das Erste/ZDF/ORF1/3sat (HLS) and the media.ccc.de CDN → 10.9 TLS
  is enough — EXCEPT ORF (api-tvthek, *.mdn.ors.at, *.sf.apa.at: only AES-GCM/TLS1.3).
- **TLS bridge (`SFCurl`)**: libcurl from MacPorts (OpenSSL). `SFNet`/`SFImageCache`
  use curl for known hosts or hosts learned from an SSL error. mpv reads ORF itself (its own
  TLS); VOD goes through `SFMediaProxy` (127.0.0.1, curl, the media store; docs/media-store.md).
  (The old `#EXT-X-VERSION` cap was for CoreMedia 10.9 - gone with AVFoundation.)

## Code structure (`~/src/sofa`)
Layered since 2026-11-05 – contract and rules in **docs/architecture.md**, how to add an app in
**docs/new-app.md**, rules enforced by `tools/check-arch` (part of test-all):
- `src/Framework` UI kit + design system (SFTheme tokens, SFScreen/SFNavigator, SFTile,
  SFMenuScreen, keyboard, SFLayers + SFImageCache, icon art, logo).
- `src/Core` (+ `Library`, `Player`, `Browse`) app-agnostic media core: SFModel, SFApp contract
  + SFAppRegistry, SFHomeSection, SFStore, downloads/follows/watch later/search, player +
  engines, SFBrowseScreen + library pages (SFLibraryPages).
- `src/Apps/<App>` one folder per source (YouTube incl. SABR/YouTube engine/phone remote, ZDF, ARD, ORF,
  CCC; Example = dev template with `SOFA_EXAMPLE_APP=1`).
- `src/Shell` AppDelegate (player host, dev FIFO, update handover), app registration
  (SFApps.m), home composition + settings (SFHome), migration.
- `ios/` Sofa for iOS, the one client besides the TV, talking to Sofa's `SFWebServer` over the tailnet
  (docs/ios.md; the web API docs/api.md, playback docs/streaming.md). The PWA went 2026-12-05.
- `helper/` SofaRemote (LaunchAgent): holds Apple IR exclusively, Menu starts Sofa,
  forwards keys to the app via Mach port.
- Data: `~/Library/Application Support/Sofa/sofa.db` (schema + rules: docs/architecture.md
  "Data"), cache `~/Library/Caches/Sofa`, log `~/Library/Logs/Sofa.log`. Dev instances:
  `Application Support/Sofa-dev/<instance>` or `$SOFA_DATA_DIR` (docs/architecture.md "Dev instances").

## Data sources
- Offline library: `~/Movies/Sofa/<source>/<show>/<title> [<id>].mp4` + `.jpg`,
  poster.jpg/fanart.jpg per show; metadata only in the DB (`downloads`, `subscriptions`).
  `SFLibrary` is now only a view on it (grouped by source + show).
- MIGRATED 2026-11-03 (`SFMigration`, one-off, setting `migration.tvshows`): from
  `~/TV Shows` (ytdl-sub/Kodi) 1787 videos / 427 GB moved (rename, 0 errors),
  141 progress entries local:… → yt:/zdf:/ard:, 127 subscriptions from `~/ytdl-sub/subscriptions-kodi.yaml`
  (+ Jay Foreman manually: the channel is now called "Map Men", UCbbQalJ4OaC0oQ0AqRaOJ9g).
  Old library without subscription binding (never deleted automatically), new subscription episodes 90 days.
  Rest (NFO + info.json, 10 GB) in the trash. ytdl-sub daemon `com.ytdlsub.run`
  disabled via `launchctl unload -w`. The bgutil PO-token server (yt-dlp's resolver) is gone too: yt-dlp
  left on 2026-11-06, PO tokens come from the Firefox engine; the server was stopped on 2026-11-18.
- Apple IR: AppleIRController, consumer page usages: 0x40 Menu, 0x41 Select,
  0x42 Up, 0x43 Down, 0x44 Left, 0x45 Right, 0xCD Play/Pause, 0xB5/0xB6 Next/Prev,
  0xE9/0xEA Vol; GenericDesktop 0x89..0x8D System-Menu*. The exclusive open fails
  as long as XBMCHelper is running (0xe00002c5).
- YouTube: without sign-in (since 2026-11-04, see decision log).
- Mediatheken: official APIs (ZDF api.zdf.de, ARD api.ardmediathek.de, ORF
  api-tvthek.orf.at) — derive endpoints from MServer. MediathekView film list
  (`liste.mediathekview.de/Filmliste-akt.xz`, 77 MB xz / 477 MB JSON, 717k entries,
  fields: Sender,Thema,Titel,Datum,Zeit,Dauer,Größe,Beschreibung,Url,Website,...,
  empty fields = same as predecessor, "Url Klein/HD" = "offset|suffix") only as a reference.
- media.ccc.de: `api.media.ccc.de/public/{conferences,events/recent,events/<guid>}`.

## Feature template from the old Kodi setup (ideas only!)
Home: Übersicht / Neue Folgen / Begonnen / Sendungen / YouTube / Handy-Streams.
YouTube: search, open link, channels+subscriptions, history+continue watching, playlists,
queue, downloads, pair phone (Lounge API "Mit TV-Code verbinden").
Subscription options: lookback (2w..10y), retention (time / max. files), no streams,
minimum duration (ARD 900 s), 720p H.264/AAC MP4. Kiosk: keep display awake during playback,
ignore the first remote press after wake, center button in fullscreen = info, no
setup assistants over the app. Player: remaining time + "Endet um", autoplay next episode.
Import watched/resume state once from Kodi `MyVideos116.db`.

## Expansion stages
1. Core: UI engine, home, local library, player, keyboard + remote helper.
2. Sources online: ZDF/ARD/ORF/CCC natively, YouTube via the YouTube engine.
3. Subscription engine natively (replaces ytdl-sub + LaunchDaemon com.ytdlsub.run).
4. Phone pairing (Lounge), Kodi import, release DMG, replace XBMCHelper/Kodi autostart.

## Guiding principle "Excellent UX" (user requirement 2026-11-03, BINDING, top priority)
"UX ist super wichtig, exzellente professionelle UX soll unbedingt gewährleistet werden.
Alles selbsterklärend und intuitiv." (UX is extremely important, excellent professional UX
must be guaranteed. Everything self-explanatory and intuitive.) For every feature this means:
- Discoverable without instructions: make hidden gestures visible (the header shows
  "OK halten: Optionen" as soon as focus is on something with options).
- Smart-TV menu navigation, always designed for the 7-button Apple Remote (Menu = back,
  Play/Pause plays directly, OK hold = options, MENU on home = power).
- Labels in the user's language ("Energie", "Neue Folgen automatisch laden"), no tech speak.
- Most important first (options: Abspielen → Download → Gesehen …).
- Destructive actions only with a confirmation that names the consequence ("Ja, 7 Folgen löschen").
- Empty states explain the next step; every action gets visible feedback (toast).
- Before "done": check the UI via dev screenshot.

## Guiding principle "Premium experience" (user requirement 2026-11-03, BINDING)
Sofa is **not a download manager with a library** (like Kodi + ytdl-sub used to be), but
per source a **native client that streams AND works offline – like YouTube Premium**.
Applies to ALL apps (YouTube, ZDF, ARD, ORF, CCC …); the implementation may differ per source.
- One video = one object with states: online · downloading (x %) · available offline.
  Same ID online/local (`externalID`), shared progress, the local copy is
  preferred automatically (quality, instant start, offline).
- Actions directly on the content (context menu/Select long): "Herunterladen", "Download
  löschen"; on a channel/show: "Neue Folgen automatisch laden" (+ number to keep).
  = the subscription engine (replaces ytdl-sub), runs silently in the background.
- "Downloads" area per app (+ across apps on home), storage display,
  "Gesehenes automatisch löschen" (smart downloads).
- Offline (no network): the app shows its downloads instead of an error page.
- Sofa manages new downloads itself: own storage location + DB table `downloads`
  (source ID, item JSON, file, status). NO Kodi compatibility needed anymore (user
  2026-11-03: "Kodi brauchen wir bald wirklich nicht mehr berücksichtigen") → no
  NFOs/~/TV Shows structure for new downloads. ~/TV Shows (ytdl-sub legacy library) is
  taken over once (ID from NFO, progress local:… → source ID), afterwards the
  folder scan goes away. No separate library concept in the UI ("Meine Sendungen" disappears
  as a special world → channels/shows with offline marker). Kodi only remains a
  manual fallback until the user releases it.

## Decision log
- 2026-12-25: **An Android app** (user; docs/android.md), replacing "no Android client" of 2026-12-05.
  Kotlin and Compose in `android/`, on the web API as it is (no server change). It offers what
  the iOS app offers except app updates (the dev portal serves iOS only). Its player and its downloads
  are Media3's; what decides about them is plain Kotlin and tested without a device.
- 2026-12-05: **Sofa is its own Tailscale node** (user; docs/api.md "Finding Sofa", "Moving to Sofa's own
  node"). Sofa links libtailscale (Tailscale's tsnet as a C library; overlay port `devel/libtailscale`,
  built with the Mavericks Go 1.27.4 and cgo through clang-22) and runs a node of its own, `sofa`, tagged
  `tag:sofa`, in userspace: "sofa/" in Safari, ports 443 and 80 without root, without touching the Mac's
  own Tailscale and without the LaunchDaemon `de.sofa.ports`. Its own certificate (Let's Encrypt through
  the node), and who a client is comes from the node's status (`tailscale_status_json` read by SFTailnet -
  SFWebIdentity/SFWebAccess unchanged; one snapshot answers for every address, as before). Per-connection
  WhoIs would need another patch to libtailscale and change nothing a client sees. The node logs in once
  with an auth key file (deleted once in; a refused key is retried every 5 min), its state in
  `<data>/node` (flock: one Sofa); no log upload (`tailscale_set_no_logs_no_support`). Patches to
  libtailscale (documented in the port): advertise tags, the certificate pair, no-logs, and
  `ts_omit_certstore` (keychain machine certificates need Security APIs newer than 10.9). The move from
  the old address follows the dev portal's: everything names the old address until an owner's device
  came through the node, then the node; hello's new `address` (feature) moves new app builds; the old
  address is dropped once the log names no device using it for two weeks. Tested in a tailnet of its own
  (`tools/test-node`: Tailscale's test control server, libtailscale peers). Measured there: 48 MB/s
  (≈390 Mbit/s) for a 200 MB answer through the node with both ends on this i5 (loopback without the
  node: ~400 MB/s); Sofa's side costs 3.4 CPU-s per 100 MB - an iPhone stream of ~1 MB/s ≈ 3 % of a core.
- 2026-12-05: **The iOS app updates itself through the dev portal** (user; docs/ios.md "Updates"). A
  separate dev portal on the Mac (its own repo, not Sofa) becomes the one distribution point of the user's
  iOS apps, so Sofa's API carries no app version: the app asks the portal (`GET <portal>api/apps/<bundle
  id>`, base URL built in from a local config) when it comes to the front, offers a newer build with a
  card above the tabs - never while anything is in the player, closed = not again for that build this
  launch - and in Settings, and warns 30 days before its profile runs out (read from its own
  embedded.mobileprovision). The client (`ios/DevPortal/`) is Foundation only and free of Sofa, for the
  user's other apps. `tools/ios publish` hands the build to the portal's CLI (skipped while there is none).
- 2026-12-05: **Live channels in AV1 for the iOS app** (user: always the most efficient codec over the
  narrow line). A live channel for a client decoding AV1 becomes Sofa's own live HLS (`SFLiveTranscode`,
  docs/streaming.md "Lives"): the 720-line variant encoded by SVT-AV1 at its 50 fps (720p50 2.0-2.9x real
  time here, measured on a recording of Das Erste and a synthetic worst case), the AAC copied (ADTS made
  into the MP4 config - also for on-demand HLS now), a sliding window of six 4-s segments, a job that runs
  only while the client asks. An encoder that falls a whole segment behind real time gives way to 25 fps,
  then to the channel's own H.264, behind a discontinuity; anything that can't be leaves the channel's
  playlist as before. HE-AAC measured (saves ~61 kbit/s) but not adopted: not checkable on the device here,
  a second lossy generation. One encoder at a time is a module of its own now (`SFEncoderSlot`).
- 2026-11-23: **A player whose engine session is gone reopens instead of "ending"** (Build 32).
  2026-11-22 19:38: a video paused for a day resumed; the engine had closed its session after
  10 min idle, mpv met 404s and reconnects for 1.5 min, a seek failed, and the player took EOF for
  the end ("end -> leaving"). The engine now names the session in that 404 (`gone`); Sofa posts
  SessionsLost for that sid only (`SFApp playback:lostIn:` picks the affected stream); the player
  reopens at once (playing) or on play (paused). Live dev check (`ytclosesession`): paused, close,
  play -> reopened at 21 s, first frame 0.4 s; playing -> detected at once (the 60-s reopen guard
  still ends a repeat right after a reopen, by design). All suites pass.
- 2026-11-23: **Replace a refused YouTube document at once; a paused player no longer pins it**
  (Build 31). Videos stalled at 60 s for 11 minutes: stream protection refused the PO token
  (SPS 3) of a document open for two days. The 6-hour refresh had not run since 2026-11-21:
  a player left paused with the screen off (2026-11-22 19:43) blocked it for 22 h. Every refusal
  in the logs came from such a stale document, none from a fresh one, and the in-page minter
  renewal never helped. Now (1) a refused token is reported to Sofa, which reloads the document
  at once - also under a playing player, which reopens at its position - at most every 15 min;
  (2) the age refresh waits only for a playing player or a pause under 30 min; (3) a player
  paused while its session service goes away reopens on play instead of in the dark (repeated
  dark reopens would have tripped the reopen guard). Validated: all suites, new forced-refresh
  unit test, live dev instance (paused: reopen on play at 15 s; playing: reopen at 180 s/376 s,
  first frame 0.2-0.4 s; second refusal within the gap: no reload). Dev command `yttokenrefused`.
- 2026-11-20: **Recover missing audio independently of video** (Build 30). Production
  stalled at audio 20 s while the combined SABR run still delivered video (frontier 27 s,
  SPS 1, HTTP audio wait expired after 25 s). Per-track advancing-media clocks prevent one
  track from masking the other's stall. After 8 s without audio progress for a live missing
  media read, start an audio-only run at the missing position; prefer and retain that run on
  later ticks. New reads/seeks get fresh grace, buffered reads/hints/linger do not rescue.
  Existing pump/start/backoff limits apply; unneeded recovery stops normally. No buffer or
  browser-pref changes. Backup/evidence: ~/Library/Logs/sofa-audio-fix-20261120-200114.
  Validated: 116 engine tests incl. typecheck, native playback regressions and architecture
  check passed. Six of seven new regression tests fail against the saved old scheduler; all
  seven pass with the fix. Live affected title delivered 105 s video / 110 s audio with SPS 1;
  idle page refresh/reconnect passed. Installed 20:07:45 via tools/sofa-deploy while idle.
  Installed executable/extension match the tested build; DB quick_check OK (1 download,
  346 progress entries, 135 follows). Engine and Lounge ready again. Build 29 is .prev and
  independently backed up. Long-term behavior still needs observation.
- 2026-11-20: **Bound the YouTube document's lifetime** (Build 29). A production page open for nearly
  three days stalled two videos at 60 s (SPS 3); minter renewal did not help. A fresh document with
  the installed engine and production prefs accepted the same video past 100 s. Refresh after
  six hours when idle, using document age across Sofa handovers; queue callers while reloading,
  recheck sessions/pending calls in the page, protect an open/paused native player. Normal page
  readiness and Lounge reconnect handle the replacement; no browser restart or identity reset.
  Installed 19:04:57 via tools/sofa-deploy. 109 engine tests, player regressions, live checks
  with a private copy of the production identity and native idle refresh passed; installed files
  match the tested build, DB quick_check OK, no rejection/stall in the first ~6 min afterward.
  Backup/evidence: ~/Library/Logs/sofa-youtube-fix-20261120-184606; .prev is Build 28.
  Exact server-side rejection criterion remains unknown. The `/att/get` challenge experiment was
  rejected in a controlled live check and removed. Details: docs/youtube-engine.md, "Document lifetime".
- 2026-11-03: Objective-C/AppKit/CA/AVFoundation chosen (native, no runtime ballast,
  hardware decoding; Kodi renders constantly via GL → CPU/GPU load). Name "Sofa".
- 2026-11-03: yt-dlp only for YouTube; everything else our own.
- 2026-11-03: Premium principle instead of download manager (see section above).
- 2026-11-03: Kodi compatibility no longer a criterion; downloads in Sofa's own storage.
- 2026-11-03: Migration done, ytdl-sub off; Kodi import (SFKodiImport) removed.
- 2026-11-03: Following instead of download subscriptions (user): "Folgen" is the core (new episodes streamed, Meine Sendungen/Kanäle, one shared Sofa list, YouTube account channels taken over once); "Automatisch herunterladen" only an add-on per followed show (the 128 taken over stay on). Downloads = a state of a video (fast start, offline), no longer a separate area in the foreground.
- 2026-11-03: No multi-user concept (user): the device is shared, everything is shared (history, continue watching, subscriptions). No sign-in/Firefox hints in the UI.
- 2026-11-03: ORF via libcurl + local HLS proxy instead of NSURLSession (10.9 TLS too old). User priority afterwards: YouTube + phone pairing.
- 2026-11-04: **No YouTube sign-in anymore** (user: the subscription/"Später ansehen" import was only a
  one-off import for us; no dependency on Firefox or similar). Firefox cookie reading, SAPISIDHASH,
  account feeds (FEsubscriptions/VLWL/FEchannels) and the cookie file removed; follows/watch list are
  Sofa's own data. yt-dlp without cookies: JS challenge with node instead of QuickJS (4 s instead of 20 s per video).
- 2026-11-06: **Firefox becomes the YouTube client** (user; supersedes "no dependency on Firefox" of
  2026-11-04 - that was about the sign-in/cookie import, the account stays out): all YouTube traffic
  through a bundled headless Firefox for one real-browser identity. Goals: section "YouTube client goals".
- 2026-11-17: **Less disk load on the SMR disk** (user approved review items 1-3; Build 23). The engine's
  HTTP cache is RAM only (`browser.cache.disk.enable=false`, memory 64 MB, SFYTBrowser.m): on disk it
  held ~1 GB, 986 MB of it SABR answers (POSTs, never served again; the media store keeps the bytes),
  ~12.5 MB/min written while playing and its index rebuilt after every hard restart. Sofa.log rotates
  at 4 MB while running too (SFCore.m). The picture disk cache is capped at 150 MB, least recently
  read first (SFLayers.m). The `ytEngineDebug` diagnosis switch was switched off (94 % of the log).
  Not done on purpose: `synchronous=OFF` (crash safety), fetch `cache: 'no-store'` (adds request
  headers), turning off Alt-Svc/HTTP/3. Review: ~/Library/Logs/sofa-efficiency-review-2026-11-17.
- 2026-11-17: **Slim engine browser** (user: as lean as sensible; Build 24). Off in the engine profile:
  new-tab page and its feeds (activity stream, contile, weather, Pocket, preloaded about:newtab),
  history, thumbnails, Safe Browsing updates, telemetry/studies/experiments/crash uploads, add-on/
  search/system-add-on update checks, captive-portal/connectivity probes, search suggestions,
  translations/ML, session store every hour instead of 15 s (SFYTBrowser.m, each with its reason).
  Hard limit: nothing a page can see or that changes requests to YouTube - so page-driven
  prefetch/preconnect, favicons, push, GMP codecs, remote settings (certificate revocation) and the
  spare content process stay. The browser restarts early when idle: past 2.2 GB and no session for
  two memory checks (~10 min) (SFYTEngine.m; the hard limit stays 3 GB).
- 2026-11-17: **Rest mode and thermal-aware load** (user: efficient everywhere, smart, integrated;
  Build 25, review fixes Build 26). "Ausschalten" and the sleep timer end playback (position saved),
  turn the screen off and Sofa rests (SFRest; also when macOS turns the screen off - never while a
  video plays on): no stall pings or pointer watchdog, no prebuffer/focus preload, follows in
  batches (~2 h by day, 4-6 h by night, jittered, SFRefreshBatchStep), the engine's processes at
  background priority (PRIO_DARWIN_BG, SFYTPriority: one serial queue applies the wanted state, also
  to a new or taken-over browser). The engine keeps running (a restart = a new page + attestation,
  bot risk); "Nachts ganz ruhen" (Energie, default off) ends it and the phone connection at night.
  A key or the screen waking ends the rest at once. Fan daemon sofa-fand (helpers/sofa-fand, own
  agent), datagrams only (SFFanLink, interface v1; the daemon does no disk I/O): Sofa sends its
  context (playback + volume, idle, ruhe; heartbeat 30 s, fire and forget) from a bound socket, the
  daemon answers with its thermal level; no answer for 120 s = level 0, a broken datagram keeps the
  last level. Warm = background work waits (prebuffer, preloads, follows/Home refreshes, decorative
  animations), hot = also no new download and an earlier idle restart (1.8 GB, never a restart
  during playback - the hard limit stays 3 GB), critical = new videos at most 720p.
- 2026-11-17: **Quiet disk while idle and resting; RAM where it pays** (user: the disk was heard
  seeking every few seconds; 16 GB, ~11 GB free; Build 27). The engine's Firefox profile runs on a
  512 MB RAM disk (SFYTRamProfile: hdiutil ram://, HFS, no Spotlight/fseventsd); the disk
  profile stays the lasting copy - changed files go back every 30 min awake, every 2 h at most
  resting, and when the browser ends (SQLite through the backup API, so storage.sqlite.exclusiveLock
  is off; files renamed into place, stale WALs removed first, deletions mirrored, caches never). A
  reboot fills the RAM disk from the disk profile again. TMPDIR of browser and display on it (not
  /var/folders: noatime is on, dirhelper would remove files there it thinks unused for 3 days). The
  log waits in memory (30 s awake, 10 min resting; failures, 64 KB, exit and a crash handler write at
  once). The picture cache counts uses itself (SFImageDiskLRU) - noatime leaves st_atime at the
  creation time. Review leftovers: the fan socket is bound again when its path vanishes, a night
  re-stop happens at most once a night (SFYTNight), PIDs written under the lock.
- 2026-11-18: **The site Cache API store stays in RAM** (user; Build 28): `storage/default/<origin>/cache`
  (caches.sqlite + WAL + morgue bodies) is skipped by fill and sync - its database stays locked
  exclusively despite shared locking, so every sync failed on it (night measurement 2026-11-17/18).
  The stale disk copy (bodies copied by Build 27, database never) is removed once, so a browser on the
  disk profile (rollback) starts it empty instead of mismatched. Firefox recreates it after a reboot.
  And the rest of the rest-mode writes, from the night measurement (Sofa/engine ≈97 HDD writes/h of
  ≈1390): the log waits up to an hour at rest (failures and waking write at once), pictures loaded at
  rest stay in memory, the follow batch writes its check times in one transaction at its end, and
  the RAM profile is synced at most every 4 h at rest (2 h before). Left: the sync bursts themselves,
  sofa.db/cache.db in the follow batches, cfprefsd touching a firefox domain (~7/h).

- 2026-11-25: **Sofa im Browser** (user: a PWA as a second, independent UI on the same backend;
  docs/pwa.md, removed 2026-12-05). Sofa serves TLS itself on port 7443 with the tailnet's own certificate (`tailscale
  cert`, read-only; since 2026-12-05 on its own node, see above - no `tailscale serve`, nothing changed on the only way into the Mac), accepting
  only connections to its tailnet addresses; the short name "imac" is learned through a plain-HTTP
  connect redirect on the same port. Pairing with a code on the TV (Einstellungen → Sofa im Browser),
  tokens stored as hashes. Every stream goes through Sofa: YouTube as a second session of the same
  engine page in H.264/AAC (a required codec, `onlyCodecs`) turned into HLS byte ranges, mediatheks
  through the media proxy. Progress, marks and follows go through the TV's own modules. PWA in
  `pwa/` (strict TypeScript, esbuild, hls.js), published by `.github/workflows/pwa.yml`.

- 2026-11-26: **Sofa im Browser: "Auf dem Fernseher abspielen" and downloads** (user; now docs/streaming.md "The TV").
  An item from the PWA opens in the TV's own player through the shell's player host, as with the
  remote (resume, history, marks); something else playing there is replaced only after the PWA asked;
  the browser's own stream of the item ends first (one player per video and person - no second
  YouTube session for a video moved to the TV). A bar "Am Fernseher" follows the TV's player (pause/
  play, stop) through one long-polled status (`SFWebStatus`). Downloads start, cancel, keep and delete
  through `SFDownloads` with the TV menu's choices; tiles follow the chip.

- 2026-11-26: **Sofa im Browser: stored items in every browser, converted on the fly** (user: "das
  Format on the fly transkodieren"; now docs/streaming.md). The PWA tells Sofa the codecs it decodes in MP4; a
  stored item the browser can't play as it is (a downloaded YouTube video's VP9/AV1 + Opus in Safari,
  two separate WebM tracks anywhere) goes through an in-process segmenter on the FFmpeg libraries libmpv
  already uses: fMP4 HLS, each track copied where the browser decodes it, else H.264 / AAC. Encoder
  order: VideoToolbox, x264, then the online H.264 session (user: software encoding allowed, the
  encoder chosen on quality and robustness). Measured: VideoToolbox 1080p30 from VP9 1080p60 at 1.95x
  real time, ~0.6 core at playback pace, VMAF 94.9 at 5.5 Mbit/s; x264 veryfast/zerolatency 1.9x,
  ~1.65 cores, VMAF 89.3 -> VideoToolbox first. Caps from the real-time margin: 1080 lines, the pixel
  rate of 1080p30 (VideoToolbox 1080p60 only 1.17x). Segments made on demand at the requested position
  (a seek = a new job), 4 ahead, stopped when idle or closed, one encoding session at a time.
  VideoToolbox on 10.9: no colour tags, no forced keyframes (constant-rate frames and its exact key
  interval instead), its clock from 0 per job, >= 640 px.

- 2026-11-26: **The web API made ready for native iOS and Android apps** (user; docs/api.md). One
  contract, `api/openapi.yaml` (OpenAPI 3.1), written first and checked by `tools/test-api` (in
  test-all) against a dev instance: every operation, request and answer validated with a strict
  validator of our own (strict TypeScript, no packages, objects closed during the test), scrubbed
  answers recorded into `api/examples/`. Additive throughout, the PWA keeps working: `/api/v1/...`
  beside `/api/...`, `hello` names `api {version, min}` and `features` (clients ask for features, not
  Sofa versions); every error carries a stable `code` beside the German text (`SFWebErrors`); a plain
  HTTP `/discover` (short name → full name) for apps; the pairing screen shows a QR code of
  `…/sofa/pair#host=&code=` (encoder `SFQRCode` in-process; the PWA pairs from it, a native app will
  claim the path as Universal/App Link - needs the user-site repo for `/.well-known/`, see docs/api.md);
  devices record their client (web/ios/android, app, version; schema step 22) and the TV lists it; the
  image key is persistent (0600 file); `formats` (the client's order) also chooses YouTube's session
  codecs - VP9/AV1 + Opus for clients that prefer them, still one engine page, one identity, no extra
  session; a stream reported `paused` lives 4 h instead of 10 min (background play, PiP - an evening's
  interruption; longer is a forgotten one, since iOS ends suspended apps silently), holding no segments
  meanwhile, and "play again on 404/410" is the documented client rule. Not built: the apps themselves.
- 2026-12-05: **Navigation and pictures without flicker** (user: tiles and navigation still blinked on
  the TV). Found with the dev filmstrip (below) and the rows log, five causes: (1) a page rebuild
  (every Home refresh, geo finding, download, info panel step) sent the focus through the first row
  before restoring it - the backdrop faded out and back in, and rows near the top were built while the
  focused ones deep down were torn down and built again (15-19 ms + 35-44 ms render hitches per
  rebuild); now the focus goes straight to its item (`SFFocusMemory`, a focused tile is never let go
  and taken again) and only rows around it exist (3-8 ms, no hitch). (2) A row whose items changed
  was built anew as a whole; now rows keep their layer and every tile whose look is unchanged
  (`SFTileLookKey`, `adoptItem:`) - the rest slide aside (`SFMoveLayer`), a new tile fades in
  (`SFFadeInNew`); `replaceItemsOfShelf:` went (the info panel just sets its page). (3) A picture faded
  in by the image layer's opacity: placeholder - nothing - picture, the progress bar, scrims and titles
  on the picture blinked with it, a watched tile (0.6) ran to 1 and jumped back; now only the contents
  crossfade (tests/units/imagelayer.m), a new source returns to the placeholder without an implicit
  colour animation, a logo's adaptive background is known per picture (no colour change after it
  appears). (4) Push/pop faded both screens at once - black showed through halfway; now the new screen
  fades in over the old one (pop: the closing one fades out over the one below). (5) A picture on disk
  was read inside a download slot and waited behind up to six downloads; the disk copy now has its own
  queue (SFImageCache split from SFLayers). A page's first rows arriving after its entrance fade in;
  the spinner fades out. Regression: test-home 2 (rebuild keeps rows, tiles and the focus) and 7.

- 2026-12-16: **Motion as one system** (user: the thumbs' transitions "flackert manchmal komisch",
  rebuild animations and transitions so they simply make sense, refactor as if planned from the start).
  Measured instead of guessed: the dev motion trace samples the presentation tree once per frame and
  names blinks, flashes and jumps (the filmstrip, ~90 ms a frame, is too slow for 0.2 s moves). The
  cause: a rebuilt row whose scroll offset changed (a channel coming or going before the focus, near
  the row's end) placed its strip at once while its tiles slid from their old places on the strip -
  the focused tile leapt a column aside and slid back (every Home refresh that changed "Jetzt live").
  Probed on 10.9 first: Core Animation's implicit animations do start from the presentation value
  (interrupted fades turn around), so implicit `SFAnimate` stays; an additive keyframe nudges on top
  of a running move. Now: `SFMotion` (Framework) owns durations, the curve and the moves (out of
  SFCore); a rebuild settles everything from where it was shown (kept rows and tiles slide, gone
  ones fade out in place, new ones fade in); a tile's order changes at once (two tiles trading the
  focus swapped which one was drawn over the other halfway); nudges are additive (the old ones jumped
  a tile mid-slide to its target, the keyboard's press snapped from 1.1 to 1); `SFBackdrop` is the
  one backdrop for hero and grid pages (grid pages swapped the picture at every key); the hero's text
  is touched by the latest step only (fast navigation faded it out and in between steps). Regression:
  test-home 9 (fails with the old settling), tests/units/motion.m and motionaudit.m.

- 2026-12-26: **The TV's picture as light** (user, through the Home Assistant session: the TV's Hue strip
  should follow the video's colours and the iMac's brightness). `GET /api/v1/tv/ambient` (feature
  `ambient`, docs/api.md): the picture's defining colour (vivid areas weigh more, black bars left out),
  its luma, the display's brightness; long-polled, a new answer only at a visible change and at most
  every 2 s (Zigbee), a cut under 3/4 s passed over. Measured only while a client asks and the TV
  plays, on the video's render queue: the frame is reduced on the GPU and read back through a pixel
  buffer without waiting (`SFFrameSampler`), measured on a background queue (`SFAmbientColor`).
  Found on the way: since the toolchain links with ld64.lld, a framework's re-exported library is looked
  up by file name in the -L directories first - OpenGL's libGL.dylib resolved to MacPorts' Mesa and
  Sofa no longer linked; MacPorts' libraries are linked by full path now (Makefile).
  Same day, `room` (user: the lamp follows the room when nothing plays): the ambient light sensor in lux,
  read from AppleLMUController's raw channels / 2^14 - exactly the driver's own "CurrentLuxValue", which
  moves only by fifths - smoothed over ~10 s, a new answer at a change of a fifth (at least 3 lux).

- 2026-12-17: **Animations always on** (user: switching them off when warm "bringt vermutlich nicht
  viel"). A warm Mac no longer turns every change into a jump (`SFReducedMotion` removed): the moves
  run in the render server and cost little next to the background work that warm still holds back.

- 2026-12-16: **One component library, one start page** (user: everything uniform and modular,
  the components a standard library so a new app is little work, the logic behind it reusable too).
  Every app built "Weiterschauen" itself and the shell found rows by their titles to add "Später
  ansehen" and the Suche tile. Now the start page is composed once (`SFStartPage`: pure composition,
  unit-tested; the loader gathers the parts): apps deliver only their own shelves and mark the one
  that leads into their sections `navigation`. Shared texts and plumbing moved to Core
  (`SFSearchResultsPage`, `SFUnreachable`, `SFJoin`, `SFNet jsonTask:`). The two hand-built
  instruction screens (YouTube pairing, iPhone install) are one Framework component, `SFGuideScreen`;
  the screens only set what it says and what OK does.
- 2026-12-05: **The web API serves the iOS app only** (user: "as if built new for the iOS app"; the PWA
  and pairing went the same day). `formats` is Apple's HLS codecs (`av01 hvc1 avc1 mp4a`, another
  refused; `SFWebStreamFormats`, `SFAVHLSCodec`): no VP9/Opus delivery, no Opus copy - a stored VP9/AV1 +
  Opus video plays copied where Apple decodes the track (AV1 on a 15 Pro), else H.264/AAC. YouTube's
  client session (`resolveForWebClient:`, `SFYTWebClientCodecs`) is AV1 or H.264 + AAC fMP4 by byte
  ranges. Kept for the app: the segmenter, `SFWebHLS`, AV1 re-encoding of files/HLS for AV1 phones.
  What docs/pwa.md knew about the segmenter, its encoders and measurements, the TV and pictures is now
  docs/streaming.md.

- 2026-12-05: **iOS: Sofa's own player in its own tab, the TV remote seeks, continuity both ways**
  (user: "eigener Custom-Player und eigener Tab ... Spulen in der Fernbedienung ... Fortsetzen jeweils auf
  Fernseher oder App"; docs/ios.md "Playing", "Continuity"). AVPlayerViewController went: one
  `SFIPlayback` (one AVPlayer) shown by the Wiedergabe tab, the bar above the tabs (iOS 26: the tab
  bar's accessory), Picture in Picture and the lock screen. The picture moves to where the playback is
  shown, so Picture in Picture starts by itself from any tab (measured on the device). Five tabs (an
  iPhone shows no more), Einstellungen behind a gear on Start. The scrubber moves by a Core Animation
  animation (no per-frame work), shared with the TV remote. Server: `tv/control seek` (feature
  `tv-seek`, 409 `not_seekable` for live); the TV's state reports the OSD's position and a remote seek
  wakes the status poll - the phone counts on between answers instead of polling faster. Continuity:
  to the TV = pause here, `tv/play at`, this stream ends; to the phone = play here at the TV's position,
  the TV stops (as MENU: it keeps the position) - one player per video and person.
- 2026-12-05: **iOS mirrors the TV's themes** (user: "die mobile app soll die tv app spiegeln", the
  apps' logos were missing; docs/ios.md "Themes"). /info's tokens drive every page, tile, header and bar:
  Core parses them complete (missing -> home -> the TV's base), UI maps them (Mac font names used as they
  are - iOS has the families; a missing face -> the system font of the role's weight). App tiles and
  headers draw the server's `logoImg`; the TV's tile geometry and corners scale with the phone's tile;
  the bars are per navigation item (UIKit carries them over a push) and the tab/status bar follow the page
  in front with the slide. Server: theme colours and tints are sent as the TV's device-RGB numbers (the
  calibrated conversion shifted them by the Mac's display profile).
- 2026-12-06: **iOS player and TV tab, end cards, the TV's remote** (user: now playing and Fernseher "noch
  verbesserungswürdig", YouTube's end cards missing in the app). The play answer carries the creator's end
  cards (feature `end-cards`): each with its place, its window and the item a tap opens - so the client
  needs no ref logic and opens them as tiles. The TV gets a remote in the API (`POST /tv/remote`, feature
  `tv-remote`): the Apple Remote's 7 buttons (and held OK/MENU) plus volume, taken as the remote's own
  presses - the TV tab is the TV's remote, never an empty page. Fixed on the way: the app posted marks to
  `/mark`, the route has always been `/state` (Später ansehen, follow, downloads from the phone failed).

## Dev loop (closed loop, does not disturb the real app)
- **Rule (user 2026-11-04): install every change live immediately after testing**
  (`tools/sofa-deploy`, swap during playback < 1 s) and check in SofaRemote.log
  ("update installed", no "forcing").
- `tools/sofa-dev cycle` = build + invisible instance (`--dev`: offscreen window,
  ActivationPolicyProhibited, muted, no power assertion) + check.
- `tools/sofa-dev do "key down" "shot name" ...` → PNG in /private/tmp/claude-501/sofa-shots.
  Screenshots via `renderInContext` (the window server does not capture offscreen windows;
  video layer, masks and 3D transforms do not appear in them → solve effects image-based,
  e.g. backdrop gradients are baked into the image).
- No web server (removed 2026-11-07; the user views the screen via RustDesk). Measuring on the
  real app: its FIFO `~/Library/Caches/Sofa/sofa.fifo` takes `key <k>`, `framemeter on|off` and `flushlog`
  (writes the lines a rest holds in memory for up to an hour - read a test's log now) only (e.g. `echo 'framemeter on' > ~/Library/Caches/Sofa/sofa.fifo`); dev instances take every
  command over theirs (`sofa-dev do ...`).
- Transitions are invisible to `shot` (it renders the model tree: where animations end). `sofa-dev do
  "filmstrip /path/prefix N MS" "key down"` renders what is on screen (the presentation tree) N times
  MS apart, half size (`SFDevFilmstrip`, dev instances; the log line lists each frame's time); a contact
  sheet: `ffmpeg -i prefix-%02d.png -vf "scale=480:-1,tile=4x3" -frames:v 1 sheet.png`. Faster and
  without looking: `sofa-dev do "motiontrace 2 LABEL" "key right"` samples once per frame and logs each
  blink, flash and jump with its layer, then "motion: LABEL - ... 0 blink, 0 flash, 0 jump; keys ...".
  The frame meter
  counts the main display's frames - a dev instance's offscreen window adds none to it.
- Log `~/Library/Logs/Sofa.log`, stderr `~/Library/Caches/Sofa/dev.stderr`, crash reports
  are reported by `sofa-dev check`.
- CA pitfall: `actionForKey:` must return nil (not NSNull).

## Hardware requirement: Apple Remote aluminium (2011), 7 buttons
Up, Down, Left, Right, Center, MENU, Play/Pause — NO home button. Everything must be
fully operable with it. Mapping: MENU = back, MENU long = home;
Center = OK, Center long = context menu; Left/Right long = seek (player);
In the player: Up/Down (+/-) = system volume (CoreAudio VirtualMasterVolume,
1/16 steps, HUD), holding repeats. Play/Pause = playback. Long-press detection in the helper
(timing), the web viewer maps exactly these buttons. No feature may require keyboard/mouse
(text input for search → own on-screen keyboard).
- 2026-11-05: **Mixed Home rows from all apps** (user: apps feature content on Home, mixed lists
  filled from several apps). Concept: topics defined in Core ("Jetzt live", "Highlights"), apps
  contribute per topic (`homeFeatures:`), structurally from their start page (live = kind live,
  highlights = the editors' lead shelf; no title heuristics), merged round-robin in registry
  order, app logo on every tile, stored + refreshed every 30 min. Home only offers what plays
  here: `drm` and items whose `geoRegion` the device is outside of are left out (region state
  learned from geo checks, ZDF probes once). Found while testing: Das Erste outside DE is NOT
  blocked (302 to the `int` feed, `isGeoBlocked` only means "programmes partly replaced") ->
  ARD needs no region; ZDF `/de/` paths are hard 403. Next topic candidates: "Nachrichten"
  (tagesschau API / ZDF heute / ORF ZIB from proper raw sources), Dokus/Filme; YouTube stays out
  (bot-flagged IP, keep requests minimal).
  Review (background agent, same day) fixed: row signature now over the full stored item (a new
  broadcast changes ref/drm/subtitle under the same id), region knowledge only from definite
  answers (2xx/403/451/wrong text; 5xx, refused HEAD, network errors teach nothing; outside valid
  6 h, inside 24 h), a topic an app leaves out keeps its old items (ORF on a failed request),
  showsSourceMark not copied (leaked into "Später ansehen"), badges stored. Regression: tools/test-home.
- 2026-11-17: **No system sleep from Sofa any more** (user; removed, brought back, removed again the
  same day - Build 24). The iMac hung waking from sleep: it ran on from RAM (ssh worked) but the disk/
  SATA link did not come back after standby - disk errors, nothing could be written (host diagnosis
  ~/Library/Logs/crash-diagnose-2026-11-17/bericht.md, Nachtrag 4). Sofa's "Energie -> Ruhezustand"
  (`pmset sleepnow`) was practically the only trigger (pmset sleep 0). The entry and SFPower
  systemSleep are gone; switching off is the display only ("Ausschalten", sleep timer).

## Backlog (user requests — open items with their state; history: docs/backlog-history.md)

Each item: what is open, the latest measured state, where its history is. Done items leave the list
(their history stays in docs/backlog-history.md, the decision log above, git).

Standing rules (not items): robustness by design (readiness signal + timeout, watchdog, a regression
check per incident); a background review after every larger building block; a UX and robustness
sweep of the whole app - findings become items here.

- [ ] **YouTube bot checks** (2026-11-07 analysis). Done: view reporting as youtube.com's player
      (lib/report.ts), human download pace (SFDownloadBudget), the engine outlives restarts.
      State 2026-12-01: no bot check in the log since 2026-11-15 (Sofa.log + .1). Open: the
      question of the first request after a breaker pause (foreground rather than the download that
      ran into it) - answer only if checks come back. Rule stays: no production restarts for testing.
- [ ] **YouTube start: the playback's first SABR run waits ~4 s** (server-ordered backoff of answer
      1, the ad context; the web player pays it once per playback too). Continued runs (seek, audio
      recovery) are fixed: 2026-12-01 log, n=2075, median 107 ms, p90 1.35 s (new runs n=3745,
      median 4.1 s). Open: compare the first run with youtube.com's own player on this IP (live
      test, opt-in, daytime) - only then decide whether anything in request 1 differs.
- [ ] **Playback performance** (mpv, without quality loss). State 2026-12-01 (150 plays since
      11-15): 0 dropped frames up to 30 fps; 60 fps 0.025 % dropped (620 frames in 11.4 h, was
      0.37 %), 0 delayed; Sofa's CPU while playing: median 22-24 % of a core up to 30 fps, 41 % at
      50/60 fps. Open: only if heat or the PSU call for it - decoder threads, scaler, the render
      path's copies, each with a before/after measurement. hwdec stays off (VideoToolbox fails on
      10.9).
- [ ] **Whole-UI smoothness** (no hitch > 33 ms in navigation, 60 fps animations). Done: hero text
      off the main thread, shadow paths, baked fades. Open: the rare slow phases (26-41 fps) -
      catch one in the production frame-meter lines with GPU stats and a time stamp.
- [ ] **Main-thread stalls at launch** (behind the launch screen, delay Home only): ~0.5 s cold -
      _setPresentationOptions (system), SFFollows init (~60-100 ms, async needs a readiness gate
      joined to Home's whenRestored), SFStore's first page reads. Weigh against the SSD upgrade.
- [ ] **Quick menu, Bluetooth headphones**: done and verified with AirPods Max. Open: see the
      dead-output fallback live once (headphones held by another device); idea: battery level via
      Apple's AAP over L2CAP (research whether IOBluetooth on 10.9 opens it cleanly).
- [ ] **Design system**: app architecture done (2026-11-05). Open when a second user appears:
      settings and context-menu contributions per app, a component gallery (`open gallery`),
      docs/ui-framework.md, motion/spacing tokens.
- [ ] **Test flakes under load** (watch; a failing suite keeps its logs in /tmp/sofa-testall-failed):
      test-downloads 8c "timeline shaded end to end" (2026-11-09, not seen since); test-sofa-yt
      Firefox start hang (mitigated, "firefox.ts: start hung"); test-playback 8 end screen
      (2026-12-01 22:20 under test-all: the second OK on the follow tile and MENU got no reaction,
      green alone) - read the kept log at the next occurrence before touching the check.

## Display sleep/wake
- macOS manages the timeouts (pmset displaysleep 5, sleep 0); Sofa has NO power
  management of its own.
- SofaRemote: EVERY IR press → `IOPMAssertionDeclareUserActivity` (IR is grabbed
  exclusively, otherwise macOS doesn't see the keys → the display would turn off while navigating).
  Display off (IODisplayWrangler CurrentPowerState<3 or CGDisplayIsAsleep) → the first
  press only wakes (is swallowed).
- Player: NoDisplaySleep + NoIdleSleep assertion during playback, released on pause/end.
  No permanently active audio device (blocked sleep with Kodi).
- The remote wakes from real system sleep via firmware; not reliably from DarkWake.

## Update mechanism (user requirement: immediately, even during playback)
`tools/sofa-deploy` → build into /Applications/Sofa.app.staged. SofaRemote checks every 3 s,
sends the app msg 1000 (SF_MSG_PREPARE_UPDATE): the app saves resume.json (screens via
restoreKey "app:<source>", running item + position), shows "Sofa wird aktualisiert …",
flush, exit. The helper swaps the bundles (old → Sofa.app.prev), `launchctl start de.sofa.app`,
exits (KeepAlive starts a new helper). The new app restores the area + video at
position −2 s. Tested 2026-11-03: ~1 s interruption.
Rollback: rename /Applications/Sofa.app.prev back.
Details: the app exits with `_exit(0)` (exit() hung in framework handlers). de.sofa.app has
KeepAlive{SuccessfulExit=false} (crash → restart). The helper checks process exit via kill(pid,0),
relaunches Sofa if it was running, verifies the
start (up to 6 attempts), ignores keys during the swap.
Remote-shell note: launchctl/open from the Tailscale SSH session (background session) have no
effect in Aqua → `sudo launchctl bsexec <loginwindow-pid> sudo -u imac launchctl ...`.

