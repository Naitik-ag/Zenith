# 0001 · Morph engine: Core Animation render-server springs

- Status: **Accepted** (M0, 2026-11-28)
- Context: PLAN.md §6.4, §7, §8

## Decision

The island shape morphs with **`CAShapeLayer.path` (+ a body layer's `bounds`/`position`) animated by
`CASpringAnimation`**, retargeted from the presentation layer. The SwiftUI `Shape.animatableData`
engine is kept behind the debug menu for comparison during M1, then deleted.

SwiftUI stays where PLAN.md already puts it: panel **content**, not the island silhouette.

## What was built

Both engines draw the same `IslandPathBuilder` path (14 elements in every state, so CA can interpolate
it natively) with the same §8 tokens (`island.expand` 0.42 s / 0.86, `island.collapse` 0.34 s / 1.0,
`island.peek` 0.30 s / 0.92). Captures of the Expanded state from each engine are pixel-identical
(0 of 671,600 pixels differ).

| | (a) Core Animation | (b) SwiftUI |
|---|---|---|
| Where interpolation runs | Render server (out of process) | App process, `path(in:)` + commit every frame |
| Retarget | Reads `presentation()` path/bounds; new spring starts at rest (CA can't take a vector velocity for a path) | Free, and it keeps velocity |
| Code | 127 lines | 100 lines |

## Measurements

Machine: 14" MacBook Pro, M1 Pro, Liquid Retina XDR at 120 Hz ProMotion, macOS 27.2.1, Xcode 27.2.
Release build, ad-hoc signed. Method and scripts: `Tools/perf/`. The benchmark driver cycles
Dormant → Compact → Expanded → Compact → Dormant: **700 ms** per step (each spring settles before the
next one starts, so it's animating ~75% of the time) and **200 ms** per step (a stress test where every
morph is interrupted mid-flight).

App CPU = `ps` cputime delta over the window (cross-checked with `top` and the Time Profiler sample count).
Hitches come from the xctrace *Animation Hitches* template (15 s windows); every hitch recorded was
attributed to Zenith.

| Metric | Budget (§7) | Core Animation | SwiftUI |
|---|---|---|---|
| Idle CPU, 60 s, Dormant | 0.0% | **0.0%** (0.01 s in 60 s = cputime resolution) | **0.0%** (0.00 s) |
| Idle wakeups, 60 s (`top` IDLEW) | < 1/s | **0** | **0** |
| Energy impact, idle (`top` POWER) | Low | 0.0 | 0.0 |
| Footprint, idle (`footprint`) | < 35 MB | **10 MB** | **12 MB** |
| Footprint while morphing | — | 10 MB | 12 MB |
| App CPU, morph every 700 ms | < 3% | **0.27%** (top 0.2%, profiler 35 ms / 15 s) | **9.1%** (top 8.8%, profiler 1,319 ms / 15 s) |
| App CPU, retarget every 200 ms | < 3% | **0.63%** (top 0.5%) | **9.9%** (top 9.5%) |
| Energy impact while morphing (`top` POWER) | Low | 0.2–0.5 | 8.9–9.5 |
| Hitches, morph every 700 ms (15 s) | 0 | **0** | **99** (97 × 8.3 ms, 2 × 16.7 ms) |
| Hitches, retarget every 200 ms (15 s) | 0 | **37** (34 × 8.3 ms, 3 × 16.7 ms; 10 flagged "potentially expensive app update") | **92** (all 8.3 ms) |
| Frame pacing during morphs | 120 Hz | 8.33 ms median vsync, 100% at 120 Hz when continuously animating | same |
| WindowServer CPU (indicative, see note) | — | 33% (700 ms), 47% (200 ms) | 48% (700 ms), 49% (200 ms) |

WindowServer baseline with Zenith quit was 9.7% over 30 s, and 9.2% while Zenith idled. That counter
covers compositing the whole 3456 × 2234 screen at 120 Hz while anything animates, plus everything else
on screen (this Claude session was streaming text during the runs). Treat it as directional only:
CA was lower in both runs.

Where SwiftUI's time goes (Time Profiler, 700 ms run): 1,034 of 1,319 samples are under
`CA::Transaction::commit` (a new layer tree every frame), 290 in SwiftUI/AttributeGraph, and only 20 in
our path builder. The path maths is cheap; the per-frame commit is what costs.

## Why Core Animation wins

1. **CPU: 30× less** while morphing (0.27% vs 9.1%), comfortably inside the < 3% budget. SwiftUI blows it.
2. **Hitches:** CA had none in normal use. SwiftUI dropped about five frames per morph.
3. **Idle is a tie** at 0.0% and 0 wakeups, so the decision rests on motion cost.
4. The hypothesis in §6.4 held. CA wins on CPU, and SwiftUI's simplicity lead is small (27 lines)
   because the path builder is shared.

## Known gaps carried into M1

> **Update (M1, ADR 0003):** the retarget hitches were not caused by retargeting. A sensor window was being resized mid-morph. Fixed, with 0 hitches at 200 ms. Velocity is now carried over on retarget, and the SwiftUI engine is deleted.

- **Retarget hitches (CA).** Interrupting a morph 5× per second produced ~0.5 one-frame hitches per
  retarget. That's a stress case (real hover/click retargets are rarer), but §7 says 0 hitches.
  Fix candidates for M1: commit retargets on a display-link tick so the new animation lands before the
  frame deadline, cache the target `CGPath`s per state (no per-retarget path building), and avoid the
  `presentation()` read when no morph is in flight.
- **Velocity on retarget (CA).** The new spring starts at rest from the current on-screen shape.
  There's no jump, but momentum isn't carried over. If it feels dead in M1, compute the old spring's analytic
  velocity at `t` and seed `initialVelocity` (scalar, projected onto the new delta), or drive a
  scalar "progress" with two springs.
- **Hit testing** uses the target shape for the current state, not the in-flight shape. That's fine for
  intent, but revisit for the M3 drag bulge.
- **Click-to-expand and the right-click debug menu haven't been checked with a real click.** The
  computer-use harness refuses to click on Zenith's own windows. The Expanded shape itself was verified
  in both engines (launch with `-ZenithInitialState expanded`), and so was every transition (benchmark
  driver). Hover → Compact and leave → Dormant (300 ms grace) were verified with the real pointer.

- **From the M0 `ui-reviewer` pass** (fixed in M0: spring durations now cover the critically damped
  tail, so `island.collapse` no longer snaps its last ~0.8%). Left for M1's state machine:
  hover intent should go Dormant → Expanded per §4.1 (M0 hovers to Compact so all three states can be
  exercised); add the §4.2 velocity gate to the 120 ms dwell; Reduce Motion should *crossfade* two
  shape layers (150 ms), not run a short path morph; give Dormant → Compact its own token rather than
  borrowing `island.peek`; check the 6pt shoulders against a light menu bar.

## Reproduce

```bash
xcodegen generate
xcodebuild -project Zenith.xcodeproj -scheme Zenith -configuration Release -derivedDataPath build/dd build
Tools/perf/measure.sh ca perf/ca && Tools/perf/measure.sh swiftui perf/swiftui
```

Switch engines at runtime by right-clicking the notch (debug menu), or at launch with
`-ZenithMorphEngine swiftui`.
