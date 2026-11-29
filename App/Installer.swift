import AppKit
import Darwin

/// Gets Zenith into Applications with as little fuss as possible for people installing a
/// download that isn't notarized. Gatekeeper's one-time "Open Anyway" can't be skipped, but
/// after it we copy ourselves out of the disk image (or Downloads), clear the quarantine flag on
/// that copy so it never asks again, eject the image and relaunch from Applications.
@MainActor
enum Installer {
    /// Where the app really is. A quarantined app opened from a disk image or Downloads runs from
    /// a random read-only "App Translocation" path; this resolves the original.
    static let originalURL: URL = {
        let url = Bundle.main.bundleURL
        typealias IsTranslocated = @convention(c) (CFURL, UnsafeMutablePointer<Bool>, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Bool
        typealias OriginalPath = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
        guard let lib = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY),
              let isSym = dlsym(lib, "SecTranslocateIsTranslocatedURL"),
              let origSym = dlsym(lib, "SecTranslocateCreateOriginalPathForURL") else { return url }
        var translocated = false
        guard unsafeBitCast(isSym, to: IsTranslocated.self)(url as CFURL, &translocated, nil), translocated,
              let original = unsafeBitCast(origSym, to: OriginalPath.self)(url as CFURL, nil) else { return url }
        return original.takeRetainedValue() as URL
    }()

    private static var home: String { FileManager.default.homeDirectoryForCurrentUser.path }

    static var isInApplications: Bool {
        let path = originalURL.resolvingSymlinksInPath().path
        return path.hasPrefix("/Applications/") || path.hasPrefix(home + "/Applications/")
    }

    /// Only offer the move for an installed-by-download copy (a disk image, Downloads, Desktop),
    /// never for a developer's build folder.
    static var shouldOfferMove: Bool {
        if UserDefaults.standard.bool(forKey: "ZenithShowInstall") { return true }
        guard !isInApplications else { return false }
        let path = originalURL.path
        return path.hasPrefix("/Volumes/") || path.hasPrefix(home + "/Downloads/") || path.hasPrefix(home + "/Desktop/")
            || Bundle.main.bundlePath.contains("/AppTranslocation/")
    }

    /// "the disk image", "your Downloads folder"… for the Move window.
    static var sourceDescription: String {
        let path = originalURL.path
        if path.hasPrefix(home + "/Downloads/") { return "your Downloads folder" }
        if path.hasPrefix(home + "/Desktop/") { return "your Desktop" }
        return "the disk image"
    }

    /// /Applications, or ~/Applications for an account that can't write there (not an admin).
    static var destination: URL {
        if FileManager.default.isWritableFile(atPath: "/Applications") { return URL(fileURLWithPath: "/Applications/Zenith.app") }
        return URL(fileURLWithPath: home + "/Applications/Zenith.app")
    }

    struct MoveError: LocalizedError {
        let why: String
        var errorDescription: String? { "Couldn't move Zenith (\(why)). Drag it into Applications yourself." }
    }

    // MARK: - Other copies

    /// Other running copies of Zenith (an older one in Applications, say).
    static var otherInstances: [NSRunningApplication] {
        guard let id = Bundle.main.bundleIdentifier else { return [] }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { $0 != .current }
    }

    /// Quits the other copies and waits (up to 3 s) for them to go, so two islands never overlap.
    static func quitOtherInstances() async {
        let others = otherInstances
        guard !others.isEmpty else { return }
        others.forEach { $0.terminate() }
        for _ in 0..<30 where others.contains(where: { !$0.isTerminated }) {
            try? await Task.sleep(for: .milliseconds(100))
        }
        others.filter { !$0.isTerminated }.forEach { $0.forceTerminate() }
    }

    // MARK: - Moving

    /// Copies `source` next to `destination` under a temporary name, then swaps it in. An older
    /// Zenith goes to the Trash only once the new copy is complete, so a failure never leaves the
    /// person with nothing. Runs off the main thread.
    nonisolated static func install(from source: URL, to destination: URL) throws {
        let fm = FileManager.default
        let folder = destination.deletingLastPathComponent()
        do { try fm.createDirectory(at: folder, withIntermediateDirectories: true) } catch {
            throw MoveError(why: "no access to \(folder.path)")
        }
        let staged = folder.appendingPathComponent(".Zenith-installing.app")
        try? fm.removeItem(at: staged)
        do { try fm.copyItem(at: source, to: staged) } catch {
            try? fm.removeItem(at: staged)
            throw MoveError(why: (error as NSError).localizedFailureReason ?? error.localizedDescription)
        }
        clearQuarantine(staged)
        if fm.fileExists(atPath: destination.path) {
            do { try fm.trashItem(at: destination, resultingItemURL: nil) } catch {
                try? fm.removeItem(at: staged)
                throw MoveError(why: "the Zenith already in Applications couldn't be replaced")
            }
        }
        do { try fm.moveItem(at: staged, to: destination) } catch {
            throw MoveError(why: error.localizedDescription)
        }
    }

    /// Removes `com.apple.quarantine` from the bundle and everything inside it.
    nonisolated static func clearQuarantine(_ url: URL) {
        removexattr(url.path, "com.apple.quarantine", XATTR_NOFOLLOW)
        guard let e = FileManager.default.enumerator(atPath: url.path) else { return }
        for case let rel as String in e {
            removexattr(url.appendingPathComponent(rel).path, "com.apple.quarantine", XATTR_NOFOLLOW)
        }
    }

    /// Quits, then (from a tiny shell step that outlives us) ejects the disk image and opens the
    /// installed copy. A copy left in Downloads or on the Desktop goes to the Trash.
    static func relaunch(_ installed: URL) {
        let source = originalURL
        if source.path.hasPrefix(home + "/Downloads/") || source.path.hasPrefix(home + "/Desktop/") {
            try? FileManager.default.trashItem(at: source, resultingItemURL: nil)
        }
        let volume = source.path.hasPrefix("/Volumes/") ? "/Volumes/" + source.path.dropFirst(9).prefix { $0 != "/" } : ""
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        // $0 = installed app, $1 = disk image volume (or empty), $2 = our pid. Ejecting can fail
        // while Finder or Spotlight still has the volume open: retry, then force.
        p.arguments = ["-c", #"""
            while kill -0 "$2" 2>/dev/null; do sleep 0.2; done
            if [ -n "$1" ]; then /usr/bin/hdiutil detach "$1" -quiet || { sleep 1; /usr/bin/hdiutil detach "$1" -quiet -force; }; fi
            /usr/bin/open -n "$0" --args -ZenithMoved YES
            """#, installed.path, volume, String(getpid())]
        do {
            try p.run()
        } catch {
            // No shell: open the installed copy directly (the disk image stays mounted).
            NSWorkspace.shared.openApplication(at: installed, configuration: .init())
        }
        NSApp.terminate(nil)
    }
}
