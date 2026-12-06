# Sofa for iOS

Status: design 2026-12-05, being built. The native client of Sofa for iPhone and iPad. It talks to the Sofa
on the TV over the tailnet through the web API (docs/api.md, `api/openapi.yaml`; playback:
docs/streaming.md). **The iOS app is the only client besides the TV** - the PWA went on 2026-12-05 and
the API is shaped for what the app needs (Apple's HLS codecs; below, "Open in the API") - no Android client.

## Toolchain: built on the iMac (Mac OS X 10.9), no Xcode

| Step | Tool |
|---|---|
| Compile, link | clang-22 (MacPorts) with the iOS SDK of Xcode 27.2 (`~/Developer/SDKs/iPhoneOS27.2.sdk`), `ld64.lld` |
| Sign | `rcodesign` (port `apple-codesign`): Apple Development certificate + development profile |
| Certificates, devices, profiles | `app-store-connect` (same port) through the App Store Connect API |
| Install, launch, screenshots, syslog | `go-ios` (port `go-ios`) over `usbmuxd` (MacPorts' daemon), iOS 17+ developer tunnel in userspace |

- Objective-C with ARC and UIKit; layout in code (no Interface Builder: `ibtool` doesn't exist here, and
  code is reviewable). No Swift (no Swift toolchain on 10.9) - and none needed.
- `clang --no-default-config`: the Mac's clang config is for macOS 10.9 targets (`TARGET_OS_OSX=1`).
- The SDKs after iOS 26 require the **scene life cycle** (`UIApplicationSceneManifest`).
- The iOS 27 SDK's stubs list `arm64e.x1`; LLVM 22.1.8 needs the backport of upstream b8007a8e40
  (llvm-22 overlay patch 0200) to read them.
- Deployment target iOS 17 (the API, the developer tunnel and the codecs below need nothing older).
  Newer UIKit (iOS 18's `setTabBarHidden:animated:`, iOS 26's tab accessory) is asked with
  `respondsToSelector:`: `@available` needs compiler-rt's iOS builtins (`__isPlatformVersionAtLeast`),
  which MacPorts' clang doesn't ship.
- Secrets and identities live outside the repo (`~/.config/sofa-ios/`: API key, signing key + certificate,
  profile); the build reads the bundle id and team from the profile. The repo is public.
- **No asset catalog** (`actool` doesn't exist here): the icon is plain PNGs (`CFBundleIcons`). That is
  enough for development installs; the App Store and TestFlight want an `Assets.car` - not needed now.

`tools/ios` builds (`build`), installs and launches on the test iPhone (`run`), and takes screenshots of
named screens (`shot`); see "Testing".

## Distribution

Development-signed, for the devices in the profile (the user's iPhones and iPad). Sofa itself offers the
newest build: `tools/ios publish` puts it into Sofa's data folder (`ios/Sofa.ipa`, `ios/app.json`), and
Sofa's root page is the install page (`src/Library/SFWebIOSApp`).

- Typing `sofa/` in Safari reaches port 80 of Sofa's own tailnet node (docs/api.md "Finding Sofa"). Sofa
  redirects to `https://<full name>/`, because the tailnet certificate is for the full name.
- The page's `itms-services://` link hands iOS's installer `/ios/manifest.plist`. The manifest names
  the package `/ios/Sofa-<build>.ipa`; the build is in the name so no stale copy is served.
- Installing again updates the app in place.
- Nothing here needs a token. Sofa answers only in the tailnet, so the tailnet is the boundary (the API
  itself also asks who the device is: "Connecting" below).
- Standard ports: the node is Sofa's own, in userspace, so it listens on 443 and 80 without root - no
  helper, no pf rule. (Before the node: the Mac's name, `imac/` - on 10.9 only root may listen below 1024,
  so the LaunchDaemon `de.sofa.ports` opened 443 and 80 and `SofaPorts` handed the sockets to Sofa; kept
  while clients move: docs/api.md "Moving to Sofa's own node". Links and redirects there keep the port the
  client addressed, its `Host` header.)
- First install on a phone: Einstellungen → Datenschutz & Sicherheit → Entwicklermodus (it appears once
  a development-signed app is on the device).
- **The dev portal** (a separate service on the Mac, not part of Sofa) becomes the one distribution point
  for all of the user's iOS apps. `tools/ios publish [DATA] [--notes TEXT]` hands the build to it through
  its CLI (`DEV_PORTAL_CLI`, else `devportal` on the PATH or in `/usr/local/bin`: `publish <ipa> [--notes TEXT]`) and, until the
  portal is verified live, still to Sofa's data folder as above. Without the CLI the portal step is
  skipped and says so. With a portal configured, app.json also names the app's page there (`portal`,
  `<portal>apps/<bundle id>`) and Sofa's install page sends „Sofa installieren" to it; Sofa's own
  manifest and package stay served until the portal is verified live, then they go.

## Updates

The app asks the dev portal whether a newer build is published and offers it; it also warns before its
provisioning profile runs out. iOS can't update an app silently: iOS's installer (the portal's
`itms-services://` link) asks the viewer and installs over the app (same bundle id: the data stays).
- **Opening the installer**: „Aktualisieren" opens the portal's install page `<page>/install` (https), not
  the `itms-services://` link: Safari comes to the front, follows the page's 302 to the link and shows the
  installer's prompt, and with Sofa in the background the update installs within seconds. Opened from
  inside Sofa, the link left the install "pending" in iOS (appstored) for as long as Sofa stayed in front
  (measured on the test iPhone, 2026-12-05). The page is opened as `x-safari-https://<host><path>` (iOS 17+:
  always Safari): with Firefox or Chrome as the default browser the plain https URL opens there, and they
  don't hand the redirect to iOS's installer. When that can't be opened (older iOS), the https page, then
  the link itself (`DPRelease installURLs`, `DPOpenInOrder`); the link alone when the portal names no
  usable page (https, no query). The installer also asks for the package with `HEAD` first - a portal
  must answer it (the size), or the install hangs ("Unable to determine download size").

- **Which portal**: `tools/ios build` writes Info.plist `DevPortalURL` from
  `~/.config/dev-portal/portal.json` (`{"url": "https://<full MagicDNS name>:<port>/"}`, local to the Mac,
  never in the repo). Without it the app asks nothing and shows nothing about updates.
- **The contract** (fixed by the portal): `GET <portal>api/apps/<bundle id>?installed=<CFBundleVersion>` → 200 `{bundle, name,
  version, build, notes | null, install, page}`, and `GET <page>/install` answers 302 to `install`; 404 `{code: not_published}`; 403 `{code: not_allowed,
  message}`; 503 `{code: not_ready}`. `installed` reports the build this device runs: the portal's
  catalog (and its Portal app) shows per device which build it has - no app can see the others. An answer that decides nothing (503, the network, an answer no
  portal gives) keeps what the app knew and is asked again after 1, 2, 4 … at most 300 s, only while the
  app is in front - an update is never urgent.
- **When**: whenever the app comes to the front, and when Settings opens. The published `build` is
  compared with the app's `CFBundleVersion` (period-separated integers, part by part).
- **The notice** (`UI/SFIUpdateBanner`): a card above the tab bar - „Neue Version verfügbar", the version,
  „Aktualisieren" and a close button. **Never while something is in the player** (anything in the bar
  above the tabs, also paused: installing replaces the app); it appears once the player is closed and goes
  when something starts. Closed, it stays away for that build until the next launch (a newer build is news).
- **Settings → App**: the installed version, „Gültig bis" (the profile), a newer build with
  „Aktualisieren" (asking first while something plays) and what the portal said (current, nothing
  published, the portal's refusal, not reachable) and the release notes.
- **The profile's expiry**: a development profile lasts a year at most; after its `ExpirationDate` iOS no
  longer launches the app. The app reads its own `embedded.mobileprovision` (`DevPortal/DPProvision`): a
  CMS (PKCS #7) SignedData message whose encapsulated content is the profile's XML property list, stored
  as it is - its bytes run from `<?xml` to the first `</plist>` after it; nothing else is guessed (iOS
  checked the signature at install, and has no public CMS API). From 30 days before, Settings shows it
  in red with „Die App läuft in N Tagen ab. Auf dem Mac muss eine neue Version veröffentlicht werden.",
  and the same notice appears (closed: again after the next launch or a day later) - unless an update is
  published, whose notice comes first: installing it is the way out. `tools/ios test` checks the reader
  against the real profile when it is on the Mac.
- **Code**: `DevPortal/` is the portal's client, Foundation only and free of Sofa (other apps share it):
  `DPRelease` (the answer, build comparison), `DPUpdateCheck` (asking, retries), `DPProvision`,
  `DPNotice` (when a notice shows). Unit-tested on the Mac (`ios/Tests/DPTests.m`, a transport of its
  own - no portal needed). Sofa's side: `App/SFIUpdates` (Info.plist, the playback, the banner),
  `Screens/SFIAppSection`.
- **Trying it on the phone without the portal**: `tools/dev-portal-mock IPA` serves the portal's contract
  for that IPA on the tailnet (the release, `<page>/install`, the manifest, the IPA with `HEAD`; the
  machine's certificate, port 7450; `--answer not_published|not_allowed|
  not_ready`, `--build`, `--notes`). Build the newer IPA with a portal config naming the mock, then install
  an older one over the phone's (`SOFA_IOS_BUILD=N tools/ios run`) and tap „Aktualisieren".

## Structure (`ios/`)

Layers as on the Mac (docs/architecture.md), one responsibility per file, at most 500 lines (check-arch):

- `Core/` - Foundation only, no UIKit, so it also builds and is unit-tested on the Mac: the API client
  (`SFIAPI`: requests, `{error, code}` errors), the connection (`SFIConnection`: which Sofa, whether it
  lets this device in), the model (`SFIItem`, `SFIShelf`, `SFIPage`, ... parsed from the API's JSON
  as the spec names it), formats (which codecs this device decodes), the status long poll.
- `UI/` - the design system: Sofa's themes (below, "Themes"), tiles in the TV's styles (landscape,
  poster, circle, app, wide, button), rails and grids, the brand, the bars, pictures with a cache.
- `Screens/` - connecting, home, an app's start page, pages, show, search, downloads, settings.
- `Player/` - playing (below): `SFIPlayback` (the one playback, +Stream: Sofa's side), `SFIVideoSurface`
  (the picture, Picture in Picture), `SFIPlayerControls`, `SFIPlayerScreen` (the tab), `SFIPlayerBar`
  (above the tabs), `SFINowPlaying` (lock screen); `UI/SFIScrubber` is shared with the TV remote.
- `TV/` - the TV as a remote target (`SFITvNowCard`: the remote with its scrubber) and `SFIContinuity`.
- `DevPortal/` - the dev portal's update client (Foundation only, no Sofa code: "Updates").
- `App/` - `main`, the app and scene delegates, `SFIUpdates` (the app's own updates), the root navigation: the tabs Start, Suche, Wiedergabe,
  Fernseher, Downloads (five: an iPhone's tab bar shows no more without "Mehr"); Einstellungen behind
  the gear on Start.

## Themes: the phone mirrors the TV

Every area looks as on the TV: Sofa's own screens in the **home** theme (Start, Suche without an app,
Fernseher, Downloads, Einstellungen, the player), each app's pages in its theme (its start page, a show of
it, its search). `GET /info` sends every theme's tokens (the TV's `src/Framework/SFTheme`: colours, fonts,
the tile corner, light or dark, wordmark, logo picture, header mark); pages and items name their theme.

- `Core/SFIThemeTokens` (Foundation): a theme parsed and complete - a token it lacks (or of the wrong type)
  is home's, home's are the TV's base (`SFTheme +base`), so drawing never meets a gap. Colours as the spec
  writes them (`rgba()`, tints `#rrggbb`) in the TV's own numbers (device RGB, as the TV puts them on screen).
- `UI/SFITheme`: the tokens as UIKit colours and fonts, by name (`SFIInfo theme:`; unknown -> home).
  **Fonts**: the API names the Mac's faces; iOS has the families the themes use (Helvetica Neue incl.
  Condensed Black, Avenir Next, Gill Sans, Menlo), so the name is used as it is. A face iOS lacks falls
  back to the system font of the role's weight (regular, medium, bold; heavy for a wordmark) -
  deliberately, never another theme's face. Read text follows Dynamic Type up to 1.5x (the phone's type
  scale `SFIType`: page title, shelf header, body, tile title and line); marks (wordmark, badges) stay fixed.
- **Geometry** (`UI/SFIMetrics`): a landscape tile is sized for the phone (a rail shows a little more than
  two); every other style and the gaps keep their TV size relative to it (SFTile's metrics). The theme's
  corner (TV design units) is scaled in the same proportion as the tile (`cornerForWidth:tvWidth:`).
- **The page** (`SFIPageScreen`, `SFIShelvesView`): the TV's ground (backgroundTop running into background,
  fixed behind the content: `SFIPageBackground`), shelf headers in the bold face (capitals where the theme
  says so), below an app's start the page's title over its backdrop (`SFIPageHeader`).
- **The header** (`SFIBrand`): the TV's top left - the app's logo picture, else the header mark (play
  pill, bar, dot) and the wordmark in its face and colour - at half the TV's design units, in the
  navigation bar after the back chevron; "Suche" (the magnifier) for an app that searches.
- **Tiles** (`SFITileCell`, SFTile's styles): app tiles with the app's logo fitted on its tint (inset
  14 % / 27 %, the TV's), else its wordmark in its own theme; wide tiles with the title in the picture;
  the badge top left (LIVE red, else accent), duration bottom right, the TV's download chip bottom left,
  the progress in the theme's colour (watched: full and the picture dimmed; live: the programme so far).
  A touch shows the TV's focus frame in the theme's focus colour.
- **Bars** (`SFITheme+Bars`, `UI/SFINavigation`): each page's navigation bar is set on its navigation item
  (clear over the page's top, the page's ground blurred once content scrolls under it; controls in the
  focus colour), so UIKit carries it over while pages slide. The tab bar and the status bar follow the page
  in front along with the slide (and back when a swipe back is let go); a tab change crossfades.
- **Light themes** (ORF): dark status bar, the light system style for the page's controls (menus,
  refresh), light bar materials.
- **The player**: the scrubber's bar in the seek-bar colour of the playing item's theme (the TV's player
  bar), on the phone and on the TV remote.
- **Nothing jumps**: a page's theme is known before the page (the tile that opened it names it), so the
  bars change with the slide; the page is shown once `/info` and its brand's logo are there (logos are
  loaded once after `/info`; a slow one: the wordmark after 3 s, and the brand never changes once shown).
  Pictures are decoded at the size shown (logos fitted, transparent), cached ones drawn at once, others fade in.

## Connecting

There is no code and no token. Sofa lets a device in by its tailnet identity (docs/api.md "Access"):
the owner's devices may, others hear why not. So connecting is only finding Sofa:
- **"Sofa öffnen"** on the install page: `sofa://connect?host=<full name>&port=<port>` (the app's URL
  scheme, `CFBundleURLTypes`) - the port the page was reached on;
- or **typing Sofa's short name** ("sofa"): `GET http://<short>/discover` gives the full name and port
  (port 80; then 7443, where a Sofa from before its own node answers). Plain HTTP to a one-label name is
  allowed by ATS's `NSAllowsLocalNetworking`.

Only tailnet names are accepted (`<name>.ts.net`: Sofa's certificate is for its MagicDNS name), from a
link and from `/discover`; another host gets a German note. Then `GET /api/v1/hello` (`Core/SFIHello`):
- `allowed` - the app shows Sofa and keeps the host (defaults);
- refused (`allowed: false` with `refusal`, or 403 `not_allowed`, the only real no) - the connect screen
  shows Sofa's `refusal` ("Kein Zugang") and "Erneut versuchen";
- **undecided** (503 `not_ready`: Sofa's tailnet lookup is pending or failed, or it doesn't know the people
  yet after a restart; or a network error) - nothing changes, and the app asks again by itself
  (`Core/SFIBackoff`: 1, 2, 4 … at most 30 s, only while the app is in front). Connecting meanwhile shows
  "Sofa prüft den Zugang …"; a page answering `not_ready` keeps loading and asks again.

**Sofa moved**: hello's `address` (feature `address`) names where Sofa is to be used. When it names
another host than the one in use (Sofa moved from the Mac's name to its own node), the app connects there
by itself and keeps it once that hello says allowed; until then the old host stays.

The app asks `hello` again whenever it comes to the front, and any `403 not_allowed` answer shows the
refusal: the owner may have changed on the TV (Einstellungen → Sofa auf dem iPhone). Settings → "Anderen
Mac wählen" forgets the host.

**The Sofa in use is replaced only by a yes.** `sofa://connect` can be opened by any app or web page: when
a Sofa is in use and the link names another one, the app asks first ("Zu „<Mac>“ wechseln?",
Wechseln/Abbrechen), and switches only once the new Sofa's `hello` says allowed - refused or unreachable,
the Sofa in use stays and the app says why.

## Playing

Sofa's own player (the TV's player is the reference: its bar, remaining time and "Endet um"), in its own
tab **Wiedergabe**, so a video plays on while one browses the other tabs:

- **One playback** (`SFIPlayback`): one `AVPlayer` for the app's life; the tab, the bar above the tabs,
  Picture in Picture and the lock screen all show it. A tap on a video opens the tab and plays.
- **The picture** (`SFIVideoSurface`, an `AVPlayerLayer`) moves to where the playback is shown: the
  player tab, else the bar's thumbnail on every other tab. So Picture in Picture starts by itself when
  the app goes to the background from any tab (`canStartPictureInPictureAutomaticallyFromInline`), and
  the picture never stops while browsing. In the background without Picture in Picture the layer lets
  go of the player and the sound plays on (`UIBackgroundModes` `audio`, `AVAudioSession` `.playback`).
- **Controls** (`SFIPlayerControls`): play/pause, ±10 s (buttons and a double tap on either half),
  the scrubber with elapsed and remaining time (`UI/SFIScrubber`), close, AirPlay (`AVRoutePickerView`,
  video devices first), Picture in Picture, full screen. They stay while paused, loading or failed and
  fade 3.5 s after the last touch while playing (VoiceOver: they stay). A failure shows Sofa's words and
  "Erneut versuchen". Below the picture (`SFIPlayerInfoView`, over the picture's blurred glow,
  `UI/SFIGlow`): the channel with its picture (a tap: its page on Start), the title, "Endet um", the
  actions as Apple's TV app lays them out - Fernseher ("Auf dem Fernseher fortsetzen"), Kanal/Sendung,
  Mehr (the item's options) - and the description. Nothing playing: the TV's video, big, with "Auf dem
  iPhone fortsetzen" when the TV plays one, else what the tab is for and „Videos entdecken“ (Start).
- **End cards** (`SFIEndCardsView`, `Core/SFIEndCards`; docs/api.md "End cards"): the creator's end
  screen over the picture - each element at its place over the video (letterboxing left out), in its time
  window (also paused; a seek back hides it): thumbnails with their title (a playlist with its list
  mark), the channel's circle, the follow circle with „Folgen“/„Gefolgt“. A tap: a video plays here, a
  playlist or channel opens its page on Start (the playback goes on in the bar), follow follows at once
  (taken back if Sofa refuses). While the cards are up they have the picture: the controls fade after
  3.5 s also when paused or ended, a tap on the picture swaps between them (cards never cover the
  controls).
- **Full screen**: turning the phone (only the player tab turns; the others stay portrait) or the
  button (it turns the phone: `requestGeometryUpdate`) - the tab bar, status bar and home indicator go.
- **The bar above the tabs** (`SFIPlayerBar`): the moving picture, title, channel, play/pause, close; a
  tap opens the player. iOS 26: the tab bar's own accessory (`UITabAccessory`); before, a bar of its own
  above the tab bar with the tabs' content inset by it.
- **Lock screen, Control Center, headphones** (`SFINowPlaying`): Now Playing (title, channel, picture,
  duration, position, rate) and the remote commands play, pause, ±10 s and the position bar.
- **Smooth and frugal**: the scrubber's bar moves by a Core Animation animation to the end at real time
  (no work per frame, smooth at any frame rate); it is set again only when the position jumps or the
  state changes, its texts once a second. Dragging a stream's scrubber seeks on release only (every look
  would fetch a segment); a video on the phone shows the spot while dragging.

Sofa's side: `POST /play` with `formats` = what the device decodes in hardware of Apple's HLS codecs,
best first: `av01` (where `VTIsHardwareDecodeSupported` says so, iPhone 15 Pro and later), `hvc1`,
`avc1`, `mp4a`. The player reports to `POST /stream/<id>` (playing, paused, buffering, ended, closed,
failed with the error) and resumes at `start`; a 404/410 of the stream means play again and seek
(docs/api.md "Client rule"). A video kept on the phone plays with no network (`SFIOffline`); its
position is remembered on the phone.

## Continuity

One playback moves between the phone and the TV with its position (`TV/SFIContinuity`):
- **"Auf dem Fernseher fortsetzen"** (player): the phone pauses and sends the item with its position
  (`POST /tv/play` `at`, asking before replacing another video). Once the TV plays it, the phone's
  stream is closed (Sofa ends it too: one player per video and person) and the player here stays paused
  at that spot, ready to take it back; the app shows the TV tab. Keeping the TV's video leaves the phone
  as it was (and playing again if it played).
- **"Auf dem iPhone fortsetzen"** (TV tab, and the empty player tab while the TV plays): the phone plays
  the TV's item from the TV's position now, and once the phone plays (its first `playing`, the readiness
  signal) the TV **stops** (`tv/control stop`) - as MENU leaves the TV's player: it keeps the position in
  its history. A phone that fails, or hasn't started within 90 s, leaves the TV running and says so. That is the mirror of the TV taking a video from
  the phone (whose stream ends), so a video never plays on both.

## The TV

Send to the TV (`POST /tv/play`, asking before replacing with `replace`), control it (`/tv/control`), and
follow what it plays and the TV's downloads through `GET /status?since=` (a long poll, at most 25 s).
The TV tab is a remote like the player (`SFITvNowCard`, over the picture's glow): the picture, the state,
the title, the channel and "Endet um", the scrubber with the times, ±10 s, the big play/pause, "Auf dem
iPhone fortsetzen", Beenden. Below, always - also when the TV plays nothing (then a line says what to
do) - **the TV's remote** (`SFITvRemoteView`, feature `tv-remote`): a click pad (tap an edge or swipe
for the arrows, the middle for OK, held: the TV's options), MENU (held: the quick menu), Play/Pause and
the volume - each press felt and sent as `POST /tv/remote`. Then the TV's downloads with their progress. The position is counted on between status
answers (`Core/SFITimeline` `SFITvClock`: the status answers at every change, so between answers the TV
plays steadily) - no faster polling. Dragging or ±10 s sends `tv/control seek` (feature `tv-seek`) and
shows the target at once; status answers that overtake it are ignored until the TV's answer to the seek
(its state right after it) arrives.

## Downloads (offline on the phone)

A phone's copy always comes from the TV's copy (`ios/Offline/SFIOffline`), so no new API is needed:

1. "Aufs iPhone laden" asks the TV (`POST /state`). If it has no copy yet, it marks `download: true`. The
   TV loads at its own pace, so the sources see no extra traffic. While the app is in front it checks
   again every 15 s.
2. When the TV's copy is done, the app asks for its stream (`POST /play` with the device's formats, so
   VP9/Opus are converted to what AVPlayer plays). `AVAssetDownloadURLSession` fetches the whole HLS
   stream in the background and the system resumes it. Afterwards the stream is closed (`closed` report).
3. The list (Application Support/Sofa/offline.json) survives restarts. A download the system lost counts
   as failed, and a tap retries it. The tab "Downloads" plays a finished one with no network
   (`SFIPlayer playOffline:`), remembers the position on the device and deletes on swipe.

## Testing

- `tools/ios test`: `Core/` and `DevPortal/` are compiled for the Mac too and checked against the API's
  recorded answers (`api/examples`, written by `tools/test-api`) and the portal's contract.
- `tools/test-ios`: the app on the test iPhone. The phone is plugged into the iMac, has no passcode,
  Auto-Lock is off and it is in the tailnet. A dev instance of Sofa serves the Example app's local media
  on the tailnet. It has its own port (7444), the machine's tailnet certificate and throwaway data; the
  real Sofa keeps running. The app is installed and connected by a launch argument (`-SofaConnect` with the
  dev instance's host); the dev instance lets the phone in by its tailnet identity, so the phone must be
  logged in to Tailscale as the tailnet's owner. Then every tab is screenshotted (`-SofaTab start|search|player|tv|downloads|settings`)
  and the phone's crash reports are checked. Then the themes side by side: the Example app's start page
  on the phone (`-SofaApp example`) and Home and that page on the dev instance's TV (its `shot`):
  `build/ios/shots/test-app.png` next to `tv-home.png` / `tv-app.png`. Then the player, driven by `tools/ios-remote` with the
  phone's volume all the way down (`mute`): a video plays (`-SofaPlay <id>`: one of the start page; the
  dev instance's media is a 5-minute clip with a clock in the picture), its controls, landscape full
  screen, the bar above the tabs, Picture in Picture on the home screen, and continuity both ways with
  the dev instance's TV player (muted, offscreen) and the remote's seek - checked in the dev instance's
  log and on the screenshots. `--keep` leaves the dev instance running for manual tries.
  Launch arguments live in `NSArgumentDomain` only, so nothing of them is kept.
- `tools/ios-remote`: the whole phone under remote control, for what launch arguments can't reach
  (system dialogs, Settings, gestures in the app). It uses Appium's WebDriverAgent, the pinned release's
  unsigned device build, checksummed. The build is re-signed with a second development profile
  (`~/.config/sofa-ios/wda-dev.mobileprovision`), run as a UI test by go-ios and reached on
  localhost:8100. Commands: tap, touch by label (scrolled into view), swipe, type, alert, home, open
  an app, turn the device (`orient`), the volume all the way down (`mute`), the element tree, screenshots.
- What iOS draws outside the app (lock screen, Picture in Picture, AirPlay) is checked with
  `tools/ios-remote` screenshots. What needs eyes and ears (sound, the TV) is checked by the user.

## Open in the API

- what the TV's options menu offers for its own library and the API doesn't reach yet: Platz schaffen,
  Alle Downloads löschen (a show's).
