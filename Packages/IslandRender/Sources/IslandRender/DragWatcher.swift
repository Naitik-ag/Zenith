import AppKit

/// Notices a file drag heading for the notch, so the island can open its tray before the file
/// arrives (PLAN.md §4.2: "a drag session near the top of the screen wakes the island").
///
/// Once a drag session starts, the system's drag loop owns the mouse: other apps' event monitors
/// stop seeing it move, and even see a stray mouse-up (measured with a real Finder drag). So the
/// watcher only uses events to notice that a press-and-move began. From then until the button
/// comes up it follows the pointer and the drag pasteboard itself, about 12 times a second.
///
/// Cost: one global monitor for mouse-dragged events while the tray is on. Polling runs only
/// while a mouse button is held after moving (drags, selections). An idle Mac costs nothing.
@MainActor
final class DragWatcher {
    /// The pointer moved during a file drag: route it to the island it's near (if any).
    var onMove: (CGPoint) -> Void = { _ in }
    /// A file drag began (anywhere): islands hidden by a full-screen app may come out for it.
    var onFileDragBegan: () -> Void = {}
    /// The drag finished, dropped or cancelled.
    var onEnd: () -> Void = {}
    /// A held drag (of anything) came near the top of a screen: put out the drop strips.
    var onHeldNearTop: () -> Void = {}
    /// The button came up after a held drag (strips go away).
    var onPressEnded: () -> Void = {}
    /// Is this point within reach of a notch's drop strip?
    var isNearTop: (CGPoint) -> Bool = { _ in false }
    private var stripsShown = false
    /// Is this point near some island's notch (cheap geometry, no IPC)?
    var isNearNotch: (CGPoint) -> Bool = { _ in false }
    /// Is this point inside one of our islands (a drag that starts there is one of our own tiles)?
    var isInsideIsland: (CGPoint) -> Bool = { _ in false }

    private enum Session { case file, ignored }
    private var monitors: [Any] = []
    private var session: Session?
    private var tracking: Task<Void, Never>?
    private var baseline = NSPasteboard(name: .drag).changeCount
    private var startedInside = false
    static let interval: Duration = .milliseconds(80)

    var isRunning: Bool { !monitors.isEmpty }
    var isTrackingFileDrag: Bool { session == .file }

    #if DEBUG
    static func trace(_ s: String) {
        guard UserDefaults.standard.bool(forKey: "ZenithDragTrace") else { return }
        let line = "\(Date().timeIntervalSince1970) \(s)\n"
        if let h = FileHandle(forWritingAtPath: "/tmp/zenith-drag.log") { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
        else { try? line.write(toFile: "/tmp/zenith-drag.log", atomically: true, encoding: .utf8) }
    }
    #else
    static func trace(_ s: @autoclosure () -> String) {}
    #endif

    func start() {
        guard monitors.isEmpty else { return }
        baseline = NSPasteboard(name: .drag).changeCount
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.began() }
        }) { monitors.append(m) }
        // Our own tiles being dragged out arrive as local events.
        if let m = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDragged, handler: { [weak self] e in
            MainActor.assumeIsolated { self?.began() }
            return e
        }) { monitors.append(m) }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        tracking?.cancel()
        tracking = nil
        // Stopping mid-drag must still take the drop windows down, or they keep eating clicks.
        if stripsShown { stripsShown = false; onPressEnded() }
        onEnd()
        session = nil
    }

    private static var buttonDown: Bool { CGEventSource.buttonState(.combinedSessionState, button: .left) }

    /// A press-and-move began: follow it until the button comes up.
    private func began() {
        guard tracking == nil else { return }
        let p = Pointer.location
        startedInside = isInsideIsland(p)
        session = nil
        Self.trace("drag start at \(p) inside=\(startedInside) cc=\(NSPasteboard(name: .drag).changeCount) base=\(baseline)")
        tracking = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                guard Self.buttonDown else { self.finish(); return }
                self.step(Pointer.location)
                try? await Task.sleep(for: Self.interval)
            }
        }
    }

    /// AppKit told a drop strip that a file drag arrived (a source whose pasteboard change we
    /// didn't see, e.g. the Dock's stacks): treat this press as a file drag from here on.
    func markFileDrag() {
        guard tracking != nil, session != .file else { return }
        Self.trace("file drag confirmed by a drop strip")
        session = .file
    }

    private func step(_ p: CGPoint) {
        if !stripsShown, isNearTop(p) {
            stripsShown = true
            onHeldNearTop()
        }
        switch session {
        case .file?:
            let near = isNearNotch(p)
            Self.trace("file drag at \(p) near=\(near)")
            if near { onMove(p) }
        case .ignored?:
            return
        case nil:
            let pb = NSPasteboard(name: .drag)
            // The drag pasteboard is rewritten when a drag session begins: a new count means one is live.
            guard pb.changeCount != baseline else { return }
            baseline = pb.changeCount
            let hasFiles = pb.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
            session = hasFiles && !startedInside ? .file : .ignored
            Self.trace("session \(session == .file ? "file" : "ignored") hasFiles=\(hasFiles) types=\(pb.types?.map(\.rawValue) ?? [])")
            if session == .file {
                onFileDragBegan()
                if isNearNotch(p) { onMove(p) }
            }
        }
    }

    private func finish() {
        Self.trace("button up session=\(String(describing: session))")
        tracking = nil
        if stripsShown {
            stripsShown = false
            // After a drop has had its chance to land.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(150))
                self?.onPressEnded()
            }
        }
        // Always end, whatever this press turned out to be: an island can be in a drop session
        // without the watcher calling it a file drag (a tray tile dragged out and back over the
        // island, a drop AppKit routed straight to the island). Ending is a no-op when nothing's open.
        // Let a drop on the island land (performDragOperation) first.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            self?.onEnd()
        }
        session = nil
        baseline = NSPasteboard(name: .drag).changeCount
    }
}
