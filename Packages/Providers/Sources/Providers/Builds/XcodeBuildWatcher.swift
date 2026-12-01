import AppKit
import CoreServices
import Foundation
import IslandCore
import os

/// Xcode builds (the app and `xcodebuild`), without hooks or setup. While a build runs, Xcode's
/// build database keeps a journal file next to it in DerivedData
/// (`<project>/Build/Intermediates.noindex/XCBuildData/build.db-journal`), and when it ends Xcode
/// writes the result to `<project>/Logs/Build/LogStoreManifest.plist`. An FSEvents stream on
/// DerivedData reports both.
///
/// Cost: directory-level FSEvents (coalesced, 0.3 s latency), so nothing at rest and a few
/// wakeups a second while something builds. Builds with a custom `-derivedDataPath` aren't seen.
@MainActor
public final class XcodeBuildWatcher {
    private let builds: BuildProvider
    private let root: URL
    private var stream: FSEventStreamRef?
    private var terminateObserver: NSObjectProtocol?
    /// Journals seen but not yet confirmed (a build lasts; a stray database write doesn't).
    private var confirming: [String: Task<Void, Never>] = [:]
    /// Builds whose journal is gone, waiting for Xcode to write the result.
    private var finishing: [String: Task<Void, Never>] = [:]
    private var startedAt: [String: Date] = [:]
    private let log = Logger(subsystem: "dev.debz.zenith", category: "builds")

    public init(builds: BuildProvider) {
        self.builds = builds
        root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Developer/Xcode/DerivedData", isDirectory: true)
    }

    public func start() {
        guard stream == nil else { return }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let list = (Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String]) ?? []
            let watcher = Unmanaged<XcodeBuildWatcher>.fromOpaque(info).takeUnretainedValue()
            MainActor.assumeIsolated { watcher.changed(list) }
        }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot)
        guard let s = FSEventStreamCreate(nil, callback, &context, [root.path] as CFArray,
                                          FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.3, flags) else {
            log.error("builds: couldn't watch DerivedData")
            return
        }
        FSEventStreamSetDispatchQueue(s, .main)
        FSEventStreamStart(s)
        stream = s
        terminateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == BuildProvider.xcode else { return }
            MainActor.assumeIsolated { self?.xcodeQuit() }
        }
        scanAll() // a build already running when Zenith starts
        log.notice("builds: watching DerivedData")
    }

    public func stop() {
        if let s = stream {
            FSEventStreamStop(s)
            FSEventStreamInvalidate(s)
            FSEventStreamRelease(s)
        }
        stream = nil
        if let o = terminateObserver { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        terminateObserver = nil
        (Array(confirming.values) + Array(finishing.values)).forEach { $0.cancel() }
        confirming.removeAll()
        finishing.removeAll()
        startedAt.removeAll()
        builds.endAll(.xcode)
    }

    // MARK: - Events

    private func changed(_ paths: [String]) {
        let base = root.standardizedFileURL.path + "/"
        var folders = Set<String>()
        for p in paths {
            guard p.hasPrefix(base) else { scanAll(); return } // the root itself moved or was recreated
            let rest = p.dropFirst(base.count)
            let parts = rest.split(separator: "/", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let inner = parts[1]
            if inner.hasPrefix("Build/Intermediates.noindex/XCBuildData") || inner.hasPrefix("Logs/Build") {
                folders.insert(String(parts[0]))
            }
        }
        folders.forEach(evaluate)
    }

    private func scanAll() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        for n in names where !n.hasSuffix(".noindex") { evaluate(n) }
    }

    private static func key(_ folder: String) -> String { "xcode:" + folder }

    private func journal(_ folder: String) -> String {
        root.appendingPathComponent(folder).appendingPathComponent("Build/Intermediates.noindex/XCBuildData/build.db-journal").path
    }

    private func evaluate(_ folder: String) {
        let key = Self.key(folder)
        if FileManager.default.fileExists(atPath: journal(folder)) {
            finishing.removeValue(forKey: folder)?.cancel()
            guard !builds.isTracking(key), confirming[folder] == nil else { return }
            let seen = Date()
            confirming[folder] = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.confirming[folder] = nil
                guard FileManager.default.fileExists(atPath: self.journal(folder)) else { return }
                self.startedAt[folder] = seen
                self.builds.started(key: key, tool: .xcode, project: self.projectName(folder), app: BuildProvider.xcode, at: seen)
            }
        } else {
            confirming.removeValue(forKey: folder)?.cancel()
            guard builds.isTracking(key) else { return }
            if finish(folder) { return }
            // The result lands a moment after the journal goes; give up after a few seconds.
            guard finishing[folder] == nil else { return }
            finishing[folder] = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled, let self else { return }
                self.finishing[folder] = nil
                if !self.finish(folder) {
                    self.startedAt[folder] = nil
                    self.builds.ended(key: key, outcome: .stopped, tool: .xcode)
                }
            }
        }
    }

    /// Ends the build if Xcode has written its result. Returns whether it did.
    private func finish(_ folder: String) -> Bool {
        let url = root.appendingPathComponent(folder).appendingPathComponent("Logs/Build/LogStoreManifest.plist")
        let since = (startedAt[folder] ?? Date()).timeIntervalSinceReferenceDate - 5
        guard let data = try? Data(contentsOf: url),
              let manifest = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
              let result = BuildRules.xcodeResult(manifest: manifest, since: since) else { return false }
        finishing.removeValue(forKey: folder)?.cancel()
        startedAt[folder] = nil
        builds.ended(key: Self.key(folder), outcome: result.outcome, tool: .xcode,
                     project: projectName(folder), duration: result.duration, app: BuildProvider.xcode)
        return true
    }

    private func xcodeQuit() {
        // xcodebuild keeps going without the app; anything else Xcode was building has stopped.
        for key in builds.keys(for: .xcode) {
            let folder = String(key.dropFirst("xcode:".count))
            if !FileManager.default.fileExists(atPath: journal(folder)) {
                startedAt[folder] = nil
                builds.ended(key: key, outcome: .stopped, tool: .xcode)
            }
        }
    }

    /// The workspace or project's own name, from DerivedData's info.plist (else the folder name).
    private func projectName(_ folder: String) -> String {
        let info = root.appendingPathComponent(folder).appendingPathComponent("info.plist")
        if let d = NSDictionary(contentsOf: info), let path = d["WorkspacePath"] as? String {
            return URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        }
        return BuildRules.projectName(derivedDataFolder: folder)
    }
}
