# 0011 · Keep Awake and hourly chime

- Status: **Accepted** (2026-11-29)
- Context: PLAN.md §3.4 (Today: Stay Awake) and §3.8 (Alcove's Utilities row)

## Keep Awake

- **How it works:** an `IOPMAssertion` (`PreventUserIdleDisplaySleep`, or `…SystemSleep` when "keep the display on too" is off), named "Zenith Keep Awake". It shows in `pmset -g assertions` and is released on Turn Off, when time runs out, or when Zenith quits (checked: 0 assertions after quit).
- **Starting it:** from the Keep Awake submenu in the menu bar and the island's right-click menu: Off, Until You Turn It Off, or 15 min / 1 h / 2 h / 5 h. The submenu opens with "On until 3:18 PM".
- **In the island:**
  - An orange steaming cup, with "1:59" or "45m" beside it ("∞" when indefinite).
  - Open, the card shows "Until 3:18 PM" and a **Turn Off** button.
  - The label rounds minutes up, so it never shows less time than is left.
  - When the time runs out, a "Keep Awake ended" peek says so.
- **Cost:** one sleeping task that wakes only when the label changes, once a minute (`KeepAwakeRules.nextChange`). Nothing at all while off.
- **Card actions:** the card's button is new and generic (`Activity.actionTitle`, routed back through `IslandCoordinator.onActivityAction`), so later activities (timers, downloads) can reuse it.

## Hourly chime

- A soft "Glass" sound at 40% volume on the hour, from 08:00 to 22:00.
- Off by default.
- One wakeup per hour.

## ui-reviewer findings (fixed)

- **The hero overstated the time left:** "2h" at 61 minutes. It's now h:mm.
- **Indefinite said "on" three times:** the hero is now "∞".
- **Tokens:** the action button uses tokens and brightens on hover.
- **Colour:** the hero takes the activity tint, matching Compact.
- **Menu:** its wording matches the island, and the current state comes first.
- **Settings:** the copy is clearer.
- **Chime:** quiet hours, lower volume.
- **Ending:** a peek when Keep Awake ends.

Not done: animated steam on the cup. Compact is drawn with Core Animation layers, and a repeating symbol effect would mean continuous animation while the island can morph (the perf rule).
