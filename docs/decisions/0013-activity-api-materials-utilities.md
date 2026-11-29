# ADR 0013 · Activity API, island materials, utilities, Settings redesign

Date: 2026-11-29 · Status: accepted

## Activity API (M5, first slice)

- **Transport: a Unix domain socket** at `~/Library/Application Support/Zenith/zenith.sock`. The folder is
  0700, the socket 0600, and `getpeereid` rejects other users. Nothing listens on the network, so there is
  no token to leak. A URL scheme and an MCP server can sit on top later.
- **Protocol: one JSON object per line** (`upsert`/`show`, `peek`, `end`, `claude`). Ids are prefixed `api.`
  so a script can't replace a built-in activity. Strings are trimmed, progress is clamped, colours are lifted to
  4.5:1 on black, and TTL is at most 24 h.
- The server **closes the connection as soon as a write ends in a newline**. That lets `nc -U` (which waits
  for the far side to hang up) return at once, so a Claude Code hook never blocks the agent. Reading happens off
  the main thread with a 2 s timeout and a 64 KB cap.
- **Claude Code**: the hook script forwards the hook's own JSON (`{"op":"claude","event":…}`) and runs `nc`
  in the background, exiting 0. Zenith interprets the events itself:
  - `UserPromptSubmit` and `PreToolUse` mean working, with elapsed minutes and "Editing X.swift".
  - `Notification` (a permission prompt) means **Needs you**, at call priority with an orange peek.
  - `Stop` shows a green Done peek. `SessionEnd` ends the activity.
  - The "waiting for your input" reminder after a finished turn is ignored.
  - Sessions silent for 30 min are dropped.
- **Hook install happens only from a Settings button.** It merges five entries into `~/.claude/settings.json`,
  keeps `settings.json.zenith-backup`, and Remove deletes only entries pointing at Zenith's script. Scripts
  are copied out of the bundle so moving the app doesn't break the hooks.

## Island materials

- The default stays **Black**. Frosted, Glass and Blur use an `NSVisualEffectView` (`.hudWindow`,
  behind-window) in the stage window. It is masked by a `CAShapeLayer` that follows every morph like the debug
  outline, flipped because the effect view is y-up.
- The shape's black fill gets a **gradient mask**: opaque through the camera band, then the style's tint. The
  band beside the camera is always solid, so the island still reads as the notch.
- The blur view is **hidden except while the panel is open** (and 200 ms after it closes, while the tint fades
  back). Compact and dormant cost exactly what they did before.

## Hiding

- **Mission Control:** an `AXObserver` on the Dock for `AXExposeShowAllWindows / ShowFrontWindows /
  ShowDesktop / Exit` (the notifications window managers use). It needs Accessibility, which HUD replacement
  already asks for, and starts when the trust list changes. A Space change always clears the flag.
- **Games:** the frontmost app's `LSApplicationCategoryType` ends in `games`, read once per bundle id.

## Utilities

- **Idle activity** is a new `ActivityPriority.idle`, below ambient. The arbiter shows it only when nothing
  live exists, never as a bubble or in the swipe cycle, and the open panel ignores it (`livePrimary`).
  - Clock wakes once a minute, date once a day, battery on IOPS notifications.
- **Timers and Pomodoro:** one wakeup per second while a countdown runs, aligned to the label change.
  - Timers go to `timerEnding` priority in the last minute, and the end is a critical peek.
  - Pomodoro runs 4×25 min focus with 5 min breaks, then a 15 min break.
- **Downloads:** `Progress.addSubscriber(forFileURL: ~/Downloads)`, the same progress Finder draws on icons.
  - No TCC prompt (checked); nothing runs until a browser publishes.
  - Updates are coalesced to 2/s.
- **Device art:** `DeviceArt` maps names to SF Symbols (AirPods variants, Beats, generic stem earbuds, wired
  earphones, speakers).
  - It is drawn larger and lit from above, and bounces once on connect.
  - Wired detection listens to CoreAudio's device list (USB/Thunderbolt outputs) and the built-in output's
    `hdpn` data source.

## Settings

- The window is a System Settings–style sidebar with coloured icon tiles and nine focused pages, each with a
  header that says what it's for.
- The style picker draws each material over a slowly drifting wallpaper and window (paused under Reduce
  Motion), so the difference between Glass, Frosted and Blur is visible, not just named.

## Release

- `Tools/release/make_dmg.sh` signs with Developer ID (hardened runtime, timestamp), then notarizes and staples
  the app, builds a UDZO DMG with an Applications link, and signs, notarizes and staples the DMG.
- Without a Developer ID certificate it builds an ad-hoc test DMG and says so. Notary credentials come from
  a keychain profile the developer creates themselves (`notarytool store-credentials`).

## Closing order (follow-up)

When the panel or an alert closes, the compact ears and side bubbles now wait until the shape is back at the
notch: their fade-in starts after half the spring's settling time, at most 0.34 s, and not at all under Reduce
Motion. Before, they faded in at once and showed beside a panel that was still shrinking.

The Settings window was also made frosted, so the desktop glows through. The page's name moved into the title bar, and each
feature's main switch got its own icon tile.

## File drags, measured on device (follow-up)

The file tray never worked with a real Finder drag. A trace (`-ZenithDragTrace YES`, debug builds, written to
`/tmp/zenith-drag.log`) found three separate causes:

1. **Detection.** The watcher now uses the mouse-dragged event only to notice that a press-and-move began.
   It then follows the held button (`CGEventSource.buttonState`) and the pointer about 12 times a second,
   until the button comes up. The events alone weren't enough: with the old code, Zenith logged a stray
   mouse-up about 0.3 s into a drag. That was seen with a simulated drag, so the exact mechanism isn't proven.
2. **The drop.** With "Keep the island still during Space switches" on, the island's windows live in a private
   SkyLight space, and the window server never routes drags there. The trace showed the panel open, not
   ignoring the mouse, `isOnActiveSpace == false`, and AppKit never calling it. Now a **catcher** window,
   shaped like the open panel with a 1% fill so it can be hit, sits in the normal space during a file drag
   and forwards the drop to the tray.
3. **Sources whose pasteboard change isn't visible** (the Dock's stacks), and full-screen Spaces. While a held
   drag is within 220 pt of the top of a screen, a 640 × 80 pt **drop strip** goes up around each notch. AppKit
   calls it only for drags carrying file URLs, whatever the source, so it confirms the drag. It also brings an
   island hidden by a full-screen app out for the drag.

Both windows exist only while the button is held. Clicks and an idle Mac never see them.

The Home/Tray tabs now always show in the open island while the file tray is on.
