import Foundation

/// The media keys on a Mac keyboard, decoded from an `NX_SYSDEFINED` event (subtype 8, aux control
/// buttons). Pure, so the bit-twiddling is unit-tested.
public struct MediaKey: Sendable, Equatable {
    public enum Code: Int, Sendable {
        case soundUp = 0, soundDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7
        case illuminationUp = 21, illuminationDown = 22, illuminationToggle = 23
    }

    public var code: Code
    public var isDown: Bool
    public var isRepeat: Bool

    /// `data1` layout: key code in bits 16–31, key state (0xA down, 0xB up) in bits 8–15, repeat in bit 0.
    public init?(subtype: Int16, data1: Int) {
        guard subtype == 8 else { return nil }
        guard let code = Code(rawValue: (data1 & 0xFFFF_0000) >> 16) else { return nil }
        let flags = data1 & 0xFFFF
        let state = (flags & 0xFF00) >> 8
        guard state == 0xA || state == 0xB else { return nil }
        self.code = code
        self.isDown = state == 0xA
        self.isRepeat = flags & 0x1 == 1
    }
}

/// Stepping rules that match macOS: 16 steps per key press, 64 with ⌥⇧ held.
public enum LevelMath {
    public static let coarse = 1.0 / 16
    public static let fine = 1.0 / 64

    /// Snaps to the step grid, so values set elsewhere (a slider) re-align on the first press.
    public static func step(_ value: Double, up: Bool, fine: Bool) -> Double {
        let s = fine ? Self.fine : coarse
        let snapped = (value / s).rounded()
        let target = up ? snapped + 1 : snapped - 1
        return min(1, max(0, (target * s * 10_000).rounded() / 10_000))
    }

    /// The value macOS would show as segments filled (0…16), for VoiceOver and the percentage.
    public static func percent(_ value: Double) -> Int { Int((min(1, max(0, value)) * 100).rounded()) }
}
