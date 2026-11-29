import AppKit
import IslandCore
import Observation
import SwiftUI

/// What the island's SwiftUI content shows. Compact ears are drawn by Core Animation layers
/// (IslandRender); SwiftUI only hosts the transient Peek and the Expanded panel (PLAN.md §6.1).
@MainActor
@Observable
public final class IslandContentModel {
    public enum Mode: Equatable, Sendable {
        case hidden
        case peek(Activity)
        case expanded
    }

    public var mode: Mode = .hidden
    public var activities: ArbiterResult = .empty
    /// A volume/brightness change while the panel is open (shown in the camera row, no morph).
    public var inlineLevel: Activity?
    /// The idle panel's calendar side: off, access denied, or the month's events.
    public var calendar: CalendarPanelState = .off
    /// Today's weather (opt-in): the camera band's left ear, and the idle panel on a clear day.
    public var weather: WeatherSnapshot?
    /// The Mac's battery for the open panel's top-right corner (nil on desktops).
    public var battery: BatteryLevel?
    /// The output's volume for the player's slider (refreshed when the panel opens and on volume keys).
    public var volume: OutputVolume?
    /// Home (media, calendar) or the file tray.
    public var page: PanelPage = .home
    /// A file drag near the notch (drop zone shown) or over the panel (drop will land).
    public var drop: TrayDrop = .none
    @ObservationIgnored public let shelf: FileShelf
    /// The user picked a tab; the island resizes the panel to fit.
    @ObservationIgnored public var onPageChange: (PanelPage) -> Void = { _ in }
    @ObservationIgnored public var onOpenSettings: () -> Void = {}
    @ObservationIgnored public var onFocus: (String) -> Void = { _ in }
    @ObservationIgnored public var onMedia: (MediaAction) -> Void = { _ in }
    @ObservationIgnored public var onOpenURL: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// The open card's action button (Activity.actionTitle), by activity id.
    @ObservationIgnored public var onActivityAction: (String) -> Void = { _ in }

    public init(shelf: FileShelf = .shared) { self.shelf = shelf }

    /// The Home/Tray tabs: always there while the file tray is on, so the tray is one click away
    /// from the open island (empty or not).
    public var showsPageTabs: Bool { ZenithPreferences.shared.fileTrayEnabled }
}

/// Geometry the content needs, all in points, measured from the top of the screen.
public struct IslandContentMetrics: Equatable, Sendable {
    public var notchHeight: CGFloat
    public var notchWidth: CGFloat
    public var peekSize: CGSize
    /// The panel's current (content-sized) size.
    public var expandedSize: CGSize

    public init(notchHeight: CGFloat, notchWidth: CGFloat, peekSize: CGSize, expandedSize: CGSize) {
        self.notchHeight = notchHeight
        self.notchWidth = notchWidth
        self.peekSize = peekSize
        self.expandedSize = expandedSize
    }
}

/// Transport actions from the media panel (IslandUI can't see the provider, so the app maps these).
public enum MediaAction: Sendable, Equatable {
    case toggle, next, previous
    case seek(TimeInterval)
    /// Show the audio output picker (speakers, AirPods, AirPlay).
    case showOutputs
    case like
    case shuffle
    case cycleRepeat
    /// Skip by seconds (podcasts): negative goes back.
    case skip(Double)
    /// The player's volume slider (0…1, the default output).
    case setVolume(Double)
}

/// The battery as the open panel shows it.
public struct BatteryLevel: Equatable, Sendable {
    public var percent: Int
    public var charging: Bool
    public var pluggedIn: Bool
    public init(percent: Int, charging: Bool, pluggedIn: Bool) {
        self.percent = percent
        self.charging = charging
        self.pluggedIn = pluggedIn
    }
}

/// The default output's level, for the player's volume slider.
public struct OutputVolume: Equatable, Sendable {
    public var value: Double
    public var muted: Bool
    /// False for outputs macOS can't set a level on (HDMI without volume control).
    public var settable: Bool
    public init(value: Double, muted: Bool, settable: Bool) {
        self.value = value
        self.muted = muted
        self.settable = settable
    }
}

public struct IslandContentView: View {
    let model: IslandContentModel
    let metrics: IslandContentMetrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(model: IslandContentModel, metrics: IslandContentMetrics) {
        self.model = model
        self.metrics = metrics
    }

    /// Panel sizes (below the camera row): as small as the content allows (PLAN.md §5, "minimal").
    public static func panelSize(for result: ArbiterResult, page: PanelPage = .home, notchHeight h: CGFloat) -> CGSize {
        if page == .tray { return CGSize(width: PanelMetrics.width, height: h + TrayMetrics.height) }
        let others = !(result.bubbles.isEmpty && result.waiting.isEmpty)
        let extra: CGFloat = others ? PanelMetrics.othersWidth + IslandTokens.Space.l : 0
        // Media and the idle calendar share one footprint (Alcove's ≈ 360 × 185 including the camera band).
        guard let primary = result.livePrimary else { return CGSize(width: PanelMetrics.width, height: h + 148) }
        if primary.media != nil {
            return CGSize(width: PanelMetrics.width, height: h + 148 + (ZenithPreferences.shared.playerVolumeSlider ? MediaCard.volumeRowHeight : 0))
        }
        return CGSize(width: PanelMetrics.width + extra, height: h + 84)
    }

    public var body: some View {
        ZStack(alignment: .top) {
            switch model.mode {
            case .hidden:
                Color.clear
            case .peek(let activity):
                if let level = activity.level {
                    // Level HUDs live in the ears at notch height; nothing hangs below the menu bar.
                    LevelEarsView(level: level, style: ZenithPreferences.shared.hudStyle(for: level.kind), tint: activity.tint, cameraWidth: metrics.notchWidth)
                        .frame(width: metrics.peekSize.width, height: metrics.notchHeight)
                } else {
                    // Alerts sit in the ears too, at notch height, like the volume HUD.
                    AlertEarsView(activity: activity, cameraWidth: metrics.notchWidth)
                        .frame(width: metrics.peekSize.width, height: metrics.notchHeight)
                        // One alert after another blurs across, like Alcove's content through a morph.
                        .id(activity.id + (AlertMetrics.value(for: activity) ?? ""))
                        .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace).combined(with: .opacity))
                }
            case .expanded:
                ExpandedPanelView(model: model, metrics: metrics)
                    .frame(width: metrics.expandedSize.width, height: metrics.expandedSize.height)
            }
        }
        // The host spans the largest panel; content sits top-centre at the current size.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(IslandTokens.Color.primary)
        .environment(\.colorScheme, .dark)
    }
}

enum PanelMetrics {
    static let inset = IslandTokens.Space.l + 4      // 20: side and bottom padding inside the panel
    static let othersWidth: CGFloat = 176
    /// Wide enough that each side of the camera band holds the time, or the tray switch and the battery.
    static let width: CGFloat = 440
    /// The band's side padding (tighter than the body's: the ears are narrow).
    static let bandInset: CGFloat = 14
}

/// Peek: one line under the camera (level HUDs use the ears instead, see `LevelEarsView`).
struct PeekView: View {
    let activity: Activity

    var body: some View {
        if activity.media != nil {
            TrackPeekView(activity: activity)
        } else {
            AlertPeekView(activity: activity)
        }
    }
}

struct AlertPeekView: View {
    let activity: Activity

    var body: some View {
        HStack(spacing: IslandTokens.Space.s) {
            Image(systemName: activity.symbol)
                .font(IslandTokens.Glyph.peek)
                .foregroundStyle(activity.tint.map(Color.init) ?? IslandTokens.Color.accent)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 20)
            Text(activity.title)
                .font(IslandTokens.Font.peekTitle)
                .lineLimit(1)
                .layoutPriority(1)
            Spacer(minLength: IslandTokens.Space.s)
            if let progress = activity.progress, !(activity.subtitle?.hasSuffix("%") ?? false) {
                ProgressCapsule(value: progress, tint: activity.tint)
                    .frame(width: 48, height: 4)
            }
            if let detail = activity.subtitle {
                Text(detail)
                    .font(IslandTokens.Font.compact)
                    .foregroundStyle(IslandTokens.Color.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, IslandTokens.Space.l)
        .accessibilityElement(children: .combine)
    }
}

/// The open panel: camera row (inline level in the left ear), then one content block.
struct ExpandedPanelView: View {
    let model: IslandContentModel
    let metrics: IslandContentMetrics

    var body: some View {
        VStack(spacing: 0) {
            // The camera row stays pure black; only the ears carry anything. Each side is held to the
            // space beside the camera: anything wider would slide under the housing and vanish.
            let ear = max(0, (metrics.expandedSize.width - metrics.notchWidth) / 2 - PanelMetrics.bandInset)
            HStack(spacing: 0) {
                Group {
                    if let level = model.inlineLevel?.level {
                        InlineLevelView(level: level, tint: model.inlineLevel?.tint, style: ZenithPreferences.shared.hudStyle(for: level.kind))
                            .transition(.opacity)
                    } else {
                        HStack(spacing: IslandTokens.Space.s) {
                            ClockBadge()
                            if model.showsPageTabs {
                                PageToggle(page: model.page, count: model.shelf.files.count, onSelect: model.onPageChange)
                            }
                        }
                        .transition(.opacity)
                    }
                }
                .frame(width: ear, alignment: .leading)
                .clipped()
                .padding(.leading, PanelMetrics.bandInset)
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    if let b = model.battery {
                        // The percentage gives way first if a narrow ear can't hold everything.
                        ViewThatFits(in: .horizontal) {
                            BatteryBadge(battery: b)
                            BatteryBadge(battery: b, showsPercent: false)
                        }
                    }
                }
                .frame(width: ear, alignment: .trailing)
                .padding(.trailing, PanelMetrics.bandInset)
                .clipped()
            }
            .frame(height: metrics.notchHeight)
            .animation(.easeOut(duration: 0.15), value: model.inlineLevel == nil)

            HStack(alignment: .center, spacing: IslandTokens.Space.l) {
                if model.page == .tray {
                    TrayView(shelf: model.shelf, drop: model.drop)
                } else if let primary = model.activities.livePrimary {
                    if primary.media != nil {
                        // One thing at a time, like Alcove; other activities are a swipe away.
                        MediaCard(activity: primary, volume: ZenithPreferences.shared.playerVolumeSlider ? model.volume : nil, onAction: model.onMedia)
                    } else if let event = primary.calendarEvent {
                        EventCard(activity: primary, event: event, onOpenURL: model.onOpenURL)
                    } else {
                        PrimaryCard(activity: primary, onAction: model.onActivityAction)
                    }
                    let others = model.activities.bubbles + model.activities.waiting
                    if primary.media == nil, !others.isEmpty {
                        Rectangle()
                            .fill(IslandTokens.Color.separator)
                            .frame(width: 1)
                            .padding(.vertical, IslandTokens.Space.xs)
                        OthersList(activities: Array(others.prefix(2)), onFocus: model.onFocus)
                            .frame(width: PanelMetrics.othersWidth)
                    }
                } else {
                    CalendarHome(state: model.calendar, weather: model.weather, onOpenURL: model.onOpenURL)
                }
            }
            .padding(.horizontal, PanelMetrics.inset)
            .padding(.top, IslandTokens.Space.s)
            .padding(.bottom, model.page == .tray ? IslandTokens.Space.l : IslandTokens.Space.m)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

struct PrimaryCard: View {
    let activity: Activity
    var onAction: (String) -> Void = { _ in }

    var body: some View {
        HStack(alignment: .center, spacing: IslandTokens.Space.m) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(IslandTokens.Color.card)
                Image(systemName: activity.symbol)
                    .font(IslandTokens.Glyph.card)
                    .foregroundStyle(activity.tint.map(Color.init) ?? IslandTokens.Color.accent)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: 48, height: 48)

            VStack(alignment: .leading, spacing: 2) {
                Text(activity.title)
                    .font(IslandTokens.Font.peekTitle)
                    .lineLimit(1)
                if let subtitle = activity.subtitle {
                    Text(subtitle)
                        .font(IslandTokens.Font.body)
                        .foregroundStyle(IslandTokens.Color.secondary)
                        .lineLimit(1)
                }
                if let progress = activity.progress {
                    ProgressCapsule(value: progress, tint: activity.tint)
                        .frame(height: 4)
                        .padding(.top, IslandTokens.Space.xs)
                }
            }
            Spacer(minLength: IslandTokens.Space.s)
            // The live value is the hero: timers, percentages, durations.
            // The hero is for live values (countdowns, percentages, ∞); a word like "On" stays small.
            if let trailing = activity.trailingText {
                Text(trailing)
                    .font(trailing.contains(where: \.isNumber) || trailing == "∞" ? IslandTokens.Font.hero : IslandTokens.Font.peekTitle)
                    // Same colour as the compact ear, so the value reads as one thing open or closed.
                    .foregroundStyle(activity.tint.map(Color.init) ?? IslandTokens.Color.primary)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .layoutPriority(1)
                    .accessibilityLabel(activity.title + ", " + (trailing == "∞" ? "until you turn it off" : trailing))
            }
            if let action = activity.actionTitle {
                CardActionButton(title: action) { onAction(activity.id) }
                    .accessibilityLabel("\(action), \(activity.title)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

struct OthersList: View {
    let activities: [Activity]
    let onFocus: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(activities) { a in
                Button { onFocus(a.id) } label: {
                    HStack(spacing: IslandTokens.Space.s) {
                        Image(systemName: a.symbol)
                            .font(IslandTokens.Glyph.small)
                            .foregroundStyle(a.tint.map(Color.init) ?? IslandTokens.Color.secondary)
                            .frame(width: 16)
                        Text(a.title)
                            .font(IslandTokens.Font.body)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if let t = a.trailingText {
                            Text(t)
                                .font(IslandTokens.Font.caption.monospacedDigit())
                                .foregroundStyle(IslandTokens.Color.secondary)
                        }
                    }
                    .padding(.horizontal, IslandTokens.Space.s)
                    .frame(height: IslandTokens.hitTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RowButtonStyle())
                .accessibilityLabel("\(a.title). Show in the island")
                .accessibilityValue(a.trailingText ?? "")
            }
        }
    }
}

/// Nothing live: one quiet line, not a slab.
struct EmptyHome: View {
    var body: some View {
        HStack(spacing: IslandTokens.Space.s) {
            Image(systemName: "sparkles")
                .font(IslandTokens.Glyph.small)
                .foregroundStyle(IslandTokens.Color.secondary)
                .accessibilityHidden(true)
            Text("Nothing live")
                .font(IslandTokens.Font.body.weight(.semibold))
            Spacer(minLength: IslandTokens.Space.s)
            HStack(spacing: 3) {
                KeyCap("⌃")
                KeyCap("⌥")
                KeyCap("Space")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Control Option Space opens and closes this panel")
        }
        .frame(maxHeight: .infinity)
    }
}

struct KeyCap: View {
    let label: String
    init(_ label: String) { self.label = label }

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(IslandTokens.Color.secondary)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 17)
            .background(IslandTokens.Color.tertiary, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

struct ProgressCapsule: View {
    let value: Double
    var tint: ActivityTint?

    var body: some View {
        LevelBar(value: value, tint: tint ?? nil, fallbackAccent: true)
            .accessibilityValue("\(Int((value * 100).rounded())) percent")
    }
}

/// `press` token (§8): scale 0.97, 120 ms ease-out-strong.
struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.12), value: configuration.isPressed)
    }
}

struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RowBody(configuration: configuration)
    }

    /// Hover state lives in a View (not the style), where SwiftUI keeps it stable.
    private struct RowBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .opacity(isEnabled ? 1 : 0.35)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(configuration.isPressed ? 0.12 : (hovering && isEnabled ? 0.07 : 0)))
                )
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.12), value: configuration.isPressed)
                .onHover { hovering = $0 }
        }
    }
}

/// The open card's action ("Turn Off"): a quiet capsule that brightens on hover.
struct CardActionButton: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(IslandTokens.Font.body.weight(.semibold))
                .padding(.horizontal, IslandTokens.Space.m)
                .frame(minHeight: IslandTokens.hitTarget)
                .background(Color.white.opacity(hovering ? 0.24 : 0.16), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
    }
}

/// The camera band's left ear: the time, to the minute (redrawn once a minute while open).
struct ClockBadge: View {
    var body: some View {
        TimelineView(.everyMinute) { ctx in
            Text(ctx.date, format: .dateTime.hour().minute())
                .font(IslandTokens.Font.compact)
                .contentTransition(.numericText())
                .foregroundStyle(IslandTokens.Color.primary)
                .accessibilityLabel(ctx.date.formatted(date: .omitted, time: .shortened))
        }
    }
}

/// The camera band's right corner: percentage and a battery drawn to its real level (SF Symbols
/// only have quarter steps). Green with a bolt while charging, red at 20% and below.
struct BatteryBadge: View {
    let battery: BatteryLevel
    var showsPercent = true

    private var fill: Color {
        if battery.charging { return Color(ActivityTint.green) }
        if battery.percent <= 20 { return Color(ActivityTint.red) }
        return IslandTokens.Color.primary
    }

    var body: some View {
        HStack(spacing: 5) {
            if showsPercent {
                Text("\(battery.percent)%")
                    .font(IslandTokens.Font.compact)
                    .contentTransition(.numericText())
                    .foregroundStyle(battery.charging ? fill : IslandTokens.Color.primary)
                    .fixedSize()
            }
            HStack(spacing: 1) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .strokeBorder(IslandTokens.Color.secondary, lineWidth: 1)
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(fill)
                        .frame(width: max(2, 19 * CGFloat(battery.percent) / 100))
                        .padding(2)
                    if battery.charging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(width: 25, height: 12)
                RoundedRectangle(cornerRadius: 1).fill(IslandTokens.Color.secondary).frame(width: 1.5, height: 4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery \(battery.percent) percent\(battery.charging ? ", charging" : "")")
    }
}

/// The camera band's left ear: condition glyph and temperature (Alcove's weather).
struct WeatherBadge: View {
    let weather: WeatherSnapshot

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: weather.symbol)
                .symbolRenderingMode(.multicolor)
                .font(IslandTokens.Glyph.small)
            Text(weather.temperatureText)
                .font(IslandTokens.Font.compact)
                .contentTransition(.numericText())
        }
        .foregroundStyle(IslandTokens.Color.primary)
        .help("\(weather.condition) · \(weather.rangeText) · \(weather.place)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(weather.condition), \(weather.temperatureText), in \(weather.place)")
    }
}
