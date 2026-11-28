# Performance measurement (M0)

Reproduces the numbers in `docs/decisions/0001-morph-engine.md`.

```bash
xcodebuild -project Zenith.xcodeproj -scheme Zenith -configuration Release -derivedDataPath build/dd build
Tools/perf/measure.sh ca perf/ca          # ~4 min: idle 60s, morph 700ms + 200ms runs, xctrace
Tools/perf/measure.sh swiftui perf/swiftui
python3 -I Tools/perf/analyze_hitches.py perf/ca/morph700_hitches.trace
python3 -I Tools/perf/analyze_profile.py perf/ca/morph700_timeprofile.trace
python3 -I Tools/perf/hitch_detail.py perf/ca/morph200_hitches.trace
```

The app's benchmark driver (`-ZenithBenchmarkCycles N -ZenithBenchmarkIntervalMs MS`) cycles
Dormant → Compact → Expanded → Compact → Dormant. It runs only when those launch arguments are given.
`diff.swift` compares two PNG captures pixel by pixel (used to check both engines draw the same shape).
Close other animating apps before measuring: WindowServer numbers include everything on screen.
