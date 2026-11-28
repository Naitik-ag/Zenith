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
    @ObservationIgnored public var onOpenSettings: () -> Void = {}
    @ObservationIgnored public var onFocus: (String) -> Void = { _ in }

    public init() {}
}

/// Geometry the content needs, all in points, measured from the top of the screen.
public struct IslandContentMetrics: Equatable, Sendable {
    public var notchHeight: CGFloat
    public var notchWidth: CGFloat
    public var peekSize: CGSize
    public var expandedSize: CGSize

    public init(notchHeight: CGFloat, notchWidth: CGFloat, peekSize: CGSize, expandedSize: CGSize) {
        self.notchHeight = notchHeight
        self.notchWidth = notchWidth
        self.peekSize = peekSize
        self.expandedSize = expandedSize
    }
}

public struct IslandContentView: View {
    let model: IslandContentModel
    let metrics: IslandContentMetrics

    public init(model: IslandContentModel, metrics: IslandContentMetrics) {
        self.model = model
        self.metrics = metrics
    }

    public var body: some View {
        ZStack(alignment: .top) {
            switch model.mode {
            case .hidden:
                Color.clear
            case .peek(let activity):
                PeekView(activity: activity)
                    .frame(width: metrics.peekSize.width, height: metrics.peekSize.height - metrics.notchHeight)
                    .padding(.top, metrics.notchHeight)
            case .expanded:
                ExpandedPanelView(model: model, metrics: metrics)
                    .frame(width: metrics.expandedSize.width, height: metrics.expandedSize.height)
            }
        }
        .frame(width: metrics.expandedSize.width, height: metrics.expandedSize.height, alignment: .top)
        .foregroundStyle(IslandTokens.Color.primary)
        .environment(\.colorScheme, .dark)
    }
}

/// Peek: one line under the camera — glyph, what happened, the detail that matters.
struct PeekView: View {
    let activity: Activity

    var body: some View {
        HStack(spacing: IslandTokens.Space.s) {
            Image(systemName: activity.symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(IslandTokens.Color.accent)
                .frame(width: 20)
            Text(activity.title)
                .font(IslandTokens.Font.peek)
                .lineLimit(1)
                .layoutPriority(1)
            Spacer(minLength: IslandTokens.Space.s)
            // A level shows as a bar; the percentage text is enough when it's already in the detail.
            if let progress = activity.progress, !(activity.subtitle?.hasSuffix("%") ?? false) {
                ProgressCapsule(value: progress)
                    .frame(width: 56, height: 5)
            }
            if let detail = activity.subtitle {
                Text(detail)
                    .font(IslandTokens.Font.compact)
                    .foregroundStyle(IslandTokens.Color.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, IslandTokens.Space.l + 2)
        .accessibilityElement(children: .combine)
    }
}

/// The Expanded panel's Home view (M1). Tabs (Shelf, Clipboard, Today) arrive with their features.
struct ExpandedPanelView: View {
    let model: IslandContentModel
    let metrics: IslandContentMetrics

    var body: some View {
        VStack(spacing: 0) {
            // The camera row stays pure black; only the right ear carries a control.
            HStack {
                Spacer()
                Button(action: model.onOpenSettings) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(IslandTokens.Color.secondary)
                        .frame(width: IslandTokens.hitTarget, height: IslandTokens.hitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityLabel("Zenith Settings")
                .padding(.trailing, IslandTokens.Space.m)
            }
            .frame(height: metrics.notchHeight)

            Group {
                if let primary = model.activities.primary {
                    HStack(alignment: .center, spacing: IslandTokens.Space.l) {
                        PrimaryCard(activity: primary)
                        let others = model.activities.bubbles + model.activities.waiting
                        if !others.isEmpty {
                            OthersList(activities: Array(others.prefix(3)), onFocus: model.onFocus)
                                .frame(width: 210)
                        }
                    }
                } else {
                    EmptyHome()
                }
            }
            .padding(.horizontal, IslandTokens.Space.xl)
            .padding(.bottom, IslandTokens.Space.s)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

struct PrimaryCard: View {
    let activity: Activity

    var body: some View {
        HStack(alignment: .center, spacing: IslandTokens.Space.m + 2) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(IslandTokens.Color.card)
                Image(systemName: activity.symbol)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(IslandTokens.Color.accent)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: 64, height: 64)

            VStack(alignment: .leading, spacing: 3) {
                Text(activity.title)
                    .font(IslandTokens.Font.title)
                    .tracking(-0.2)
                    .lineLimit(1)
                if let subtitle = activity.subtitle {
                    Text(subtitle)
                        .font(IslandTokens.Font.body)
                        .foregroundStyle(IslandTokens.Color.secondary)
                        .lineLimit(1)
                }
                if let progress = activity.progress {
                    ProgressCapsule(value: progress)
                        .frame(height: 5)
                        .padding(.top, IslandTokens.Space.s)
                }
            }
            Spacer(minLength: IslandTokens.Space.m)
            // The live value is the hero: timers, percentages, durations.
            if let trailing = activity.trailingText {
                Text(trailing)
                    .font(IslandTokens.Font.hero)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .layoutPriority(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct OthersList: View {
    let activities: [Activity]
    let onFocus: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("ALSO LIVE")
                .font(IslandTokens.Font.caption)
                .tracking(0.6)
                .foregroundStyle(IslandTokens.Color.secondary)
                .padding(.leading, IslandTokens.Space.s)
                .padding(.bottom, IslandTokens.Space.xs)
            ForEach(activities) { a in
                Button { onFocus(a.id) } label: {
                    HStack(spacing: IslandTokens.Space.s) {
                        Image(systemName: a.symbol)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(IslandTokens.Color.secondary)
                            .frame(width: 18)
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

struct EmptyHome: View {
    var body: some View {
        HStack(spacing: IslandTokens.Space.l) {
            Image(systemName: "sparkles")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(IslandTokens.Color.secondary)
                .frame(width: 64, height: 64)
                .background(IslandTokens.Color.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text("Nothing live right now")
                    .font(IslandTokens.Font.title)
                    .tracking(-0.2)
                Text("Music, timers, downloads and your own scripts show up here.")
                    .font(IslandTokens.Font.body)
                    .foregroundStyle(IslandTokens.Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 4) {
                    KeyCap("⌃")
                    KeyCap("⌥")
                    KeyCap("Space")
                    Text("opens and closes this panel")
                        .font(IslandTokens.Font.caption)
                        .foregroundStyle(IslandTokens.Color.secondary)
                }
                .padding(.top, IslandTokens.Space.xs)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Control Option Space opens and closes this panel")
            }
            Spacer(minLength: 0)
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

    var body: some View {
        Capsule()
            .fill(IslandTokens.Color.tertiary)
            .overlay(alignment: .leading) {
                // Not in a hot path (drawn when the value changes), so GeometryReader is fine here.
                GeometryReader { geo in
                    Capsule()
                        .fill(IslandTokens.Color.accent)
                        .frame(width: max(geo.size.height, geo.size.width * min(1, max(0, value))))
                }
            }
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

        var body: some View {
            configuration.label
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(configuration.isPressed ? 0.12 : (hovering ? 0.07 : 0)))
                )
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.12), value: configuration.isPressed)
                .onHover { hovering = $0 }
        }
    }
}
