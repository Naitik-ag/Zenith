import Foundation

/// Installs Zenith's Gradle init script (Settings › Integrations › Gradle Builds). Only ever runs
/// when the user presses the button. Two files: a small loader in ~/.gradle/init.d that every
/// Gradle build (Android Studio and the command line) runs, and the reporting script it applies,
/// kept next to Zenith's socket. The loader skips Gradle older than 8.1 and swallows any error,
/// so it can't break a build. Remove deletes both.
enum GradleHooks {
    static var initScript: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gradle/init.d/zenith-builds.gradle")
    }
    static var flowScript: URL { ClaudeHooks.supportDir.appendingPathComponent("gradle/zenith-flow.gradle") }
    private static var files: [(resource: String, dest: URL)] {
        [("zenith-builds.gradle", initScript), ("zenith-flow.gradle", flowScript)]
    }

    enum Failure: LocalizedError {
        case missingScript
        var errorDescription: String? { "The Gradle script is missing from Zenith.app." }
    }

    static var isInstalled: Bool { FileManager.default.fileExists(atPath: initScript.path) }

    static func install() throws {
        let fm = FileManager.default
        for (name, dest) in files {
            guard let src = Bundle.main.url(forResource: name, withExtension: nil) else { throw Failure.missingScript }
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.removeItem(at: dest)
            try fm.copyItem(at: src, to: dest)
        }
    }

    static func uninstall() throws {
        let fm = FileManager.default
        for (_, dest) in files where fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
    }

    /// After an update, re-copies the scripts if they're installed and the bundled ones changed.
    static func refreshIfInstalled() {
        guard isInstalled else { return }
        let changed = files.contains { name, dest in
            guard let src = Bundle.main.url(forResource: name, withExtension: nil) else { return false }
            return !FileManager.default.contentsEqual(atPath: src.path, andPath: dest.path)
        }
        if changed { try? install() }
    }
}
