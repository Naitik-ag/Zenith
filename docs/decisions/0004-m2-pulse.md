# 0004 · M2 Pulse: system HUDs, Now Playing, battery, devices

- Status: **Accepted** (M2, 2026-11-28)
- Context: PLAN.md §3.2, §6.2, §6.5, §9, §12 M2; follows [0002](0002-now-playing-signing.md), [0003](0003-m1-surface.md)

## What shipped

| Feature | Source | Permission | Default |
|---|---|---|---|
| Volume / brightness / keyboard-light HUD replacement | `CGEventTap` on `NX_SYSDEFINED` media keys; CoreAudio `VirtualMainVolume` + mute; DisplayServices (private); CoreBrightness `KeyboardBrightnessClient` (private) | Accessibility | On (waits for permission) |
| Now Playing: compact art + live bars, panel with scrubber and transport, track-change peek | Our own helper library loaded by `/usr/bin/perl` (MediaRemote); Music/Spotify distributed notifications as fallback | None (fallback controls: Automation) | On |
| Battery: plugged in, unplugged, fully charged, low (20/10%), critical (≤5%, persistent), Low Power Mode | `IOPSNotificationCreateRunLoopSource`, `NSProcessInfoPowerStateDidChange` | None | On |
| Camera / microphone in use | CoreMediaIO and CoreAudio `…DeviceIsRunningSomewhere` listeners | None | On |
| AirPods / headphones connect & disconnect with battery | IOBluetooth connect/disconnect notifications; private per-bud battery properties, each checked | Bluetooth | **Off** (asks on enable, §9) |

Every source is an OS callback or notification. Nothing polls.

## The system HUD replacement (user request: "like Alcove: no macOS popup, only ours")

- The tap sees the volume, brightness and keyboard-light keys before macOS does. Zenith consumes a key
  **only when it can both apply the change and show it**. Otherwise the key goes on to macOS, which shows its own HUD:
  - the island is paused, hidden for an hour, or hidden by a full-screen app (`canShowHUD`);
  - the output has no volume control (HDMI);
  - the lid is closed, so there's no active built-in panel;
  - **⌥** is held (macOS opens Sound/Displays settings).
- **⌥⇧** gives quarter steps (64), like macOS. Values snap to the 1/16 grid, so a level set with a slider re-aligns on the next press.
- Mute toggles. Volume-up while muted unmutes first. The "volume changed" pop plays on key-up only
  when Sound settings › "Play feedback when volume is changed" is on (`com.apple.sound.beep.feedback`).
- Brightness fades over ~100 ms with a 12-step one-shot timer (alive only during the fade).
  `DisplayServicesSetBrightnessSmooth` exists, but its arguments aren't `(display, float)`: a probe set the
  panel to 1.0, and the value was restored right away. So it isn't used.
- If Zenith quits or crashes, the tap dies with it and macOS's own HUD is back. If the system disables a
  slow tap, it is re-enabled from the callback.
- **Permission flow:** the toggle is on by default, but launch never shows a prompt. The Settings toggle, the
  "Allow…" button and a menu bar item call `AXIsProcessTrustedWithOptions(prompt)`. Zenith listens for the
  `com.apple.accessibility.api` distributed notification, so the tap starts the moment the box is ticked, with no polling.
  - Ad-hoc signing caveat: TCC keys Accessibility to the code signature, so **every rebuild needs Zenith re-ticked**
    in System Settings › Privacy & Security › Accessibility. Release DMGs are stable per version.
- **Presentation:** a level HUD is a Peek (glyph · bar · value) that never queues. It replaces an alert peek (the alert
  resumes afterwards) and updates in place on repeat presses (`PeekQueue`, unit-tested). The bar catches up in 80 ms,
  linear (`hud.level`, §8). With the panel open, the level shows in the panel's camera row instead of morphing.

## Now Playing: our own helper instead of vendoring the adapter

ADR 0002 planned to vendor `ungive/mediaremote-adapter`. M2 writes its own ~200-line Objective-C library
(`Helpers/NowPlaying/ZenithNowPlaying.m`, MIT) and a 10-line perl loader instead:
- It uses the same mechanism (Apple's perl is trusted by MediaRemote) with nothing downloaded or vendored, and no third-party code to review on updates.
- One long-lived process: JSON lines out, commands (`toggle/play/pause/next/previous/seek`) in. It **exits when
  stdin closes**, so it can't outlive Zenith.
- MediaRemote notifications are coalesced for 60 ms. Artwork is sent once per new artwork (MediaRemote first
  reports a track without art, then with it, so Zenith keeps the previous art for the same track).
- Elapsed time is extrapolated from `elapsedAt`. The scrubber ticks once a second, only while the panel is open.
- Quarantine is stripped from the helper **before every spawn** (ADR 0002). On a read-only bundle, a verified copy
  in Application Support is used.
- The helper restarts with backoff (2, 4, 8 s). After four failures Zenith falls back to Music/Spotify distributed
  notifications (no artwork; controls via AppleScript, which asks for Automation).
- Ships in `Contents/Resources` (copied, **not linked**: linking it made dyld require it at launch).
- **Album-art accent:** a 12×12 downsample, weighted by saturation × brightness, lifted to HSB value ≥ 0.85 and
  saturation ≥ 0.45 so it reads on black. Greyscale art falls back to the system accent. The accent tints the compact bars, the
  scrubber and the art placeholder.
- **Compact bars** are four layers with repeating `CABasicAnimation`s at unrelated periods. They run in the render server, so
  the app does nothing per frame. They stop whenever the ears are hidden, and rest at fixed heights when paused or under Reduce Motion.
- Paused media stays (as ambient priority) for 10 minutes so the panel can resume it, then ends.

Verified end to end with a test player: state, artwork, toggle and next all round-trip. Compact, peek and the panel were screenshotted.

## Measurements (`Tools/perf/perf_gate.sh`, providers on, Release, M1 Pro 14" 120 Hz)

| Gate | Budget | M2 |
|---|---|---|
| Dormant idle 60 s: CPU / wakeups / footprint | 0.0% / < 1/s / < 35 MB | **0.00 s / 2 per 60 s / 14 MB** |
| Compact idle (sample activities) 60 s | same | **0.01 s / 1 per 60 s / 18 MB** |
| **Now Playing compact with live bars**, 60 s, app CPU | < 1% (§7) | **0.0%** (bars run in the render server) |
| Now Playing helper (perl) CPU / footprint | < 1% | **0.0% / 4.6 MB** |
| Morph CPU every 700 ms | < 3% | **1.7%** (M1: 1.2%) |
| Hitches every 700 ms, 15 s | 0 | **0** |
| Hitches every 200 ms (retargets), 15 s | 0 | **1** (see below) |

**The 200 ms hitch is the machine, not M2.** It repeated (1 per run), so the M1 commit (d3beeee) was rebuilt in a
temporary worktree and measured back to back under the same conditions: **1 and 2 hitches** (M1 originally measured 0).
M2 with providers off measured 2–4, and with them on 2–3. All are single frames (8.3 ms; one 16.7 ms). So today's machine
state adds about one dropped frame per 15 s of non-stop retargeting. This stays open: re-measure on a quiet machine before 1.0.

The first gate run also showed 1.96 s of CPU and 39 MB in "Dormant". A Now Playing session changed during the
measurement (the test player had just been killed), which built the SwiftUI peek. A re-run and a manual 30 s check both gave 0.00 s and 14 MB.

## Deviations from PLAN §6.2

Providers are `@MainActor` classes fed by OS callbacks on the main run loop, not `actor`s with `AsyncStream`s.
Every callback is already delivered on main, the work per event is tiny, and it avoids hopping actors to reach
the main-actor coordinator. They report through the `ActivitySink` protocol in IslandCore.

## Not verified on this machine

- **The media-key tap itself.** It needs Accessibility, which only the user can grant. The volume path (CoreAudio
  read/write), brightness get/set, keyboard backlight client and key decoding were each checked or unit-tested on their own.
- Keyboard backlight keys: this MacBook Pro's F-row has none (F5/F6 are Dictation/Focus). Only the API was exercised.
- AirPods connect peeks (needs the Bluetooth permission and a device).
- Battery transitions on real plug/unplug (the rules are unit-tested; the IOKit source is the standard one).
- Music/Spotify fallback (the helper works, so the fallback never engaged).

## Hover failing while another app is focused (user report, fixed)

The report said hover didn't open the island while Claude was in front, but did after clicking somewhere first. Reproduced with TextEdit and Slack in front
and logged: the tracking area fired (it is `.activeAlways`), but the hover check rejected the pointer. Pushed against the
top of the screen, `NSEvent.mouseLocation.y` equals the screen's `maxY` exactly, and `CGRect.contains` excludes the max
edge. "Throwing" the pointer at the notch therefore never opened it, and an open panel could collapse with the pointer at the
edge. Clicking first only helped because the pointer then rested a pixel lower. `PointerClamp` nudges top-edge points
half a point inside their screen (unit-tested, including stacked displays), and every pointer check uses it. Verified
with the real pointer: TextEdit and Slack frontmost, pointer at y = 0 → the island opens.

## Minimal pass (user: "the dropdowns on hover are too big")

- The panel is **content-sized** instead of a fixed 640×190. The stage window keeps the max size, so there are still no resizes.
  - Nothing live: **340×80**, one line.
  - Now Playing: **452×140**.
  - A card: **400×116**.
  - The "also live" list adds 192pt.
  - When content changes while the panel is open, the panel springs to the new size.
- Peek **320×56** (was 380×58). Panel radius 24 (was 28). Titles 14pt (17pt was loud at these heights). Hero 26pt.
- Media panel: 84pt art and column share one height; transport sits beside the title; the source app is a badge on the art.

## ui-reviewer (M2) findings

Fixed:
- **The accent now always reaches ≥ 4.5:1 on black.** Before, saturated blue art gave a 2:1 accent. It now mixes toward white until WCAG luminance ≥ 0.175. Tested on blue, red, purple, navy and green art.
- **Scrubber:**
  - An accessibility seek on live streams went to 0; it's now guarded.
  - A LIVE capsule shows when there's no duration.
  - It dims when the player can't be controlled.
  - It holds the seek position until the player confirms it.
  - The hit target is 28pt.
  - The fill glides between ticks.
  - Time labels hug the bar and use the U+2212 minus sign.
- **HUD:** a fixed value slot sized for "100"; muted shows the slashed glyph and a dimmed bar, with no word.
- **Bars:** one shared set of keyframe tables (cubic) for the ears and peeks. Pause settles them low over 200 ms and fades to 50%. They're now 3pt wide and 16pt tall.
- **Artwork:** crossfades between tracks in both the ears and the panel.
- **VoiceOver:** level announcements use high priority, so each one interrupts the last instead of queueing.
- **Source app icon:** cached per bundle id.
- **Settings:** the preview shows art and bars, and the copy was tightened.

Deferred:
- The "art rises out of the notch" shared-element morph from the compact ear to the panel (the reviewer's "wow"). It's planned with the fluidity pass.
- Reduce Motion toggled mid-session doesn't restart the bars until the next state change.
- The percent heuristic in alert peeks.
