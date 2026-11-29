import AppKit

/// Notices a file drag heading for the notch, so the island can open its tray before the file
/// arrives (PLAN.md §4.2: "a drag session near the top of the screen wakes the island").
///
/// Cost: two global monitors (mouse dragged, mouse up) that exist only while the tray is on. They
/// wake Zenith only while a mouse button is held and moving; clicks and an idle Mac cost nothing.
/// The drag pasteboard is only read when the pointer is already near a notch.
@MainActor
final class DragWatcher {
    /// The pointer moved during a file drag: route it to the island it's near (if any).
    var onMove: (CGPoint) -> Void = { _ in }
    /// The drag finished, dropped or cancelled.
    var onEnd: () -> Void = {}
    /// Is this point near some island's notch (cheap geometry, no IPC)?
    var isNearNotch: (CGPoint) -> Bool = { _ in false }
    /// Is this point inside one of our islands (a drag that starts there is one of our own tiles)?
    var isInsideIsland: (CGPoint) -> Bool = { _ in false }

    private enum Session { case file, ignored }
    private var monitors: [Any] = []
    private var session: Session?
    private var dragged = false
    private var baseline = NSPasteboard(name: .drag).changeCount
    private var startedInside = false

    var isRunning: Bool { !monitors.isEmpty }

    func start() {
        guard monitors.isEmpty else { return }
        baseline = NSPasteboard(name: .drag).changeCount
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.dragMoved(Pointer.location) }
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseUp() }
        }) { monitors.append(m) }
        // Our own tiles being dragged out arrive as local events.
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp], handler: { [weak self] e in
            MainActor.assumeIsolated {
                if e.type == .leftMouseUp { self?.mouseUp() } else { self?.dragMoved(Pointer.location) }
            }
            return e
        }) { monitors.append(m) }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        if session == .file { onEnd() }
        session = nil
        dragged = false
    }

    private func dragMoved(_ p: CGPoint) {
        if !dragged {
            dragged = true
            startedInside = isInsideIsland(p)
        }
        switch session {
        case .file?:
            onMove(p)
        case .ignored?:
            return
        case nil:
            guard isNearNotch(p) else { return }
            let pb = NSPasteboard(name: .drag)
            // The drag pasteboard is rewritten when a drag begins: a new count means a drag is live.
            guard pb.changeCount != baseline else { return }
            baseline = pb.changeCount
            let hasFiles = pb.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
            session = hasFiles && !startedInside ? .file : .ignored
            if session == .file { onMove(p) }
        }
    }

    private func mouseUp() {
        guard dragged else { return }
        dragged = false
        if session == .file {
            // Let a drop on the island land (performDragOperation) before the session ends.
            DispatchQueue.main.async { [weak self] in self?.onEnd() }
        }
        session = nil
        baseline = NSPasteboard(name: .drag).changeCount
    }
}
