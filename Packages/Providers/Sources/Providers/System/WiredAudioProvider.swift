import CoreAudio
import Foundation
import IslandCore

/// Wired earphones (USB-C IEMs, DACs, the headphone jack) plugging in and out. Bluetooth has its
/// own provider; this covers what Bluetooth can't see.
///
/// Cost: two CoreAudio property listeners (the device list, and the built-in output's data
/// source for the jack). Nothing runs until something is plugged in. No permission.
@MainActor
public final class WiredAudioProvider {
    private weak var sink: ActivitySink?
    private var known: [AudioDeviceID: String] = [:]
    private var listening = false
    private var builtIn: AudioDeviceID?
    private var jackPlugged = false
    private var devicesBlock: AudioObjectPropertyListenerBlock?
    private var jackBlock: AudioObjectPropertyListenerBlock?

    public init(sink: ActivitySink) { self.sink = sink }

    private static var devicesAddress = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                                     mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    private static var sourceAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDataSource,
                                                                    mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    public func start() {
        guard !listening else { return }
        listening = true
        known = Self.wiredOutputs()
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.devicesChanged() }
        }
        devicesBlock = block
        var a = Self.devicesAddress
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main, block)
        attachJack()
    }

    public func stop() {
        guard listening else { return }
        listening = false
        var a = Self.devicesAddress
        if let devicesBlock { AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main, devicesBlock) }
        devicesBlock = nil
        if let builtIn, let jackBlock {
            var s = Self.sourceAddress
            AudioObjectRemovePropertyListenerBlock(builtIn, &s, .main, jackBlock)
        }
        jackBlock = nil
        builtIn = nil
    }

    /// USB (and Thunderbolt/PCI) outputs, by id. HDMI/DisplayPort displays and the built-in
    /// speakers aren't "plugged in" the way earphones are.
    private static func wiredOutputs() -> [AudioDeviceID: String] {
        var out: [AudioDeviceID: String] = [:]
        for d in AudioOutputs.devices() where d.transport == kAudioDeviceTransportTypeUSB || d.transport == kAudioDeviceTransportTypeThunderbolt {
            out[d.id] = d.name
        }
        return out
    }

    private func devicesChanged() {
        let now = Self.wiredOutputs()
        for (id, name) in now where known[id] == nil { announce(name, connected: true, key: "\(id)") }
        for (id, name) in known where now[id] == nil { announce(name, connected: false, key: "\(id)") }
        known = now
    }

    // MARK: - The headphone jack (built-in output's data source flips to "hdpn")

    private func attachJack() {
        guard let d = AudioOutputs.devices().first(where: { $0.transport == kAudioDeviceTransportTypeBuiltIn })?.id else { return }
        var s = Self.sourceAddress
        guard AudioObjectHasProperty(d, &s) else { return }
        builtIn = d
        jackPlugged = Self.dataSource(d) == Self.headphones
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.jackChanged() }
        }
        jackBlock = block
        AudioObjectAddPropertyListenerBlock(d, &s, .main, block)
    }

    private static let headphones: UInt32 = 0x6864_706E // 'hdpn'

    private static func dataSource(_ d: AudioDeviceID) -> UInt32? {
        var s = sourceAddress
        var v: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(d, &s, 0, nil, &size, &v) == noErr ? v : nil
    }

    private func jackChanged() {
        guard let builtIn else { return }
        let plugged = Self.dataSource(builtIn) == Self.headphones
        guard plugged != jackPlugged else { return }
        jackPlugged = plugged
        announce("Headphones", connected: plugged, key: "jack")
    }

    private func announce(_ name: String, connected: Bool, key: String) {
        sink?.peek(Activity(id: DeviceArt.idPrefix + "wired.\(key)", priority: .hud, title: DeviceArt.wiredTitle(name),
                            subtitle: connected ? "Connected" : "Disconnected",
                            symbol: DeviceArt.symbol(.wiredEarphones), tint: connected ? .green : nil),
                   duration: .milliseconds(connected ? 2200 : 1600))
    }
}
