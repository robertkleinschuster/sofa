# Sofa for iOS

Status: design 2026-12-05, being built. The native client of Sofa for iPhone and iPad. It talks to the Sofa
on the TV over the tailnet through the web API (docs/api.md, `api/openapi.yaml`), like the PWA does today.
**The iOS app is the only client besides the TV.** Once it can do everything the PWA does, the PWA goes,
and the API is reshaped for what the app needs (below, "API after the PWA") - no Android client.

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

- Typing `imac/` in Safari reaches port 80. Sofa redirects to `https://<full name>/`, because the tailnet
  certificate is for the full name. `imac:7443` works the same way, keeping the port.
- The page's `itms-services://` link hands iOS's installer `/ios/manifest.plist`. The manifest names
  the package `/ios/Sofa-<build>.ipa`; the build is in the name so no stale copy is served.
- Installing again updates the app in place.
- Nothing here needs a token. Sofa answers only on its tailnet addresses, so the tailnet is the
  boundary. Links and redirects keep the port the client addressed (its `Host` header).
- Standard ports: on 10.9 only root may listen below 1024. `tools/standard-ports install` sets up the
  LaunchDaemon `de.sofa.ports`: launchd opens 443 and 80 and runs `SofaPorts` (`ports/SofaPorts.c`) as
  Sofa's user. `SofaPorts` passes the listening sockets to Sofa over `~/Library/Caches/Sofa/ports.sock`
  (0600). Sofa serves them like its own port 7443, with the tailnet filter and TLS or the redirect.
  There is no pf rule and no root code of Sofa's own.
- First install on a phone: Einstellungen → Datenschutz & Sicherheit → Entwicklermodus (it appears once
  a development-signed app is on the device).

## Structure (`ios/`)

Layers as on the Mac (docs/architecture.md), one responsibility per file, at most 500 lines (check-arch):

- `Core/` - Foundation only, no UIKit, so it also builds and is unit-tested on the Mac: the API client
  (`SFIAPI`: requests, the bearer token, `{error, code}` errors), the account (`SFIAccount`: host + token,
  the token in the Keychain), the model (`SFIItem`, `SFIShelf`, `SFIPage`, ... parsed from the API's JSON
  as the spec names it), formats (which codecs this device decodes), the status long poll.
- `UI/` - the design system: Sofa's themes (`/info` sends every theme's tokens), tiles in the TV's styles
  (landscape, poster, circle, app, wide, button), rails and grids, pictures with a cache.
- `Screens/` - pairing, home, an app's start page, pages, show, search, downloads, settings.
- `Player/` - playing (below).
- `TV/` - the TV as a remote target.
- `App/` - `main`, the app and scene delegates, the root navigation.

## Pairing

The TV's pairing screen shows a 6-digit code and a QR code of
`https://robertkleinschuster.github.io/sofa/pair#host=<full name>:<port>&code=<code>`. The app pairs by
- **scanning the QR code in the app** (AVFoundation's QR reader; `NSCameraUsageDescription`), reading
  `host` and `code` from the fragment - no Universal Link needed, so no `.well-known` site;
- or **typing the short name** ("imac") and the code: `GET http://<short>:7443/discover` gives the full
  name. Plain HTTP to a one-label name is allowed by ATS's `NSAllowsLocalNetworking`.

`POST /api/v1/pair {code, name, client: {kind: "ios", app, version}}` → the token (Keychain).

## Playing

`AVPlayerViewController`: the system's controls, Picture in Picture, AirPlay, the lock screen and Control
Center (Now Playing from the player item's metadata), background audio (`UIBackgroundModes` `audio`,
`AVAudioSession` category `.playback`). `POST /play` with `formats` = what the device decodes in hardware
of Apple's HLS codecs, best first: `av01` (where `VTIsHardwareDecodeSupported` says so, iPhone 15 Pro and
later), `hvc1`, `avc1`, `mp4a`. The player reports to `POST /stream/<id>` (playing, paused, buffering,
ended, closed, failed with the error) and resumes at `start`; a 404/410 of the stream means play again and
seek (docs/api.md "Client rule").

## The TV

Send to the TV (`POST /tv/play`, asking before replacing with `replace`), control it (`/tv/control`), and
follow what it plays and the TV's downloads through `GET /status?since=` (a long poll, at most 25 s).

## Downloads (offline on the phone)

A phone's copy always comes from the TV's copy (`ios/Offline/SFIOffline`), so no new API is needed:

1. "Aufs iPhone laden" asks the TV (`POST /mark`). If it has no copy yet, it marks `download: true`. The
   TV loads at its own pace, so the sources see no extra traffic. While the app is in front it checks
   again every 15 s.
2. When the TV's copy is done, the app asks for its stream (`POST /play` with the device's formats, so
   VP9/Opus are converted to what AVPlayer plays). `AVAssetDownloadURLSession` fetches the whole HLS
   stream in the background and the system resumes it. Afterwards the stream is closed (`closed` report).
3. The list (Application Support/Sofa/offline.json) survives restarts. A download the system lost counts
   as failed, and a tap retries it. The tab "Downloads" plays a finished one with no network
   (`SFIPlayer playOffline:`), remembers the position on the device and deletes on swipe.

## Testing

- `tools/ios test`: `Core/` is compiled for the Mac too and checked against the API's recorded answers
  (`api/examples`, written by `tools/test-api`).
- `tools/test-ios`: the app on the test iPhone. The phone is plugged into the iMac, has no passcode,
  Auto-Lock is off and it is in the tailnet. A dev instance of Sofa serves the Example app's local media
  on the tailnet. It has its own port (7444), the machine's tailnet certificate and throwaway data; the
  real Sofa keeps running. The app is installed and paired by a launch argument (`-SofaPair` with the
  dev instance's pairing link). Then every tab is screenshotted (`-SofaTab start|search|tv|downloads|settings`)
  and the phone's crash reports are checked. `--keep` leaves the dev instance running for manual tries.
  Launch arguments live in `NSArgumentDomain` only, so nothing of them is kept.
- `tools/ios-remote`: the whole phone under remote control, for what launch arguments can't reach
  (system dialogs, Settings, gestures in the app). It uses Appium's WebDriverAgent, the pinned release's
  unsigned device build, checksummed. The build is re-signed with a second development profile
  (`~/.config/sofa-ios/wda-dev.mobileprovision`), run as a UI test by go-ios and reached on
  localhost:8100. Commands: tap, touch by label (scrolled into view), swipe, type, alert, home, open
  an app, the element tree, screenshots.
- What iOS draws outside the app (lock screen, Picture in Picture, AirPlay) is checked with
  `tools/ios-remote` screenshots. What needs eyes and ears (sound, the TV) is checked by the user.

## API after the PWA

Kept here while the app is built: what serves only browsers today and goes or changes once the PWA does.
- the pairing link via GitHub Pages (`/sofa/pair`, `pair.html`) - the QR code points at Sofa's own page
  (`https://<full name>/pair#code=`): the phone's camera opens the install page, the app's scanner
  pairs. GitHub Pages goes away with the PWA;
- what the TV's options menu offers for its own library and the API doesn't reach yet: Platz schaffen,
  Alle Downloads löschen (a show's);
- `/connect` (the redirect for pages that can't fetch plain HTTP), CORS headers, `reportBeacon`
  (`sendBeacon` from a closing tab);
- `formats` negotiation for browsers (hls.js, MSE) - the app's set is Apple's HLS codecs;
- the unversioned `/api/...` routes kept for the PWA.
