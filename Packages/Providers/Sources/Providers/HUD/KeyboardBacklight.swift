import Foundation
import Platform

/// Keyboard backlight through CoreBrightness's `KeyboardBrightnessClient` (private, kill switch
/// `Zenith.disable.keyboard`). Every selector is checked before it's called.
@MainActor
public final class KeyboardBacklight {
    private typealias GetFn = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias SetFn = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool

    private let framework: PrivateFramework
    private let client: NSObject
    private let keyboardID: UInt64
    private let getter: GetFn
    private let setter: SetFn
    private let getSel = NSSelectorFromString("brightnessForKeyboard:")
    private let setSel = NSSelectorFromString("setBrightness:forKeyboard:")

    public init?() {
        guard !KillSwitch.isDisabled("keyboard"),
              let fw = PrivateFramework(path: "/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness"),
              let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { return nil }
        let c = cls.init()
        let idsSel = NSSelectorFromString("copyKeyboardBacklightIDs")
        guard c.responds(to: idsSel), c.responds(to: getSel), c.responds(to: setSel),
              let ids = c.perform(idsSel)?.takeRetainedValue() as? [NSNumber], let first = ids.first,
              let g = c.method(for: getSel), let s = c.method(for: setSel) else { return nil }
        framework = fw
        client = c
        keyboardID = first.uint64Value
        getter = unsafeBitCast(g, to: GetFn.self)
        setter = unsafeBitCast(s, to: SetFn.self)
    }

    public var brightness: Double {
        get { Double(getter(client, getSel, keyboardID)) }
        set { _ = setter(client, setSel, Float(min(1, max(0, newValue))), keyboardID) }
    }
}
