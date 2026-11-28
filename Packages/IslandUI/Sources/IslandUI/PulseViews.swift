import AppKit
import IslandCore
import SwiftUI

extension Color {
    init(_ tint: ActivityTint) { self.init(.sRGB, red: tint.red, green: tint.green, blue: tint.blue) }
}

// MARK: - Level HUD (volume, brightness, keyboard)

enum LevelHUDView {
    static func percent(_ v: Double) -> Int { Int((min(1, max(0, v)) * 100).rounded()) }
}

/// The level HUD as Alcove draws it: the island widens at notch height. Left ear: glyph and a short
/// label; right ear: a short bar. No number: the bar is the value (VoiceOver still reads it).
struct LevelEarsView: View {
    let level: LevelState
    let tint: ActivityTint?
    /// Width of the camera housing between the ears (0 on a notchless pill).
    let cameraWidth: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: level.symbol)
                    .font(IslandTokens.Glyph.hud)
                    .foregroundStyle(level.muted ? IslandTokens.Color.secondary : IslandTokens.Color.primary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 20, alignment: .leading)
                Text(level.shortTitle)
                    .font(IslandTokens.Font.compact)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, IslandTokens.Space.l)

            Color.clear.frame(width: cameraWidth)

            LevelBar(value: level.value, dimmed: level.muted, tint: tint)
                .frame(height: 5)
                .padding(.horizontal, IslandTokens.Space.l)
                .frame(maxWidth: .infinity)
        }
        .animation(.linear(duration: 0.08), value: level.value)
        .animation(.easeOut(duration: 0.12), value: level.muted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(level.title)
        .accessibilityValue(level.muted ? "Muted" : "\(LevelHUDView.percent(level.value)) percent")
    }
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
            NowPlayingBars(playing: activity.media?.isPlaying ?? false, color: activity.tint.map(NSColor.init) ?? NSColor(white: 1, alpha: 0.6))
                .frame(width: 19, height: 16)
        }
        .padding(.horizontal, IslandTokens.Space.l)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Now playing: \(activity.title)\(activity.subtitle.map { ", \($0)" } ?? "")")
    }
}

/// Expanded Now Playing, laid out like Alcove's player (docs/design/alcove-reference.md):
/// art · title over artist · live bars, then the scrubber, then five controls across the width.
struct MediaCard: View {
    let activity: Activity
    let onAction: (MediaAction) -> Void
    static let artSize: CGFloat = 56

    var body: some View {
        let media = activity.media ?? MediaState(isPlaying: false)
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: IslandTokens.Space.m) {
                ArtworkView(artwork: activity.artwork, symbol: activity.symbol, size: Self.artSize, radius: 12, tint: activity.tint)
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
                }
                Spacer(minLength: IslandTokens.Space.s)
                // Grey like Alcove's: the art is the colour in this panel. Static colour, not a dynamic
                // NSColor, so it can't resolve against a Light-mode appearance.
                NowPlayingBars(playing: media.isPlaying, color: NSColor(white: 1, alpha: 0.6))
                    .frame(width: 19, height: 16)
                    .padding(.top, 6)
                    .frame(maxHeight: Self.artSize, alignment: .top)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: IslandTokens.Space.s)
            Scrubber(media: media, onSeek: { onAction(.seek($0)) })
            Transport(isPlaying: media.isPlaying, enabled: media.canControl, bundleID: media.bundleID, onAction: onAction)
        }
        .frame(maxWidth: .infinity)
    }
}

extension NSColor {
    convenience init(_ tint: ActivityTint) { self.init(srgbRed: tint.red, green: tint.green, blue: tint.blue, alpha: 1) }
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
            appButton(url: url, icon: icon)
        } else {
            // Keep the slot so play/pause stays centred: a quiet glyph instead of a hole.
            Image(systemName: "music.note")
                .font(IslandTokens.Glyph.small)
                .foregroundStyle(IslandTokens.Color.tertiary)
                .frame(width: 36, height: 32)
                .accessibilityHidden(true)
        }
    }

    private func appButton(url: URL, icon: NSImage) -> some View {
            Button {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            } label: {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 18, height: 18)
                    .frame(width: 36, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel("Open \(FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))")
    }
}

/// Elapsed · bar · remaining. Ticks once a second while the panel is open. No glide between ticks:
/// a SwiftUI animation runs in the app at 120 Hz and cost 60+ dropped frames per 15 s of morphing
/// (measured, ADR 0005). Drag or click to seek; the bar holds the new position
/// until the player confirms it. Live streams (no duration) show LIVE instead of a bar.
struct Scrubber: View {
    let media: MediaState
    let onSeek: (TimeInterval) -> Void
    @State private var dragFraction: Double?
    @State private var pendingSeek: (fraction: Double, at: Date)?
    @State private var hovering = false

    private var duration: TimeInterval { media.duration ?? 0 }
    private var seekable: Bool { duration > 0 && media.canControl }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let position = media.position(at: media.isPlaying ? ctx.date : media.elapsedAt)
            let pending = pendingSeek.flatMap { Date.now.timeIntervalSince($0.at) < 1.2 ? $0.fraction : nil }
            let fraction = dragFraction ?? pending ?? (duration > 0 ? (position ?? 0) / duration : 0)
            let shown = duration > 0 ? fraction * duration : (position ?? 0)
            // Both time slots are sized by the same template, so the bar is centred and hours fit.
            let template = max(duration, shown) >= 3600 ? "0:00:00" : "00:00"
            HStack(spacing: IslandTokens.Space.s) {
                if duration > 0 || position != nil {
                    timeSlot(Self.format(shown), template: template, alignment: .leading)
                }
                if duration > 0 {
                    GeometryReader { geo in
                        // Light grey fill like Alcove's: the scrubber is chrome, the art carries the colour.
                        LevelBar(value: fraction, tint: IslandTokens.scrubFill)
                            .frame(height: hovering || dragFraction != nil ? 7 : 5)
                            .frame(maxHeight: .infinity)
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
                    timeSlot("\u{2212}" + Self.format(max(0, duration - shown)), template: "\u{2212}" + template, alignment: .trailing)
                } else {
                    // A live stream: a static track and a red LIVE tag, not an empty row.
                    Capsule().fill(IslandTokens.Color.tertiary).frame(height: 5)
                    Text("LIVE")
                        .font(IslandTokens.Font.caption.weight(.semibold))
                        .tracking(0.6)
                        .foregroundStyle(Color(ActivityTint.red))
                }
            }
            .frame(height: IslandTokens.hitTarget)
            .font(IslandTokens.Font.caption.monospacedDigit())
            .foregroundStyle(media.canControl ? IslandTokens.Color.secondary : IslandTokens.Color.tertiary)
            .animation(.easeOut(duration: 0.12), value: hovering)
            .onChange(of: media.elapsedAt) { pendingSeek = nil }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Playback position")
            .accessibilityValue(duration > 0 ? "\(Self.spoken(position ?? 0)) of \(Self.spoken(duration))" : "Live")
            .accessibilityAdjustableAction { dir in
                guard seekable else { return }
                let step: TimeInterval = dir == .increment ? 10 : -10
                onSeek(min(max(0, (position ?? 0) + step), duration))
            }
        }
    }

    private func timeSlot(_ text: String, template: String, alignment: Alignment) -> some View {
        Text(template).hidden().overlay(alignment: alignment) { Text(text) }
    }

    static func spoken(_ t: TimeInterval) -> String {
        Duration.seconds(max(0, t.rounded())).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }

    static func format(_ t: TimeInterval) -> String {
        guard t.isFinite, t >= 0 else { return "0:00" }
        let s = Int(t.rounded(.down))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Five controls spread across the panel: source app · previous · play/pause · next · output device.
/// The hovered control gets a dark rounded backdrop (RowButtonStyle).
struct Transport: View {
    let isPlaying: Bool
    let enabled: Bool
    let bundleID: String?
    let onAction: (MediaAction) -> Void

    var body: some View {
        HStack(spacing: 0) {
            SourceAppIcon(bundleID: bundleID)
                .frame(width: 36)
            Spacer(minLength: 0)
            control("backward.fill", font: IslandTokens.Glyph.transportSkip, label: "Previous track") { onAction(.previous) }
                .disabled(!enabled)
            Spacer(minLength: 0)
            control(isPlaying ? "pause.fill" : "play.fill", font: IslandTokens.Glyph.transportPlay, label: isPlaying ? "Pause" : "Play", width: 46) { onAction(.toggle) }
                .disabled(!enabled)
            Spacer(minLength: 0)
            control("forward.fill", font: IslandTokens.Glyph.transportSkip, label: "Next track") { onAction(.next) }
                .disabled(!enabled)
            Spacer(minLength: 0)
            control("airplayaudio", font: IslandTokens.Glyph.transportSkip, label: "Choose audio output", dimmed: true) { onAction(.showOutputs) }
        }
    }

    private func control(_ symbol: String, font: Font, label: String, width: CGFloat = 36, dimmed: Bool = false,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(font)
                .foregroundStyle(dimmed ? IslandTokens.Color.secondary : IslandTokens.Color.primary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: width, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityLabel(label)
    }
}
