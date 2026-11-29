# ADR 0014 · Ears that fit their text, custom Pomodoro, free distribution, 1.0

Status: accepted, shipped in 1.0.0 (2026-11-29).

## Compact ears size to their text

**Problem.** Each ear was a fixed 40 pt. A Pomodoro "25:00" in 13 pt rounded semibold is about 38 pt wide. The text frame spilled about 4 pt into the camera housing, so the first digit was hidden on every MacBook.

**Decision.** `IslandLayout.compactEar` is variable: `max(40, textWidth + 1 + 8 + 10)`, capped at 100 pt.
- **Padding:** 8 pt keeps the text clear of the camera; 10 pt keeps it off the rounded outer edge. Notch sides are straight at mid-height on every model, so fixed padding clears the camera on 13", 14", 15" and 16" at any scaling. Geometry still comes from `NSScreen`, never from a hard-coded notch width.
- **Slack:** the extra 1 pt stops `CATextLayer` from truncating ("24:5…").
- **Pill screens:** inside a pill there's no camera to clear, so no padding is added.
- **Measuring:** digits are measured as zeros, and countdowns at least as "00:00" (percentages as "00%"), so the width doesn't change every tick.
- **Sticky width:** within one activity id an ear only grows. A 90-minute focus doesn't jolt the menu bar at 59:59. The width is recomputed when the activity changes.
- **Motion:** a width change springs the shape with `islandPeek`, and the ear contents spring to their new positions with it. With Reduce Motion they snap.

## Custom Pomodoro

**Decision.** `PomodoroPlan` is focus, short break, long break and rounds, with clamped ranges (5–120, 1–30, 5–60, 1–8).
- **Presets:** Classic 25/5/15 × 4, Deep Work 50/10/30 × 3, Sprint 15/3/10 × 4.
- **When changes apply:** the provider reads the plan when each phase starts, so an edit applies from the next phase.
- **Settings:** a preset picker plus steppers in Settings › Utilities.
- **Menus:** "Start <preset>" items with a checkmark on the saved plan, and "Custom Lengths…", which opens Settings via `SettingsRouter`.
- **Launch arguments:** integer preferences read with `integer(forKey:)`, so `-pomodoroFocus 50` works too.

## Free distribution without notarization

**Context.** Notarization needs the paid Apple Developer Program (US$99 a year), which is too much for a free hobby project. Gatekeeper's one-time "Open Anyway" can't be skipped by any code inside the app.

**Decision.** `make_dmg.sh` has a "friends" mode for when there's no Developer ID. It signs with the stable self-signed identity from the git-ignored `Config/Local.xcconfig` and doesn't notarize. Because macOS ties permissions to the designated requirement (`certificate leaf = H"…"`), Accessibility survives updates. Ad-hoc signing would lose it every time. With a Developer ID and a `zenith-notary` profile, the same script notarizes and staples.
- **Release builds** drop `get-task-allow` (`CODE_SIGN_INJECT_BASE_ENTITLEMENTS: NO`). Notarization rejects it, and the script now fails if it appears.
- **The signing certificate** lives only in the maintainer's keychain. If it's lost, the next release makes everyone grant Accessibility again. Back it up (Keychain Access › export as .p12).

## Guided install

**Decision.**
- **Disk image window** (`dmgbuild`, which writes Finder's `.DS_Store` without scripting Finder):
  - Background: a dotted arrow to Applications and, underneath, the one step people get wrong: "click Done (not Move to Trash), then Privacy & Security › Open Anyway".
  - File names: with a background picture Finder draws them in black even in dark mode, so they sit on light pills.
- **Installer** (`App/Installer.swift`), when the app is opened from a disk image, Downloads, the Desktop or an App Translocation path (resolved with `SecTranslocateCreateOriginalPathForURL`), offers to move itself:
  1. Quits other running copies.
  2. Copies to a staged `.Zenith-installing.app`, clears `com.apple.quarantine` on it, and only then trashes an older copy and swaps the new one in. A failure never leaves nothing installed.
  3. Falls back to `~/Applications` for accounts that can't write to `/Applications`.
  4. A small shell step waits for the process to exit, ejects the disk image (retrying with `-force`), and opens the installed copy with `-ZenithMoved YES`.
- **Welcome window** (`App/WelcomeWindow.swift`), on first launch from Applications:
  - Rows: how to open the island, Open at Login (on by default; `.requiresApproval` shows a Login Items button), and optional Accessibility.
  - Esc, the close button and Done all apply the choices.
  - On Done the window shrinks up into the notch while the island peeks "Zenith · Ready". This is the signature moment.
- **One island at a time:** a second launch quits itself, unless it came from a disk image, in which case it replaces the running copy.

## Icon

The "Glow" style was chosen from four drawn candidates (sunrise, glow, zenith arc, panel): a black notch hanging from the top edge of a dark tile, spilling orange-pink-violet light. It reads as "the notch" at 16 pt. `Tools/icon/make_icon.swift` draws every size, and the other styles stay in the script for reference.

## Docs

- **For people:** `INSTALL.md` is the install guide, with the Open Anyway screenshot.
- **For agents:** `AGENTS.md`.
- **For building from source:** `setup.md`, including a paste-in agent prompt.
- **Design language:** `design.md`.
- **Repo text never names other apps.** The old reference doc that described another app was deleted, and the plan, ADRs and comments were rewritten on Zenith's own terms.

## Measurements

The perf gate for 1.0 passed everything except dormant CPU (0.23 s per 60 s) and the known 700 ms hitch noise (7). An A/B run against the published 0.1.0 under identical conditions gave:

| Build | Idle CPU over two 45 s runs |
|---|---|
| 0.1.0 | 0.15 s, 0.06 s |
| 1.0.0 | 0.08 s, 0.02 s |

The Mac registered keyboard or mouse input throughout (HID idle 0 s), so the dormant number reflects someone using the Mac, not a regression. Measure idle CPU only when the Mac is untouched, or A/B against the previous release.
