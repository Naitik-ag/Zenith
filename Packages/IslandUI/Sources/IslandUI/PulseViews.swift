import AppKit
import IslandCore
import SwiftUI

extension Color {
    init(_ tint: ActivityTint) { self.init(.sRGB, red: tint.red, green: tint.green, blue: tint.blue) }
}

// MARK: - Level HUD (volume, brightness, keyboard)

/// The system-HUD replacement: glyph · bar · value, under the camera. Repeat presses update it in
/// place; the bar catches up in 80 ms, linear (`hud.level`, §8): frequent, so barely animated.
struct LevelHUDView: View {
    let level: LevelState
    let tint: ActivityTint?

    var body: some View {
        HStack(spacing: IslandTokens.Space.m) {
            Image(systemName: level.symbol)
                .font(IslandTokens.Glyph.hud)
                .foregroundStyle(level.muted ? IslandTokens.Color.secondary : IslandTokens.Color.primary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 20, alignment: .leading)
            LevelBar(value: level.value, dimmed: level.muted, tint: tint)
                .frame(height: 5)
            // Slot sized for "100" so the gap to the bar never changes; muted shows the slashed glyph only.
            Text("100")
                .hidden()
                .overlay(alignment: .trailing) {
                    Text("\(Self.percent(level.value))")
                        .foregroundStyle(level.muted ? IslandTokens.Color.tertiary : IslandTokens.Color.secondary)
                }
                .font(IslandTokens.Font.compact)
        }
        .padding(.horizontal, IslandTokens.Space.l)
        .animation(.linear(duration: 0.08), value: level.value)
        .animation(.easeOut(duration: 0.12), value: level.muted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(level.title)
        .accessibilityValue(level.muted ? "Muted" : "\(Self.percent(level.value)) percent")
    }

    static func percent(_ v: Double) -> Int { Int((min(1, max(0, v)) * 100).rounded()) }
}

/// Track and fill. The fill is a scaled capsule (not a re-laid-out frame), so catch-up animations
/// are a transform the render server interpolates.
struct LevelBar: View {
    let value: Double
    var dimmed: Bool = false
    var tint: ActivityTint?
    /// Untinted bars use the system accent instead of white (progress, not a level).
    var fallbackAccent: Bool = false

    var body: some View {
        Capsule()
            .fill(IslandTokens.Color.tertiary)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(fill)
                    .scaleEffect(x: max(0.0001, min(1, value)), y: 1, anchor: .leading)
            }
            .clipShape(Capsule())
    }

    private var fill: Color {
        if dimmed { return IslandTokens.Color.secondary }
        if let tint { return Color(tint) }
        return fallbackAccent ? IslandTokens.Color.accent : IslandTokens.Color.primary
    }
}

/// The same HUD, compact enough to live in the open panel's camera row.
struct InlineLevelView: View {
    let level: LevelState
    let tint: ActivityTint?

    var body: some View {
        HStack(spacing: IslandTokens.Space.s) {
            Image(systemName: level.symbol)
                .font(IslandTokens.Glyph.small)
                .foregroundStyle(level.muted ? IslandTokens.Color.secondary : IslandTokens.Color.primary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 18, alignment: .leading)
            LevelBar(value: level.value, dimmed: level.muted, tint: tint)
                .frame(height: 4)
        }
        .animation(.linear(duration: 0.08), value: level.value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(level.title)
        .accessibilityValue(level.muted ? "Muted" : "\(LevelHUDView.percent(level.value)) percent")
    }
}

// MARK: - Now Playing

struct ArtworkView: View {
    let artwork: ActivityImage?
    let symbol: String
    let size: CGFloat
    let radius: CGFloat
    var tint: ActivityTint?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(IslandTokens.Color.card)
            if let artwork {
                Image(decorative: artwork.image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .id(artwork.id) // new identity per track, so the crossfade runs between tracks
                    .transition(.opacity)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.36, weight: .semibold))
                    .foregroundStyle(tint.map(Color.init) ?? IslandTokens.Color.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(IslandTokens.Color.separator, lineWidth: 0.5))
        .animation(.easeOut(duration: 0.2), value: artwork?.id)
        .accessibilityHidden(true)
    }
}

/// Track change: art, title, artist, under the camera.
struct TrackPeekView: View {
    let activity: Activity

    var body: some View {
        HStack(spacing: IslandTokens.Space.s) {
            ArtworkView(artwork: activity.artwork, symbol: activity.symbol, size: 18, radius: 5, tint: activity.tint)
            Text(activity.title)
                .font(IslandTokens.Font.peekTitle)
                .lineLimit(1)
                .layoutPriority(1)
            if let artist = activity.subtitle {
                Text(artist)
                    .font(IslandTokens.Font.body)
                    .foregroundStyle(IslandTokens.Color.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: IslandTokens.Space.s)
            Bars(playing: activity.media?.isPlaying ?? false, tint: activity.tint)
                .frame(width: 18, height: 14)
        }
        .padding(.horizontal, IslandTokens.Space.l)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Now playing: \(activity.title)\(activity.subtitle.map { ", \($0)" } ?? "")")
    }
}

/// Bar motion shared by the SwiftUI bars and the Core Animation ears: per-bar keyframe tables
/// played with cubic interpolation, so the motion reads as music, not as four metronomes.
public enum BarMotion {
    public static let keyframes: [[Double]] = [
        [0.35, 0.9, 0.5, 1.0, 0.45, 0.8, 0.3, 0.7, 0.35],
        [0.6, 0.3, 1.0, 0.55, 0.85, 0.4, 0.95, 0.5, 0.6],
        [0.45, 1.0, 0.65, 0.3, 0.9, 0.6, 0.4, 0.85, 0.45],
        [0.3, 0.7, 0.4, 0.95, 0.35, 0.75, 1.0, 0.5, 0.3],
    ]
    public static let durations: [Double] = [1.45, 1.7, 1.3, 1.6]
    /// Paused: every bar rests low and even.
    public static let rest = 0.3

    static func value(bar i: Int, at t: Double) -> Double {
        let k = keyframes[i]
        let phase = (t / durations[i]).truncatingRemainder(dividingBy: 1) * Double(k.count - 1)
        let j = Int(phase), f = phase - Double(j)
        let e = f * f * (3 - 2 * f) // smoothstep between keyframes
        return k[j] + (k[min(j + 1, k.count - 1)] - k[j]) * e
    }
}

/// Four bars that move while playing and rest low when paused. SwiftUI version for peeks; the
/// compact ears use a Core Animation copy that costs the app nothing per frame.
struct Bars: View {
    let playing: Bool
    var tint: ActivityTint?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !playing || reduceMotion)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<4, id: \.self) { i in
                    Capsule()
                        .fill(tint.map(Color.init) ?? IslandTokens.Color.accent)
                        .frame(width: 3)
                        .scaleEffect(y: playing && !reduceMotion ? BarMotion.value(bar: i, at: t) : BarMotion.rest, anchor: .center)
                }
            }
            .opacity(playing ? 1 : 0.5)
        }
        .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.2), value: playing)
        .accessibilityHidden(true)
    }
}

/// Expanded Now Playing: art, title and artist, scrubber, transport. Art and column share one height.
struct MediaCard: View {
    let activity: Activity
    let onAction: (MediaAction) -> Void
    static let artSize: CGFloat = 84

    var body: some View {
        let media = activity.media ?? MediaState(isPlaying: false)
        HStack(alignment: .top, spacing: IslandTokens.Space.m + 2) {
            ArtworkView(artwork: activity.artwork, symbol: activity.symbol, size: Self.artSize, radius: 14, tint: activity.tint)
                .overlay(alignment: .bottomTrailing) {
                    SourceAppIcon(bundleID: media.bundleID).offset(x: 6, y: 6)
                }
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: IslandTokens.Space.s) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(activity.title)
                            .font(IslandTokens.Font.peekTitle)
                            .lineLimit(1)
                        if let subtitle = activity.subtitle {
                            Text(subtitle)
                                .font(IslandTokens.Font.body)
                                .foregroundStyle(IslandTokens.Color.secondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(.top, 4)
                    Spacer(minLength: 0)
                    Transport(isPlaying: media.isPlaying, enabled: media.canControl, onAction: onAction)
                        .fixedSize()
                }
                Spacer(minLength: 0)
                Scrubber(media: media, tint: activity.tint, onSeek: { onAction(.seek($0)) })
            }
            .frame(height: Self.artSize)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The playing app's icon (click to bring it forward). Looked up once per bundle id.
struct SourceAppIcon: View {
    let bundleID: String?

    @MainActor private static var cache: [String: (URL, NSImage)?] = [:]

    @MainActor private static func lookup(_ id: String) -> (URL, NSImage)? {
        if let hit = cache[id] { return hit }
        let found = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { ($0, NSWorkspace.shared.icon(forFile: $0.path)) }
        cache[id] = found
        return found
    }

    var body: some View {
        if let bundleID, let (url, icon) = Self.lookup(bundleID) {
            Button {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            } label: {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 22, height: 22)
                    .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                    .frame(width: IslandTokens.hitTarget, height: IslandTokens.hitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel("Open \(FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))")
        }
    }
}

/// Elapsed · bar · remaining. Ticks once a second while the panel is open; the fill glides between
/// ticks (a render-server scale animation). Drag or click to seek; the bar holds the new position
/// until the player confirms it. Live streams (no duration) show LIVE instead of a bar.
struct Scrubber: View {
    let media: MediaState
    let tint: ActivityTint?
    let onSeek: (TimeInterval) -> Void
    @State private var dragFraction: Double?
    @State private var pendingSeek: (fraction: Double, at: Date)?
    @State private var hovering = false

    private var duration: TimeInterval { media.duration ?? 0 }
    private var seekable: Bool { duration > 0 && media.canControl }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let position = media.position(at: media.isPlaying ? ctx.date : media.elapsedAt) ?? 0
            let pending = pendingSeek.flatMap { Date.now.timeIntervalSince($0.at) < 1.2 ? $0.fraction : nil }
            let fraction = dragFraction ?? pending ?? (duration > 0 ? position / duration : 0)
            let shown = duration > 0 ? fraction * duration : position
            HStack(spacing: IslandTokens.Space.s) {
                Text(Self.format(shown))
                    .frame(width: 34, alignment: .trailing)
                if duration > 0 {
                    GeometryReader { geo in
                        LevelBar(value: fraction, tint: tint, fallbackAccent: true)
                            .frame(height: hovering || dragFraction != nil ? 6 : 4)
                            .frame(maxHeight: .infinity)
                            .animation(dragFraction == nil && media.isPlaying ? .linear(duration: 1) : nil, value: fraction)
                            .contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 0)
                                .onChanged { v in
                                    guard seekable else { return }
                                    dragFraction = min(1, max(0, v.location.x / max(1, geo.size.width)))
                                }
                                .onEnded { v in
                                    guard seekable else { return }
                                    let f = min(1, max(0, v.location.x / max(1, geo.size.width)))
                                    pendingSeek = (f, .now)
                                    onSeek(f * duration)
                                    dragFraction = nil
                                })
                            .onHover { hovering = $0 && seekable }
                    }
                    .frame(height: IslandTokens.hitTarget)
                    Text("\u{2212}" + Self.format(max(0, duration - shown)))
                        .frame(width: 40, alignment: .leading)
                } else {
                    Text("LIVE")
                        .font(IslandTokens.Font.caption)
                        .tracking(0.6)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(IslandTokens.Color.tertiary, in: Capsule())
                    Spacer(minLength: 0)
                }
            }
            .frame(height: IslandTokens.hitTarget)
            .font(IslandTokens.Font.caption.monospacedDigit())
            .foregroundStyle(IslandTokens.Color.secondary)
            .opacity(media.canControl ? 1 : 0.4)
            .animation(.easeOut(duration: 0.12), value: hovering)
            .onChange(of: media.elapsedAt) { pendingSeek = nil }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Playback position")
            .accessibilityValue(duration > 0 ? "\(Self.format(position)) of \(Self.format(duration))" : "\(Self.format(position)) elapsed, live")
            .accessibilityAdjustableAction { dir in
                guard seekable else { return }
                let step: TimeInterval = dir == .increment ? 10 : -10
                onSeek(min(max(0, position + step), duration))
            }
        }
    }

    static func format(_ t: TimeInterval) -> String {
        guard t.isFinite, t >= 0 else { return "0:00" }
        let s = Int(t.rounded(.down))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct Transport: View {
    let isPlaying: Bool
    let enabled: Bool
    let onAction: (MediaAction) -> Void

    var body: some View {
        HStack(spacing: IslandTokens.Space.xs) {
            control("backward.fill", font: IslandTokens.Glyph.transportSkip, label: "Previous track") { onAction(.previous) }
            control(isPlaying ? "pause.fill" : "play.fill", font: IslandTokens.Glyph.transportPlay, label: isPlaying ? "Pause" : "Play") { onAction(.toggle) }
            control("forward.fill", font: IslandTokens.Glyph.transportSkip, label: "Next track") { onAction(.next) }
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }

    private func control(_ symbol: String, font: Font, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(font)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 32, height: IslandTokens.hitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityLabel(label)
    }
}
