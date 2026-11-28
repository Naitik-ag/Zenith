import CoreGraphics
import Foundation
import Platform

/// Built-in display brightness through DisplayServices (private, `dlopen`ed, kill switch
/// `Zenith.disable.brightness`). External displays are left to macOS (DDC is a later feature).
@MainActor
public final class DisplayBrightness {
    private typealias Get = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (UInt32, Float) -> Int32
    private typealias Can = @convention(c) (UInt32) -> Bool

    private let framework: PrivateFramework
    private let get: Get
    private let set: Set
    private let can: Can?
    private var ramp: DispatchSourceTimer?

    public init?() {
        guard !KillSwitch.isDisabled("brightness"),
              let fw = PrivateFramework(path: "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"),
              let g = fw.function("DisplayServicesGetBrightness", as: Get.self),
              let s = fw.function("DisplayServicesSetBrightness", as: Set.self) else { return nil }
        framework = fw
        get = g
        set = s
        can = fw.function("DisplayServicesCanChangeBrightness", as: Can.self)
    }

    /// The built-in panel, if it's online and awake (closed lid → nil, and macOS handles the keys).
    public var builtInDisplay: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var n: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &n) == .success else { return nil }
        let id = ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 }
        guard let id, can?(id) ?? true else { return nil }
        return id
    }

    public func brightness(of id: CGDirectDisplayID) -> Double? {
        var b: Float = 0
        return get(id, &b) == 0 ? Double(b) : nil
    }

    /// Fades to `value` over ~100 ms (the system's own keys fade too). The timer exists only
    /// for the length of the fade.
    public func setBrightness(_ value: Double, of id: CGDirectDisplayID) {
        let target = Float(min(1, max(0, value)))
        let from = Float(brightness(of: id) ?? Double(target))
        ramp?.cancel()
        let steps = 12
        var i = 0
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now(), repeating: .milliseconds(8), leeway: .milliseconds(2))
        t.setEventHandler { [weak self, set] in
            i += 1
            let f = Float(i) / Float(steps)
            let eased = 1 - (1 - f) * (1 - f)
            _ = set(id, from + (target - from) * eased)
            if i >= steps { MainActor.assumeIsolated { self?.ramp?.cancel(); self?.ramp = nil } }
        }
        ramp = t
        t.resume()
    }
}
