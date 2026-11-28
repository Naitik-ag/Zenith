# 0006 · Now Playing extras: favourite, shuffle, repeat, speed, skip, live waveform

- Status: **Accepted** (2026-11-29)
- Context: PLAN.md §3.8 (Alcove parity, Now Playing rows); follows [0004](0004-m2-pulse.md)

## What players actually expose (probed on macOS 27.2)

The helper now reports each player's **supported MediaRemote commands**
(`MRMediaRemoteGetSupportedCommandsForOrigin` on the local origin), so the panel only shows controls that work.

| Player | Commands reported | State published |
|---|---|---|
| Spotify | 0 play, 1 pause, 2 toggle, 4/5 next/prev, 8–11 FF/rewind, 24 seek | title, artist, album, duration, elapsed only |
| An `MPRemoteCommandCenter` app with like/shuffle/repeat/rate (test player) | + 19 rate, 21 like, 25 repeat mode, 26 shuffle mode | as published |

Command ids are confirmed by sending them to the test player:
- 21 like → `likeCommand`.
- 19 + `kMRMediaRemoteOptionPlaybackRate` → `changePlaybackRateCommand` at 1.5.
- 26 + `kMRMediaRemoteOptionShuffleMode` and 25 + `kMRMediaRemoteOptionRepeatMode` → the shuffle and repeat handlers.

Advance commands 6/7 are used where a player offers them; otherwise the set-mode commands with a target mode.

**Spotify** publishes no shuffle, repeat or like through MediaRemote. Shuffle and repeat use its AppleScript dictionary (`shuffling`, `repeating`), as does Copy Song Link (`spotify url of current track` → `open.spotify.com`).
- This needed the `com.apple.security.automation.apple-events` entitlement. Without it the hardened runtime silently blocks Apple Events, which also means the M2 Music/Spotify fallback could never have sent commands.
- macOS asks for Automation the first time you use one of these.
- After that, the state is re-read when the panel opens, and never before permission exists, so it never prompts on its own.
- Scripts run on a background queue, because AppleScript blocks while the prompt is up.

## UI (Alcove's layout, docs/design/alcove-reference.md)

- **Controls row:** ★ favourite (when supported) · ⏮ · ⏯ · ⏭ · AirPlay output.
  - Without favourites, the left slot shows the source app.
  - Podcasts and audiobooks that skip by interval get ⟲15 / ⟳30 instead of previous/next.
  - Previous and next are disabled when unsupported.
  - Seeking is disabled unless the player supports it.
- **Title row:** an "E" badge for explicit tracks; small shuffle/repeat glyphs only while those are on.
- **Right-click menu:** Shuffle, Repeat (cycles off → all → one), Playback Speed (0.5–2×), Copy Song Link (Spotify), Open App. Only what the player supports appears.
- **Swipe to skip:** a horizontal swipe on media skips tracks (finger left = next):
  - in the open panel;
  - in Compact, when there's no other activity to swipe to.
- **Settings:**
  - **Tidy titles** (on): strips "(Remastered 2009)", "– Radio Edit" and the like, never emptying a title. Tested.
  - **Hide while the music app is in front** (off).
  - **Live waveform** (off).

## Live waveform

- **Pipeline:** a Core Audio process tap on the system output mix (`CATapDescription(stereoGlobalTapButExcludeProcesses:)`) feeds a private aggregate device with an IO block on a user-interactive queue. A 1024-point FFT runs every ~33 ms and produces four bands (40–160, 160–640, 640–2.5k, 2.5k–10k Hz), dB-compressed to 0…1 with fast attack and slow release.
- **Drawing:** levels reach the bars through `WaveformBus`, which goes straight to every `BarsLayer` and never through SwiftUI state. Each update glides in 50 ms in the render server.
- **When it runs:** only while the setting is on and media is playing. It asks for audio-capture permission (`NSAudioCaptureUsageDescription`). The audio is reduced to four numbers on the Mac and never recorded.
- **Cost (Release, 30 s while playing):**

  | Live waveform | CPU |
  |---|---|
  | Off | 0.0% |
  | On | **0.67%** (budget < 1%, PLAN §7) |

  A Debug build costs ~10%, because the per-sample loop is unoptimised.

## Also fixed

- Boolean preferences read `UserDefaults` with `as? Bool`, which ignores string values such as launch arguments or `defaults write -string`. They now use `bool(forKey:)`.

## ui-reviewer findings (fixed)

- **Favourite is optimistic:** it flips on tap and stays until the player reports back. The filled star takes the art tint and bounces once. VoiceOver reads "Favourite, On/Off" (selected trait) instead of an action label that flips.
- **The scrubber says when it can't seek:** dimmed bar, a tooltip, and no VoiceOver adjustable action.
- **One swipe rule:** Compact always switches activities; the open panel skips tracks. The content follows the finger (rubber-banded, render-server transform) and springs back. Podcasts skip −15/+30, and nothing fires when the player can't be controlled.
- **Feedback in the island:** Copy Song Link confirms with a "Link copied" peek, or "Allow Zenith to control Spotify" on failure.
- **Menus:**
  - Repeat is an Off / All / One submenu where the player can set a mode. Spotify, which can only toggle, gets one checkable item.
  - The menu starts with a section header naming the track.
  - Speed reads "1×".
- **Shuffle/repeat glyphs are buttons:** they show while on, and dimmed while the pointer is over the panel.
- **Settings:**
  - Live waveform shows "Zenith can't hear audio yet" with a Privacy & Security button when the tap is refused.
  - Every toggle has a subtitle.
  - "Hide while the playing app is in front" (renamed) notes that it covers browsers.
- **Live bars:** they never dip below the paused pose and ease over 66 ms. A SwiftUI re-render can't reset them.
- **Smaller fixes:** explicit is `e.square.fill` at 12pt; the outer transport glyphs align with the art and time columns; the placeholder glyph is legible.

Perf gate after the change: **PASS**:
- 0.00 s CPU and 0 wakeups at rest (Dormant and Compact);
- 2.0% while morphing;
- **0 hitches at 700 ms and 200 ms** (and again after the review fixes);
- Now Playing 0.0% app, 0.0% helper.
