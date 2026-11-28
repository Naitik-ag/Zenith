# 0008 · Calendar events

- Status: **Accepted** (2026-11-29)
- Context: PLAN.md §3.4 (Today) and §3.8 (Alcove's calendar); follows [0005](0005-fluidity-pass.md)

## What it does

- **Countdown:** in Compact, before each timed event: the calendar glyph (a video glyph for calls) and "10m", in the calendar's colour (lifted to ≥ 4.5:1 on black). The lead time is configurable: 5, 10, 15 or 30 minutes.
- **Starting now:** a peek when the event starts, with an optional sound. The activity stays 5 minutes, then ends.
- **Join:** for Zoom, Meet, Teams, Webex, FaceTime, Whereby or Around links found in the event's URL, location or notes.
- **Open panel while an event is live:** the event card (what, when, where, a large countdown, Join).
- **Idle panel (nothing live):**
  - Left column: today's remaining events, up to 2 plus "+n more", with a colour bar. Otherwise "No events / Your day is clear".
  - Month grid: days with events get a dot in that calendar's colour, and hovering a day shows it in the left column.
- **Settings › Live Activities › Calendar:** the toggle, lead time, sound, and which calendars to include. Declined and cancelled events never count down.

## Decisions

- **Permission:** off by default. Turning it on asks for full Calendar access (`requestFullAccessToEvents`); launch never prompts. The hardened runtime needs the `com.apple.security.personal-information.calendars` entitlement. If access is refused, Settings shows a link to Privacy & Security.
- **No polling:**
  - EventKit's change notification, the day changing, and waking from sleep trigger a reload. One task sleeps until `CalendarRules.nextWake`: the next lead-time boundary, start, end of the "now" window, or midnight.
  - While a countdown is on screen it wakes once a minute, on the minute of the countdown, not the clock.
  - The idle panel's `TimelineView(.everyMinute)` only runs while the panel is open.
- **Pure rules in IslandCore:** phases, countdown text, next wake, meeting-link detection, and grouping multi-day events by day are all unit-tested.

## Not verified here

Real Calendar data. That needs you to turn the feature on and allow access. The UI was checked with injected sample events (debug flag `-ZenithPreviewCalendar YES`).

## ui-reviewer findings (fixed)

- **Hovering an earlier day showed next month's weekday.** `date(bySetting:)` searches forward; the date is now built from components.
- **Pinned selection:** click a day to pin it, so its Join stays reachable after the pointer leaves the grid. VoiceOver gets one button per day through `accessibilityRepresentation`.
- **Join:**
  - **Contrast:** black on green (≈ 8.8:1; white on that green was 2.4:1). It's at least 28pt tall.
  - **When it shows:** as a round button in the narrow idle column, and only when the call is within the lead time or under way. Otherwise a quiet video glyph.
  - **After start:** once the event starts, a large Join replaces the countdown on the event card.
- **Busy days:** when there are more than 2 events, one row plus "+n more" (no overflow). Titles are 13pt.
- **New states:**
  - Off: the date and month only.
  - Denied: "No calendar access" with Open Settings.
  - "No more events / Rest of the day is clear" after today's last event.
- **Row times:**
  - "Now · until 3:30 AM" while an event is under way.
  - "Until 5:00 PM" for events continuing from an earlier day.
  - Start–end on other days.
  - Ended events dimmed and struck through.
- **Colour:** dark calendar colours are lifted to ≥ 4.5:1 once, in the provider, so every surface benefits.
- **Grid marks:** hovered and selected days use an outline (today keeps the red disc), and the event dot stays visible.
- **Countdown ring** on the event card: one segment per minute of the lead time. It's redrawn by the per-minute update, with no animation loop.

## Measurement note

The month grid became plain cells with one hover/click handler instead of 42 buttons. Run side by side under
the same conditions, the 200 ms stress test gave:

| Build | Hitches per 15 s, three runs |
|---|---|
| Previous commit | 4, 2, 2 |
| This one | 3, 1, 2 |

So the calendar didn't regress it; this Mac currently shows 1–4 single-frame hitches at 200 ms whatever the build.
The rest of the gate passed:
- idle 0.00 s, 0 wakeups, 17/20 MB;
- morph 2.0%;
- 0 hitches at 700 ms.

One gate run read Now Playing at 1.8%. A clean re-run gave 0.1%, so something else was running during that minute.
