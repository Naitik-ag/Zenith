# Performance measurement

**Perf gate (§7 budgets, exits 1 when over):** `Tools/perf/perf_gate.sh [outdir]`, about 5 minutes.

`quick_hitches.sh <name> <ms> <sequence>` isolates hitches for one benchmark sequence (`activity+`, `activity-`, `press`, `escape`, `peek`, `peekEnd`).

The M0 engine comparison below reproduces `docs/decisions/0001-morph-engine.md` (that run needs the M0 commit; the SwiftUI engine is gone).

```bash
xcodebuild -project Zenith.xcodeproj -scheme Zenith -configuration Release -derivedDataPath build/dd build
Tools/perf/measure.sh m1 perf/m1           # ~4 min: idle 60s, morph 700ms + 200ms runs, xctrace
python3 -I Tools/perf/analyze_hitches.py perf/ca/morph700_hitches.trace
python3 -I Tools/perf/analyze_profile.py perf/ca/morph700_timeprofile.trace
python3 -I Tools/perf/hitch_detail.py perf/ca/morph200_hitches.trace
```

The app's benchmark driver (`-ZenithBenchmarkCycles N -ZenithBenchmarkIntervalMs MS`) cycles
Dormant → Compact → Expanded → Compact → Dormant. It runs only when those launch arguments are given.
`diff.swift` compares two PNG captures pixel by pixel (used to check both engines draw the same shape).
Close other animating apps before measuring: WindowServer numbers include everything on screen.
