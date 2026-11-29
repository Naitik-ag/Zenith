# Zenith — Product & Engineering Plan

> **Zenith** /ˈziːnɪθ/ — the highest point; the point in the sky directly overhead.
> That is exactly where this app lives: a living, liquid shape at the very top of your screen.
>
> Tagline: **"The top of your Mac, alive."**
> Free and open source. Native. Obsessively light.

Status: planning · Drafted 2026-11-28 · Target first public release: v1.0 (see Roadmap)

---

## 0. TL;DR

- A native macOS (Swift 6, AppKit + SwiftUI + Core Animation) Dynamic Island for notched **and** notchless Macs.
- Feature set = the best of **Alcove** (polish, HUDs, lock screen, swipe gestures) + the useful core of **Droppy** (file shelf, clipboard, calendar, timers, agents), minus the bloat.
- Three things nobody else does well, and our reasons to exist:
  1. **Performance is a feature.** 0.0% CPU when idle (no timers, no display links, no polling where an event exists), a published budget, and a built-in meter so users can check it.
  2. **Fewer permissions.** No Screen Recording permission, ever (Droppy requires it). Each permission is asked for only when you turn on the feature that needs it.
  3. **An open Activity API.** Any script, CLI, agent or app can post a live activity through a CLI, URL scheme, local socket or MCP. Claude Code / Codex hooks ship built in. We grow through an open API instead of 53 bundled "Droplets".
- Signature moment: **surface tension.** The island behaves like liquid: it stretches toward a dragged file, wobbles slightly only when you flick it, and content "surfaces" one beat after the shape settles.

---

## 1. Competitive teardown

| | **Alcove** ($12.99) | **Droppy** (€9, 53 Droplets) | **NotchNook** ($25 / $3 mo) | **boring.notch** (free, GPL-3) |
|---|---|---|---|---|
| Strength | Most polished; closest to iPhone island; lock screen widgets; swipe gestures; HUDs | Breadth: shelf, clipboard, Beam, phone sync, 53 plugins, agents watcher | Productivity shelf, mature | Free, community, media + shelf + calendar |
| Weakness | Few features: no shelf, no clipboard, no timers | Feature soup; needs **Screen Recording + Accessibility**; heavy surface | Paid subscription | Unsigned builds; uneven polish; GPL |
| macOS | 15+ | 14+ | 13+ | 14+ |
| Notchless | Pill | Draws its own island | Fake notch | Yes |

**What we take**
- From Alcove: fluid transitions, compact live activities either side of the camera, HUD replacement, swipe-to-cycle and swipe-to-dismiss, lock screen media widget, a restrained feature list.
- From Droppy: file tray with quick actions (zip, AirDrop, resize image, pin), clipboard history, calendar peek, Pomodoro, the agents watcher, concurrent activities with side bubbles, "privacy dot never covered", low-battery lite mode, releasing hidden panels' memory.
- From boring.notch / the OSS ecosystem (ideas only, **no GPL code copied**): mediaremote-adapter usage, a SkyLight space so the window stays still during Space switches.

**What we deliberately do not take:** phone apps and sync, cloud file sharing, 53 plugins, an app uninstaller, OCR, background removal. If the community wants them, they build them on the Activity API.

---

## 2. Product principles (tie-breakers for every decision)

1. **Invisible until useful.** At rest the island *is* the notch: pure black, pixel-matched, zero CPU, clicks pass through. It never steals focus, never covers menu items, and never shows in screenshots or screen shares unless you allow it.
2. **One glance, one gesture.** Compact state answers "what's happening" in under 200ms of attention. Expanded state answers "what can I do" in one hover or click.
3. **Physics, not choreography.** Everything is a spring that you can interrupt, reverse or grab mid-flight. Nothing waits for an animation to finish.
4. **Earn every byte.** Each feature declares its CPU, memory and permission cost before it ships. Features are off-by-default if they need a permission.
5. **Private and local.** No account, no telemetry, no network calls except the update check (and weather, only if you turn it on).
6. **Mac-native to the bone.** SF Pro, SF Symbols, system sounds, trackpad haptics, VoiceOver, Reduce Motion, Reduce Transparency, Increase Contrast, keyboard access.

---

## 3. Feature map

Legend: **P** = permission needed · ⚠️ = private API or fragile technique (guarded, auto-disables if it breaks).

### 3.1 Core surface
| Feature | Notes |
|---|---|
| Notch-matched island | Exact notch geometry from `NSScreen.safeAreaInsets` + `auxiliaryTopLeftArea/RightArea`; concave "shoulders" flaring into the bezel. |
| Notchless Macs and external displays | A floating pill centred in the menu bar, sized so it never overlaps menu items or status items. |
| Camera-island Macs (2026 OLED MacBook Pro) | Wraps the ~58 × 31pt camera pill, never covers the privacy dot, and coexists with macOS 27's own Dynamic Island (yields to Apple's activities, or hides by setting). |
| Multi-display | One island per screen, or follow the main screen / screen under the cursor (setting). |
| States | Dormant → Compact (live activity) → Peek (transient HUD/alert) → Expanded (panel with tabs). See §4. |
| Concurrent activities | One primary activity owns the island; up to two secondary activities show as side bubbles (Droppy-style). A priority arbiter decides. |
| Full-screen behaviour | Hidden in full-screen apps by default; optional "show media / HUDs in full screen". |
| Capture privacy | `sharingType = .none` by default, so the island never appears in screenshots, recordings or screen shares (setting to allow). |
| Low-power mode | Automatically uses lighter visuals (no blur, no visualiser, fewer springs) in Low Power Mode or under 20% battery. |

### 3.2 Live activities and HUDs (v0.2 "Pulse")
| Feature | Source of truth | Notes |
|---|---|---|
| Now Playing: compact (art + live bars), expanded (art, title, scrubber, controls, output device, like) | `mediaremote-adapter` subprocess ⚠️, with AppleScript fallback for Music/Spotify (**P**: Automation) | Event stream, no polling. Album-art accent colour extracted once per track. |
| Swipe to skip / scrub | Trackpad scroll-phase gestures on the island | Elastic, velocity-seeded. |
| Volume HUD replacement | CoreAudio + media-key `CGEventTap` (**P**: Accessibility) | We consume the keys, so macOS's own pop-up never shows; only the island's HUD does (as Alcove does). Keys we can't handle (island hidden, HDMI output, ⌥) pass through to macOS. Restores system behaviour on quit. See [ADR 0004](docs/decisions/0004-m2-pulse.md). |
| Brightness HUD (built-in display) | DisplayServices ⚠️ + the same key tap | Replaces macOS's brightness pop-up too. External displays: optional DDC later. |
| Keyboard backlight HUD | CoreBrightness `KeyboardBrightnessClient` ⚠️ | |
| Battery: charging, plugged/unplugged, low battery, full | `IOPSNotificationCreateRunLoopSource` | Event-driven. |
| AirPods / Bluetooth connect with battery ring | IOBluetooth connect notifications + battery properties ⚠️ | |
| Camera / microphone in use | CoreMediaIO `kCMIODevicePropertyDeviceIsRunningSomewhere` listeners, CoreAudio `kAudioDevicePropertyDeviceIsRunningSomewhere` | Respects the privacy dot: we never draw over it. |
| Focus mode changes | Best effort ⚠️ (no public API) | Ships only if a non-Full-Disk-Access method proves reliable. |

### 3.3 Shelf (v0.3)
| Feature | Notes |
|---|---|
| File tray | Drag files toward the top of the screen: the island stretches toward the cursor (signature moment) and accepts the drop. Files are stored as security-scoped bookmarks, not copies. |
| Quick actions | AirDrop (`NSSharingService`), Zip/Unzip, Reveal, Open With, Copy, Resize image, Compress PDF (Quartz), Pin. |
| Drag out | Drag any tray item out to Finder or any app. |
| Clipboard history | Text, images, files and links; pinned items; ⌘⇧V-style shortcut (configurable). Ignores entries marked `org.nspasteboard.ConcealedType` (password managers). Local only, size-capped. |

### 3.4 Today (v0.4)
| Feature | Notes |
|---|---|
| Calendar + reminders peek | EventKit (**P**: Calendar/Reminders); the next event countdown becomes a live activity 10 min before; join-meeting button detects Zoom/Meet/Teams links. |
| Timer / Pomodoro | Compact ring activity, done chime, Stay Awake toggle (`IOPMAssertion`). |
| Downloads | FSEvents on ~/Downloads; progress for `.download`/`.crdownload`/`.part` files; ✓ on completion. |
| Mirror | Camera preview from the island (**P**: Camera). Starts on demand, stops the instant the island collapses. |

### 3.5 Open (v0.5)
| Feature | Notes |
|---|---|
| **Activity API** | `zenith` CLI + `zenith://` URL scheme + Unix-domain socket + MCP server. Post / update / end an activity: icon (SF Symbol or image), title, subtitle, progress, compact-left/right glyphs, actions, TTL, priority. |
| Agents | Built-in Claude Code / Codex hook recipes: "thinking", "needs permission" (with Approve/Deny buttons that call back), "done". Shortcuts.app actions. |
| Quick note | One scratchpad, Markdown-lite, local file. |

### 3.6 v1.0 polish
| Feature | Notes |
|---|---|
| Lock screen widgets | Media + battery + time on the lock screen via SkyLight space at an absolute level ⚠️ (approach from Lakr233/SkyLightWindow, MIT, rewritten). Behind an "Experimental" toggle; loaded with `dlopen`, auto-disables on failure. Known macOS 27 quirk: ignore the return value of `SLSShowSpaces`. |
| Onboarding | A 4-step first run: the island introduces itself by morphing; each permission is explained live with a demo of what it unlocks. |
| Settings | Native SwiftUI Settings window (Liquid Glass on macOS 26+), live preview of the island, per-feature toggles, "Energy" page showing Zenith's own CPU and memory. |
| Updates | Sparkle 2 (EdDSA-signed appcast), Homebrew cask. |

### 3.7 Later / community
Weather (opt-in network), system stats, synced lyrics, per-app volume, DDC brightness for external displays, notification mirroring (research only: no public API, and Accessibility scraping is fragile).

### 3.8 Alcove parity (user goal, 2026-11-29: "each and every feature Alcove has")

Inventory taken from Alcove 1.7.7's own settings strings (installed from the user's DMG; Developer ID
Henrik Ruscon, notarized) and its public changelog. ✅ = Zenith has it, ◐ = partly, ○ = not yet, with the milestone it lands in.

| Area | Alcove feature | Zenith |
|---|---|---|
| Surface | Notch-matched island, pill for notchless displays, all/main/selected/built-in display, Duo mode | ✅ notch, pill, display modes · ○ Duo (two islands on one screen) → M6 |
| Surface | Notch width/height/offset tuning, force simulated notch, contrast outline | ○ → M3 (Settings › Display) |
| Surface | Appearance styles: glass, frosted, progressive blur, stylized; accent/colored/monochrome/white | ✅ custom accent (any colour, lifted to 4.5:1), materials: Black, Frosted, Glass, Blur (progressive) ([ADR 0013](docs/decisions/0013-activity-api-materials-utilities.md)) |
| Motion | "Natural movement", speed Smooth/Fast/Instant, HUD overshoot | ✅ springs + 1:1 gestures, HUD overshoot, speed setting ([ADR 0010](docs/decisions/0010-behaviour-settings.md)) |
| Behaviour | Expand on hover, hover duration, tap to expand, peek duration, quick peek, idle activity + idle duration | ✅ hover/click, hover delay, alert (peek) duration, idle activity (battery, clock, date) |
| Behaviour | Hide in full screen, hide in Mission Control, hide while gaming, hide from screen capture, haptics, launch at login, hide menu bar icon | ✅ full screen, Mission Control (Dock AX notifications), games (App Store category), capture, haptics, launch at login, hide icon |
| Gestures | Swipe to cycle / dismiss activity, swipe to toggle open, swipe horizontally to skip media | ✅ all |
| Now Playing | Artwork, controls, scrubber, podcasts and live indicators, explicit badge | ✅ incl. podcast ±15/30 and explicit badge |
| Now Playing | Live waveform from real audio (audio capture permission), compact waveform toggle | ✅ opt-in Core Audio tap, 0.67% CPU ([ADR 0006](docs/decisions/0006-now-playing-extras.md)) |
| Now Playing | Like/favourite, shuffle, repeat, playback speed, copy link, open in app, artwork flip on track change | ✅ favourite, shuffle, repeat, speed, Spotify link, open app (per player support) · ○ artwork flip |
| Now Playing | Output volume slider, output device / AirPlay picker, Spotify depth, browser tab focus | ✅ output picker, volume slider · ○ browser tab focus |
| Now Playing | Hide while the source app is frontmost, hide title extras ("– Remastered") | ✅ both (Settings) |
| HUDs | Volume, brightness, keyboard backlight replacing the system HUD | ✅ (needs Accessibility) |
| HUDs | Style options: show/hide percentage, label, symbol, device name, decibels; link settings between HUDs; BetterDisplay volume | ✅ colour (white/accent/coloured), glow, gradient, label (name/device/none), value (none/%/dB), overshoot bounce, linked or per-HUD, live preview in Settings · ○ BetterDisplay |
| Battery | Charging, low battery threshold + warning, low power mode, sounds | ✅ events, threshold setting (10/20/30%), sounds |
| Devices | AirPods/headphones connect with battery, 3D device animations | ✅ peek + battery (opt-in), device art per kind (AirPods, Beats, earbuds, wired IEMs, speakers), wired USB-C/jack detection · ○ true 3D renders |
| Focus | Focus mode activity (DND, Sleep, Work, Personal, Driving, Fitness, Gaming, Mindfulness, Reading) | ✅ opt-in, reads the Focus database (Full Disk Access; no public API works, [ADR 0012](docs/decisions/0012-focus-weather-accent-alert-ears.md)) |
| Calendar | Calendar live activity, month view, event indicators, calendar colours, all-day, sound, time-to-leave (location: walking/driving/transit) | ✅ countdown activity, start peek with Join, month view with event dots and day hover, calendar colours, all-day, sound, calendar choice ([ADR 0008](docs/decisions/0008-calendar.md)) · ○ time-to-leave (needs location) |
| Weather | Conditions, precipitation, show on empty day (location) | ✅ opt-in Open-Meteo, city typed in Settings (no Location prompt), camera band + empty day |
| Notifications | Allowed notifications, duration, sound, reduce interruptions | ○ research (§3.7: no public API) |
| Shelf | File tray | ✅ drag toward the notch, drop zone, tiles with drag-out, open/reveal/copy/AirDrop/remove, kept as bookmarks ([ADR 0009](docs/decisions/0009-file-tray.md)) |
| Utilities | Keep awake, hourly chime, lock/unlock/sleep sounds | ✅ keep awake (timed or until off, Turn Off on the card), hourly chime ([ADR 0011](docs/decisions/0011-keep-awake-chime.md)) · ○ lock/unlock/sleep sounds |
| Lock Screen | Widgets: now playing, focus, weather, battery, connectivity, calendar; show on screen saver | ○ → M6 (experimental) |
| App | Onboarding, updates, iCloud settings sync | ○ → M6 (no licence: Zenith is free) |

---

## 4. Interaction model

### 4.1 State machine
```
            hover intent / click / ⌃⌥Space
 Dormant ─────────────────────────────────────► Expanded
   │  ▲                                           │  ▲
   │  │ activity ends            mouse leaves +   │  │ hover / click
   ▼  │                          grace (300ms)    ▼  │
 Compact ◄───────────── Peek (HUD / alert, auto-dismiss) 
```
- **Dormant**: exactly the notch (or the hidden pill on notchless Macs). Click-through.
- **Compact**: notch + "ears" either side for the primary activity (e.g. art left, bars right). Width grows only as much as the content needs.
- **Peek**: transient, taller compact state for HUDs and alerts (volume, AirPods connected, timer done). Auto-dismiss 1.2–2.5s; hover pauses the timer.
- **Expanded**: the full panel (default ~ 640 × 190pt, content-sized), with tabs: Home (media + next event + activities) · Shelf · Clipboard · Today. Tabs switch **instantly** (frequent action, no animation).

### 4.2 Input and "hover intent"
- **Hover-to-expand with intent**: expand once the pointer has rested 30 ms on the notch (Settings › Open delay, 0–300 ms) **and** moved under 600 pt/s over the last 30 ms, so sweeping to the menu bar never opens it. Leaving closes it after an 80 ms grace. Configurable: hover / click only.
- **Click**: expands immediately on mouse-down (respond on press-down, not release).
- **Trackpad on the island**: two-finger horizontal swipe = next/previous track or cycle activities; swipe up = collapse/dismiss; pull down = expand. Track 1:1, release with a velocity-seeded spring, rubber-band at the ends.
- **Keyboard**: global shortcut (default ⌃⌥Space) toggles the panel; arrows/tab move focus; Esc collapses. Keyboard-triggered opens use a **shortened** animation (frequency gate).
- **Drag-and-drop**: a drag session anywhere near the top 80pt of the screen wakes the island; it bulges toward the cursor with magnetic pull and opens the Shelf drop target.
- **Right-click**: context menu (Settings, pause activities, hide for 1 hour, quit).
- **Haptics**: `NSHapticFeedbackManager` `.alignment` on Force Touch trackpads when a swipe commits or a file drops. Once per event, on the same frame as the visual.

### 4.3 Never interfere
- **Two-window design** (see §6.3): a tiny sensor panel over the notch receives hover; the large stage panel ignores mouse events unless expanded. Outside the island shape, clicks always reach the app below.
- Non-activating `NSPanel`: never becomes key, except while a text field (note, quick reply) is focused.
- Window level just above the menu bar but **below** system alerts, password prompts and the lock screen (`.statusBar + 1` class, own SkyLight space ⚠️ so it does not slide during Space switches).
- On notchless screens the pill sits in the dead centre of the menu bar, and shrinks or hides if the app menu would collide with it.
- Respects menu bar auto-hide, Stage Manager, Mission Control and full-screen.

---

## 5. Design language

The `ui-design` skill and its motion reference drive this section. Bedrock and Obsidian are Android Compose systems, so this app gets its own native token set, built with Bedrock's discipline (tokens only, restrained colour, critically damped by default). Where `motion.md` allows springs for "alive Dynamic Island-style elements", we use them deliberately.

### 5.1 Personality
**Liquid · Calm · Precise.** Black glass at rest, alive in motion, never loud.

### 5.2 Shape
- The island is one continuous path: **concave shoulders** (radius 6pt) flowing into the bezel, straight sides, **continuous-curvature bottom corners** (superellipse) whose radius scales with height: Compact 10pt → Peek 14pt → Expanded 24pt.
- The path builder always emits the **same number of control points** in every state, so Core Animation can interpolate the path natively (see §6.4).
- Notch zone is always pure `#000` so the camera housing disappears; below the camera line, the Expanded panel can transition to a material ("Dynamic Glass": black at the top, glass below).

### 5.3 Colour
| Role | Value |
|---|---|
| Island base | `#000000` (the hardware's black) |
| Primary text | white 100% |
| Secondary text | white 60% |
| Tertiary / separators | white 12–18% |
| Accent | **Contextual**: extracted from the current album art or activity icon (vImage, once per change), clamped to a luminance range that keeps 4.5:1 on black. Default accent: system accent colour. |
| Semantic | system green (charging, done), orange (low battery ≤ 20%), red (≤ 10%, recording) |
No gradients for decoration. The one exception is a subtle accent-tinted rim on Expanded (2% opacity), turned off in Increase Contrast.

### 5.4 Typography
- **SF Pro** text styles; **SF Pro Rounded** for numerals in compact activities (timers, percentages) with `.monospacedDigit()` so changing numbers never jitter.
- Scale: Compact 13pt semibold · Peek 15pt · Expanded title 17pt semibold / body 13pt / caption 11pt. Tight tracking (-0.2) on 17pt+.

### 5.5 Iconography and sound
- SF Symbols throughout, with **symbol effects** (`.contentTransition(.symbolEffect(.replace))`, `.bounce` on rare events only).
- Sounds: off by default except timer done; system sounds only.

### 5.6 Materials
- Expanded only: `NSVisualEffectView` (.hudWindow / .popover), or `glassEffect` on macOS 26+. **Never** blur while Dormant or Compact (GPU cost every frame the backdrop changes).
- Reduce Transparency → solid `#000` / `#1C1C1E` panels.

---

## 6. Architecture

### 6.1 Stack and targets
- **Swift 6** (strict concurrency), **macOS 15 Sequoia minimum** (matches Alcove; `@Observable`, modern SwiftUI, `NSView.displayLink`), Liquid Glass via `#available(macOS 26, *)`. Universal binary.
- AppKit owns windows, events and the island shape (Core Animation). SwiftUI renders panel **content** only.
- Project generated with **XcodeGen** (`project.yml` checked in, no `.xcodeproj` merge conflicts), Swift Package modules:

```
Zenith/
├── project.yml
├── App/                    # @main, AppDelegate, menu bar extra, onboarding, Settings
├── Packages/
│   ├── IslandCore/         # State machine, ActivityArbiter, geometry, tokens (pure Swift, 100% unit-tested)
│   ├── IslandRender/       # NotchPanel, SensorPanel, IslandLayer (CAShapeLayer), morph engine
│   ├── IslandUI/           # SwiftUI content views per module, design tokens
│   ├── Providers/          # Event sources: NowPlaying, Audio, Display, Power, Bluetooth, Calendar, Files, Clipboard…
│   ├── Platform/           # Private API shims: dlopen + symbol checks + kill switches (SkyLight, DisplayServices, CoreBrightness)
│   └── ActivityAPI/        # Socket server, URL scheme, CLI protocol, MCP bridge
├── Tools/zenith-cli/     # The `zenith` command
├── Vendor/mediaremote-adapter/   # BSD-3, pinned, signed with our Developer ID
└── Tests/
```

### 6.2 Module contract
```swift
protocol IslandModule: AnyObject, Sendable {
    static var id: ModuleID { get }
    var permission: Permission? { get }          // nil = none needed
    func start(context: ModuleContext) async     // subscribe to events; NO timers unless declared
    func stop() async                            // release everything; called when disabled or idle
    var activities: AsyncStream<Activity> { get } // compact/peek/expanded presentations
}
```
- Providers are `actor`s that convert OS callbacks into `AsyncStream`s. The UI layer observes `@Observable` view models on the main actor and updates only when a value it reads changes.
- **ActivityArbiter** (pure, testable): priority (critical alert > HUD > call > timer-ending > media > ambient), recency and user pins → which activity is primary, which go into side bubbles, which wait.

### 6.3 Windows
| Window | Size | Mouse | Lifetime |
|---|---|---|---|
| **SensorPanel** | notch rect + 6pt margin | `NSTrackingArea` (zero cost until the cursor enters) | Always |
| **StagePanel** | fixed at the max expanded size, transparent, never resized per frame (window-server resizes are expensive and janky) | `ignoresMouseEvents = true` unless Expanded/Peek; when active, `hitTest` returns nil outside the shape path | Always, but its SwiftUI hosting view is **torn down** 30s after collapse |

### 6.4 Morph engine (the heart)
- The island background and its mask are a `CAShapeLayer` whose `path` and `bounds` animate with **`CASpringAnimation`**. Core Animation runs the interpolation in the **render server**, so the app process does ~zero work per frame, even at 120Hz.
- Content (SwiftUI) is clipped by the same shape. It enters with opacity + scale 0.96 + blur 3pt→0, and leaves with a fast fade.
- Retargeting: on a new target mid-flight, read the presentation layer's current path/velocity and start the new spring from there, so motion is fully interruptible.
- **M0 spike decides this with data**: build the morph two ways (pure SwiftUI `Shape.animatableData` vs CA render-server springs), measure CPU, hitches and energy in Instruments at 120Hz, and keep the winner. Hypothesis: CA wins on CPU; SwiftUI wins on code simplicity.

### 6.5 Data-source rules
- **Events over polling, always.** CoreAudio listeners, IOKit run-loop sources, EventKit change notifications, FSEvents, distributed notifications, `NSWorkspace` notifications.
- When polling is unavoidable (clipboard `changeCount`, brightness when changed outside the keys), use a `DispatchSourceTimer` with large leeway (OS can coalesce it), at the slowest rate that feels instant (clipboard 0.5s), and **suspend it** when the screen is locked or asleep, the display is off, or the feature is disabled.
- The mediaremote-adapter process starts only while the Now Playing module is enabled, streams JSON over a pipe, and is restarted with backoff if it dies.

### 6.6 Activity API
- Socket: `~/Library/Application Support/Zenith/activity.sock` (user-only permissions). Newline-delimited JSON.
- `zenith post --id build --title "Building" --progress 0.4 --symbol hammer --ttl 600`
- `zenith://post?...` for Shortcuts and Raycast/Alfred.
- MCP server exposing `post_activity`, `update_activity`, `end_activity`, `ask` (shows Approve/Deny buttons and returns the choice).
- Rate-limited, size-limited, and priority-capped so a runaway script cannot take over the island.

---

## 7. Performance budget (release gates; a regression blocks the release)

| Metric | Budget | How we measure |
|---|---|---|
| CPU, Dormant/Compact idle | **0.0%** averaged over 60s (no wakeups from us) | Activity Monitor, `powermetrics --samplers tasks`, Instruments Energy Log |
| CPU, Now Playing compact with bars | < 1% on M1 | Same |
| CPU, during morph | < 3% app process; frame pacing at 120Hz with **0 hitches** | Instruments Animation Hitches + Time Profiler |
| Idle wakeups | < 1/s | `powermetrics` |
| Memory, idle (phys footprint) | < 35 MB | `footprint`, Instruments Allocations |
| Memory, expanded with artwork + shelf | < 80 MB; back under 40 MB within 30s of collapse | Same |
| Energy Impact | "Low" in Activity Monitor at all times | |
| Cold launch to visible island | < 300ms | os_signpost |
| Binary + bundle | < 15 MB | |

**Techniques that get us there**
- No `Timer`, `TimelineView` or display link while idle. The visualiser uses `NSView.displayLink` only while it is visible **and** music is playing, and drops to 30fps in Low Power Mode. Visualiser bars are procedural (driven by playback state), not real audio analysis, which would need Screen Recording / audio capture permission.
- Artwork decoded with ImageIO `CGImageSourceCreateThumbnailAtIndex` at exactly 2× display size, `NSCache` capped at 3 images.
- SwiftUI: fine-grained `@Observable`, stable identities, no `GeometryReader` in hot paths, no `AnyView`, `.drawingGroup()` only where profiling shows a win. Tear down hosting views when hidden.
- Pause everything on `NSWorkspace.screensDidSleep`, `com.apple.screenIsLocked`, and display off.
- Built-in **debug overlay** (⌃⌥⌘P in debug builds): FPS, CPU %, footprint, active providers, wakeups.
- CI perf test: launch, idle 60s, sample with `xctrace`/`footprint`, fail if over budget.
- We publish a comparison (idle CPU, wakeups, memory) against Alcove, Droppy, NotchNook and boring.notch in the README, measured the same way.

---

## 8. Motion system

| Token | Spec | Used for |
|---|---|---|
| `island.expand` | spring response 0.34s, damping 0.80 (≈1.5% settle) | Dormant/Compact → Expanded (the "alive" island) |
| `island.collapse` | spring response 0.36s, damping 0.80 (≈1.5% settle) | Any collapse: a liquid surface coming to rest ([ADR 0005](docs/decisions/0005-fluidity-pass.md)) |
| `island.fling` | spring seeded with gesture velocity, response 0.45s, damping 0.75 | Release after swipe/pull |
| `island.peek` | spring response 0.32s, damping 0.72 | HUD/alert in and out |
| `island.keyboard` | spring response 0.26s, damping 0.90 | Keyboard-triggered open/close |
| `hover.lift` / `hover.rest` | scale 1.075 about the top centre, 0.40s / 0.45 · back 0.44s / 0.71 | The pointer arrives, before hover intent opens the island |
| `content.enter` | spring 0.36s / 0.70, 40ms after the shape starts: scale 0.8→1 about the top, ⅓-height travel down, opacity 0→1 (200ms), blur 10→0pt (220ms) | Panel and peek content arriving |
| `content.exit` | 120ms ease-out, all at once, no stagger | Panel content leaving |
| `hud.level` | 80ms linear catch-up | Volume/brightness bar (frequent: barely animated) |
| `press` | scale 0.97, 120ms ease-out-strong | Every button |
| `drag.magnet` | 1:1 tracking with rubber-band (0.55 coefficient), bulge derived from distance | Shelf drag "surface tension" |

**Rules** (from the `ui-design` motion reference): nothing scales from 0; exit is faster than enter; island morphs settle (≤ 5% overshoot, ADR 0005) but controls never bounce; no continuous SwiftUI animation while the island can morph (it runs in-process at 120 Hz); every motion is interruptible from its current value; tab switches and keyboard-repeated actions don't animate; volume/brightness (frequent) stay minimal.

**Reduced Motion:** morphs become a 150ms crossfade between shape states; no bounce, blur or stagger; the visualiser stops; direct-manipulation drags still track but settle without bounce.

**Signature moment, "surface tension":** while a file is dragged near the top edge, the island's bottom edge bulges toward the cursor like the curved surface of a liquid. The bulge is a single extra control point in the path, offset by the cursor's distance, with rubber-band falloff. It "snaps" open with a haptic tick when you cross the threshold, and gulps the file on drop with a tiny 1.03 scale overshoot (momentum earned). Rare action, so it gets the delight budget.

---

## 9. Permissions (progressive, explained in context)

| Permission | Asked when | Unlocks |
|---|---|---|
| None | Install | Island, battery, camera/mic indicator, downloads, timers, shelf, clipboard, Activity API |
| Accessibility | You turn on "Replace system HUDs" or global gestures | Media-key interception |
| Automation (Music/Spotify) | Only if mediaremote-adapter is unavailable | Now Playing fallback |
| Calendar / Reminders | You enable Today | Events, countdowns |
| Camera | You open Mirror | Mirror |
| Bluetooth | You enable device activities | AirPods battery |
| **Screen Recording** | **Never** | — |

---

## 10. Accessibility
- Every island element exposes an accessibility label and role; VoiceOver announces Peek alerts (`NSAccessibility.post(.announcementRequested)`).
- Keyboard: open, navigate and act on everything without a pointer.
- Reduce Motion, Reduce Transparency and Increase Contrast honoured (§5, §8).
- Hit targets ≥ 28pt in the panel (macOS pointer scale); text never smaller than 11pt; 4.5:1 contrast on black.

---

## 11. Distribution and OSS

- **Licence: MIT.** Compatible with everything we plan to vendor (mediaremote-adapter BSD-3, SkyLightWindow MIT). **We never copy GPL code** (boring.notch); ideas only.
- **Distribution: DMG only.** No Mac App Store, ever (private APIs and global event taps rule it out anyway). A signed DMG with a drag-to-Applications background, published on GitHub Releases. Optional Homebrew cask (`brew install --cask <name>`).
- **Signing, two tiers:**
  - *Default (free):* ad-hoc signed DMG, not notarized. On first launch users right-click → Open, or run `xattr -dr com.apple.quarantine /Applications/<App>.app`. The README and the DMG background explain this. boring.notch and Brim ship this way, and Brim bundles mediaremote-adapter unnotarized.
  - *Optional upgrade:* Apple Developer Program (US$99/yr) for Developer ID + notarization. That gives a clean double-click install with no Gatekeeper warning. This is separate from the App Store; we'd use it only to sign the DMG.
  - **M0 must verify** that Now Playing works through mediaremote-adapter with ad-hoc signing on macOS 15.4+ and 27. One report says it returns empty sessions without a valid signature, but Brim and boring.notch ship it unsigned. If it fails, the fallback is AppleScript Now Playing for Music and Spotify (works ad-hoc), or buying the developer account.
- Updates: Sparkle 2 with an EdDSA-signed appcast hosted on GitHub Pages. This works without notarization; Sparkle's own key signs each update.
- Repo hygiene: CONTRIBUTING, module template, Activity API docs, issue templates, GitHub Actions (build, test, SwiftLint/SwiftFormat, perf gate).
- No App Store: private APIs and global event taps rule it out.

---

## 12. Roadmap

Each milestone ends with: build passes, perf budget met, `ui-reviewer` pass on UI, and a screen recording at 120Hz reviewed frame by frame.

| Milestone | Scope | Exit criteria |
|---|---|---|
| **M0 · Spike** ✅ 2026-11-28 | XcodeGen project, notch geometry on this MacBook Pro, SensorPanel + StagePanel, morph spike (CA vs SwiftUI) with Instruments numbers | Decision recorded; island matches the notch to the pixel; 0.0% idle CPU. **Measured (M1 Pro 14", 120 Hz, macOS 27.2.1):** engine = **Core Animation** ([ADR 0001](docs/decisions/0001-morph-engine.md)). Notch rect 771.5–956.5 × 32pt, Dormant outline lands exactly on it. Idle 0.0% CPU, 0 wakeups/60s, 10 MB footprint. Morphing: CA 0.27% CPU and 0 hitches vs SwiftUI 9.1% and 99 hitches/15s. Open item: CA drops ~0.5 frames per retarget under 5 retargets/s. Now Playing works ad-hoc signed once quarantine is stripped ([ADR 0002](docs/decisions/0002-now-playing-signing.md)). The sensor covers the notch rect only (no 6pt margin) so menu items next to the notch are never blocked. |
| **M1 · Surface** ✅ 2026-11-28 | State machine, ActivityArbiter, hover intent, click, keyboard, trackpad gestures, notchless pill, multi-display, full-screen/screen-share rules, menu bar extra, Settings shell, debug overlay | You can't tell the island from the notch at rest; morphs hitch-free; clicks never blocked. **Measured ([ADR 0003](docs/decisions/0003-m1-surface.md), `Tools/perf/perf_gate.sh` PASS):** idle 0.0% CPU and 0 wakeups (Dormant and Compact), footprint 13 / 17 / 19 MB (Dormant / Compact / Expanded), morph CPU 1.2%, **0 hitches** at 700 ms and 200 ms retargeting (M0: 37). The cause was resizing a window mid-morph, so there are now two fixed sensor windows. Not verified here: multi-display, the notchless pill on hardware, and trackpad gestures (feel-test list in ADR 0003). |
| **M2 · Pulse** ✅ 2026-11-28 | Now Playing (adapter + fallback), volume/brightness/backlight HUDs, battery, AirPods, camera/mic indicator | Daily-drivable replacement for Alcove's core. **Measured ([ADR 0004](docs/decisions/0004-m2-pulse.md)):** idle 0.0% CPU with every provider on (14 MB Dormant, 18 MB Compact). Now Playing compact with live bars: 0.0% app CPU, and the perl helper 0.0% at 4.6 MB. Morph CPU 1.7%. Hitches: 0 at 700 ms, 1 at 200 ms, which the M1 build also shows on this machine today (open item). Now Playing uses our own MIT helper in Apple's perl instead of vendoring the adapter. Not verified here: the media-key tap (needs Accessibility, granted by you), AirPods, real plug/unplug. |
| **M3 · Shelf** | File tray, drag magnet signature moment, quick actions, AirDrop, clipboard history | Shelf round-trips files with Finder, Mail and Slack |
| **M4 · Today** | Calendar/reminders, timer/Pomodoro, Stay Awake, downloads, mirror | |
| **M5 · Open** | Activity API (socket, CLI, URL scheme, MCP), Claude Code/Codex hooks, quick note | A Claude Code session shows thinking/permission/done live, with working Approve/Deny |
| **M6 · 1.0** | Lock screen (experimental), onboarding, accessibility audit, Sparkle, notarized DMG, Homebrew, README with benchmarks, website | Public launch |

---

## 13. Risk register

| Risk | Likelihood | Mitigation |
|---|---|---|
| MediaRemote further locked down in a future macOS | Medium | Adapter isolated behind the `NowPlayingSource` protocol; AppleScript fallback for Music/Spotify; track the MxIris fork (fixes seeking on 26.2). |
| SkyLight / DisplayServices / CoreBrightness change | Medium | `dlopen` + symbol checks + per-feature kill switch; the feature hides itself rather than crashing. Lock screen is opt-in "Experimental". |
| Event tap disabled by the system (timeout) | Low | Re-enable on `kCGEventTapDisabledByTimeout`; keep the callback trivial; fall back to the system HUD. |
| Unnotarized DMG friction | Certain | First launch needs right-click → Open. Clear install steps in the README and on the DMG background; Homebrew cask strips quarantine. Notarize later if the project grows. |
| mediaremote-adapter refuses ad-hoc signed builds | ~~Medium~~ Low (M0: works ad-hoc on 27.2.1) | Quarantined copies fail to load: strip `com.apple.quarantine` from the bundled framework before spawning perl (ADR 0002). AppleScript fallback stays as a safety net. |
| Apple's native Dynamic Island (OLED MacBook Pro, macOS 27) | Certain on those Macs | Detect the camera island (~58 × 31pt) and the system island. Never cover the privacy dot; sit beside or yield to Apple's own activities; option to hide our island where Apple's is active. |
| No full Xcode on this Mac today | Certain | Install Xcode before M0 (actool, Metal compiler, Instruments, signing all need it). |
| Scope creep toward Droppy's 53 features | High | The Activity API is the release valve; core features need a written cost/benefit entry. |
| Name collision | Low | "Zenith" had no notch/island apps in a 2026-11-28 search. It's a common word (watches, old TVs), so check the GitHub org, the domain and the Homebrew cask name before announcing. |

---

## 14. Decisions needed from you

1. **Xcode**: install it from the App Store (needs your Apple ID). It is the only hard blocker for M0.
2. **Signing**: ship ad-hoc signed DMGs for free (recommended to start), and decide on the US$99/yr notarization later.
3. **Minimum macOS**: 15 Sequoia (recommended; same as Alcove) or 14 Sonoma (wider reach, more code paths).
4. **Licence**: MIT (recommended) vs GPL-3.
5. ~~Name~~ **Decided: Zenith** (2026-11-28). Folder renamed to `~/debz/Zenith`.

---

## Sources
- Droppy: https://getdroppy.app/
- Alcove: https://tryalcove.com/ · comparisons: https://macfolio.com/blog/best-dynamic-island-apps-for-mac, https://getseam.app/blog/best-mac-notch-apps-2026 (competitor blog, possibly biased)
- boring.notch: https://github.com/TheBoredTeam/boring.notch
- MediaRemote 15.4 restriction and adapter: https://github.com/ungive/mediaremote-adapter, https://github.com/MxIris-LyricsX-Project/mediaremote-adapter, https://github.com/aviwad/LyricFever/issues/94, https://github.com/michael-berardi/ultra-media-remote
- HUD replacement approaches: https://github.com/akshithkonda1/Dynamo/pull/44, https://github.com/monuk7735/mew-notch, https://notchy.dev/mac-volume-hud/
- Lock screen via SkyLight: https://github.com/Lakr233/SkyLightWindow, https://github.com/tgtools123/NUEM/issues/6, https://github.com/andrefongkc-cyber/mininotch/pull/1
- Design and motion: `~/.claude/skills/ui-design/references/motion.md` (distilled from emilkowalski/skills, MIT)
