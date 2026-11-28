import Foundation

/// Experimental: moves windows into a dedicated SkyLight space at an absolute level, so they don't
/// slide during Space switches and Mission Control (the approach from Lakr233/SkyLightWindow, MIT,
/// rewritten). Off by default; behind the `skylight` kill switch; every symbol is checked.
///
/// `canJoinAllSpaces` + `stationary` already keep the island in place in normal Space switches,
/// so Zenith only uses this when the user opts in.
@MainActor
public final class SkyLightSpace {
    private typealias MainConnectionID = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, Int32) -> UInt64
    private typealias SpaceSetAbsoluteLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindows = @convention(c) (Int32, UInt64, CFArray, Int32) -> Int32
    private typealias RemoveWindows = @convention(c) (Int32, CFArray, CFArray) -> Int32

    public static let feature = "skylight"
    /// Absolute level just above the menu bar's space, below system alerts and the lock screen.
    public static let absoluteLevel: Int32 = 100

    private let framework: PrivateFramework
    private let connection: Int32
    private let space: UInt64
    private let add: AddWindows

    /// `nil` when disabled by the kill switch or when any symbol is missing.
    public init?() {
        guard !KillSwitch.isDisabled(Self.feature) else { return nil }
        guard let fw = PrivateFramework(path: "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"),
              let cid = fw.function("SLSMainConnectionID", as: MainConnectionID.self),
              let create = fw.function("SLSSpaceCreate", as: SpaceCreate.self),
              let setLevel = fw.function("SLSSpaceSetAbsoluteLevel", as: SpaceSetAbsoluteLevel.self),
              let show = fw.function("SLSShowSpaces", as: ShowSpaces.self),
              let add = fw.function("SLSSpaceAddWindowsAndRemoveFromSpaces", as: AddWindows.self)
        else {
            KillSwitch.disable(Self.feature, reason: "SkyLight symbols missing")
            return nil
        }
        framework = fw
        connection = cid()
        let s = create(connection, 1, 0)
        guard s != 0 else {
            KillSwitch.disable(Self.feature, reason: "SLSSpaceCreate returned 0")
            return nil
        }
        space = s
        self.add = add
        _ = setLevel(connection, space, Self.absoluteLevel)
        // macOS 27 quirk: SLSShowSpaces can return an error even though it works; ignore it.
        _ = show(connection, [NSNumber(value: space)] as CFArray)
    }

    public func adopt(windowNumber: Int) {
        _ = add(connection, space, [NSNumber(value: windowNumber)] as CFArray, 7)
    }
}
