import Foundation

/// Where a build comes from: Gradle (Android Studio, the command line) or Xcode (the app, `xcodebuild`).
public enum BuildTool: String, Sendable, Codable {
    case gradle, xcode

    public var title: String {
        switch self {
        case .gradle: "Gradle"
        case .xcode: "Xcode"
        }
    }
}

public enum BuildOutcome: Sendable, Equatable {
    case succeeded
    case failed
    /// Cancelled, or it ended without saying how.
    case stopped
}

/// Pure rules for build activities: labels, when a finished build is worth a peek, and reading
/// Xcode's build log manifest.
public enum BuildRules {
    /// A build shows once it has run this long, so the many tiny runs an IDE fires (model
    /// queries, up-to-date checks) never flash in the island.
    public static let showAfter: TimeInterval = 1
    /// Successful builds shorter than this end quietly: you were watching anyway.
    public static let announceAfter: TimeInterval = 5
    /// A build nobody hears the end of for this long is assumed gone (daemon killed, Xcode crashed).
    public static let staleAfter: TimeInterval = 3 * 3600

    /// Time running, counting up: "0:07", "1:05", "1:02:03".
    public static func elapsed(_ t: TimeInterval) -> String {
        let s = max(0, Int(t.rounded(.down)))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// A duration in a sentence, with units: "42 s", "1 min 5 s", "1 h 2 min".
    public static func spoken(_ t: TimeInterval) -> String {
        let s = max(0, Int(t.rounded(.down)))
        if s >= 3600 { return s / 60 % 60 == 0 ? "\(s / 3600) h" : "\(s / 3600) h \(s / 60 % 60) min" }
        if s >= 60 { return s % 60 == 0 ? "\(s / 60) min" : "\(s / 60) min \(s % 60) s" }
        return "\(s) s"
    }

    /// Whether a finished build gets a peek. Failures always do. Successes do once they took long
    /// enough to look away from, except an IDE sync (Android Studio syncs on every Gradle edit).
    public static func announces(_ outcome: BuildOutcome, duration: TimeInterval?, sync: Bool) -> Bool {
        switch outcome {
        case .failed: true
        case .stopped: false
        case .succeeded: !sync && (duration ?? 0) >= announceAfter
        }
    }

    /// "ArtiumApplication-afopdvxizxtuoxbwkvuevgiolewm" → "ArtiumApplication" (DerivedData folders).
    public static func projectName(derivedDataFolder name: String) -> String {
        guard let dash = name.lastIndex(of: "-") else { return name }
        let suffix = name[name.index(after: dash)...]
        guard suffix.count >= 20, suffix.allSatisfy({ $0.isLetter && $0.isLowercase }) else { return name }
        return String(name[..<dash])
    }

    /// "Building project Zenith with scheme Zenith and configuration Debug" → "Zenith".
    public static func scheme(fromTitle title: String) -> String? {
        guard let r = title.range(of: " with scheme ") else { return nil }
        let rest = title[r.upperBound...]
        let end = rest.range(of: " and configuration ")?.lowerBound ?? rest.endIndex
        let s = rest[..<end].trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? nil : s
    }

    /// The build in Xcode's `Logs/Build/LogStoreManifest.plist` that ended last, if it ended at or
    /// after `since` (seconds since 2001, the manifest's clock). Its status letter: S succeeded,
    /// W succeeded with warnings, E failed; anything else (a cancelled build) is `.stopped`.
    public static func xcodeResult(manifest: [String: Any], since: TimeInterval) -> (outcome: BuildOutcome, title: String?, duration: TimeInterval?)? {
        guard let logs = manifest["logs"] as? [String: Any] else { return nil }
        let entries = logs.values.compactMap { $0 as? [String: Any] }
        guard let last = entries.max(by: { stopped($0) < stopped($1) }), stopped(last) >= since else { return nil }
        let status = (last["primaryObservable"] as? [String: Any])?["highLevelStatus"] as? String
        let outcome: BuildOutcome = switch status {
        case "S", "W": .succeeded
        case "E": .failed
        default: .stopped
        }
        let started = (last["timeStartedRecording"] as? NSNumber)?.doubleValue
        return (outcome, last["title"] as? String, started.map { stopped(last) - $0 })
    }

    private static func stopped(_ e: [String: Any]) -> TimeInterval { (e["timeStoppedRecording"] as? NSNumber)?.doubleValue ?? 0 }
}
