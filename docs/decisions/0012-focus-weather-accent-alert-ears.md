# 0012 · Focus, weather, custom accent, alerts in the ears

- Status: **Accepted** (2026-11-29)
- Context: PLAN.md §3.8 (Alcove's Focus, Weather and Appearance rows); user requests on 2026-11-29

## Focus (opt-in, Full Disk Access)

**Probed on macOS 27.2, with the user switching Focus on and off:**
- `INFocusStatusCenter` was authorized but reported `isFocused == false` the whole time a Work Focus was on.
- A bare process asking for it without `NSFocusStatusUsageDescription` is killed by TCC.
- No distributed notification arrived while observing all names.
- So there's no public, reliable signal.

**The reliable source:** `~/Library/DoNotDisturb/DB`.
- `Assertions.json` → `storeAssertionRecords` gives the active mode. The newest record wins.
- `ModeConfigurations.json` gives each mode's name, `symbolImageName` and `tintColorName`.
- Reading them needs **Full Disk Access**, so Focus is off by default. Settings explains why and links to the Full Disk Access pane. The user agreed to this approach.
- `FocusRules` parses both files and is pinned by tests with a trimmed real database.

**How the provider watches:**
- A kqueue vnode watch on the folder (the files are replaced atomically), debounced 150 ms. Zero wakeups until Focus changes.
- The island shows the mode's own symbol and colour, lifted to 4.5:1 on black, with "On".
- A peek appears when a Focus starts or ends.

**Limit:** a Focus started by a schedule may not write an assertion. Manual and Control Center changes were verified by the user.

## Weather (opt-in, Open-Meteo)

- **Data sent:**
  - The city the user types is geocoded once; only the name is sent.
  - Forecasts send coordinates rounded to two decimals (~1 km).
  - No key, no account, no Location permission. Ephemeral `URLSession`.
- **When it fetches:** only when the island opens and the last fetch is over 30 minutes old. No timers.
- **Where it shows:**
  - In the camera band's left ear: condition glyph and temperature.
  - On a day with no events left, the idle panel's left column shows it instead of "No events": conditions, then either the chance of rain (≥ 30%) or today's high and low.
- **Units:** °F where the locale uses US measurements.

## Custom accent

- **Choices** (Appearance › Accent colour): follow macOS, nine system hues, or any colour from the colour panel.
- **Storage:** `#RRGGBB`.
- **Contrast:** `ActivityTint.readableOnBlack` mixes toward white just enough to reach 4.5:1 on the black island, so a navy pick still reads.
- **Where it applies:** the SwiftUI token, the Core Animation compact glyphs (`SymbolImage.accent`), the Accent HUD style and the Settings preview.

## Alerts in the ears

The user asked for alerts to behave like the volume HUD, so all peeks now use `PeekStyle.ears`. That covers Focus, AirPods and devices, charging, Low Power Mode, track changes, Keep Awake ended and Song link copied.
- **Left ear:** a tinted glyph (album art for tracks) and a short name.
- **Right ear:** the value, a mini bar for percentages, live bars for music.
- **Sizing:** `AlertMetrics.earWidth` sizes both ears from the text (64–220 pt each).
- **Wording:** titles were shortened to fit ("AirPods Pro" · "82%", "Work" · "On", "Low Power Mode" · "On").

## ui-reviewer findings (fixed)

- **Alert colours:** values in the ears take the activity's tint, matching the open card and Alcove. Off, Ended and Disconnected have no tint and read grey.
- **Alert size:** ears are capped at 160 pt each, so an alert can't cover the menu bar. Device names lose the owner ("Debayan's AirPods Pro Max" becomes "AirPods Pro Max"). The 36 pt mini bar is gone; the tinted percentage says it.
- **VoiceOver:** it announces the value the ears show ("Work, On"; "Work, Off").
- **Focus Off peek:** it keeps the mode's name and symbol, in grey.
- **Focus card:** reads "On since 2:17 PM", from the assertion's start time. Words like "On" no longer use the hero size; only numbers and ∞ do.
- **Weather:**
  - The unit follows System Settings › Temperature.
  - A snapshot older than 3 h is hidden until the fresh one lands.
  - Numbers roll with `numericText`.
  - The day lines read "9° Partly cloudy", then "↑12° ↓4° · 40% rain", then "No events".
  - Condition labels are short ("Storm", "Hailstorm").
- **City field:** shows the resolved place with a check mark; a failed lookup shows a red line, not a button that repeats the typo.
- **Accent picker:**
  - The large colour well is replaced by a matching swatch that opens the colour panel.
  - Swatches show the lifted, readable colour.
- **Peek transitions:** one alert blurs into the next (opacity only under Reduce Motion).

Not done: lifting contrast in OKLCH instead of mixing toward white in sRGB, which keeps dark saturated picks more saturated. Left for a later pass.

Perf gate:
- 0 s idle with Focus watching on; morph 2.1%; 0 hitches at 200 ms;
- 1 single-frame hitch at 700 ms, inside the noise range in ADR 0009.
