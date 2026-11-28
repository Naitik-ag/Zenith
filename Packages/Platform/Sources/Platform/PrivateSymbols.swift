import Darwin
import Foundation
import os

/// Per-feature kill switches for anything built on private API (PLAN.md §6.1, §13).
///
/// A feature is off when the user (or a crash guard) sets `Zenith.disable.<feature>` to true:
/// `defaults write dev.debz.zenith Zenith.disable.skylight -bool YES`.
/// Features also disable themselves when their symbols are missing, instead of crashing.
public enum KillSwitch {
    public static func isDisabled(_ feature: String, defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: "Zenith.disable.\(feature)")
    }

    public static func disable(_ feature: String, reason: String, defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: "Zenith.disable.\(feature)")
        Logger(subsystem: "dev.debz.zenith", category: "platform").error("Disabled \(feature, privacy: .public): \(reason, privacy: .public)")
    }
}

/// A private framework opened with `dlopen`, whose symbols are looked up one by one.
/// Nothing links against private API at build time, so a missing symbol is a runtime `nil`.
public final class PrivateFramework: @unchecked Sendable {
    private let handle: UnsafeMutableRawPointer

    public init?(path: String) {
        guard let h = dlopen(path, RTLD_LAZY | RTLD_LOCAL) else { return nil }
        handle = h
    }

    deinit { dlclose(handle) }

    /// Returns the symbol cast to a `@convention(c)` function type, or nil if it isn't exported.
    public func function<T>(_ name: String, as type: T.Type) -> T? {
        guard let sym = dlsym(handle, name) else { return nil }
        return unsafeBitCast(sym, to: type)
    }
}
