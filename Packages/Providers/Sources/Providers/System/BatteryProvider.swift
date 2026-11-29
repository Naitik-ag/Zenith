import AppKit
import Foundation
import IOKit.ps
import IslandCore

/// One reading of the internal battery.
public struct BatterySnapshot: Sendable, Equatable {
    public var percent: Int
    public var isPluggedIn: Bool
    public var isCharging: Bool
    public var isCharged: Bool
    public var lowPowerMode: Bool

    public init(percent: Int, isPluggedIn: Bool, isCharging: Bool, isCharged: Bool, lowPowerMode: Bool = false) {
        self.percent = percent
        self.isPluggedIn = isPluggedIn
        self.isCharging = isCharging
        self.isCharged = isCharged
        self.lowPowerMode = lowPowerMode
    }
}

/// What the island should say about a battery change. Pure, so every rule is unit-tested.
public enum BatteryEvent: Sendable, Equatable {
    case pluggedIn(BatterySnapshot)
    case unplugged(BatterySnapshot)
    case fullyCharged(BatterySnapshot)
    case low(BatterySnapshot)
    /// ≤ 5% on battery: a critical activity that stays until you plug in.
    case critical(BatterySnapshot)
    case criticalResolved
    case lowPowerMode(Bool)

    public static let criticalThreshold = 5

    /// `lowThreshold` is the user's "warn at" level (Settings); 10% always warns too.
    public static func events(from old: BatterySnapshot?, to new: BatterySnapshot, lowThreshold: Int = 20) -> [BatteryEvent] {
        let lowThresholds = Set([lowThreshold, 10]).filter { $0 > criticalThreshold }
        guard let old else {
            // First reading: only a critical level is worth saying anything about.
            return !new.isPluggedIn && new.percent <= criticalThreshold ? [.critical(new)] : []
        }
        var out: [BatteryEvent] = []
        if !old.isPluggedIn, new.isPluggedIn {
            out.append(.pluggedIn(new))
            if old.percent <= criticalThreshold { out.append(.criticalResolved) }
        } else if old.isPluggedIn, !new.isPluggedIn {
            out.append(.unplugged(new))
        }
        if new.isPluggedIn, new.isCharged, !old.isCharged, old.isPluggedIn { out.append(.fullyCharged(new)) }
        if !new.isPluggedIn {
            if new.percent <= criticalThreshold, old.percent > criticalThreshold || old.isPluggedIn {
                out.append(.critical(new))
            } else if lowThresholds.contains(where: { new.percent <= $0 && old.percent > $0 }) {
                out.append(.low(new))
            }
        }
        if old.lowPowerMode != new.lowPowerMode { out.append(.lowPowerMode(new.lowPowerMode)) }
        return out
    }
}

/// Battery and power-source changes through `IOPSNotificationCreateRunLoopSource` (event-driven,
/// no permission). Macs without a battery never show anything.
@MainActor
public final class BatteryProvider {
    public static let criticalID = "battery.critical"
    private weak var sink: ActivitySink?
    private var source: CFRunLoopSource?
    private var lowPowerObserver: NSObjectProtocol?
    private var last: BatterySnapshot?

    /// Warn when the battery drops to this percentage (Settings › Live Activities › Battery).
    public var lowThreshold: () -> Int = { 20 }
    /// Play a short sound on plug-in and low battery.
    public var playsSounds: () -> Bool = { false }

    public init(sink: ActivitySink) { self.sink = sink }

    public func start() {
        guard source == nil else { return }
        last = nil
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        guard let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let me = Unmanaged<BatteryProvider>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { me.refresh() }
        }, ctx)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
        source = src
        lowPowerObserver = NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    public func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode) }
        source = nil
        if let lowPowerObserver { NotificationCenter.default.removeObserver(lowPowerObserver) }
        lowPowerObserver = nil
        sink?.end(Self.criticalID)
    }

    public static func read() -> BatterySnapshot? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                  let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            return BatterySnapshot(
                percent: Int((Double(cur) / Double(max) * 100).rounded()),
                isPluggedIn: (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue,
                isCharging: d[kIOPSIsChargingKey] as? Bool ?? false,
                isCharged: d[kIOPSIsChargedKey] as? Bool ?? false,
                lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled
            )
        }
        return nil
    }

    private func refresh() {
        guard let snap = Self.read(), let sink else { return }
        let events = BatteryEvent.events(from: last, to: snap, lowThreshold: lowThreshold())
        last = snap
        for e in events { present(e, sink: sink) }
    }

    private func present(_ e: BatteryEvent, sink: ActivitySink) {
        if playsSounds() {
            switch e {
            case .pluggedIn: NSSound(named: "Pop")?.play()
            case .low, .critical: NSSound(named: "Funk")?.play()
            default: break
            }
        }
        switch e {
        case .pluggedIn(let s):
            sink.peek(Activity(id: "battery.power", priority: .hud, title: s.isCharging ? "Charging" : "Plugged In",
                               subtitle: "\(s.percent)%", symbol: "battery.100percent.bolt", progress: Double(s.percent) / 100,
                               tint: .green), duration: .milliseconds(2200))
        case .unplugged(let s):
            sink.peek(Activity(id: "battery.power", priority: .hud, title: "On Battery", subtitle: "\(s.percent)%",
                               symbol: Self.symbol(s.percent), progress: Double(s.percent) / 100,
                               tint: s.percent <= lowThreshold() ? .red : nil), duration: .milliseconds(1800))
        case .fullyCharged(let s):
            sink.peek(Activity(id: "battery.power", priority: .hud, title: "Fully Charged", subtitle: "\(s.percent)%",
                               symbol: "battery.100percent", progress: 1, tint: .green), duration: .milliseconds(2200))
        case .low(let s):
            sink.peek(Activity(id: "battery.low", priority: .hud, title: "Low Battery", subtitle: "\(s.percent)%",
                               symbol: Self.symbol(s.percent), progress: Double(s.percent) / 100,
                               tint: s.percent <= 10 ? .red : .yellow), duration: .milliseconds(2500))
        case .critical(let s):
            sink.upsert(Activity(id: Self.criticalID, priority: .critical, title: "Battery at \(s.percent)%", subtitle: "Plug in soon",
                                 symbol: "battery.0percent", trailingText: "\(s.percent)%", progress: Double(s.percent) / 100, tint: .red))
        case .criticalResolved:
            sink.end(Self.criticalID)
        case .lowPowerMode(let on):
            sink.peek(Activity(id: "battery.lowpower", priority: .hud, title: on ? "Low Power Mode On" : "Low Power Mode Off",
                               symbol: "leaf.fill", tint: on ? .yellow : nil), duration: .milliseconds(1800))
        }
    }

    static func symbol(_ percent: Int) -> String {
        switch percent {
        case ..<13: "battery.0percent"
        case ..<38: "battery.25percent"
        case ..<63: "battery.50percent"
        case ..<88: "battery.75percent"
        default: "battery.100percent"
        }
    }
}
