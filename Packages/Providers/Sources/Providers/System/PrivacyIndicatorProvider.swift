import CoreAudio
import CoreMediaIO
import Foundation
import IslandCore

/// "Camera / microphone in use" (PLAN.md §3.2), from CoreMediaIO and CoreAudio's
/// `…DeviceIsRunningSomewhere` listeners. No permission: it only asks whether a device is busy,
/// never for its data. The island never draws over macOS's own privacy dot; this is an ambient
/// activity in the ears.
@MainActor
public final class PrivacyIndicatorProvider {
    public static let activityID = "privacy.inuse"
    private weak var sink: ActivitySink?
    private var running = false
    private var cameraIDs: [CMIOObjectID] = []
    private var micIDs: [AudioObjectID] = []
    private var cameraBlocks: [(CMIOObjectID, CMIOObjectPropertyListenerBlock)] = []
    private var micBlocks: [(AudioObjectID, AudioObjectPropertyListenerBlock)] = []
    private var deviceListBlock: AudioObjectPropertyListenerBlock?
    private var cameraListBlock: CMIOObjectPropertyListenerBlock?
    private var lastState: (camera: Bool, mic: Bool) = (false, false)

    public init(sink: ActivitySink) { self.sink = sink }

    public func start() {
        guard !running else { return }
        running = true
        watchDeviceLists()
        rewatch()
    }

    public func stop() {
        guard running else { return }
        running = false
        unwatchDevices()
        if let b = deviceListBlock {
            var a = Self.audioAddress(kAudioHardwarePropertyDevices, scope: kAudioObjectPropertyScopeGlobal)
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main, b)
        }
        if let b = cameraListBlock {
            var a = Self.cmioAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
            CMIOObjectRemovePropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &a, .main, b)
        }
        deviceListBlock = nil
        cameraListBlock = nil
        sink?.end(Self.activityID)
        lastState = (false, false)
    }

    // MARK: - Devices

    private static func audioAddress(_ s: AudioObjectPropertySelector, scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func cmioAddress(_ s: CMIOObjectPropertySelector) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: s, mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                  mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }

    private func watchDeviceLists() {
        let audioBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in MainActor.assumeIsolated { self?.rewatch() } }
        var a = Self.audioAddress(kAudioHardwarePropertyDevices, scope: kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main, audioBlock)
        deviceListBlock = audioBlock
        let camBlock: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in MainActor.assumeIsolated { self?.rewatch() } }
        var c = Self.cmioAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
        CMIOObjectAddPropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &c, .main, camBlock)
        cameraListBlock = camBlock
    }

    private func rewatch() {
        guard running else { return }
        unwatchDevices()
        cameraIDs = Self.cameras()
        micIDs = Self.microphones()
        for id in cameraIDs {
            let b: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in MainActor.assumeIsolated { self?.update() } }
            var a = Self.cmioAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
            if CMIOObjectAddPropertyListenerBlock(id, &a, .main, b) == 0 { cameraBlocks.append((id, b)) }
        }
        for id in micIDs {
            let b: AudioObjectPropertyListenerBlock = { [weak self] _, _ in MainActor.assumeIsolated { self?.update() } }
            var a = Self.audioAddress(kAudioDevicePropertyDeviceIsRunningSomewhere, scope: kAudioObjectPropertyScopeGlobal)
            if AudioObjectAddPropertyListenerBlock(id, &a, .main, b) == noErr { micBlocks.append((id, b)) }
        }
        update()
    }

    private func unwatchDevices() {
        for (id, b) in cameraBlocks {
            var a = Self.cmioAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
            CMIOObjectRemovePropertyListenerBlock(id, &a, .main, b)
        }
        for (id, b) in micBlocks {
            var a = Self.audioAddress(kAudioDevicePropertyDeviceIsRunningSomewhere, scope: kAudioObjectPropertyScopeGlobal)
            AudioObjectRemovePropertyListenerBlock(id, &a, .main, b)
        }
        cameraBlocks.removeAll()
        micBlocks.removeAll()
    }

    public static func cameras() -> [CMIOObjectID] {
        var a = cmioAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &a, 0, nil, &size) == 0, size > 0 else { return [] }
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &a, 0, nil, size, &used, &ids) == 0 else { return [] }
        return ids
    }

    public static func microphones() -> [AudioObjectID] {
        var a = audioAddress(kAudioHardwarePropertyDevices, scope: kAudioObjectPropertyScopeGlobal)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.filter { id in
            var s = audioAddress(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
            var n: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &s, 0, nil, &n) == noErr, n > 0 else { return false }
            // Skip aggregate/virtual devices that mirror real ones (they'd double-count).
            var t = audioAddress(kAudioDevicePropertyTransportType, scope: kAudioObjectPropertyScopeGlobal)
            var transport: UInt32 = 0
            var ts = UInt32(MemoryLayout<UInt32>.size)
            AudioObjectGetPropertyData(id, &t, 0, nil, &ts, &transport)
            return transport != kAudioDeviceTransportTypeAggregate && transport != kAudioDeviceTransportTypeVirtual
        }
    }

    public static func isRunning(camera id: CMIOObjectID) -> Bool {
        var a = cmioAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
        var v: UInt32 = 0
        var used: UInt32 = 0
        return CMIOObjectGetPropertyData(id, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &v) == 0 && v != 0
    }

    public static func isRunning(mic id: AudioObjectID) -> Bool {
        var a = audioAddress(kAudioDevicePropertyDeviceIsRunningSomewhere, scope: kAudioObjectPropertyScopeGlobal)
        var v: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr && v != 0
    }

    private func update() {
        guard running, let sink else { return }
        let camera = cameraIDs.contains(where: Self.isRunning(camera:))
        let mic = micIDs.contains(where: Self.isRunning(mic:))
        guard camera != lastState.camera || mic != lastState.mic else { return }
        lastState = (camera, mic)
        guard camera || mic else { sink.end(Self.activityID); return }
        let title = camera && mic ? "Camera and Microphone" : camera ? "Camera" : "Microphone"
        // Same colours as macOS's indicators: green for camera, orange for microphone.
        sink.upsert(Activity(id: Self.activityID, priority: .ambient, title: "\(title) in Use",
                             subtitle: "Shown by macOS's privacy indicator too", symbol: camera ? "video.fill" : "mic.fill",
                             trailingSymbol: camera && mic ? "mic.fill" : nil, tint: camera ? .green : .orange))
    }
}
