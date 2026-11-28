import AppKit
import IslandCore

/// Shared configuration for every Zenith window (PLAN.md §4.3, §6.3).
///
/// - Non-activating: never becomes key or main, never steals focus.
/// - Level just above the menu bar (`.statusBar + 1`) but far below pop-up menus (101),
///   system alerts, password prompts and the lock screen.
/// - On every Space, stationary during Space switches/Mission Control, allowed over full-screen apps.
/// - Hidden from screenshots and screen sharing (`sharingType = .none`) unless the user allows it.
@MainActor
open class IslandPanel: NSPanel {
    public static let islandLevel = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)

    public init(frame: CGRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = Self.islandLevel
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        isMovable = false
        isMovableByWindowBackground = false
        becomesKeyOnlyIfNeeded = true
        sharingType = .none
    }

    override open var canBecomeKey: Bool { false }
    override open var canBecomeMain: Bool { false }

    /// Borderless windows are normally pushed below the menu bar; the island must sit on top of it.
    override open func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// A window exactly over the camera housing whose only job is to notice the pointer.
/// An `NSTrackingArea` costs nothing until the cursor enters it, so this is free while idle.
/// It covers the notch rect only: nothing in the menu bar or in app windows below is ever blocked.
@MainActor
public final class SensorPanel: IslandPanel {
    public let sensorView = SensorView()

    public override init(frame: CGRect) {
        super.init(frame: frame)
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = false
        contentView = sensorView
    }
}

@MainActor
public final class SensorView: NSView {
    public var onEnter: (() -> Void)?
    public var onExit: (() -> Void)?
    public var onMouseDown: (() -> Void)?
    public var onRightMouseDown: ((NSEvent) -> Void)?

    public override init(frame: NSRect) {
        super.init(frame: frame)
        // .inVisibleRect keeps the area in sync with the view; .activeAlways because we are never key.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    convenience init() { self.init(frame: .zero) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    public override func mouseEntered(with event: NSEvent) { onEnter?() }
    public override func mouseExited(with event: NSEvent) { onExit?() }
    // Respond on press-down, not release (§4.2).
    public override func mouseDown(with event: NSEvent) { onMouseDown?() }
    public override func rightMouseDown(with event: NSEvent) { onRightMouseDown?(event) }
}

/// The big transparent stage the island is drawn in. Fixed at the largest state's size and never
/// resized per frame (window-server resizes are expensive and janky). It ignores the mouse while
/// Dormant; when active, the controller flips `ignoresMouseEvents` with the pointer so only the
/// shape itself captures clicks, and `hitTest` refuses anything outside the shape as a backstop.
@MainActor
public final class StagePanel: IslandPanel {
    public let stageView: StageView

    public init(frame: CGRect, contains: @escaping @MainActor (CGPoint) -> Bool) {
        stageView = StageView(frame: CGRect(origin: .zero, size: frame.size), contains: contains)
        super.init(frame: frame)
        ignoresMouseEvents = true
        contentView = stageView
    }
}

@MainActor
public final class StageView: NSView {
    /// Point-in-shape test in this view's y-down coordinate space (top of screen = 0).
    var contains: @MainActor (CGPoint) -> Bool
    public var onMouseDown: (() -> Void)?
    public var onRightMouseDown: ((NSEvent) -> Void)?

    init(frame: CGRect, contains: @escaping @MainActor (CGPoint) -> Bool) {
        self.contains = contains
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public override var isFlipped: Bool { true }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        // `point` is in the superview's (the window frame view's, y-up) coordinates.
        let local = convert(point, from: superview)
        guard contains(local) else { return nil }
        return self
    }

    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    public override func mouseDown(with event: NSEvent) { onMouseDown?() }
    public override func rightMouseDown(with event: NSEvent) { onRightMouseDown?(event) }
}
