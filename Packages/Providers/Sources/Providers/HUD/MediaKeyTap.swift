import AppKit
import ApplicationServices
import os

/// Intercepts the volume, brightness and keyboard-light keys so the macOS HUD never appears
/// (PLAN.md §3.2). Needs Accessibility. The handler decides per key whether to consume it; anything
/// it doesn't handle goes on to macOS untouched. If Zenith quits or crashes the tap dies with it,
/// so the system behaviour comes back on its own.
@MainActor
public final class MediaKeyTap {
    /// Return true to consume the event.
    public typealias Handler = @MainActor (MediaKey, NSEvent.ModifierFlags) -> Bool

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private let handler: Handler
    private let log = Logger(subsystem: "dev.debz.zenith", category: "hud")

    public init(handler: @escaping Handler) { self.handler = handler }

    public static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Shows macOS's own "allow Accessibility" prompt (only when the user turns the feature on).
    public static func requestTrust() {
        let key = "AXTrustedCheckOptionPrompt" // kAXTrustedCheckOptionPrompt, as a literal for Swift 6
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    public var isRunning: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    @discardableResult
    public func start() -> Bool {
        guard tap == nil else { return true }
        guard Self.isTrusted else { return false }
        let mask = CGEventMask(1 << 14) // NX_SYSDEFINED
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: mediaKeyCallback, userInfo: refcon) else {
            log.error("Media key tap could not be created")
            return false
        }
        let src = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        tap = port
        source = src
        return true
    }

    public func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    /// Returns true to consume the event.
    fileprivate func shouldConsume(type: CGEventType, key: MediaKey?, modifiers: UInt) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // The system turns slow taps off; turn it back on (the callback stays trivial).
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard let key else { return false }
        return handler(key, NSEvent.ModifierFlags(rawValue: modifiers).intersection(.deviceIndependentFlagsMask))
    }
}

private func mediaKeyCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<MediaKeyTap>.fromOpaque(refcon).takeUnretainedValue()
    var key: MediaKey?
    var modifiers: UInt = 0
    if type.rawValue == 14, let ns = NSEvent(cgEvent: event) {
        key = MediaKey(subtype: ns.subtype.rawValue, data1: ns.data1)
        modifiers = ns.modifierFlags.rawValue
    }
    // The run-loop source is on the main run loop, so this is the main thread.
    let consume = MainActor.assumeIsolated { tap.shouldConsume(type: type, key: key, modifiers: modifiers) }
    return consume ? nil : Unmanaged.passUnretained(event)
}
