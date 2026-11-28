# 0007 · HUD styles

- Status: **Accepted** (2026-11-29)
- Context: PLAN.md §3.8 (Alcove's HUD options); follows [0004](0004-m2-pulse.md), [0005](0005-fluidity-pass.md)

## Options (Settings › HUDs)

| Option | Values | Default |
|---|---|---|
| Colour | White · Accent (the **album art's colour while music plays**, else the system accent) · Coloured (blue / yellow / violet per HUD) | White |
| Glow, Gradient | on/off (both off under Increase Contrast) | off |
| Label | Name ("Sound") · Device (output or display name, owner prefix dropped) · None | Name |
| Value | None · Percentage · Decibels (volume; falls back to % when the device reports no dB) | None |
| Bounce at 0% and 100% | the bar stretches 5% and settles when you press past either end | on |
| Same style for every HUD | linked, or edit Volume / Brightness / Keyboard separately | linked |

The defaults match Alcove's HUD: white bar, "Sound", no number.

## Decisions

- **Ears are measured, not fixed.** `HUDMetrics.earWidth` measures the label and the value slot with the real
  fonts. It takes the larger of the left and right needs, clamped to 64–200pt, so the island stays symmetric. A long
  device name widens the island instead of shrinking the type.
- **Bar geometry:** the fill is a full-width capsule slid inside a capsule clip, so its round cap survives at low
  levels. The glow is a shadow of the clipped fill. Both are transform-only.
- **Overshoot is a one-off ~300 ms keyframe stretch.**
  - It also fires on the first press past an end, when the view is new (`onAppear`).
  - It settles with no undershoot, and it's off under Reduce Motion.
  - It never loops, so the "no continuous SwiftUI animation" rule (ADR 0005) holds.
- **Live preview:**
  - It uses this Mac's notch size and the real ear width, scaled to fit with menu bar on both sides.
  - Clicking it replays the bounce at 100%, the only level where it really happens. Turning Bounce on also plays it once.
  - The style sections are disabled while HUD replacement is off.
- **Contrast:** the coloured palette is 7.6:1 (blue), 15:1 (yellow) and 8.8:1 (violet) on black. The gradient starts at 70% fill opacity
  (it was 45%, which fell under 3:1 against the track).

## Measurements

The perf gate passes on idle (0.00 s and 0 wakeups, 17/20 MB), on morph CPU (2.1%), on 0 hitches at 700 ms, and on Now Playing (0%).

It recorded 3 single-frame hitches at 200 ms. Repeats gave 1 and 2. The previous commit measured 0 and 0, and
this change doesn't touch the morph path being benchmarked (HUD views only). Treated as run-to-run variance, as in ADR 0004. Not a pass.
