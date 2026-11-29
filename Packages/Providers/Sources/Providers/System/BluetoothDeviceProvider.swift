import Foundation
import IOBluetooth
import IslandCore

/// AirPods and other Bluetooth audio devices connecting and disconnecting, with battery levels
/// where the device reports them (PLAN.md §3.2). Asks for Bluetooth permission, so it starts only
/// once the user turns it on in Settings (§9).
@MainActor
public final class BluetoothDeviceProvider: NSObject {
    private weak var sink: ActivitySink?
    private var connectNote: IOBluetoothUserNotification?
    private var disconnectNotes: [String: IOBluetoothUserNotification] = [:]
    private var startedAt = Date.distantPast

    public init(sink: ActivitySink) { self.sink = sink }

    public func start() {
        guard connectNote == nil else { return }
        startedAt = .now
        connectNote = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
    }

    public func stop() {
        connectNote?.unregister()
        connectNote = nil
        disconnectNotes.values.forEach { $0.unregister() }
        disconnectNotes.removeAll()
    }

    // IOBluetooth posts these on CoreBluetooth's background queue (seen after wake, when AirPods
    // reconnect), not on main. They must stay nonisolated and hop to main before touching state:
    // running them as main-actor code trips Swift's isolation check and kills the app.
    @objc nonisolated private func connected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let device = Unchecked(device)
        DispatchQueue.main.async { self.handleConnect(device.value) }
    }

    @objc nonisolated private func disconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let note = Unchecked(note), device = Unchecked(device)
        DispatchQueue.main.async { self.handleDisconnect(note.value, device: device.value) }
    }

    private func handleConnect(_ device: IOBluetoothDevice) {
        guard connectNote != nil, Self.isAudio(device), let address = device.addressString else { return }
        disconnectNotes[address]?.unregister()
        disconnectNotes[address] = device.register(forDisconnectNotification: self, selector: #selector(disconnected(_:device:)))
        // Already-connected devices report in as soon as we register; don't greet them at launch.
        guard Date.now.timeIntervalSince(startedAt) > 3 else { return }
        // Battery levels arrive a moment after the connection.
        let box = Unchecked(device)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1500))
            self?.announce(box.value, connected: true)
        }
    }

    private func handleDisconnect(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        if let address = device.addressString { disconnectNotes[address] = nil }
        note.unregister()
        guard connectNote != nil else { return }
        announce(device, connected: false)
    }

    private func announce(_ device: IOBluetoothDevice, connected: Bool) {
        // "Debayan's AirPods Pro Max" → "AirPods Pro Max": the ears stay narrow and off the menu bar.
        let name = (device.name ?? "Headphones").replacing(/^.+?['’]s\s+/, with: "")
        let battery = Self.battery(of: device)
        let detail = connected ? (battery.text ?? "Connected") : "Disconnected"
        sink?.peek(Activity(id: DeviceArt.idPrefix + "bt.\(device.addressString ?? name)", priority: .hud, title: name, subtitle: detail,
                            symbol: DeviceArt.symbol(name: name), progress: connected ? battery.lowest.map { Double($0) / 100 } : nil,
                            tint: connected ? (battery.lowest.map { $0 <= 20 } == true ? .red : .green) : nil),
                   duration: .milliseconds(connected ? 2800 : 1600))
    }

    static func isAudio(_ d: IOBluetoothDevice) -> Bool {
        // Major class 0x04 = Audio/Video (headphones, speakers); name check catches odd reports.
        d.deviceClassMajor == 0x04 || (d.name ?? "").localizedCaseInsensitiveContains("airpods") || (d.name ?? "").localizedCaseInsensitiveContains("beats")
    }

    /// Battery through IOBluetooth's private per-bud properties; each is checked before use.
    static func battery(of d: IOBluetoothDevice) -> (text: String?, lowest: Int?) {
        func pct(_ key: String) -> Int? {
            guard d.responds(to: NSSelectorFromString(key)), let n = d.value(forKey: key) as? NSNumber, n.intValue > 0 else { return nil }
            return n.intValue
        }
        let left = pct("batteryPercentLeft"), right = pct("batteryPercentRight"), single = pct("batteryPercentSingle")
        return BatteryText.make(left: left, right: right, case: pct("batteryPercentCase"), single: single)
    }
}

/// Carries an IOBluetooth object (not Sendable) from its callback queue to main, where it is used.
private struct Unchecked<T>: @unchecked Sendable { let value: T; init(_ value: T) { self.value = value } }

/// "L 80% · R 78% · Case 40%" or "64%". Pure, tested.
public enum BatteryText {
    public static func make(left: Int?, right: Int?, case caseLevel: Int?, single: Int?) -> (text: String?, lowest: Int?) {
        if let single { return ("\(single)%", single) }
        if let l = left, let r = right, abs(l - r) <= 5 {
            let buds = "\(min(l, r))%"
            return (caseLevel.map { "\(buds) · Case \($0)%" } ?? buds, min(l, r))
        }
        var parts: [String] = []
        if let left { parts.append("L \(left)%") }
        if let right { parts.append("R \(right)%") }
        if let caseLevel { parts.append("Case \(caseLevel)%") }
        let lowest = [left, right].compactMap { $0 }.min()
        return (parts.isEmpty ? nil : parts.joined(separator: " · "), lowest)
    }
}
