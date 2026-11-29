import AppKit
import ServiceManagement
import IslandCore
import SwiftUI

/// Live state the Settings window shows but doesn't own (permission status lives in the app).
public struct PulseStatus {
    public var hudActive: @MainActor () -> Bool
    public var requestAccessibility: @MainActor () -> Void
    public var waveformDenied: @MainActor () -> Bool
    /// Calendars to choose from (empty until access is granted).
    public var calendars: @MainActor () -> [CalendarChoice]
    public var calendarDenied: @MainActor () -> Bool
    /// Focus is on but Zenith can't read the Focus database yet (no Full Disk Access).
    public var focusNeedsAccess: @MainActor () -> Bool
    /// Weather: look up a typed city and keep it; returns its name, or nil if not found.
    public var lookUpCity: @MainActor (String) async -> String?

    public init(hudActive: @escaping @MainActor () -> Bool, requestAccessibility: @escaping @MainActor () -> Void,
                waveformDenied: @escaping @MainActor () -> Bool = { false },
                calendars: @escaping @MainActor () -> [CalendarChoice] = { [] },
                calendarDenied: @escaping @MainActor () -> Bool = { false },
                focusNeedsAccess: @escaping @MainActor () -> Bool = { false },
                lookUpCity: @escaping @MainActor (String) async -> String? = { _ in nil }) {
        self.lookUpCity = lookUpCity
        self.focusNeedsAccess = focusNeedsAccess
        self.hudActive = hudActive
        self.requestAccessibility = requestAccessibility
        self.waveformDenied = waveformDenied
        self.calendars = calendars
        self.calendarDenied = calendarDenied
    }
}

public struct CalendarChoice: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let color: ActivityTint

    public init(id: String, title: String, color: ActivityTint) {
        self.id = id
        self.title = title
        self.color = color
    }
}

/// The Settings window (PLAN.md §3.6): General · Live Activities · HUDs · Appearance · About.
public struct SettingsView: View {
    @Bindable var prefs: ZenithPreferences
    let version: String
    let pulse: PulseStatus?

    public init(prefs: ZenithPreferences, version: String, pulse: PulseStatus? = nil) {
        self.prefs = prefs
        self.version = version
        self.pulse = pulse
    }

    /// Debug/screenshot aid: `-ZenithSettingsTab hud` opens on that tab.
    @State private var tab = UserDefaults.standard.string(forKey: "ZenithSettingsTab") ?? "general"

    public var body: some View {
        TabView(selection: $tab) {
            GeneralSettings(prefs: prefs)
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag("general")
            LiveActivitiesSettings(prefs: prefs, status: pulse)
                .tabItem { Label("Live Activities", systemImage: "waveform") }
                .tag("live")
            HUDSettings(prefs: prefs, status: pulse)
                .tabItem { Label("HUDs", systemImage: "speaker.wave.2") }
                .tag("hud")
            AppearanceSettings(prefs: prefs)
                .tabItem { Label("Appearance", systemImage: "paintpalette") }
                .tag("appearance")
            AboutSettings(version: version)
                .tabItem { Label("About", systemImage: "info.circle") }
                .tag("about")
        }
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct GeneralSettings: View {
    @Bindable var prefs: ZenithPreferences
    var shelf: FileShelf = .shared

    var body: some View {
        Form {
            Section {
                LaunchAtLoginToggle()
                Toggle(isOn: $prefs.showMenuBarIcon) {
                    Text("Show in the menu bar")
                    Text("When hidden, open Settings from the island's right-click menu or by opening Zenith again.")
                }
            }

            Section {
                Picker("Open the island", selection: $prefs.expandTrigger) {
                    Text("On hover").tag(ExpandTrigger.hover)
                    Text("On click").tag(ExpandTrigger.click)
                }
                .pickerStyle(.segmented)
                if prefs.expandTrigger == .hover {
                    LabeledContent("Open delay") {
                        HStack(spacing: 10) {
                            Slider(value: Binding(get: { Double(prefs.hoverDelayMs) }, set: { prefs.hoverDelayMs = Int($0) }),
                                   in: 0...300, step: 25)
                                .frame(width: 180)
                                .accessibilityValue("\(prefs.hoverDelayMs) milliseconds")
                            Text("\(prefs.hoverDelayMs) ms")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 52, alignment: .trailing)
                        }
                    }
                }
                Text(prefs.expandTrigger == .hover
                     ? "Rest the pointer on the notch. Sweeping past it on the way to the menu bar won't open it."
                     : "Click the notch. Hovering never opens it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                LabeledContent("Keyboard") {
                    Text("⌃⌥Space toggles · Esc closes")
                        .foregroundStyle(.secondary)
                }
            }

            Section("Displays") {
                Picker("Show the island", selection: $prefs.displayMode) {
                    Text("On the main display").tag(DisplayMode.mainScreen)
                    Text("On every display").tag(DisplayMode.allScreens)
                    Text("On the display you're using").tag(DisplayMode.followCursor)
                }
                Toggle("Show in full-screen apps", isOn: $prefs.showInFullScreen)
            }

            Section("File Tray") {
                Toggle(isOn: $prefs.fileTrayEnabled) {
                    Text("Keep files dragged to the notch")
                    Text("Drag files toward the notch to drop them in the tray, then drag them out into any app.")
                }
                if !shelf.isEmpty {
                    LabeledContent("In the tray") {
                        HStack(spacing: 10) {
                            Text(shelf.summary).foregroundStyle(.secondary)
                            Button("Clear") { shelf.removeAll() }
                        }
                    }
                }
            }

            Section {
                Toggle("Haptic feedback", isOn: $prefs.hapticsEnabled)
                Toggle("Pause live activities", isOn: $prefs.isPaused)
            } footer: {
                Text("While paused the island stays dark; a click still opens it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("Experimental") {
                Toggle("Keep the island still during Space switches", isOn: $prefs.pinnedSpace)
                Text("Uses a private macOS API. Zenith turns it off by itself if the API is missing.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .settingsPageHeight()
    }
}

struct LiveActivitiesSettings: View {
    @Bindable var prefs: ZenithPreferences
    let status: PulseStatus?
    @State private var hudActive = true
    @State private var waveformDenied = false
    @State private var calendars: [CalendarChoice] = []
    @State private var calendarDenied = false
    @State private var focusNeedsAccess = false

    var body: some View {
        Form {
            Section("Now Playing") {
                Toggle(isOn: $prefs.nowPlayingEnabled) {
                    Text("Show what's playing")
                    Text("Album art and live bars beside the camera; controls and a scrubber when you open the island. Swipe sideways in the open island to skip; right-click for shuffle, repeat and speed.")
                }
                Toggle("Peek when the track changes", isOn: $prefs.trackChangePeeks)
                    .disabled(!prefs.nowPlayingEnabled)
                Toggle(isOn: $prefs.liveWaveform) {
                    Text("Live waveform")
                    Text("The bars move with the sound. macOS asks to let Zenith capture audio; it's turned into four levels on your Mac and never recorded.")
                }
                .disabled(!prefs.nowPlayingEnabled)
                if prefs.liveWaveform, waveformDenied {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .accessibilityHidden(true)
                        Text("Zenith can't hear audio yet, so the bars use their built-in motion.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button("Open Privacy & Security…") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }
                Toggle(isOn: $prefs.cleanMediaTitles) {
                    Text("Tidy titles")
                    Text("Hides “(Remastered 2011)”, “– Radio Edit” and similar.")
                }
                .disabled(!prefs.nowPlayingEnabled)
                Toggle(isOn: $prefs.hideMediaWhileSourceActive) {
                    Text("Hide while the playing app is in front")
                    Text("You're already looking at it. Includes browsers playing video.")
                }
                .disabled(!prefs.nowPlayingEnabled)
            }

            Section("Weather") {
                Toggle(isOn: $prefs.weatherEnabled) {
                    Text("Today's weather")
                    Text("Beside the camera when the island opens, and in place of an empty day. From Open-Meteo: only your city's name, and then coordinates rounded to about 1 km, are sent.")
                }
                WeatherCityField(prefs: prefs, lookUp: status?.lookUpCity)
                    .disabled(!prefs.weatherEnabled)
            }

            Section("Calendar") {
                Toggle(isOn: $prefs.calendarEnabled) {
                    Text("Upcoming events")
                    Text("Counts down in the island before each event and shows your day when the island opens. Join video calls in one click.")
                }
                if prefs.calendarEnabled, calendarDenied {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .accessibilityHidden(true)
                        Text("Zenith doesn't have access to your calendars. macOS asks the first time you turn this on; after that, allow it in Privacy & Security.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Button("Open Privacy & Security…") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }
                Picker("Start countdown", selection: $prefs.calendarLeadMinutes) {
                    Text("5 minutes before").tag(5)
                    Text("10 minutes before").tag(10)
                    Text("15 minutes before").tag(15)
                    Text("30 minutes before").tag(30)
                }
                .disabled(!prefs.calendarEnabled)
                Toggle("Play a sound when an event starts", isOn: $prefs.calendarSound)
                    .disabled(!prefs.calendarEnabled)
                if prefs.calendarEnabled, !calendars.isEmpty {
                    DisclosureGroup("Calendars (\(calendars.count - prefs.hiddenCalendars.intersection(calendars.map(\.id)).count) of \(calendars.count))") {
                        ForEach(calendars) { c in
                            Toggle(isOn: Binding(get: { !prefs.hiddenCalendars.contains(c.id) },
                                                 set: { on in if on { prefs.hiddenCalendars.remove(c.id) } else { prefs.hiddenCalendars.insert(c.id) } })) {
                                HStack(spacing: 6) {
                                    Circle().fill(Color(c.color)).frame(width: 9, height: 9).accessibilityHidden(true)
                                    Text(c.title)
                                }
                            }
                            .toggleStyle(.checkbox)
                        }
                    }
                }
            }

            Section("System") {
                Toggle(isOn: $prefs.batteryEnabled) {
                    Text("Battery and charging")
                    Text("Plugging in, unplugging, fully charged, low battery and Low Power Mode.")
                }
                Picker("Low battery warning", selection: $prefs.batteryLowThreshold) {
                    Text("At 10%").tag(10)
                    Text("At 20%").tag(20)
                    Text("At 30%").tag(30)
                }
                .disabled(!prefs.batteryEnabled)
                Toggle(isOn: $prefs.batterySounds) {
                    Text("Play sounds")
                    Text("When you plug in and when the battery runs low.")
                }
                .disabled(!prefs.batteryEnabled)
                Toggle(isOn: $prefs.focusEnabled) {
                    Text("Focus")
                    Text("Shows which Focus is on, with its symbol and colour. Needs Full Disk Access to read the Focus settings file. Nothing leaves your Mac.")
                }
                if prefs.focusEnabled, focusNeedsAccess {
                    PermissionWarning(text: "Allow Zenith in Full Disk Access, then come back here.",
                                      buttonTitle: "Open Full Disk Access…") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                Toggle(isOn: $prefs.keepAwakeDisplay) {
                    Text("Keep Awake: keep the display on too")
                    Text("Keep Awake starts from the menu bar or the island's right-click menu. With this off, the Mac stays awake but the screen can dim.")
                }
                Toggle(isOn: $prefs.hourlyChime) {
                    Text("Hourly chime")
                    Text("A soft sound on the hour, from 8:00 to 22:00.")
                }
                Toggle(isOn: $prefs.privacyIndicatorEnabled) {
                    Text("Camera and microphone in use")
                    Text("A green or orange glyph beside the camera while an app records.")
                }
                Toggle(isOn: $prefs.bluetoothDevicesEnabled) {
                    Text("AirPods and headphones")
                    Text("Connections with battery levels. macOS asks for Bluetooth access the first time.")
                }
            }
        }
        .formStyle(.grouped)
        .settingsPageHeight()
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onChange(of: prefs.calendarEnabled) {
            // Access is asked for asynchronously; pick up the calendar list once it's granted.
            Task { @MainActor in
                for _ in 0..<20 {
                    try? await Task.sleep(for: .milliseconds(500))
                    refresh()
                    if !calendars.isEmpty || calendarDenied { break }
                }
            }
        }
        .onChange(of: prefs.focusEnabled) {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                refresh()
            }
        }
        .onChange(of: prefs.liveWaveform) {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(600))
                refresh()
            }
        }
        .onChange(of: prefs.replaceSystemHUDs) {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(400))
                refresh()
            }
        }
    }

    private func refresh() {
        hudActive = status?.hudActive() ?? true
        waveformDenied = status?.waveformDenied() ?? false
        calendars = status?.calendars() ?? []
        calendarDenied = status?.calendarDenied() ?? false
        focusNeedsAccess = status?.focusNeedsAccess() ?? false
    }
}

struct HUDSettings: View {
    @Bindable var prefs: ZenithPreferences
    let status: PulseStatus?
    @State private var hudActive = true
    @State private var kind: LevelState.Kind = .volume
    @State private var previewBumps = 0
    @State private var previewValue = 0.62

    private var style: Binding<HUDStyle> {
        Binding(get: { prefs.hudStyle(for: kind) }, set: { prefs.setHUDStyle($0, for: kind) })
    }

    private var previewLevel: LevelState {
        LevelState(kind: kind, value: previewValue,
                   deviceName: kind == .volume ? "MacBook Pro Speakers" : (kind == .brightness ? "Built-in Retina Display" : nil),
                   decibels: kind == .volume ? -14 : nil, bump: previewValue >= 1 ? 1 : 0, bumpCount: previewBumps)
    }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $prefs.replaceSystemHUDs) {
                    Text("Replace the volume and brightness pop-ups")
                    Text("Volume, display and keyboard-light keys show their level in the island instead of macOS's corner pop-up. Hold ⌥⇧ for quarter steps; ⌥ alone still opens Sound or Displays settings.")
                }
                if prefs.replaceSystemHUDs, !hudActive {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .accessibilityHidden(true)
                        Text("Needs Accessibility so Zenith can see the media keys. Until then, macOS shows its own pop-up. If Zenith is already ticked there, remove it with − and allow it again.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button("Open Accessibility Settings…") { status?.requestAccessibility() }
                    }
                }
            }

            Group {
                Section {
                    HUDPreview(level: previewLevel, style: prefs.hudStyle(for: kind))
                        .frame(height: 52)
                        .listRowInsets(EdgeInsets())
                        .contentShape(Rectangle())
                        .onTapGesture(perform: playBounce)
                        .accessibilityAction(named: "Play the bounce", playBounce)
                        .help("Click to play the bounce")
                    Toggle("Same style for every HUD", isOn: $prefs.linkHUDStyles)
                    Picker(prefs.linkHUDStyles ? "Preview" : "Editing", selection: $kind) {
                        Text("Volume").tag(LevelState.Kind.volume)
                        Text("Brightness").tag(LevelState.Kind.brightness)
                        Text("Keyboard").tag(LevelState.Kind.keyboard)
                    }
                    .pickerStyle(.segmented)
                }

                Section("Style") {
                    Picker("Colour", selection: style.color) {
                        Text("White").tag(HUDStyle.Color.white)
                        Text("Accent").tag(HUDStyle.Color.accent)
                        Text("Coloured").tag(HUDStyle.Color.colored)
                    }
                    .pickerStyle(.segmented)
                    Toggle(isOn: style.glow) {
                        Text("Glow")
                        if prefs.hudStyle(for: kind).color == .accent {
                            Text("Accent follows the album art while music plays.")
                        }
                    }
                    Toggle("Gradient", isOn: style.gradient)
                }

                Section {
                    Picker("Label", selection: style.label) {
                        Text("Name").tag(HUDStyle.Label.title)
                        Text("Device").tag(HUDStyle.Label.device)
                        Text("None").tag(HUDStyle.Label.none)
                    }
                    Picker("Value", selection: style.value) {
                        Text("None").tag(HUDStyle.Value.none)
                        Text("Percentage").tag(HUDStyle.Value.percent)
                        Text("Decibels").tag(HUDStyle.Value.decibels)
                    }
                    Toggle(isOn: style.overshoot) {
                        Text("Bounce at 0% and 100%")
                        Text("The bar stretches when you press past either end.")
                    }
                } header: {
                    Text("Content")
                } footer: {
                    Text("Device shows the output (speakers, AirPods) or display. Decibels applies to volume; brightness shows a percentage.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .disabled(!prefs.replaceSystemHUDs)
        }
        .formStyle(.grouped)
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onChange(of: prefs.replaceSystemHUDs) {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(400))
                refresh()
            }
        }
        .onChange(of: prefs.hudStyle(for: kind).overshoot) { _, on in if on { playBounce() } }
    }

    /// Show the bounce where it really happens: at 100%, then back to the sample level.
    private func playBounce() {
        guard prefs.hudStyle(for: kind).overshoot else { return }
        previewValue = 1
        previewBumps += 1
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(.linear(duration: 0.08)) { previewValue = 0.62 }
        }
    }

    private func refresh() { hudActive = status?.hudActive() ?? true }
}

/// The HUD ears on a mock menu bar, at this Mac's real notch size and the real ear width,
/// scaled down to fit the card with menu bar showing on both sides.
struct HUDPreview: View {
    let level: LevelState
    let style: HUDStyle

    var body: some View {
        let real = NSScreen.screens.first.map { NotchGeometry.compute(for: ScreenMetrics(screen: $0)) }
        let notchSize = real.flatMap { $0.kind == .notch ? $0.rect.size : nil } ?? CGSize(width: 185, height: 32)
        let ear = HUDMetrics.earWidth(style: style, level: level)
        let notch = NotchGeometry(kind: .notch, rect: CGRect(origin: .zero, size: notchSize),
                                  screenFrame: CGRect(x: 0, y: 0, width: 1000, height: notchSize.height + 20))
        let spec = IslandLayout(notch: notch, peekStyle: .ears(width: ear)).spec(for: .peek)
        GeometryReader { geo in
            let scale = min(1, geo.size.width * 0.86 / max(1, spec.topWidth))
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(white: 0.30), Color(white: 0.16)], startPoint: .top, endPoint: .bottom)
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: notchSize.height * scale) // menu bar
                ZStack(alignment: .top) {
                    Canvas { ctx, size in
                        ctx.fill(Path(IslandPathBuilder.path(for: spec, centerX: size.width / 2)), with: .color(.black))
                    }
                    .frame(width: spec.topWidth + 4, height: spec.height + 2)
                    LevelEarsView(level: level, style: style, cameraWidth: notchSize.width)
                        .frame(width: spec.bodyWidth, height: notchSize.height)
                        .environment(\.colorScheme, .dark)
                        .foregroundStyle(.white)
                }
                .frame(width: spec.topWidth + 4)
                .scaleEffect(scale, anchor: .top)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top) // centred, overflow trimmed by the scale
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct AppearanceSettings: View {
    @Bindable var prefs: ZenithPreferences

    /// "2", "1.5": no trailing ".0".
    static func seconds(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Form {
            Section {
                IslandPreview(showBubbles: prefs.showSideBubbles)
                    .frame(height: 96)
                    .listRowInsets(EdgeInsets())
                Toggle("Show other live activities as side bubbles", isOn: $prefs.showSideBubbles)
            }
            Section {
                AccentPicker(prefs: prefs)
            }
            Section {
                Picker(selection: $prefs.motionSpeed) {
                    ForEach(MotionSpeed.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: {
                    Text("Animation speed")
                    Text(reduceMotion ? "Reduce Motion is on, so the island crossfades instead."
                         : prefs.motionSpeed == .smooth ? "Soft springs that settle gently."
                         : prefs.motionSpeed == .fast ? "Quicker, with less bounce."
                         : "Opens and closes in about a tenth of a second.")
                }
                .pickerStyle(.segmented)
                .disabled(reduceMotion)
                LabeledContent("Peeks stay for") {
                    HStack(spacing: 10) {
                        Slider(value: $prefs.peekSeconds, in: 1...5, step: 0.5)
                            .frame(width: 180)
                            .accessibilityValue("\(Self.seconds(prefs.peekSeconds)) seconds")
                        Text("\(Self.seconds(prefs.peekSeconds)) s")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 52, alignment: .trailing)
                    }
                }
            } header: {
                Text("Motion")
            }
            Section("Accessibility") {
                LabeledContent("Reduce Transparency") {
                    Text(reduceTransparency ? "On: solid panels" : "Off")
                        .foregroundStyle(.secondary)
                }
                Text("Zenith follows System Settings › Accessibility › Display.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
    }
}

struct AboutSettings: View {
    let version: String

    var body: some View {
        VStack(spacing: 14) {
            IslandPreview(showBubbles: false)
                .frame(height: 88)
            VStack(spacing: 4) {
                Text("Zenith")
                    .font(.system(size: 26, weight: .bold))
                    .tracking(-0.4)
                Text("The top of your Mac, alive.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            Text("Version \(version)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
            Text("Free and open source under the MIT licence.\nNo account, no telemetry, nothing leaves your Mac.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity)
    }
}

/// A static preview of the island in its compact state, drawn with the real path builder.
struct IslandPreview: View {
    let showBubbles: Bool

    var body: some View {
        let notch = NotchGeometry(kind: .notch, rect: CGRect(x: 0, y: 0, width: 120, height: 22),
                                  screenFrame: CGRect(x: 0, y: 0, width: 400, height: 100))
        let layout = IslandLayout(notch: notch)
        let spec = layout.spec(for: .compact)
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(white: 0.30), Color(white: 0.16)], startPoint: .top, endPoint: .bottom)
            Canvas { ctx, size in
                let cx = size.width / 2
                ctx.fill(Path(IslandPathBuilder.path(for: spec, centerX: cx)), with: .color(.black))
                if showBubbles {
                    let d = layout.bubbleDiameter
                    for i in 0..<2 {
                        let c = layout.bubbleCenter(index: i, centerX: cx)
                        ctx.fill(Path(ellipseIn: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)), with: .color(.black))
                    }
                }
                let leftEar = CGPoint(x: cx - spec.bodyWidth / 2 + IslandLayout.compactEarWidth / 2, y: notch.height / 2)
                let rightEar = CGPoint(x: cx + spec.bodyWidth / 2 - IslandLayout.compactEarWidth / 2, y: notch.height / 2)
                if let wave = ctx.resolveSymbol(id: 0) { ctx.draw(wave, at: leftEar) }
                if let time = ctx.resolveSymbol(id: 1) { ctx.draw(time, at: rightEar) }
            } symbols: {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(IslandTokens.Color.accent).frame(width: 14, height: 14).tag(0)
                HStack(spacing: 1.5) {
                    ForEach([0.5, 0.9, 0.65, 0.35], id: \.self) { h in
                        Capsule().fill(IslandTokens.Color.accent).frame(width: 2, height: 11 * h)
                    }
                }
                .frame(height: 11)
                .tag(1)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement()
        .accessibilityLabel("Preview of the island playing music")
    }
}

/// Launch at login through `SMAppService` (no helper app). The state lives in macOS, not in our
/// preferences, so it's read back on appear, whenever Zenith comes forward, and after every change.
struct LaunchAtLoginToggle: View {
    @State private var status = SMAppService.mainApp.status
    @State private var failed = false

    var body: some View {
        Toggle(isOn: Binding(get: { status == .enabled || status == .requiresApproval }, set: set)) {
            Text("Open at login")
            if failed {
                Text("macOS didn't accept the change. Move Zenith to the Applications folder, then try again.")
            }
        }
        .accessibilityValue(status == .requiresApproval ? "Waiting for approval" : "")
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
        if status == .requiresApproval {
            PermissionWarning(text: "Allow Zenith in Login Items so it can open when you log in.",
                              buttonTitle: "Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
        }
    }

    private func refresh() {
        status = SMAppService.mainApp.status
        failed = false
    }

    private func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            failed = false
        } catch {
            failed = true
        }
        status = SMAppService.mainApp.status
    }
}

/// An orange warning line with a button that fixes it (permissions, approvals).
struct PermissionWarning: View {
    let text: String
    let buttonTitle: String
    let action: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(buttonTitle, action: action)
        }
    }
}

extension View {
    /// Long tabs scroll instead of growing past the screen (a 13" Air has ≈ 850 pt to spare).
    func settingsPageHeight() -> some View {
        let available = (NSScreen.main?.visibleFrame.height ?? 900) - 140
        return self.frame(height: min(780, available))
    }
}

/// City for the weather: typed, looked up on Return, and shown as the place it resolved to.
struct WeatherCityField: View {
    @Bindable var prefs: ZenithPreferences
    let lookUp: (@MainActor (String) async -> String?)?
    @State private var text = ""
    @State private var searching = false
    @State private var notFound = false

    var body: some View {
        LabeledContent("City") {
            HStack(spacing: 8) {
                if searching { ProgressView().controlSize(.small) }
                TextField("City", text: $text, prompt: Text("e.g. Kolkata"))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 200)
                    .onSubmit(search)
            }
        }
        .onAppear { text = prefs.weatherPlace.components(separatedBy: ",").first ?? "" }
        if notFound {
            Text("Couldn't find \u{201C}\(text)\u{201D}. Try the city's English name, or check you're online.")
                .font(.callout)
                .foregroundStyle(.red)
        } else if !prefs.weatherPlace.isEmpty {
            Label(prefs.weatherPlace, systemImage: "checkmark.circle.fill")
                .font(.callout)
                .foregroundStyle(.secondary)
                .symbolRenderingMode(.multicolor)
        } else if prefs.weatherEnabled, prefs.weatherPlace.isEmpty {
            Text("Type your city and press Return.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func search() {
        guard let lookUp, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        searching = true
        notFound = false
        Task { @MainActor in
            let name = await lookUp(text)
            searching = false
            if name == nil { notFound = true }
        }
    }
}

/// Accent colour: follow macOS, one of the system hues, or any colour from the colour panel.
/// Whatever is picked is lifted to 4.5:1 on black (`ActivityTint.readableOnBlack`), so the swatch
/// shows the colour as the island will actually draw it.
struct AccentPicker: View {
    @Bindable var prefs: ZenithPreferences

    static let presets: [(name: String, hex: String)] = [
        ("Blue", "#0A84FF"), ("Purple", "#BF5AF2"), ("Pink", "#FF375F"), ("Red", "#FF453A"),
        ("Orange", "#FF9F0A"), ("Yellow", "#FFD60A"), ("Green", "#30D158"), ("Mint", "#66D4CF"), ("Graphite", "#98989D"),
    ]

    /// Any colour: a swatch like the others that opens the macOS colour panel.
    private var customSwatch: some View {
        let custom = isPreset || prefs.accentHex.isEmpty ? nil : ActivityTint(hex: prefs.accentHex)?.readableOnBlack
        return Button { ColorPanelBridge.shared.open(current: ActivityTint(hex: prefs.accentHex)) { prefs.accentHex = $0.hex } } label: {
            Group {
                if let custom {
                    Circle().fill(Color(.sRGB, red: custom.red, green: custom.green, blue: custom.blue))
                } else {
                    Circle().fill(Color.primary.opacity(0.12))
                        .overlay(Image(systemName: "plus").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary))
                }
            }
            .frame(width: 16, height: 16)
            .padding(3)
            .overlay { if custom != nil { Circle().strokeBorder(Color.primary, lineWidth: 2) } }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Any colour…")
        .accessibilityLabel("Custom colour")
        .accessibilityAddTraits(custom != nil ? .isSelected : [])
    }

    private var isPreset: Bool { Self.presets.contains { $0.hex == prefs.accentHex } }

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                swatch(nil, name: "Follow macOS")
                ForEach(Self.presets, id: \.hex) { p in swatch(p.hex, name: p.name) }
                customSwatch
            }
        } label: {
            Text("Accent colour")
            Text(prefs.accentHex.isEmpty ? "Follows macOS."
                 : (ActivityTint(hex: prefs.accentHex).map { $0.contrastOnBlack < 4.5 } ?? false) ? "Lightened a little so it reads on black."
                 : "Bars, glyphs and HUDs without their own colour.")
        }
    }

    private func swatch(_ hex: String?, name: String) -> some View {
        let selected = (hex ?? "") == prefs.accentHex
        return Button { prefs.accentHex = hex ?? "" } label: {
            Group {
                if let hex, let t = ActivityTint(hex: hex)?.readableOnBlack {
                    Circle().fill(Color(.sRGB, red: t.red, green: t.green, blue: t.blue))
                } else {
                    Circle().fill(AngularGradient(colors: [.red, .orange, .yellow, .green, .blue, .purple, .red], center: .center))
                }
            }
            .frame(width: 16, height: 16)
            .overlay { Circle().strokeBorder(.black.opacity(0.25), lineWidth: 0.5) }
            .padding(3)
            .overlay { if selected { Circle().strokeBorder(Color.primary, lineWidth: 2) } }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Opens the shared colour panel and reports picks (SwiftUI's ColorPicker draws a large well).
@MainActor
final class ColorPanelBridge: NSObject {
    static let shared = ColorPanelBridge()
    private var onPick: ((ActivityTint) -> Void)?

    func open(current: ActivityTint?, onPick: @escaping (ActivityTint) -> Void) {
        self.onPick = onPick
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        if let c = current { panel.color = NSColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: 1) }
        panel.setTarget(self)
        panel.setAction(#selector(changed(_:)))
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func changed(_ sender: NSColorPanel) {
        guard let c = sender.color.usingColorSpace(.sRGB) else { return }
        onPick?(ActivityTint(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent))
    }
}
