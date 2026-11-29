# Zenith product video

A 42-second film drawn entirely in code with [Remotion](https://www.remotion.dev) (React → MP4). It uses no footage, screen recordings or music. A generic laptop opens on a dark stage, the screen wakes, and the camera moves in to the notch. The island then works through Now Playing, the volume and brightness HUD, AirPods connecting, a timer, a file dropped into the tray, the calendar and Claude Code. The camera pulls back to an end card.

This folder is self-contained: it has its own `package.json` and doesn't touch the app build.

## Render

You need macOS (for the SF Pro fonts) and Node 18 or later. Remotion downloads its own headless Chrome and ffmpeg on first run.

```sh
cd Marketing/video
npm install
./scripts/prepare-fonts.sh   # copies SF Pro and SF Pro Rounded from /System/Library/Fonts into public/fonts
npm run render               # both cuts
```

Output goes to `out/`, which is git-ignored:

| File | Composition | Size |
|---|---|---|
| `out/zenith-1080p.mp4` | `Zenith` | 1920 × 1080, 60 fps |
| `out/zenith-square.mp4` | `ZenithSquare` | 1080 × 1080, 60 fps |

You can also render one cut at a time with `npm run render:wide` or `npm run render:square`, or call Remotion directly: `npx remotion render Zenith out/zenith-1080p.mp4`. On an M-series Mac each cut takes a few minutes.

To scrub through the film and tweak it live, run `npm run studio`. For a single frame, run `npx remotion still Zenith out/frame.png --frame=600`.

Apple's fonts can't be redistributed, so `public/fonts/` is git-ignored. `prepare-fonts.sh` copies them from your own Mac for local renders.

## How it's built

| File | What it does |
|---|---|
| `src/timeline.ts` | Every time in the film, plus the captions. Change the edit here. |
| `src/Film.tsx` | Camera (orbit, dolly in, pull back), captions, end card |
| `src/scene/Laptop.tsx` | The laptop in CSS 3D: deck, keys, trackpad, hinged lid. It has no logo or marks. |
| `src/scene/Screen.tsx` | Wallpaper, menu bar, pointer and the dragged file |
| `src/island/islandPath.ts` | A line-for-line port of `IslandPathBuilder`: concave shoulders and continuous-curvature corners, always 14 path elements |
| `src/island/Island.tsx` | The island's beats. Each beat springs from wherever the last one had got to. |
| `src/island/panels.tsx` | Each panel's content, laid out to the app's numbers |
| `src/island/tokens.ts` | Colours, type, spacing and spring tokens |
| `src/island/spring.ts` | Closed-form springs (response and damping ratio, as in `MotionTokens.swift`) and easing curves |

The island follows the app's own values:

- **Shapes:** the four-number spec from `IslandLayout`, on a 185 × 32 pt notch.
- **Springs:** `islandExpand` 0.34 s / 0.80, `islandCollapse` 0.36 s / 0.80 and `islandPeek` 0.32 s / 0.72. Hover lift is 1.075 about the top centre.
- **Content:** panel content enters with `contentEnter` and leaves in 120 ms.
- **Visual details:** music bar keyframes, panel layouts, colours and type come from `design.md`, `Tokens.swift` and the SwiftUI views.

The screen is laid out in points and drawn at 2.5 px per point (CSS `zoom`), so the type stays sharp in the close-up.

## Changing it

- **Copy:** edit `CAPTIONS` in `src/timeline.ts`. Keep captions short and plain, in British English.
- **Timing:** move the times in `T`. The pointer, island and captions all read from there.
- **App changes:** if the app's look changes, update `tokens.ts` or the relevant panel in `panels.tsx` to match `design.md`.
- **Naming:** never name other notch apps anywhere in this folder.
