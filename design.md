# Zenith design

How Zenith looks, moves and speaks. Values here match the code. Tokens live in `Packages/IslandUI/Sources/IslandUI/Tokens.swift` (`IslandTokens`) and `Packages/IslandCore/Sources/IslandCore/MotionTokens.swift`; geometry lives in `IslandShape.swift` (`IslandLayout`). If you change a value, change it there and update this file.

## Principles

**Liquid · Calm · Precise.** Black glass at rest, alive in motion, never loud.

1. **Invisible until useful.** At rest the island is exactly the hardware notch. Nothing draws, animates or wakes the CPU.
2. **Smallest form that works.** Ears before peeks, peeks before panels. Panels are sized to their content, not to a fixed slab.
3. **Never in the way.** Nothing hangs below the menu bar except the open panel. Hit areas cover only what's drawn.
4. **One surface.** The island is a single continuous shape that morphs between states; it never swaps windows or fades between two shapes.
5. **Motion has a job.** Springs for the island itself; quick fades for content; nothing loops while idle.

## The shape

One continuous path: concave **shoulders** (radius 6 pt) flowing into the bezel, straight sides, and **continuous-curvature bottom corners** (a superellipse, 1.528 × r long). Every state is described by four numbers, `IslandShapeSpec(bodyWidth, height, cornerRadius, shoulderRadius)`, and `IslandPathBuilder` always emits the same 14 path elements so Core Animation can interpolate any two states.

| State | Shape | Corner radius |
|---|---|---|
| **Dormant** | Exactly the notch (no shoulders). On screens without a notch: a hairline sliver under the menu bar's top edge | 10 pt |
| **Compact** | Notch + an ear each side, at notch height | 10 pt |
| **Peek** | Wider ears at notch height (HUDs and alerts); never drops below the menu bar | 10 pt |
| **Expanded** | The open panel, content-sized, at most 640 × 240 pt | up to 24 pt |

Geometry is never hard-coded: the notch comes from the screen (`auxiliaryTopLeftArea` / `auxiliaryTopRightArea`, `safeAreaInsets.top`), so the same rules fit 13", 14", 15" and 16" MacBooks at any display scaling. Screens without a notch get a 185 pt pill that shrinks around menu-bar items.

### Ears

- Each ear is at least **40 pt** wide (an 18 pt glyph centred in it).
- Text grows the ear: it keeps **8 pt** from the camera housing and **10 pt** from the rounded outer edge, capped at **100 pt** (`IslandLayout.compactEar(fittingText:)`). Both ears match so the island stays centred on the camera.
- Digits are measured as zeros and countdowns at least as "00:00", so the width doesn't change every second; within one activity an ear only grows.
- Left ear: the activity's glyph or 20 pt album art (radius 5). Right ear: its value (tabular, in the activity's tint), a trailing symbol, or live music bars.
- Up to two more activities sit as **side bubbles**: circles just right of the island, `notch height − 6` in diameter, 6 pt apart.

### Open panel

- Width **440 pt**; height follows the content.
- **Camera band** (the strip beside the camera at the top): the clock and a Home/Tray switch left of the camera, the battery right. Each side is limited to its ear width so nothing ever sits under the camera.
- **Pages**: the live activities plus the calendar. Swipe sideways or click the page dots (5 pt dots; the selected one stretches into a capsule). The file tray is reached only through the switch beside the time.

## Colour

| Role | Value |
|---|---|
| Island base | `#000000`, the hardware's own black, so the notch disappears |
| Primary text | white 100 % |
| Secondary text | white 60 % |
| Dimmed text (still 4.5:1 on black) | white 50 % |
| Separators | white 12 % |
| Cards on black | `#1C1C1C` (white 0.11), solid |
| Accent | The person's accent from Settings, else the system accent. Now Playing takes its accent from the album art, clamped to keep 4.5:1 on black |
| Activity tints | orange (timers), red (Pomodoro focus, recording, calendar soon), green (breaks, charging, done), indigo (Focus), sky (downloads), purple (builds) |
| Scrubber fill | light grey (`0.86, 0.86, 0.88`): the artwork carries the colour |

No decorative gradients inside the island. Colour means something: a tint says which activity, a semantic colour says state.

## Typography

SF Pro for text, **SF Pro Rounded with tabular figures** for anything that counts (countdowns, percentages, times), so changing numbers never jitter.

| Token | Spec | Use |
|---|---|---|
| `compact` | 13 pt semibold rounded, tabular | Ear values |
| `peekTitle` | 14 pt semibold | Peek and panel titles |
| `peek` | 15 pt semibold | Alert values |
| `title` | 17 pt semibold | Large titles (rare at panel heights) |
| `body` | 13 pt | Body text |
| `caption` / `tileLabel` | 11 pt medium | Captions, file names |
| `hero` | 26 pt semibold rounded, tabular | The live value on the primary card |
| `dayNumber` | 46 pt light | The calendar's day number |
| `grid` | 11 pt semibold rounded, tabular | Month grid |

Text is never smaller than 11 pt.

## Spacing and sizes

- Spacing scale: **4 · 8 · 12 · 16 · 24** (`IslandTokens.Space`).
- Radii: tiles 10 pt, drop zones 14 pt, album art in the panel about 12 pt.
- Hit targets in the panel: at least 28 pt.
- Glyphs: 12 pt (small), 13 pt (HUD), 14 pt (peek, transport skip), 20 pt (cards, play/pause).

## Materials

The island is **Black** by default, indistinguishable from the notch. Two optional styles (Settings › Appearance) apply only while the panel is open, and both keep the camera band pure black. **Glass** fades quickly (about the first third of the panel) from black to clear glass under a lit rim. **Blur** fades evenly from black at the top to blur at the bottom, so it stays dark through the middle. The quick clear fade and the rim are what tell them apart. Never blur while dormant or compact (the GPU would redraw every time the backdrop changes). Reduce Transparency falls back to solid black.

## Motion

Core Animation springs run in the render server, so morphs stay smooth even if the app is busy, and every motion can be interrupted from wherever it is.

| Token | Spring | Used for |
|---|---|---|
| `islandExpand` | response 0.34 s, damping 0.80 | Opening the panel |
| `islandCollapse` | 0.36 s, 0.80 | Any collapse: a liquid surface coming to rest |
| `islandPeek` | 0.32 s, 0.72 | HUDs and alerts in and out; ears resizing |
| `islandKeyboard` | 0.26 s, 0.90 | Opening and closing from the keyboard |
| `islandFling` | 0.45 s, 0.75, seeded with gesture velocity | Release after a swipe or pull |
| `hoverLift` / `hoverRest` | 0.40 s / 0.45 · 0.44 s / 0.71, scale 1.075 about the top centre | The pointer arrives, before the island opens |
| `contentEnter` | 0.36 s, 0.70; from scale 0.8 and a third of its height up, fading and un-blurring in about 200 ms | Panel and peek content arriving |
| Content exit | 120 ms ease-out, all at once | Panel content leaving |

**Rules**
- Nothing scales from 0; exits are faster than entrances.
- The island settles (at most about 5 % overshoot); buttons and controls never bounce.
- Collapsing: the shape returns to the notch first, then the ears appear.
- Hover opens about 30 ms after the pointer settles; the island closes 80 ms after it leaves.
- Frequent things barely animate: volume and brightness levels catch up in 80 ms; page switches use a short slide (40 pt) and fade.
- No continuous animation while idle; music bars stop when hidden.
- **Reduce Motion**: morphs become a crossfade, no bounce, blur or stagger.

## Components

**Level HUD** (volume, brightness, keyboard light). Widens the island at notch height: glyph and optional label left of the camera, a short level bar and optional value right. Styles in Settings: colour (white, accent, coloured), label (title, device, none), value (none, percent, decibels).

**Alert peek.** Same shape as the HUD: glyph and title left, value right (a device's battery, "Ready", "5 min"). Devices are drawn as objects (a larger glyph lit from above) that hop in once as they connect.

**Now Playing.** Compact: art left, live bars right. Panel: art, title over artist, a scrubber with grey times, transport controls spread across the width, and an optional volume slider aligned with the scrubber.

**Calendar home** (when nothing is playing). Weekday in small red capitals and a large thin day number on the left; a Monday-first month grid on the right with today in red and the selected day ringed. Click a day to see its plan; the change slides with a soft blur. Weather sits beside the weekday when enabled.

**File tray.** A grid of file tiles with names under them; drop files onto the notch to keep them, drag them out to use them. While a drag is held near the top of the screen, a drop zone opens even over full-screen apps.

**Settings window.** Frosted throughout, a sidebar of pages with coloured icon tiles, each page opening with a short line saying what it's for. Grouped forms; every main switch has an icon tile and a one-line explanation underneath. Style choices are shown as live previews, not lists. Values sit in tabular figures in a right-hand column with their controls.

**Welcome window.** The app icon, one sentence, at most three rows, one prominent button. On Done the window shrinks up into the notch as the island says "Ready": the window becomes the island.

**Disk image window.** Dark, with the icon's warm glow at the top; Zenith and Applications with a dotted arrow between them; names on light pills (Finder draws them in black); the one-time "Open Anyway" step written at the bottom with a shield mark.

## App icon

A black notch hanging from the top edge of a dark tile, spilling warm light (orange → pink → violet) down the tile. It reads at 16 pt as "the notch, glowing". Drawn by `Tools/icon/make_icon.swift` (style `glow`), so it can be regenerated at every size from code.

## Copy

- Plain, short, friendly. Say what happens, not how it's implemented ("Zenith starts with your Mac", not "Registers an SMAppService login item").
- Sentence case for titles and buttons. Verbs on buttons ("Move to Applications", "Allow…", "Done").
- One line of explanation under a switch, never a paragraph.
- Numbers with units ("25 min", "4 rounds"); spoken forms for VoiceOver ("25 minutes").
- Never name other apps.

## Accessibility

- Every element has a VoiceOver label; peeks and page changes are announced.
- Everything works from the keyboard (⌃⌥Space opens the island, Esc closes it, default and cancel buttons are wired).
- Reduce Motion, Reduce Transparency and Increase Contrast are honoured.
- Contrast is at least 4.5:1 for text on black, 3:1 for controls.
