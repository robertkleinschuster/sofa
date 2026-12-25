# Sofa for Android

Status: begun 2026-12-25. The native client of Sofa for Android phones, foldables and tablets, on the same
web API as the iOS app (docs/api.md, `api/openapi.yaml`). docs/ios.md describes the behaviour both share;
this page names what is there and what differs.

## What it does

Unless said otherwise as docs/ios.md describes it, with "Handy" where iOS says "iPhone".

- **Connecting**: a typed name through `/discover`, or `sofa://connect` from the install page - followed
  only after the viewer agrees. Only `*.ts.net` names; the Sofa in use is replaced only by a yes;
  `not_ready` and a network error are never a no; Sofa's own `address` is followed.
- **Tabs**: Start, Suche, Wiedergabe, Fernseher, Downloads; settings behind the gear on Start. They wear
  the theme of the page in front. From 600 dp width on (the unfolded phone, a tablet) they stand at the
  side, pages show more tiles instead of bigger ones, and the TV tab puts the remote beside what plays.
- **Pages** in the TV's themes and tile styles. A tap on a video plays it **on this device**. A page shown
  again is asked for anew only when something may have changed it (an item's marks, a playback) or after
  ten minutes; where the viewer has loaded further items only the tiles change, so the place is kept.
- **Options**: holding a tile (`core/Choices`: the TV's labels, order and conditions, plus what only a
  phone has). A tile follows the TV's download of its video through the status.
- **Suche**: one app at a time, chosen above the field (the API has no search over all apps), with the
  household's recent searches and suggestions while typing.
- **Fernseher**: what the TV plays with scrubber and ±10 s (feature `tv-seek`), the remote (feature
  `tv-remote`), the TV's downloads. Status answers that overtake a seek on its way don't move the bar.
- **The player** (Media3 ExoPlayer): below.
- **Continuity** both ways; the side it leaves stops only once the other one plays.
- **Downloads** on the device: below.

**App updates are not part of the app**: the dev portal serves iOS apps only (docs/ios.md "Updates").
A new version is installed with `tools/android install`.

## Playing

- **Formats** for `POST /play`: `av01` and `hvc1` only where the chip decodes them, then `avc1`, `mp4a`.
- `core/Playback` is the one playback: opening, reports to Sofa (every 10 s and at each change), the
  replay of a lost stream, hand-overs. It knows the player only as an `Engine`, so it is tested without
  one; `player/ExoEngine` is that engine. A segment may take 60 s to be made: media requests wait 75 s.
  404 and 410 are not retried - the stream is gone, the item is played again where it was.
- **In the background** `PlayerService` (a media session) keeps the sound and shows the notification.
  What it is asked goes through `Playback`, which may have to open a stream again. ±10 s stand where
  other players have previous and next.
- **Picture in picture** starts by itself when the app is left while a video plays. Closing the small
  window pauses, as everywhere on Android (iOS plays on); the notification plays on with sound only.
- **Full screen**: a phone's screen is turned by the button and by turning the phone; on the unfolded
  screen (from 600 dp smallest width, where Android 16 ignores orientation wishes) the picture fills the
  screen as it is held.
- **Headphones unplugged, another app's sound**: it pauses.

## Downloads on the device

As on iOS a copy always comes from the TV's: `core/KeptVideos` has the TV download the item first, then
fetches its stream whole through Media3's download manager (`offline/Downloads`) into the app's own
storage; no size limit, nothing is deleted by itself. One at a time and one segment after the other, the
order in which Sofa makes them. `DownloadsService` keeps it running in the background; a download the
system stopped goes on when the app is opened (Android lets none start from the background). The position
of a kept video stays on the device, stored every 10 s while it plays.

## Structure (`android/`)

One responsibility per file, at most 500 lines (`tools/check-arch`).

- `core/` - plain Kotlin, no Android, tested on the JVM (the parsers against `api/examples/`, the rest
  against a local server and a pretend player): requests and errors (`Api`, `ApiError`), finding Sofa
  (`Discovery`, `Tailnet`), access (`Hello`, `Connection`), the model and theme tokens, `Choices`, the
  status long poll (`StatusFeed`) and the TV (`TvLink`), `Playback`, `Continuity`, `KeptVideos`.
- `app/` - Android and Compose:
  - `Sofa` - the objects shared by screens and services, as old as the process. `ShellState` in it says
    where the viewer is, so folding the phone or a recreated activity loses nothing.
  - `Root` (connect screen, tabs, or the small window's picture), `Tabs`, `MainActivity`.
  - `screens/`, `player/` (engine, service, picture, controls, end cards, bar above the tabs, full
    screen and picture in picture), `offline/`, `ui/` (theme, tiles, scrubber, notes).

Libraries: Media3 (player, HLS, session, downloads), OkHttp (requests, media), kotlinx.serialization,
coroutines, Coil (pictures). Versions: `android/gradle/libs.versions.toml`.

**Fonts**: the themes name the Mac's faces; Android has none of them. The system's face stands for all,
in each role's weight.

**Plain HTTP** is allowed for the names `sofa` and `imac` only (`network_security.xml`): Android's rules
know no "one-label names" as iOS's do. Any other name is typed in full (`<name>.<tailnet>.ts.net`).

## Building

`tools/android test | build | install` with a JDK 21 and an Android SDK (platform 37.2, build-tools
37.0.0; `ANDROID_HOME` or `android/local.properties`). Signed with the machine's debug key: a build from
another machine doesn't install over it.

On an ARM Linux Google's `aapt2` doesn't run (x86 only): name an ARM build of it in
`~/.gradle/gradle.properties` (`android.aapt2FromMavenOverride=<path>`), never in the repo.

## Trying it out

`android/standin/server.py` is a stand-in Sofa on 127.0.0.1 for everything that plays or changes something,
so that no real Sofa and no TV is touched. It answers from `api/examples`, keeps its state in memory and can
be told to misbehave (`GET /set?key=value`, the keys are named in the file; `GET /log` shows what the app sent).

1. The silent test clip, once, made on the phone by its own encoders. `$D` is a folder outside the repo, `$SDK` the Android SDK:

       javac -source 17 -target 17 -cp $SDK/platforms/<platform>/android.jar -d $D/cls android/standin/MakeClip.java
       java -cp $SDK/build-tools/37.0.0/lib/d8.jar com.android.tools.r8.D8 --min-api 31 \
            --lib $SDK/platforms/<platform>/android.jar --output $D/clip.jar $D/cls/*.class
       CLASSPATH=$D/clip.jar /system/bin/app_process / MakeClip $D 120

2. `python3 android/standin/server.py $D 7460`
3. `am start -S -n de.sofa.android/.StandInActivity --ei port 7460` starts the app on it. What the app keeps
   then lies apart from the real Sofa's. `--ez recreate true` (without `-S`) makes the running activity anew.

The entry and the permission for plain HTTP to 127.0.0.1 exist in debug builds only (`app/src/debug`), and
only adb's shell may use the entry.
