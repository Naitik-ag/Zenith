# 0009 · File tray

- Status: **Accepted** (2026-11-29)
- Context: PLAN.md §3.3 (Shelf) and §4.2 (drag-and-drop); Alcove's File Tray (§3.8)

## What it does

- **Dropping files in:** drag files toward the notch. Once the pointer is within 80 pt of the top edge and 320 pt of the notch's centre, the island opens on the **Tray** page with a dashed drop zone. Over the panel, the zone turns solid, the glyph drops in and the label reads "Release to keep". Dropping adds the files with a haptic and a VoiceOver announcement.
  - Dropping straight onto the notch also works, because the sensor windows are drag destinations.
  - Moving the drag away closes the island again.
- **Tiles:** QuickLook thumbnails (Finder icons as fallback) with middle-truncated names, newest first.
  - Click a tile to open the file. Drag a tile out into any app.
  - Hover shows a remove button.
  - Right-click: Open, Show in Finder, Copy, AirDrop, Remove from Tray. VoiceOver gets the same actions.
- **Footer:** a count ("3 files", "2 folders", "5 items") plus AirDrop all, Copy all, Show all in Finder and Clear. Copy confirms with "Copied" in place of the count.
- **Pages:** Home/Tray tabs sit in the camera band's right ear, and only once the tray has something in it.
  - Every hover opens on Home, and only a file drag opens on the tray.
  - The tray page is 384 × (notch + 124) pt.
- **Settings › General › File Tray:** on/off (on by default), a count, and Clear.

## Storage

- **Bookmarks, never copies:** `~/Library/Application Support/Zenith/tray.json`, capped at 30 items. A file dropped again moves to the front.
- **When files are checked:** bookmarks are re-resolved when the tray is shown, so moved files are followed and deleted ones drop out.
- **Never at launch:** Desktop, Documents and Downloads are privacy-protected. Touching a kept file there would make macOS ask for folder access before the user had opened the tray.
- **Folder usage strings:** Zenith now has the Desktop, Documents, Downloads, removable-volume and network-volume strings. Without them, any read in those folders crashes the app: TCC aborts with `__TCC_CRASHING_DUE_TO_PRIVACY_VIOLATION__`.
  - The drop itself grants access.
  - After a relaunch, macOS asks once for each protected folder the tray holds files from.

## Noticing a drag (cost)

`DragWatcher` keeps two global monitors (left-mouse dragged, left-mouse up) and one local one, and only while the tray is on.
- They wake Zenith only while a mouse button is held and moving. Idle time and plain clicks cost nothing: the perf gate still measures 0 wakeups at rest.
- Each event first runs a geometry check. The drag pasteboard's change count is read only when the pointer is already near a notch.
- A new count means a drag is live. Its contents decide whether it's a file drag.
- A drag that starts inside the island (a tile being dragged out) is ignored, so the tray never reopens itself.
- The session ends on mouse-up, one runloop turn later, so a drop on the island lands first.

## Not verified by automation

The computer-use harness can't move the pointer over Zenith's own windows, so the real Finder → notch drag has to be checked by hand on the device. The drop zone, targeted and filled states were captured with `-ZenithPreviewTray` (Debug only).

## ui-reviewer findings (fixed)

- **A landing moment:** with files in the tray, a drag no longer swaps the row for a big drop zone, which made the tray look empty.
  - A dashed **ghost "+" slot** opens at the end of the row and scrolls into view.
  - Over the panel it turns solid, and the footer reads "Release to add".
  - The new tile springs in exactly where the ghost was.
  - The full-width zone is only for the empty tray.
- **Haptic on targeting, not on release:** Force Touch haptics are only felt with the finger down. It now fires as the drop zone lights up.
- **Layout:** the tile row is exactly 70 pt, and the page is 8 + 70 + 4 + 28 + 16 = 126 pt. The footer no longer crowds the bottom edge.
- **Thumbnails:**
  - Documents and folders use their Finder icon, with the kind badge.
  - Images get a QuickLook thumbnail, rounded 6 pt with a hairline.
  - Raw QuickLook page previews read as glaring white blocks at 44 pt on black.
- **Contrast:**
  - At rest the empty tray is a quiet card with no dashes.
  - While a drag is near, the dashes appear at 40% white, about 3.6:1.
  - Targeted, the border is solid 70% white.
- **Clear is undoable:** "Cleared · Undo" shows for 4 s. Trash sits apart from the other footer buttons. "Remove from Tray" is marked destructive.
- **Share:** the footer's share button opens the system picker (AirDrop, Messages, Mail…) instead of AirDrop only.
- **Overflow:** more than five tiles scroll, with faded edges. A sideways swipe on the tray page scrolls the tiles and never skips tracks.
- **Turning the tray off:** this hides the tabs and returns to Home. Settings can still clear files that are left.
- **Accessibility:**
  - Reduce Motion turns tile and zone motion into fades.
  - Tiles are buttons with a focus ring.
  - VoiceOver reads the kind ("notes.pdf, PDF document") and announces "Release to add to the tray".
- **Smaller fixes:**
  - The tray tab shows the count while on Home.
  - Values use tokens: `Font.tileLabel`, `Radius.tile/zone`, 28 pt hit targets.
  - The drag preview is the thumbnail.
