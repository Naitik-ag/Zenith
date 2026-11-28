# Alcove reference: component by component

Source: a public review video of Alcove 1.7 (YouTube `PP9pQRRCtYw`), stepped frame by frame at 2160p, plus Alcove's
own settings strings (PLAN.md §3.8). The reviewer recorded zoomed in, so sizes below are **proportions**, scaled
against a 14pt title. No frames are stored in this repo; they are someone else's footage.

## Volume / brightness HUD (0:20)

- **Never drops below the menu bar.** The island widens sideways at notch height and nothing else.
- Left ear: speaker glyph + the word **"Sound"** (white, semibold). Right ear: a short bar (~90pt), white fill on a
  grey track. **No percentage.**
- Zenith before: a peek row 24pt *under* the notch with glyph · long bar · number, which reads as a drop-down.

## Compact activity (0:15, 0:25)

- Glyph left, short value right (Focus: moon + "On"; Calendar: calendar glyph + "2m").
- **Both sides use the activity's tint** (indigo for Focus, red for Calendar). Zenith used white for the right side.
- Media compact (0:06): small rounded art left, small waveform right.

## Now Playing panel (0:09, lock screen 0:47)

About 360 × 185pt including the camera band, so narrower and taller than Zenith's 452 × 140. Three rows, no gear:

1. Art (~56pt, radius ~12) · title (semibold) over artist (grey) · small grey waveform glyph at the top right.
   Explicit tracks get an "E" badge after the title.
2. `0:09` · a ~5pt scrubber with a **light-grey fill** (not the art accent) · `-3:34`, times grey.
3. **Five controls spread across the full width:** ★ favourite, ⏮, ⏯ (larger), ⏭, output device. The hovered
   control gets a dark rounded backdrop.

## Idle panel: calendar (0:27–0:35)

What opens when nothing is playing:
- Left: the weekday in small red caps and a large, thin day number. It rolls through a blur when it changes. Below it,
  "No events / This day is clear" in grey.
- Right: the month in red caps over a Monday-first grid. Weekends are dimmed, today is red, and the hovered or selected
  day is circled.

## Motion (0:06.0–0:07.6, 0.1s steps)

- Hover: the compact pill swells slightly before opening (Zenith's hover lift matches this).
- Open: compact to ~70% size by +0.1s with **all content heavily blurred**; full size and sharp by +0.2s; a barely
  visible settle after. Faster than Zenith's 0.50s expand response.

## Settings (0:55)

A sidebar of sections with coloured icon tiles (General · Battery, Connectivity, Focus, Sound… · Now Playing, Calendar,
File Tray, Lock Screen · Licence, About). Inside: grouped cards, style pickers drawn as live preview thumbnails
(Glass / Clear / Frosted), sliders with value chips (`10 m`, `0 px`), toggles.
