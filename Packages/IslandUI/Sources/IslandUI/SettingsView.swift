import AppKit
import IslandCore
import SwiftUI

/// Live state the Settings window shows but doesn't own (permission status lives in the app).
public struct PulseStatus {
    public var hudActive: @MainActor () -> Bool
    public var requestAccessibility: @MainActor () -> Void
    public var waveformDenied: @MainActor () -> Bool

    public init(hudActive: @escaping @MainActor () -> Bool, requestAccessibility: @escaping @MainActor () -> Void,
                waveformDenied: @escaping @MainActor () -> Bool = { false }) {
        self.hudActive = hudActive
        self.requestAccessibility = requestAccessibility
        self.waveformDenied = waveformDenied
    }
}

/// The Settings window (PLAN.md §3.6): General · Live Activities · Appearance · About.
public struct SettingsView: View {
    @Bindable var prefs: ZenithPreferences
    let version: String
    let pulse: PulseStatus?

    public init(prefs: ZenithPreferences, version: String, pulse: PulseStatus? = nil) {
        self.prefs = prefs
        self.version = version
        self.pulse = pulse
    }

    public var body: some View {
        TabView {
            GeneralSettings(prefs: prefs)
                .tabItem { Label("General", systemImage: "gearshape") }
            LiveActivitiesSettings(prefs: prefs, status: pulse)
                .tabItem { Label("Live Activities", systemImage: "waveform") }
            AppearanceSettings(prefs: prefs)
                .tabItem { Label("Appearance", systemImage: "paintpalette") }
            AboutSettings(version: version)
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct GeneralSettings: View {
    @Bindable var prefs: ZenithPreferences

    var body: some View {
        Form {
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
        .scrollDisabled(true)
    }
}

struct LiveActivitiesSettings: View {
    @Bindable var prefs: ZenithPreferences
    let status: PulseStatus?
    @State private var hudActive = true
    @State private var waveformDenied = false

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $prefs.replaceSystemHUDs) {
                    Text("Replace the volume and brightness pop-ups")
                    Text("Volume, display and keyboard-light keys show their level in the island instead of macOS's corner pop-up.")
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
            } footer: {
                Text("Hold ⌥⇧ while pressing a key for quarter steps. ⌥ alone still opens Sound or Displays settings.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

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

            Section("System") {
                Toggle(isOn: $prefs.batteryEnabled) {
                    Text("Battery and charging")
                    Text("Plugging in, unplugging, fully charged, low battery and Low Power Mode.")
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
        .scrollDisabled(true)
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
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
    }
}

struct AppearanceSettings: View {
    @Bindable var prefs: ZenithPreferences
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
            Section("Accessibility") {
                LabeledContent("Reduce Motion") {
                    Text(reduceMotion ? "On: morphs crossfade" : "Off: morphs spring")
                        .foregroundStyle(.secondary)
                }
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
                RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(Color.accentColor).frame(width: 14, height: 14).tag(0)
                HStack(spacing: 1.5) {
                    ForEach([0.5, 0.9, 0.65, 0.35], id: \.self) { h in
                        Capsule().fill(Color.accentColor).frame(width: 2, height: 11 * h)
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
