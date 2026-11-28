import Observation
import SwiftUI

/// Live numbers for the debug overlay (⌃⌥⌘P, debug builds). Sampled once a second, only while visible.
@MainActor
@Observable
public final class DebugMetrics {
    public var fps: Double = 0
    public var cpuPercent: Double = 0
    public var footprintMB: Double = 0
    public var wakeupsPerSecond: Double = 0
    public var state: String = ""
    public var providers: [String] = []

    public init() {}
}

public struct DebugOverlayView: View {
    let metrics: DebugMetrics

    public init(metrics: DebugMetrics) { self.metrics = metrics }

    public var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            row("FPS", String(format: "%.0f", metrics.fps))
            row("CPU", String(format: "%.1f%%", metrics.cpuPercent))
            row("Mem", String(format: "%.1f MB", metrics.footprintMB))
            row("Wake", String(format: "%.1f/s", metrics.wakeupsPerSecond))
            row("State", metrics.state)
            row("Prov", metrics.providers.isEmpty ? "none" : metrics.providers.joined(separator: ", "))
        }
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .foregroundStyle(.white)
        .padding(10)
        .background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .fixedSize()
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack(spacing: 8) {
            Text(k).foregroundStyle(.white.opacity(0.6)).frame(width: 38, alignment: .leading)
            Text(v)
        }
    }
}
