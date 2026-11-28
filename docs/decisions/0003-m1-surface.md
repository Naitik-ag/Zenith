# 0003 · M1 Surface: what was built, what was measured, what was decided

- Status: **Accepted** (M1, 2026-11-28)
- Context: PLAN.md §4, §5, §7, §8, §12 M1; follows [0001](0001-morph-engine.md)

## Measurements (`Tools/perf/perf_gate.sh`, all PASS)

Machine: 14" MacBook Pro M1 Pro, 120 Hz ProMotion, macOS 27.2.1. Release build, ad-hoc signed.

| Gate (§7) | Budget | M1 result |
|---|---|---|
| CPU, Dormant idle, 60 s | 0.0% | **0.0%** (0.00 s of CPU) |
| Idle wakeups, Dormant, 60 s (`top` IDLEW) | < 1/s | **0** |
| CPU, Compact idle with three sample activities + two bubbles, 60 s | 0.0% | **0.0%** (0.01 s = cputime resolution) |
| Idle wakeups, Compact, 60 s | < 1/s | **0** |
| Footprint, Dormant / Compact | < 35 MB | **13 MB / 17 MB** |
| Footprint, Expanded with panel content | < 80 MB | **19 MB** (19 MB 35 s after collapse; budget < 40 MB) |
| App CPU, morphing every 700 ms (full cycle incl. SwiftUI panel) | < 3% | **1.2%** (M0 shape-only: 0.27%) |
| Hitches, full cycle every 700 ms, 15 s | 0 | **0** |
| Hitches, full cycle every 200 ms (every morph retargeted), 15 s | 0 | **0** (M0: 37) |
| Hitches, peek in/out every 700 ms | 0 | **0** |

One earlier gate run recorded 1 hitch at 200 ms while a review agent and edits were running on the
machine. The clean re-run was 0. Treat a single hitch under load as noise, and repeat runs as the gate.

## The hitch fix (and what M0 got wrong)

ADR 0001 blamed retargeting. Splitting the benchmark by transition showed otherwise:

| Sequence @ 200 ms | Hitches / 10 s |
|---|---|
| Expanded ↔ Dormant (constant retargeting) | 0 |
| Dormant ↔ Compact | 33 |
| Dormant ↔ Compact, sensor never resized (experiment) | 0 |

The cause was **resizing the sensor window to the compact extent mid-morph**. A window-server
resize can't land in the same frame as the render-server animation. M1 keeps the notch sensor fixed
and adds a second fixed **ears sensor** that is ordered in only after the spring settles, and
resized only while it's off screen. The M0 notes' other ideas are also in: per-state cached paths,
analytic retargets (`SpringSolver`, so there's no `presentation()` read), explicit `beginTime`, retarget
commits on a display-link tick, and momentum carried into the new spring by projecting the in-flight
velocity onto the new direction.

## Decisions

- **Core Animation only.** The SwiftUI morph engine and its toggle are deleted. SwiftUI hosts only
  Peek/Expanded content (masked to the body, torn down 30 s after collapse) and Settings.
- **Compact ears and bubbles are CA layers**, not SwiftUI: static content costs 0 CPU at rest.
- **Hover intent** = 120 ms dwell **and** pointer speed < 300 pt/s over the last ~60 ms. A fast
  pointer re-checks every 60 ms instead of opening.
- **Hover/click/pull-down open Expanded** (§4.1). Compact is reserved for activities. When an activity
  ends, the island settles to Dormant.
- **Esc is claimed only while needed:** for keyboard-opened panels, or while the pointer is on the open
  island. A hover-opened panel never steals Esc from the app you're typing in (ui-reviewer, important).
- **Full-screen:** panels drop `.fullScreenAuxiliary` (absent from other apps' full-screen Spaces at
  zero cost) **and** hide when the frontmost app covers the screen with a borderless window. Verified
  with a test window: 2 → 0 → 2 Zenith windows on screen.
- **Notchless pill** shrinks symmetrically around status items (window-server bounds, no permission)
  and app menus (Accessibility, only if already trusted), or hides. With an auto-hiding menu bar the
  resting pill is hidden. Peek/Expanded still show.
- **SkyLight space** is opt-in (Settings › Experimental), `dlopen`-only, symbol-checked and behind the
  `Zenith.disable.skylight` kill switch. `canJoinAllSpaces + stationary` already keep the island
  still, so it's off by default. It loads and runs on 27.2.1, but holding still during an actual Space
  switch hasn't been verified.
- **Shortcuts** use Carbon `RegisterEventHotKey`: no Accessibility permission, no event tap.

## ui-reviewer findings (M1)

Fixed:
- The Reduce Motion crossfade went grey mid-fade. Now the larger shape stays opaque and only the difference fades.
- Gesture settles, bubbles and cycling ignored Reduce Motion. Now no-bounce tokens and fades are used.
- A hover-opened panel stole Esc. It's now scoped (see above).
- The keycap hint was hidden from VoiceOver and set at 10pt. It now has a label and an 11pt font.
- The progress bar squashed at low values. It's now width-based.
- The live value was buried. It's now a 30pt SF Rounded tabular hero with `.numericText()`.
- Bubbles looked like status items. They now have an accent glyph and a 12% white ring; the leading ear is accent-tinted.
- Nits: peek title priority, duplicate percentage, row accessibility values, hover state moved out of the `ButtonStyle`, 13pt glyphs, "Toggle Island" wording, "Hide for 1 Hour", and direct focus instead of repeated cycling.

Deferred:
- **Arrow/Tab focus inside the panel (§4.2/§10).** The panel would need key status, taking focus from
  the frontmost app. To be done for keyboard-opened sessions only, with focus handed back on close.
  M2, alongside the first interactive controls.
- "Preview Activities" stays in release builds until M2 brings real activities, because it's the only way to see Compact/Peek.

From the M0 review, now done: hover → Expanded, the velocity gate, the Reduce Motion crossfade, and settling durations.

## Not verified on this machine

- **Multi-display modes and screen add/remove:** only one display is connected. The logic is
  event-driven (`didChangeScreenParameters`, app activation) and per-display keyed.
- **The notchless pill on real hardware:** unit-tested only.
- **Trackpad gestures, haptics, click-to-expand, right-click menu, menu bar extra clicks:** the
  computer-use harness can't click on Zenith or send scroll phases. Hover → Expanded, pointer-leave
  → Compact, ⌃⌥Space and Esc were verified with the real pointer and keyboard.
- **Swipe direction under natural vs. classic scrolling:** the code maps to physical finger direction via
  `isDirectionInvertedFromDevice`.
