import Foundation
import IslandCore
import os

/// Focus (Alcove's Focus activity): which Focus is on, with its own name, symbol and colour.
///
/// macOS has no public API for this (`INFocusStatusCenter` reported "not focused" with Work on, and
/// no distributed notification fires; ADR 0012). The Focus database in `~/Library/DoNotDisturb/DB`
/// is the reliable source, and reading it needs Full Disk Access, so the feature is opt-in.
///
/// Cost: a kqueue vnode watch on the folder (macOS replaces `Assertions.json` atomically, so the
/// folder changes). Zero wakeups until a Focus actually changes. Nothing at all while off.
@MainActor
public final class FocusProvider {
    public static let activityID = "focus"
    public enum State: Equatable, Sendable { case off, needsAccess, on }

    private weak var sink: ActivitySink?
    private var source: DispatchSourceFileSystemObject?
    private var debounce: Task<Void, Never>?
    private var current: String?
    private var started = false
    private let log = Logger(subsystem: "dev.debz.zenith", category: "focus")

    public private(set) var state: State = .off { didSet { if state != oldValue { onState(state) } } }
    public var onState: (State) -> Void = { _ in }
    /// Peek when a Focus turns on or off.
    public var peeksOnChange: () -> Bool = { true }

    static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/DoNotDisturb/DB", isDirectory: true)

    public init(sink: ActivitySink) { self.sink = sink }

    public func start() {
        guard !started else { return }
        started = true
        attach()
    }

    public func stop() {
        started = false
        source?.cancel()
        source = nil
        debounce?.cancel()
        if current != nil { sink?.end(Self.activityID) }
        current = nil
        state = .off
    }

    /// Re-check after the user may have granted Full Disk Access (Settings comes forward).
    public func retry() {
        guard started, source == nil else { return }
        attach()
    }

    private func attach() {
        // Without Full Disk Access the folder can't be opened or read.
        guard readAssertions() != nil else {
            log.notice("focus: can't read the Focus database (no Full Disk Access)")
            state = .needsAccess
            return
        }
        let fd = open(Self.folder.path, O_EVTONLY)
        guard fd >= 0 else { state = .needsAccess; return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete, .extend], queue: .main)
        src.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.scheduleRefresh() }
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
        state = .on
        log.notice("focus: watching the Focus database")
        refresh(announce: false)
    }

    private func scheduleRefresh() {
        // A Focus change rewrites several files in a burst: read once it's settled.
        debounce?.cancel()
        debounce = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            self?.refresh(announce: true)
        }
    }

    private func readAssertions() -> Data? {
        try? Data(contentsOf: Self.folder.appendingPathComponent("Assertions.json"))
    }

    private func refresh(announce: Bool) {
        guard let data = readAssertions() else { return }
        let active = FocusRules.active(assertions: data)
        guard active?.id != current else { return }
        current = active?.id
        guard let sink else { return }
        guard let active else {
            log.notice("focus: off")
            sink.end(Self.activityID)
            // The mode that just ended keeps its identity; no tint reads as "off".
            if announce, peeksOnChange() {
                sink.peek(Activity(id: "focus.change", priority: .hud, title: lastMode?.name ?? "Focus",
                                   symbol: lastMode?.symbol ?? "moon", trailingText: "Off"), duration: .milliseconds(2000))
            }
            lastMode = nil
            return
        }
        let configs = (try? Data(contentsOf: Self.folder.appendingPathComponent("ModeConfigurations.json"))) ?? Data()
        let mode = FocusRules.mode(active.id, in: FocusRules.modes(configurations: configs))
        lastMode = mode
        let tint = mode.tint.map { Artwork.accent(samples: [($0.red, $0.green, $0.blue)]) ?? $0 }
        log.notice("focus: \(mode.name, privacy: .public) on")
        let since = active.since.formatted(.dateTime.hour().minute())
        sink.upsert(Activity(id: Self.activityID, priority: .ambient, title: mode.name, subtitle: "On since \(since)",
                             symbol: mode.symbol, trailingText: "On", tint: tint))
        if announce, peeksOnChange() {
            sink.peek(Activity(id: "focus.change", priority: .hud, title: mode.name, subtitle: "Focus",
                               symbol: mode.symbol, trailingText: "On", tint: tint), duration: .milliseconds(2000))
        }
    }

    private var lastMode: FocusMode?
}
