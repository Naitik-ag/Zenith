<p align="center"><img src="docs/images/icon.png" width="128" alt="Zenith's icon: a black notch spilling warm light"></p>

# Zenith

**A Dynamic Island for the Mac notch.** Free, open source, native, and built to cost nothing while it sits there.

Zenith turns the camera notch into a live surface. It shows what's playing, replaces the volume and brightness pop-ups,
reports your battery and headphones, and opens into a small panel when you rest the pointer on it. It's written in Swift
with AppKit and Core Animation. There's no Electron, no web view, and no telemetry.

<p align="center">
  <img src="docs/images/now-playing.png" width="560" alt="Zenith's open panel playing a track: album art, title, artist, transport controls and a scrubber">
</p>
<p align="center">
  <img src="docs/images/compact.png" width="420" alt="Compact island: album art left of the camera, live bars to the right">
  &nbsp;
  <img src="docs/images/volume-hud.png" width="420" alt="Volume HUD under the notch: speaker glyph, level bar and 62">
</p>

> **Status: public beta (0.1.0).** Download it from [Releases](https://github.com/Redfox-OSS/Zenith/releases), or build it from source (below).

## Install

1. Download `Zenith-<version>.dmg` from the [latest release](https://github.com/Redfox-OSS/Zenith/releases/latest) and open it.
2. Drag **Zenith** onto **Applications**, as the arrow in the window shows, and open it from Applications.
   - Or just double-click Zenith in the disk image. It offers to **move itself to Applications**, ejects the disk image and reopens from there.
3. The first time, macOS blocks it once (see below).
4. A welcome window shows how to open the island and turns on **Open at Login**. After that, Zenith lives in the notch and the menu bar (the capsule icon); there's no Dock icon.

Zenith needs a MacBook with a notch for the full effect. On other Macs it draws a small island in the middle of the menu bar.
Requires macOS 15 Sequoia or later. Each release lists the SHA-256 of its disk image.

### Opening it the first time

Zenith is free and open source, and it isn't notarized by Apple (that needs a paid developer account). So the first time you open it, macOS says it "could not verify Zenith is free of malware". To allow it once:

1. Click **Done** on that message.
2. Open **System Settings › Privacy & Security** and scroll down to **Security**.
3. Next to "Zenith was blocked to protect your Mac", click **Open Anyway**, then confirm with your password or Touch ID.

Or do the same from Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/Zenith.app
```

Every release is signed with the same certificate, so after an update you only repeat this step. Permissions you've already given, such as Accessibility, stay.

To uninstall, quit Zenith from its menu and move it from Applications to the Trash.

## Features

**The island**
- **Matches your notch exactly.** It's built from the screen's real notch geometry, so at rest you can't tell it apart from the hardware.
- **Opens when you rest the pointer on the notch.** It opens about 30 ms after the pointer settles (adjustable) and ignores a pointer sweeping past on its way to the menu bar.
  - It can also open on click, or with **⌃⌥Space**. **Esc** closes it.
- **Moves like liquid.**
  - Core Animation springs run in the render server, so morphs don't depend on the app's main thread.
  - The island swells the instant the pointer arrives.
  - Content springs in from the notch.
  - Every motion can be interrupted halfway.
- **Pages:** with music playing you can still check the calendar or a timer. Swipe sideways in the open island to move between live activities and the calendar.
- **Trackpad gestures:** pull down to open, swipe up to close.
- **Several activities at once.** A priority arbiter picks what owns the island; up to two more show as side bubbles.
- **Four styles:** solid Black (the default, indistinguishable from the notch), Frosted, Glass and a progressive Blur.
- **Stays out of the way:**
  - It hides in full-screen apps, during Mission Control and while a game is in front, and never appears in screenshots or screen shares.
  - It works on Macs without a notch (as a floating pill) and on external displays.

**Live activities**
- **Now Playing** from any app: album art and animated bars beside the camera, plus a player with a scrubber and transport controls.
  - The accent colour comes from the album art.
  - The panel peeks when the track changes.
- **Volume, brightness and keyboard backlight.** Zenith takes the media keys, so macOS's own pop-up never shows, only Zenith's.
  - Hold ⌥⇧ for quarter steps.
  - Keys Zenith can't handle pass through to macOS. That covers ⌥ (which opens settings), HDMI outputs and a closed lid.
- **Battery:** plugged in, unplugged, fully charged, low battery, and Low Power Mode.
- **Calendar** (opt-in): a countdown before each event, a Join button for video calls, and today's events beside a month view when nothing is playing.
- **Camera and microphone in use.**
- **AirPods, earbuds and wired earphones** connecting, each with its own picture, and battery levels where the device reports them.
- **Timers and Pomodoro** from the menu bar or the island's right-click menu. Pomodoro has Classic, Deep Work and Sprint presets, or your own focus, break and round lengths.
- **Download progress** from Safari, Chrome and other browsers.
- **When nothing is live**, the closed island can show the battery, the time or the date.

**Your own live activities**
- A local **Activity API** (a Unix socket only your account can reach) and a `zenith` command:
  ```sh
  zenith show build "Building" --trailing 42% --progress 0.42 --symbol hammer
  zenith end build
  ```
- **Claude Code:** one click in Settings › Integrations installs hooks that show each session in the island: working (with time elapsed and what it's doing), **Needs you** when it asks for permission, and **Done** when it finishes.

**File tray**
- Drag files toward the notch and the island opens a drop zone, even over full-screen apps and from the Dock. Drop them to keep them for later.
- Open the tray any time with the tray button beside the time in the open island.
- Drag them back out into any app, or open, reveal, copy or AirDrop them from the tray.
- Files are kept as bookmarks, never copied, so the tray takes no disk space and follows files you move.

Everything is event-driven: nothing polls, and a feature you've turned off doesn't run at all.

## Performance

Measured on a 14" MacBook Pro (M1 Pro, 120 Hz) with every feature on, using
[`Tools/perf/perf_gate.sh`](Tools/perf/perf_gate.sh), which fails the build when a budget is missed.

| | Budget | Zenith |
|---|---|---|
| CPU at rest (60 s, nothing showing or an activity in the ears) | 0.0% | **0.0%**, 0 wakeups |
| Memory | < 35 MB | **14 MB** at rest · 18 MB with an activity |
| CPU while music plays (animated bars) | < 1% | **0.0%** (the bars animate in the render server) |
| CPU while opening and closing non-stop | < 3% | **1.1%** |
| Dropped frames, morph retargeted every 200 ms | 0 | **0** |

Every measurement and decision is written up in [`docs/decisions`](docs/decisions).

## Build and run

Requirements:
- macOS 15 Sequoia or later;
- Xcode 26 or later;
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
git clone https://github.com/Redfox-OSS/Zenith.git
```

```bash
cd Zenith && xcodegen generate
```

```bash
xcodebuild -project Zenith.xcodeproj -scheme Zenith -configuration Release -derivedDataPath build/dd build
```

```bash
open build/dd/Build/Products/Release/Zenith.app
```

Run the tests with:

```bash
xcodebuild -project Zenith.xcodeproj -scheme Zenith -derivedDataPath build/dd test
```

Zenith lives in the menu bar (the capsule icon). Settings are under that menu, or the gear in the open panel.

### Permissions

Zenith asks only when you turn a feature on, and never asks for Screen Recording.

| Feature | Permission |
|---|---|
| Island, Now Playing, battery, camera/mic indicator | none |
| Replacing the volume and brightness pop-ups | **Accessibility** (System Settings › Privacy & Security › Accessibility) |
| AirPods and headphones | Bluetooth |
| Music/Spotify controls, Spotify shuffle/repeat | Automation |
| Calendar events (opt-in) | Calendars |
| File tray, after a relaunch, for files kept from Desktop, Documents or Downloads | Files and Folders (asked once per folder) |

Builds from source are ad-hoc signed. macOS ties the Accessibility permission to the exact binary, so after rebuilding,
untick and re-tick Zenith in that list. (Release downloads don't have this problem.)

## How it works

The code is split into Swift packages under `Packages/`, generated into an Xcode project by `project.yml`.

| Module | What's in it |
|---|---|
| `IslandCore` | Pure Swift: notch geometry, the island path builder, state machine, activity arbiter, spring maths, motion tokens. Fully unit-tested. |
| `IslandRender` | The windows and the morph: a fixed transparent stage plus two small sensor windows, so no window is resized while the island moves. Hover intent, gestures, multi-display. |
| `IslandUI` | SwiftUI content for the panel and peeks, design tokens, Settings. |
| `Providers` | Event sources: media keys, CoreAudio, DisplayServices, IOKit power, CoreMediaIO, IOBluetooth, Now Playing. |
| `Platform` | Private frameworks opened with `dlopen`, checked symbol by symbol, each behind a kill switch (`defaults write dev.debz.zenith Zenith.disable.<feature> -bool YES`). |

**Now Playing:** since macOS 15.4, MediaRemote only answers Apple-signed processes. Zenith ships a small helper
library ([`Helpers/NowPlaying`](Helpers/NowPlaying)) that Apple's `/usr/bin/perl` loads. The helper streams changes as JSON
lines and takes commands back, and it exits when Zenith does. See [ADR 0002](docs/decisions/0002-now-playing-signing.md).

## Roadmap

| Milestone | Scope | |
|---|---|---|
| M0 · Spike | Notch geometry, morph engine chosen with Instruments data | ✅ |
| M1 · Surface | State machine, hover/click/keyboard/trackpad, multi-display, Settings | ✅ |
| M2 · Pulse | Now Playing, system HUDs, battery, devices, camera/mic | ✅ |
| M3 · Shelf | File tray with drag-to-notch, quick actions · clipboard history next | ◐ |
| M4 · Today | Calendar, timers, Keep Awake, downloads | ✅ |
| M5 · Open | Activity API: CLI, socket, Claude Code hooks · URL scheme, MCP server, Codex next | ◐ |
| M6 · 1.0 | Onboarding and move-to-Applications · Lock Screen widgets, automatic updates, Homebrew | ◐ |

Release DMGs are built by [`Tools/release/make_dmg.sh`](Tools/release/make_dmg.sh). It lays out the disk image window, and signs with a stable certificate so permissions survive updates. Given a Developer ID, it also notarizes and staples the app and the disk image.

The full plan is in [`PLAN.md`](PLAN.md).

## Contributing

Issues and pull requests are welcome. Before opening a PR:
- `xcodebuild … build` has **0 warnings** (Swift 6, strict concurrency);
- the tests pass;
- for anything that animates or runs in the background, `Tools/perf/perf_gate.sh` passes.

Never copy GPL code into Zenith; ideas only.

## Licence

[MIT](LICENSE) © 2026 Debayan G and Zenith contributors.
