import AppKit
import IslandCore
import SwiftUI

/// The Settings window shell (PLAN.md §3.6): General · Appearance · About.
public struct SettingsView: View {
    @Bindable var prefs: ZenithPreferences
    let version: String

    public init(prefs: ZenithPreferences, version: String) {
        self.prefs = prefs
        self.version = version
    }

    public var body: some View {
        TabView {
            GeneralSettings(prefs: prefs)
                .tabItem { Label("General", systemImage: "gearshape") }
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
                Text(prefs.expandTrigger == .hover
                     ? "Rest the pointer on the notch for a moment. Sweeping past it won't open it."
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
                Image(systemName: "music.note").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).tag(0)
                Text("3:41").font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit()).foregroundStyle(.white).tag(1)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement()
        .accessibilityLabel("Preview of the island showing a live activity")
    }
}
