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
        collectionBehavior = Self.behavior(showInFullScreen: false)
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

    /// Without `.fullScreenAuxiliary` the window simply isn't present in other apps' full-screen
    /// Spaces: hiding there costs nothing at runtime (§3.1 "hidden in full-screen apps by default").
    public static func behavior(showInFullScreen: Bool) -> NSWindow.CollectionBehavior {
        var b: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        if showInFullScreen { b.insert(.fullScreenAuxiliary) }
        return b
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

/// What a view does with files dragged onto it (the island forwards these to the tray).
@MainActor
struct DropHandler {
    var entered: () -> Void
    var exited: () -> Void
    var perform: ([URL]) -> Bool
}

/// A Zenith view that can take files dragged onto the island. Registers for file URLs only while
/// the tray is on, so with it off a drag over the notch passes straight through.
@MainActor
protocol DropTarget: NSView {
    var dropHandler: DropHandler? { get set }
    var acceptsFiles: Bool { get set }
}

extension DropTarget {
    func updateDragRegistration() {
        if acceptsFiles { registerForDraggedTypes([.fileURL]) } else { unregisterDraggedTypes() }
    }

    static func fileURLs(from info: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        return info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
    }

    func dropEntered(_ info: NSDraggingInfo) -> NSDragOperation {
        guard acceptsFiles, !Self.fileURLs(from: info).isEmpty else { return [] }
        dropHandler?.entered()
        return .copy
    }

    func dropPerform(_ info: NSDraggingInfo) -> Bool {
        let urls = Self.fileURLs(from: info)
        guard acceptsFiles, !urls.isEmpty else { return false }
        return dropHandler?.perform(urls) ?? false
    }
}

@MainActor
public final class SensorView: NSView, DropTarget {
    var dropHandler: DropHandler?
    var acceptsFiles = false { didSet { if acceptsFiles != oldValue { updateDragRegistration() } } }
    public override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { dropEntered(sender) }
    public override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { acceptsFiles ? .copy : [] }
    public override func draggingExited(_ sender: NSDraggingInfo?) { dropHandler?.exited() }
    public override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { dropPerform(sender) }

    public var onEnter: ((NSEvent) -> Void)?
    public var onMove: ((NSEvent) -> Void)?
    public var onExit: (() -> Void)?
    public var onMouseDown: (() -> Void)?
    public var onRightMouseDown: ((NSEvent) -> Void)?
    public var onScroll: ((NSEvent) -> Void)?
    public var accessibilityText = "Zenith"

    public override init(frame: NSRect) {
        super.init(frame: frame)
        // .inVisibleRect keeps the area in sync with the view; .activeAlways because we are never key.
        // .mouseMoved only fires while the pointer is inside this small rect (hover-intent speed).
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    convenience init() { self.init(frame: .zero) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    public override func mouseEntered(with event: NSEvent) { onEnter?(event) }
    public override func mouseMoved(with event: NSEvent) { onMove?(event) }
    public override func mouseExited(with event: NSEvent) { onExit?() }
    // Respond on press-down, not release (§4.2).
    public override func mouseDown(with event: NSEvent) { onMouseDown?() }
    public override func rightMouseDown(with event: NSEvent) { onRightMouseDown?(event) }
    public override func scrollWheel(with event: NSEvent) { onScroll?(event) }

    public override func accessibilityLabel() -> String? { accessibilityText }
    public override func accessibilityPerformPress() -> Bool { onMouseDown?(); return true }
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
public final class StageView: NSView, DropTarget {
    var dropHandler: DropHandler?
    var acceptsFiles = false { didSet { if acceptsFiles != oldValue { updateDragRegistration() } } }
    public override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        DragWatcher.trace("stage entered at \(convert(sender.draggingLocation, from: nil)) contains=\(contains(convert(sender.draggingLocation, from: nil))) accepts=\(acceptsFiles)")
        return contains(convert(sender.draggingLocation, from: nil)) ? dropEntered(sender) : []
    }
    public override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        // Only the island's shape takes the drop; the rest of the stage is empty air.
        let inside = acceptsFiles && contains(convert(sender.draggingLocation, from: nil))
        DragWatcher.trace("stage updated inside=\(inside)")
        if !inside { dropHandler?.exited() } else { dropHandler?.entered() }
        return inside ? .copy : []
    }
    public override func draggingExited(_ sender: NSDraggingInfo?) { dropHandler?.exited() }
    public override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        DragWatcher.trace("stage perform")
        return contains(convert(sender.draggingLocation, from: nil)) && dropPerform(sender)
    }

    /// Point-in-shape test in this view's y-down coordinate space (top of screen = 0).
    var contains: @MainActor (CGPoint) -> Bool
    public var onMouseDown: (() -> Void)?
    public var onRightMouseDown: ((NSEvent) -> Void)?
    public var onScroll: ((NSEvent) -> Void)?
    public var accessibilityText = "Zenith"

    init(frame: CGRect, contains: @escaping @MainActor (CGPoint) -> Bool) {
        self.contains = contains
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = .clear
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public override var isFlipped: Bool { true }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        // `point` is in the superview's (the window frame view's, y-up) coordinates.
        let local = convert(point, from: superview)
        guard contains(local) else { return nil }
        // Panel content (SwiftUI buttons) gets its clicks; anywhere else on the shape is ours.
        if let hit = super.hitTest(point), hit !== self, !(hit is IslandSurfaceView) { return hit }
        return self
    }

    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    public override func mouseDown(with event: NSEvent) { onMouseDown?() }
    public override func rightMouseDown(with event: NSEvent) { onRightMouseDown?(event) }
    public override func scrollWheel(with event: NSEvent) { onScroll?(event) }
    public override func accessibilityLabel() -> String? { accessibilityText }
}
