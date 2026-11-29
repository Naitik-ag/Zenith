import Foundation

/// A Focus mode as macOS defines it (Do Not Disturb, Work, Reading…).
public struct FocusMode: Equatable, Sendable {
    public var id: String
    public var name: String
    public var symbol: String
    public var tint: ActivityTint?

    public init(id: String, name: String, symbol: String, tint: ActivityTint?) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.tint = tint
    }
}

/// Reads macOS's Focus database (`~/Library/DoNotDisturb/DB`): `Assertions.json` says which mode
/// is on, `ModeConfigurations.json` names it. Pure, so the format is pinned by tests.
public enum FocusRules {
    /// The mode of the newest live assertion, or nil when no Focus is on.
    public static func activeModeID(assertions data: Data) -> String? { active(assertions: data)?.id }

    /// The newest live assertion: its mode and when it started.
    public static func active(assertions data: Data) -> (id: String, since: Date)? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let stores = root["data"] as? [[String: Any]] else { return nil }
        var newest: (t: Double, id: String)?
        for store in stores {
            for record in store["storeAssertionRecords"] as? [[String: Any]] ?? [] {
                guard let details = record["assertionDetails"] as? [String: Any],
                      let id = details["assertionDetailsModeIdentifier"] as? String else { continue }
                let t = record["assertionStartDateTimestamp"] as? Double ?? 0
                if newest == nil || t > newest!.t { newest = (t, id) }
            }
        }
        return newest.map { ($0.id, Date(timeIntervalSinceReferenceDate: $0.t)) }
    }

    /// Every configured mode, by identifier.
    public static func modes(configurations data: Data) -> [String: FocusMode] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let stores = root["data"] as? [[String: Any]] else { return [:] }
        var out: [String: FocusMode] = [:]
        for store in stores {
            for (_, value) in store["modeConfigurations"] as? [String: Any] ?? [:] {
                guard let mode = (value as? [String: Any])?["mode"] as? [String: Any],
                      let id = mode["modeIdentifier"] as? String else { continue }
                out[id] = FocusMode(id: id, name: mode["name"] as? String ?? "Focus",
                                    symbol: mode["symbolImageName"] as? String ?? "moon.fill",
                                    tint: tint(named: mode["tintColorName"] as? String))
            }
        }
        return out
    }

    /// The mode for `id`, falling back to a generic Focus when it isn't configured (yet).
    public static func mode(_ id: String, in modes: [String: FocusMode]) -> FocusMode {
        if let m = modes[id] { return m }
        if id == "com.apple.donotdisturb.mode.default" { return FocusMode(id: id, name: "Do Not Disturb", symbol: "moon.fill", tint: tint(named: "systemIndigoColor")) }
        return FocusMode(id: id, name: "Focus", symbol: "moon.fill", tint: tint(named: "systemIndigoColor"))
    }

    /// System colour names in the database, as their dark-mode values.
    public static func tint(named name: String?) -> ActivityTint? {
        switch name {
        case "systemIndigoColor": ActivityTint(red: 0.37, green: 0.36, blue: 0.90)
        case "systemPurpleColor": ActivityTint(red: 0.75, green: 0.35, blue: 0.95)
        case "systemPinkColor": ActivityTint(red: 1.00, green: 0.22, blue: 0.37)
        case "systemRedColor": .red
        case "systemOrangeColor": .orange
        case "systemYellowColor": .yellow
        case "systemGreenColor": .green
        case "systemMintColor": ActivityTint(red: 0.39, green: 0.90, blue: 0.89)
        case "systemTealColor": ActivityTint(red: 0.25, green: 0.78, blue: 0.88)
        case "systemCyanColor": ActivityTint(red: 0.39, green: 0.82, blue: 1.00)
        case "systemBlueColor": ActivityTint(red: 0.04, green: 0.52, blue: 1.00)
        case "systemBrownColor": ActivityTint(red: 0.67, green: 0.56, blue: 0.41)
        case "systemGrayColor": ActivityTint(red: 0.56, green: 0.56, blue: 0.58)
        default: nil
        }
    }
}
