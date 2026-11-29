import AppKit
import ApplicationServices
import CoreGraphics

/// Event-driven queries about what else is on screen. Nothing here polls: callers ask when an
/// app activates, the Space changes, or the island is about to show.
@MainActor
enum ScreenQueries {
    /// Window bounds from the window server are in global *top-left* coordinates; AppKit is bottom-left.
    static func appKitRect(fromCG r: CGRect) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    /// True when the frontmost app has a window covering `screen` entirely: a full-screen Space,
    /// or a borderless full-screen window (games, video players, presentations).
    static func frontmostAppIsFullScreen(on screen: NSScreen) -> Bool {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return false }
        for w in list {
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let rect = CGRect(dictionaryRepresentation: b as CFDictionary) else { continue }
            if appKitRect(fromCG: rect).insetBy(dx: 1, dy: 1).contains(screen.frame.insetBy(dx: 2, dy: 2)) { return true }
        }
        return false
    }

    /// Menu-bar items the notchless pill must not cover. Status items are windows at the status
    /// level (readable without any permission). App menus are only visible through Accessibility,
    /// so they're included when Zenith is trusted (M2 asks for it for HUDs) and skipped otherwise.
    static func menuBarObstructions(on screen: NSScreen) -> [CGRect] {
        var rects: [CGRect] = []
        let strip = CGRect(x: screen.frame.minX, y: screen.frame.maxY - 40, width: screen.frame.width, height: 40)
        let myPID = ProcessInfo.processInfo.processIdentifier
        if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] {
            for w in list {
                guard (w[kCGWindowLayer as String] as? Int) == Int(CGWindowLevelForKey(.statusWindow)),
                      (w[kCGWindowOwnerPID as String] as? pid_t) != myPID,
                      let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                      let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { continue }
                let a = appKitRect(fromCG: r)
                if a.intersects(strip), a.width < screen.frame.width / 2 { rects.append(a) }
            }
        }
        if AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication {
            let ax = AXUIElementCreateApplication(app.processIdentifier)
            var bar: CFTypeRef?
            if AXUIElementCopyAttributeValue(ax, kAXMenuBarAttribute as CFString, &bar) == .success, let bar {
                var children: CFTypeRef?
                if AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &children) == .success,
                   let items = children as? [AXUIElement] {
                    for item in items {
                        var pos: CFTypeRef?, size: CFTypeRef?
                        guard AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &pos) == .success,
                              AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &size) == .success else { continue }
                        var p = CGPoint.zero, s = CGSize.zero
                        AXValueGetValue(pos as! AXValue, .cgPoint, &p)
                        AXValueGetValue(size as! AXValue, .cgSize, &s)
                        let a = appKitRect(fromCG: CGRect(origin: p, size: s))
                        if a.intersects(strip) { rects.append(a) }
                    }
                }
            }
        }
        return rects
    }
}

/// Mission Control open/closed, from the Dock's own accessibility notifications (the same ones
/// window managers use). Event-driven: nothing runs until Mission Control opens or closes.
/// Needs Accessibility (Zenith already asks for it to replace the volume HUD); without it this is inert.
@MainActor
final class MissionControlWatcher {
    private(set) var isActive = false { didSet { if isActive != oldValue { onChange(isActive) } } }
    var onChange: (Bool) -> Void = { _ in }
    private var observer: AXObserver?
    private var dockPID: pid_t = 0
    private static let shows = ["AXExposeShowAllWindows", "AXExposeShowFrontWindows", "AXExposeShowDesktop"]
    private static let exit = "AXExposeExit"

    func start() {
        guard observer == nil, AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return }
        dockPID = dock.processIdentifier
        var obs: AXObserver?
        let callback: AXObserverCallback = { _, _, name, refcon in
            guard let refcon else { return }
            let me = Unmanaged<MissionControlWatcher>.fromOpaque(refcon).takeUnretainedValue()
            let n = name as String
            MainActor.assumeIsolated { me.isActive = n != MissionControlWatcher.exit }
        }
        guard AXObserverCreate(dockPID, callback, &obs) == .success, let obs else { return }
        let app = AXUIElementCreateApplication(dockPID)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for n in Self.shows + [Self.exit] { AXObserverAddNotification(obs, app, n as CFString, refcon) }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        observer = obs
    }

    func stop() {
        if let obs = observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        }
        observer = nil
        isActive = false
    }

    /// A Space switch always ends Mission Control (in case its exit notification was missed).
    func spaceChanged() { isActive = false }
}

@MainActor
enum GameDetection {
    private static var cache: [String: Bool] = [:]

    /// Whether an app is a game: its App Store category (`LSApplicationCategoryType`) is Games or a
    /// games subcategory ("public.app-category.action-games"). Read once per app.
    static func isGame(_ app: NSRunningApplication?) -> Bool {
        guard let app, let id = app.bundleIdentifier else { return false }
        if let hit = cache[id] { return hit }
        let category = app.bundleURL.flatMap { Bundle(url: $0)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String } ?? ""
        let game = category.hasSuffix("games")
        cache[id] = game
        return game
    }
}
