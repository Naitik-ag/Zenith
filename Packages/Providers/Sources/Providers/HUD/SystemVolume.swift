import AudioToolbox
import CoreAudio
import Foundation

/// The default output device's volume and mute, through CoreAudio (public API, no permission).
/// Queried on each key press; nothing is cached, so device switches (AirPods, HDMI) just work.
@MainActor
public struct SystemVolume {
    public init() {}

    public var device: AudioDeviceID? {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let err = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return err == noErr && id != kAudioObjectUnknown ? id : nil
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    /// False for outputs macOS can't set a level on (HDMI/DisplayPort without volume control).
    public var canSetVolume: Bool {
        guard let d = device else { return false }
        var addr = Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        guard AudioObjectHasProperty(d, &addr) else { return false }
        var settable: DarwinBoolean = false
        return AudioObjectIsPropertySettable(d, &addr, &settable) == noErr && settable.boolValue
    }

    public var volume: Double? {
        get {
            guard let d = device else { return nil }
            var v = Float32(0)
            var size = UInt32(MemoryLayout<Float32>.size)
            var addr = Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
            return AudioObjectGetPropertyData(d, &addr, 0, nil, &size, &v) == noErr ? Double(v) : nil
        }
        nonmutating set {
            guard let d = device, let newValue else { return }
            var v = Float32(min(1, max(0, newValue)))
            var addr = Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
            AudioObjectSetPropertyData(d, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
        }
    }

    public var isMuted: Bool {
        get {
            guard let d = device else { return false }
            var m = UInt32(0)
            var size = UInt32(MemoryLayout<UInt32>.size)
            var addr = Self.address(kAudioDevicePropertyMute)
            return AudioObjectGetPropertyData(d, &addr, 0, nil, &size, &m) == noErr && m != 0
        }
        nonmutating set {
            guard let d = device else { return }
            var m = UInt32(newValue ? 1 : 0)
            var addr = Self.address(kAudioDevicePropertyMute)
            guard AudioObjectHasProperty(d, &addr) else { return }
            AudioObjectSetPropertyData(d, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m)
        }
    }
}
