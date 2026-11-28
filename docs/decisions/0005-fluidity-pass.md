# 0005 · Fluidity pass: closer to Alcove's motion

- Status: **Accepted** (2026-11-29)
- Context: user feedback, "ours is smooth but it can be way more fluid", with Alcove as the reference. PLAN.md §8.

## Reference

Alcove's trial on this Mac had already expired, so the installed app couldn't be driven (its licence is not ours to work
around). The reference is the interactive island on tryalcove.com, whose public page script spells out its springs (Motion
`type: spring`, unit mass):

| Moment | Alcove demo (stiffness / damping → response / ζ) | Zenith before |
|---|---|---|
| Pointer enters | scale **1.075**, k 250 / c 14 → 0.40 s / **0.44** | nothing until hover intent |
| Pointer leaves | scale 1, k 200 / c 20 → 0.44 s / 0.71 | — |
| Grow | k 150 / c 20 → 0.51 s / 0.82 | expand 0.42 s / 0.86 |
| Shrink | k 175 / c 17.5 → 0.47 s / **0.66** | collapse 0.34 s / **1.0** |
| Quick peek open / close | k 250 / c 21 → 0.40 s / 0.66 · c 25 → 0.79 | peek 0.30 s / 0.92 |
| Content in | scale 0.8→1, y ⅓ height, blur h/6→0, k 150 / c 14 (ζ 0.57) | 220 ms fade, scale 0.96 |

The difference is mostly in collapse and peek. Zenith stopped dead (critically damped, short), where Alcove settles.
Its content also arrives with travel and focus, not a fade.

## Changes

- **Tokens:**
  - expand 0.50 s / 0.80
  - collapse 0.46 s / 0.78 (≈2% settle)
  - peek 0.40 s / 0.70
  - keyboard 0.30 s / 0.90
  - fling 0.45 s / 0.75

  A test keeps every island spring between 0.5% and 5% overshoot, settled in under 1.3 s.
- **Hover lift:** on pointer arrival, the resting island (with its ears and bubbles) swells to 1.075 about the top centre, with
  `hoverLift` (0.40 s / 0.45). It releases with `hoverRest` (0.44 s / 0.71) when the pointer leaves, or alongside the morph when the island opens. It's a
  `sublayerTransform` animation, so the render server does the work. Verified with the real pointer (frames from a screen recording). Off under Reduce Motion.
- **Content entrance:** scale 0.8 about the top centre, starting ⅓ of its height higher (out of the notch), opacity in 240 ms,
  and a Gaussian blur 10 → 0 pt in 280 ms, 40 ms after the shape starts. It springs on `contentEnter` (0.51 s / 0.62).
  - The blur filter exists only during the entrance and is removed afterwards, so there's no offscreen rendering at rest.
  - This replaces §8's "blur left out" note.

## Found while measuring: the scrubber's glide

Hitches jumped to **69 per 15 s** with real music playing. Bisected:
- Without providers: 3.
- Without the compact bars: 89.
- **Without the scrubber's 1 s linear glide: 6.**

A SwiftUI `.animation` is driven by the app at the display rate (120 Hz on the main thread), unlike Core Animation
springs, which run in the render server. The glide is gone and the scrubber steps once a second.

**Rule for the codebase:** no continuous SwiftUI animation while the island can morph. Anything that moves for more than a moment must be a
Core Animation animation, like the compact bars.

The entrance blur was cleared the same way: with it off, 7 / 11 hitches; with it on, 1 / 7. That's run-to-run variance on this machine today (the M1
build measures 1–2 under the same conditions, ADR 0004).

## Found while measuring: a flapping Now Playing source

One gate run showed 0.2 s of CPU per idle minute and repeated morphs. The source was a web page (the Alcove site's
looping demo in a browser pane), which reported "playing" then "nothing" every few seconds, so the island grew and shrank on
every loop. Now Playing ends the activity only after **3 s** of "nothing". The provider also drops position reports that only
confirm the extrapolated position (unit-tested), so browsers re-reporting every few seconds cost nothing.

## Measurements after the pass (`perf_gate.sh`, Release, providers on)

| Gate | Budget | Result |
|---|---|---|
| Dormant / Compact idle, 60 s | 0.0% CPU, < 1 wakeup/s | **0.00 s / 0 wakeups**, both · 14 / 18 MB |
| Morph CPU every 700 ms | < 3% | **1.1%** (was 1.7%) |
| Hitches every 200 ms | 0 | **0** |
| Hitches every 700 ms (full entrance with blur each cycle) | 0 | **2**, repeats **1** and **1** (M1 build today: 1–2, ADR 0004) |
| Now Playing compact with bars | < 1% | **0.0%** app, **0.0%** helper (4.8 MB) |
