import AppKit
import IslandCore
import os

/// M0 controller: owns the two windows for the main screen and drives Dormant ↔ Compact ↔ Expanded.
///
/// Idle cost is the design constraint: in Dormant there are no timers, no event monitors and no
/// display links. The only live hook is the sensor's tracking area. Monitors are installed when the
/// island leaves Dormant and removed when it returns.
@MainActor
public final class IslandController {
    public private(set) var state: IslandState = .dormant
    public private(set) var engineKind: MorphEngineKind
    public var onQuit: (() -> Void)?

    private var layout: IslandLayout
    private let sensor: SensorPanel
    private let stage: StagePanel
    private var engine: MorphEngine
    private var showsOutline = false
    private var allowsCapture = false

    private var hoverIntentTask: Task<Void, Never>?
    private var collapseTask: Task<Void, Never>?
    private var monitors: [Any] = []
    private var screenObserver: NSObjectProtocol?
    private var benchmark: Task<Void, Never>?

    private let log = Logger(subsystem: "dev.debz.zenith", category: "island")
    private let signposter = OSSignposter(subsystem: "dev.debz.zenith", category: .pointsOfInterest)

    /// Hover must dwell this long before the island reacts (§4.2), so sweeping to the menu bar
    /// doesn't make it explode.
    static let hoverIntentDelay: Duration = .milliseconds(120)
    /// Grace period after the pointer leaves before collapsing (§4.1).
    static let collapseGrace: Duration = .milliseconds(300)

    public init(engine kind: MorphEngineKind, screen: NSScreen) {
        engineKind = kind
        layout = IslandLayout(notch: NotchGeometry.compute(for: ScreenMetrics(screen: screen)))
        sensor = SensorPanel(frame: layout.notch.rect)
        // Temporary closure; replaced right below once `self` exists.
        stage = StagePanel(frame: Self.stageFrame(for: layout), contains: { _ in false })
        engine = makeMorphEngine(kind, size: layout.stageSize, scale: screen.backingScaleFactor)

        stage.stageView.contains = { [weak self] p in self?.shapeContains(stagePoint: p) ?? false }
        stage.stageView.addSubview(engine.view)
        engine.morph(to: layout.spec(for: .dormant), motion: .none)
        wireInput()

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screenParametersChanged() }
        }
    }

    public func show() {
        stage.orderFrontRegardless()
        sensor.orderFrontRegardless()
        // The stage must sit above the sensor so that, once active, it receives the clicks.
        stage.order(.above, relativeTo: sensor.windowNumber)
        log.info("Island shown: notch \(String(describing: self.layout.notch.rect)) kind \(String(describing: self.layout.notch.kind))")
    }

    // MARK: - Debug toggles

    public func setEngine(_ kind: MorphEngineKind) {
        guard kind != engineKind else { return }
        engine.view.removeFromSuperview()
        engineKind = kind
        engine = makeMorphEngine(kind, size: layout.stageSize, scale: stage.backingScaleFactor)
        engine.showsOutline = showsOutline
        stage.stageView.addSubview(engine.view)
        engine.morph(to: layout.spec(for: state), motion: .none)
        UserDefaults.standard.set(kind.rawValue, forKey: DebugDefaults.engine)
    }

    public func setShowsOutline(_ on: Bool) {
        showsOutline = on
        engine.showsOutline = on
    }

    /// Screenshot verification only. Normal builds keep the island out of every capture.
    public func setAllowsCapture(_ on: Bool) {
        allowsCapture = on
        let t: NSWindow.SharingType = on ? .readOnly : .none
        stage.sharingType = t
        sensor.sharingType = t
    }

    // MARK: - State

    public func transition(to target: IslandState, motion override: MorphMotion? = nil) {
        guard target != state else { return }
        let from = state
        state = target
        let motion: MorphMotion = override ?? (NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? .reduced
            : .spring(MotionTokens.spring(from: from, to: target)))
        signposter.emitEvent("Morph", "\(from.rawValue, privacy: .public) → \(target.rawValue, privacy: .public)")
        engine.morph(to: layout.spec(for: target), motion: motion)

        if target == .dormant {
            stage.ignoresMouseEvents = true
            removeMonitors()
            cancelCollapse()
        } else if from == .dormant {
            installMonitors()
            updateMouseCapture(at: NSEvent.mouseLocation)
        }
    }

    // MARK: - Input

    private func wireInput() {
        let sv = sensor.sensorView
        sv.onEnter = { [weak self] in self?.pointerEnteredSensor() }
        sv.onExit = { [weak self] in self?.pointerMoved(to: NSEvent.mouseLocation) }
        sv.onMouseDown = { [weak self] in self?.pressed() }
        sv.onRightMouseDown = { [weak self] e in self?.showMenu(for: e, in: sv) }
        stage.stageView.onMouseDown = { [weak self] in self?.pressed() }
        stage.stageView.onRightMouseDown = { [weak self] e in
            guard let self else { return }
            self.showMenu(for: e, in: self.stage.stageView)
        }
    }

    private func pointerEnteredSensor() {
        cancelCollapse()
        guard state == .dormant else { return }
        hoverIntentTask?.cancel()
        hoverIntentTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.hoverIntentDelay)
            guard let self, !Task.isCancelled, self.state == .dormant,
                  self.layout.notch.rect.contains(NSEvent.mouseLocation) else { return }
            self.transition(to: .compact)
        }
    }

    private func pressed() {
        hoverIntentTask?.cancel()
        cancelCollapse()
        if state != .expanded { transition(to: .expanded) }
    }

    /// Monitors exist only while the island is not Dormant, so they cost nothing at rest.
    private func installMonitors() {
        guard monitors.isEmpty else { return }
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved(to: NSEvent.mouseLocation) }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: moves, handler: { [weak self] e in
            MainActor.assumeIsolated { self?.pointerMoved(to: NSEvent.mouseLocation) }
            return e
        }) { monitors.append(m) }
        // A click anywhere else collapses immediately.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.benchmark == nil else { return }
                if !self.isInsideIsland(NSEvent.mouseLocation) { self.transition(to: .dormant) }
            }
        }) { monitors.append(m) }
    }

    private func removeMonitors() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
    }

    private func pointerMoved(to p: CGPoint) {
        guard state != .dormant else {
            if !layout.notch.rect.contains(p) { hoverIntentTask?.cancel() }
            return
        }
        updateMouseCapture(at: p)
        guard benchmark == nil else { return }
        if isInsideIsland(p) {
            cancelCollapse()
        } else if collapseTask == nil {
            collapseTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: Self.collapseGrace)
                guard let self, !Task.isCancelled else { return }
                self.collapseTask = nil
                if !self.isInsideIsland(NSEvent.mouseLocation) { self.transition(to: .dormant) }
            }
        }
    }

    /// Only the shape captures clicks; everywhere else in the stage they fall through to the app below.
    private func updateMouseCapture(at p: CGPoint) {
        let inside = state != .dormant && isInsideIsland(p)
        if stage.ignoresMouseEvents == inside { stage.ignoresMouseEvents = !inside }
    }

    private func cancelCollapse() {
        collapseTask?.cancel()
        collapseTask = nil
    }

    // MARK: - Geometry

    private static func stageFrame(for layout: IslandLayout) -> CGRect {
        let size = layout.stageSize
        return CGRect(x: layout.notch.midX - size.width / 2, y: layout.notch.screenFrame.maxY - size.height,
                      width: size.width, height: size.height)
    }

    /// Hit test against the *target* shape for the current state (what the user is aiming at).
    private func shapeContains(stagePoint p: CGPoint) -> Bool {
        let path = IslandPathBuilder.path(for: layout.spec(for: state), centerX: layout.stageSize.width / 2)
        return path.contains(p)
    }

    /// Global (y-up) point → inside the island (or the notch itself, which is always "ours").
    private func isInsideIsland(_ p: CGPoint) -> Bool {
        if layout.notch.rect.contains(p) { return true }
        let f = stage.frame
        return shapeContains(stagePoint: CGPoint(x: p.x - f.minX, y: f.maxY - p.y))
    }

    private func screenParametersChanged() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let newLayout = IslandLayout(notch: NotchGeometry.compute(for: ScreenMetrics(screen: screen)))
        guard newLayout != layout else { return }
        layout = newLayout
        sensor.setFrame(layout.notch.rect, display: false)
        stage.setFrame(Self.stageFrame(for: layout), display: false)
        engine.view.removeFromSuperview()
        engine = makeMorphEngine(engineKind, size: layout.stageSize, scale: screen.backingScaleFactor)
        engine.showsOutline = showsOutline
        stage.stageView.frame = CGRect(origin: .zero, size: layout.stageSize)
        stage.stageView.addSubview(engine.view)
        engine.morph(to: layout.spec(for: state), motion: .none)
    }

    // MARK: - Debug menu

    private func showMenu(for event: NSEvent, in view: NSView) {
        let menu = NSMenu()
        let header = NSMenuItem(title: "Morph engine", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        for kind in MorphEngineKind.allCases {
            let item = ClosureMenuItem(title: kind.displayName) { [weak self] in self?.setEngine(kind) }
            item.state = kind == engineKind ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let outline = ClosureMenuItem(title: "Show outline") { [weak self] in
            guard let self else { return }
            self.setShowsOutline(!self.showsOutline)
        }
        outline.state = showsOutline ? .on : .off
        menu.addItem(outline)
        let capture = ClosureMenuItem(title: "Allow screen capture") { [weak self] in
            guard let self else { return }
            self.setAllowsCapture(!self.allowsCapture)
        }
        capture.state = allowsCapture ? .on : .off
        menu.addItem(capture)
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "Quit Zenith") { [weak self] in self?.onQuit?() })
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    // MARK: - Benchmark driver (measurement only; never runs unless asked for at launch)

    /// Cycles Dormant → Compact → Expanded → Compact → Dormant `cycles` times, one transition every
    /// `interval`. An interval shorter than the spring's settle time exercises retargeting.
    public func runBenchmark(cycles: Int, interval: Duration, then done: @escaping @MainActor () -> Void) {
        let sequence: [IslandState] = [.compact, .expanded, .compact, .dormant]
        benchmark = Task { @MainActor [weak self] in
            guard let signposter = self?.signposter else { return }
            let run = signposter.beginInterval("Benchmark")
            for _ in 0..<cycles {
                for s in sequence {
                    guard let self, !Task.isCancelled else { return }
                    self.transition(to: s)
                    try? await Task.sleep(for: interval)
                }
            }
            signposter.endInterval("Benchmark", run)
            self?.benchmark = nil
            done()
        }
    }
}

enum DebugDefaults {
    static let engine = "ZenithMorphEngine"
}

/// NSMenuItem that runs a closure (keeps the debug menu free of @objc selector plumbing).
@MainActor
private final class ClosureMenuItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(title: String, handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func run() { handler() }
}
