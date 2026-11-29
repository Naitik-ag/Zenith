import Foundation
import IslandCore
import os

/// Downloads in progress (Safari, Chrome, Firefox and anything else that publishes file progress
/// into ~/Downloads, the same progress Finder draws on the file's icon).
///
/// Cost: a progress subscription (the system calls back when a download starts). While one runs,
/// updates are coalesced to at most two a second. Nothing at rest.
@MainActor
public final class DownloadsProvider {
    public static let activityID = "download"
    private weak var sink: ActivitySink?
    private var subscriber: Any?
    private var running: [ObjectIdentifier: Item] = [:]
    private var flush: Task<Void, Never>?
    private let log = Logger(subsystem: "dev.debz.zenith", category: "downloads")

    private final class Item {
        let progress: Progress
        let name: String
        var observation: NSKeyValueObservation?
        init(progress: Progress, name: String) { self.progress = progress; self.name = name }
    }

    public init(sink: ActivitySink) { self.sink = sink }

    public func start() {
        guard subscriber == nil else { return }
        let downloads = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
        subscriber = Progress.addSubscriber(forFileURL: downloads) { [weak self] progress in
            let name = DownloadRules.displayName(progress.fileURL ?? downloads)
            let p = progress
            MainActor.assumeIsolated { self?.began(p, name: name) }
            return { [weak self] in
                MainActor.assumeIsolated { self?.ended(p) }
            }
        }
        log.notice("downloads: subscribed")
    }

    public func stop() {
        if let subscriber { Progress.removeSubscriber(subscriber) }
        subscriber = nil
        for i in running.values { i.observation?.invalidate() }
        running.removeAll()
        flush?.cancel()
        sink?.end(Self.activityID)
    }

    private func began(_ p: Progress, name: String) {
        let item = Item(progress: p, name: name)
        item.observation = p.observe(\.fractionCompleted) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.scheduleFlush() }
        }
        running[ObjectIdentifier(p)] = item
        publish()
    }

    private func ended(_ p: Progress) {
        guard let item = running.removeValue(forKey: ObjectIdentifier(p)) else { return }
        item.observation?.invalidate()
        let finished = p.isFinished || p.fractionCompleted >= 0.999
        publish()
        guard !p.isCancelled else { return }
        sink?.peek(Activity(id: "download.done", priority: .hud, title: item.name, subtitle: finished ? "Downloaded" : "Stopped",
                            symbol: finished ? "arrow.down.circle.fill" : "xmark.circle", trailingText: finished ? "Done" : "Stopped",
                            tint: finished ? .sky : nil), duration: .milliseconds(2200))
    }

    private func scheduleFlush() {
        guard flush == nil else { return }
        flush = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            self?.flush = nil
            self?.publish()
        }
    }

    private func publish() {
        guard let first = running.values.first else { sink?.end(Self.activityID); return }
        let count = running.count
        let total = running.values.reduce(Int64(0)) { $0 + max(0, $1.progress.totalUnitCount) }
        let done = running.values.reduce(Int64(0)) { $0 + max(0, $1.progress.completedUnitCount) }
        let fraction: Double? = total > 0 ? Double(done) / Double(total) : nil
        sink?.upsert(Activity(id: Self.activityID, priority: .ambient,
                              title: count == 1 ? first.name : "\(count) downloads",
                              subtitle: total > 0 ? "\(ByteCountFormatter.string(fromByteCount: done, countStyle: .file)) of \(ByteCountFormatter.string(fromByteCount: total, countStyle: .file))" : "Downloading",
                              symbol: "arrow.down.circle", trailingText: DownloadRules.trailing(fraction: fraction, completed: done),
                              progress: fraction, tint: .sky))
    }
}
