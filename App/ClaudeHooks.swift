import Foundation

/// Installs Zenith's Claude Code hooks (Settings › Activity API › Install). Only ever runs when
/// the user presses the button. It copies the hook script next to Zenith's socket and adds one
/// entry per event to ~/.claude/settings.json, keeping a backup and leaving every other setting
/// and hook as it was. Uninstall removes exactly the entries it added.
enum ClaudeHooks {
    static let events = ["UserPromptSubmit", "PreToolUse", "Notification", "Stop", "SessionEnd"]
    static var supportDir: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Zenith", isDirectory: true)
    }
    static var scriptURL: URL { supportDir.appendingPathComponent("claude-code-hook.sh") }
    static var cliURL: URL { supportDir.appendingPathComponent("bin/zenith") }
    static var settingsURL: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json") }
    /// The command as written into settings.json (quoted: the path has a space).
    static var command: String { "\"\(scriptURL.path)\"" }

    enum Failure: LocalizedError {
        case missingScript, unreadableSettings
        var errorDescription: String? {
            switch self {
            case .missingScript: "The hook script is missing from Zenith.app."
            case .unreadableSettings: "~/.claude/settings.json isn't valid JSON, so it was left alone."
            }
        }
    }

    static var isInstalled: Bool {
        guard let hooks = (try? readSettings())?["hooks"] as? [String: Any] else { return false }
        return events.allSatisfy { contains(hooks[$0]) }
    }

    /// Copies the scripts out of the app bundle (so moving the app doesn't break the hooks).
    static func installScripts() throws {
        let fm = FileManager.default
        try fm.createDirectory(at: cliURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        for (name, dest) in [("claude-code-hook.sh", scriptURL), ("zenith", cliURL)] {
            guard let src = Bundle.main.url(forResource: name, withExtension: nil) else { throw Failure.missingScript }
            try? fm.removeItem(at: dest)
            try fm.copyItem(at: src, to: dest)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dest.path)
        }
    }

    /// After an update, re-copies the scripts if the hooks are installed and the bundled hook script
    /// changed, so sessions pick up what the new version sends without reinstalling.
    static func refreshScriptsIfInstalled() {
        guard isInstalled, let src = Bundle.main.url(forResource: "claude-code-hook.sh", withExtension: nil),
              !FileManager.default.contentsEqual(atPath: src.path, andPath: scriptURL.path) else { return }
        try? installScripts()
    }

    static func install() throws {
        try installScripts()
        var settings = try readSettings() ?? [:]
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        for e in events where !contains(hooks[e]) {
            var list = hooks[e] as? [[String: Any]] ?? []
            var entry: [String: Any] = ["hooks": [["type": "command", "command": command, "timeout": 5]]]
            if e == "PreToolUse" { entry["matcher"] = "*" }
            list.append(entry)
            hooks[e] = list
        }
        settings["hooks"] = hooks
        try write(settings)
    }

    static func uninstall() throws {
        guard var settings = try readSettings(), var hooks = settings["hooks"] as? [String: Any] else { return }
        for e in events {
            guard let list = hooks[e] as? [[String: Any]] else { continue }
            let kept = list.filter { !isOurs($0) }
            hooks[e] = kept.isEmpty ? nil : kept
        }
        settings["hooks"] = hooks.isEmpty ? nil : hooks
        try write(settings)
    }

    private static func isOurs(_ entry: [String: Any]) -> Bool {
        ((entry["hooks"] as? [[String: Any]]) ?? []).contains { ($0["command"] as? String)?.contains("Zenith/claude-code-hook.sh") == true }
    }

    private static func contains(_ v: Any?) -> Bool { ((v as? [[String: Any]]) ?? []).contains(where: isOurs) }

    private static func readSettings() throws -> [String: Any]? {
        guard let data = try? Data(contentsOf: settingsURL) else { return nil }
        if data.isEmpty { return [:] }
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure.unreadableSettings }
        return o
    }

    private static func write(_ settings: [String: Any]) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: settingsURL.path) {
            let backup = settingsURL.appendingPathExtension("zenith-backup")
            try? fm.removeItem(at: backup)
            try fm.copyItem(at: settingsURL, to: backup)
        }
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: settingsURL, options: .atomic)
    }
}
