# 0010 · Behaviour settings: login, menu bar icon, animation speed, alert duration, battery

- Status: **Accepted** (2026-11-29)
- Context: PLAN.md §3.8 (Alcove's Behaviour, Motion and Battery rows)

## What was added

| Setting | Where | How |
|---|---|---|
| Open at login | General | `SMAppService.mainApp` (no helper app). The state is read back from macOS; when it needs approval, a button opens Login Items. |
| Show in the menu bar | General | Hides the status item. Settings stays reachable from the island's right-click menu, and reopening Zenith (Finder, Spotlight) shows Settings (`applicationShouldHandleReopen`). |
| Animation speed: Smooth / Fast / Snappy | Appearance › Motion | `MotionSpeed.adjust(_:)` maps every spring. Fast is response × 0.72 with damping + 0.08 (≤ 1). Snappy is response 0.12, critically damped. Applies to state morphs, panel resizes, peek restyles and gesture settles. Disabled (crossfade) under Reduce Motion. |
| Peeks stay for (1–5 s, default 2) | Appearance › Motion | Scales every peek's own duration (tuned for the 2 s default). Level HUDs keep their 1.5 s. |
| Low battery warning at 10 / 20 / 30% | Live Activities › System | `BatteryEvent.events(…, lowThreshold:)`; 10% always warns, 5% stays critical. |
| Play sounds (battery) | Live Activities › System | "Pop" on plug-in, "Funk" on low or critical (system sounds, off by default). |

## Tests

- `MotionSpeedTests`:
  - Smooth is identity.
  - Fast settles sooner with no more overshoot, for every island token.
  - Snappy settles in < 0.2 s with no overshoot.
- `PulseTests.testLowBatteryThresholdIsConfigurable`.

## Not done here

- Hide in Mission Control and hide while gaming: these need private window-server state, so they're left for later.
- Notch size tuning: left for later.

## ui-reviewer findings (fixed)

- **Open at login:** the status is re-read on appear and whenever Zenith comes forward, so an approval in Login Items shows up at once.
  - "Needs approval" uses the shared orange warning row (`PermissionWarning`), with "Waiting for approval" for VoiceOver.
- **Battery rows:** they are disabled, not hidden, when Battery is off. The window doesn't jump, and it matches the Now Playing and Calendar rows.
- **Long tabs:** General and Live Activities scroll at min(780 pt, screen − 140) instead of being clipped on a 13" display.
- **Copy:**
  - No competitor names.
  - "Peeks" everywhere, not "alerts".
  - "Instant" is now "Snappy", since it isn't instant.
  - The menu-bar subtitle is rewritten.
  - The speed description is the picker's subtitle, not a row of its own.
  - The duplicate Reduce Motion row is removed.
- **Peek slider:** the default (2 s) sits on a slider stop, and the label drops the trailing ".0".

Not done: animating the Appearance preview with the chosen speed. It's a nice idea, left for a later pass.

Perf gate:
- idle 0.01 s, morph 2.1%, Now Playing 0%;
- 0 hitches at 200 ms;
- 5 single-frame hitches at 700 ms, inside the 1–5 range that the previous commit shows on this Mac today (ADR 0009 A/B).
