import Foundation
import IOKit.ps
import IslandCore

/// The idle activity (Settings › Appearance): battery, clock or date in the closed island while
/// nothing else is live. The arbiter keeps it below every real activity.
///
/// Cost: battery listens for power-source changes (no polling); the clock wakes once a minute,
/// the date once a day. Nothing while off.
@MainActor
public final class IdleActivityProvider {
    private weak var sink: ActivitySink?
    private var kind: IdleActivity = .off
    private var task: Task<Void, Never>?
    private var source: CFRunLoopSource?

    public init(sink: ActivitySink) { self.sink = sink }

    public func set(_ kind: IdleActivity) {
        guard kind != self.kind else { return }
        stop()
        self.kind = kind
        switch kind {
        case .off: return
        case .battery: listenToPower()
        case .clock, .date: break
        }
        update()
    }

    public func stop() {
        task?.cancel()
        task = nil
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode) }
        source = nil
        kind = .off
        sink?.end(IdleActivity.activityID)
    }

    private func listenToPower() {
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        guard let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let me = Unmanaged<IdleActivityProvider>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { me.update() }
        }, ctx)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
        source = src
    }

    private func update() {
        let now = Date()
        switch kind {
        case .off:
            return
        case .battery:
            // Desktops have no battery: nothing to show.
            guard let b = BatteryProvider.read() else { sink?.end(IdleActivity.activityID); return }
            let charging = b.isCharging || (b.isPluggedIn && !b.isCharged)
            sink?.upsert(Activity(id: IdleActivity.activityID, priority: .idle, title: "Battery",
                                  subtitle: charging ? "Charging" : (b.isPluggedIn ? "On power" : nil),
                                  symbol: charging ? "battery.100percent.bolt" : BatteryProvider.symbol(b.percent),
                                  trailingText: "\(b.percent)%", progress: Double(b.percent) / 100,
                                  tint: charging ? .green : (b.percent <= 20 ? .red : nil)))
        case .clock:
            sink?.upsert(Activity(id: IdleActivity.activityID, priority: .idle, title: "Time",
                                  symbol: "clock", trailingText: now.formatted(date: .omitted, time: .shortened)
                                      .replacingOccurrences(of: " AM", with: "").replacingOccurrences(of: " PM", with: "")))
        case .date:
            sink?.upsert(Activity(id: IdleActivity.activityID, priority: .idle, title: "Today",
                                  symbol: "calendar", trailingText: now.formatted(.dateTime.weekday(.abbreviated).day())))
        }
        guard let wait = IdleActivity.nextChange(for: kind, from: now) else { return }
        task?.cancel()
        task = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(wait + 0.05))
            guard !Task.isCancelled else { return }
            self?.update()
        }
    }
}
