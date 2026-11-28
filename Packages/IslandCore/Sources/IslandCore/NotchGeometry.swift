import CoreGraphics

/// Everything the geometry code needs to know about a screen, decoupled from `NSScreen`
/// so it can be unit-tested with fixtures. All rects are in AppKit global coordinates
/// (origin bottom-left, y up), the same space `NSScreen.frame` uses.
public struct ScreenMetrics: Sendable, Equatable {
    public var frame: CGRect
    /// `NSScreen.safeAreaInsets.top`. Non-zero only on screens with a camera housing.
    public var safeAreaTop: CGFloat
    /// `NSScreen.auxiliaryTopLeftArea`: the menu-bar strip left of the notch.
    public var auxiliaryTopLeft: CGRect?
    /// `NSScreen.auxiliaryTopRightArea`: the menu-bar strip right of the notch.
    public var auxiliaryTopRight: CGRect?
    /// Menu bar height on this screen (`frame.maxY - visibleFrame.maxY`, or the status bar thickness).
    public var menuBarHeight: CGFloat
    public var backingScale: CGFloat
    /// `CGDirectDisplayID`, stable across resolution changes; 0 in fixtures.
    public var displayID: UInt32 = 0
    /// The user set the menu bar to hide automatically (the visible frame reaches the top edge).
    public var menuBarAutoHides = false

    public init(
        frame: CGRect,
        safeAreaTop: CGFloat,
        auxiliaryTopLeft: CGRect?,
        auxiliaryTopRight: CGRect?,
        menuBarHeight: CGFloat,
        backingScale: CGFloat
    ) {
        self.frame = frame
        self.safeAreaTop = safeAreaTop
        self.auxiliaryTopLeft = auxiliaryTopLeft
        self.auxiliaryTopRight = auxiliaryTopRight
        self.menuBarHeight = menuBarHeight
        self.backingScale = backingScale
    }
}

/// The hardware notch (or, on notchless screens, the pill we draw in its place).
public struct NotchGeometry: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// A real camera housing. At rest the island is drawn exactly inside it, so it is invisible.
        case notch
        /// No housing: a floating pill centred in the menu bar. Hidden at rest.
        case pill
    }

    public var kind: Kind
    /// On a pill screen with an auto-hiding menu bar the pill would float over app content, so
    /// the resting Compact island is hidden there (Peek and Expanded still show). §4.3
    public var hidesAtRest = false
    /// Global AppKit coordinates (y up). `rect.maxY == screen.frame.maxY`.
    public var rect: CGRect
    /// The screen the geometry was computed for.
    public var screenFrame: CGRect

    public var width: CGFloat { rect.width }
    public var height: CGFloat { rect.height }
    public var midX: CGFloat { rect.midX }

    public init(kind: Kind, rect: CGRect, screenFrame: CGRect) {
        self.kind = kind
        self.rect = rect
        self.screenFrame = screenFrame
    }

    /// Default pill size on notchless screens. Width matches the 14"/16" MacBook Pro notch
    /// so the island feels the same on every Mac; height follows the menu bar.
    public static let pillWidth: CGFloat = 185

    /// Computes the notch rect from the auxiliary areas either side of it.
    ///
    /// The notch spans the gap between `auxiliaryTopLeftArea.maxX` and `auxiliaryTopRightArea.minX`,
    /// and is `safeAreaInsets.top` tall. Anything inconsistent (missing areas, zero or negative gap)
    /// falls back to the notchless pill, so a weird display can never produce a broken island.
    public static func compute(for screen: ScreenMetrics) -> NotchGeometry {
        let frame = screen.frame
        if screen.safeAreaTop > 0,
           let left = screen.auxiliaryTopLeft,
           let right = screen.auxiliaryTopRight {
            let minX = left.maxX
            let maxX = right.minX
            let width = maxX - minX
            if width > 0, width < frame.width / 2 {
                let height = screen.safeAreaTop
                let rect = CGRect(x: minX, y: frame.maxY - height, width: width, height: height)
                return NotchGeometry(kind: .notch, rect: rect.pixelAligned(scale: screen.backingScale), screenFrame: frame)
            }
        }
        let height = max(screen.menuBarHeight, 22)
        let width = min(pillWidth, frame.width / 3)
        let rect = CGRect(x: frame.midX - width / 2, y: frame.maxY - height, width: width, height: height)
        var pill = NotchGeometry(kind: .pill, rect: rect.pixelAligned(scale: screen.backingScale), screenFrame: frame)
        pill.hidesAtRest = screen.menuBarAutoHides
        return pill
    }
}

extension NotchGeometry {
    /// Smallest pill worth showing; below this the content can't fit, so the pill hides instead.
    public static let minimumPillWidth: CGFloat = 120
    /// Breathing room kept between the pill and any menu-bar item.
    public static let pillClearance: CGFloat = 8

    /// Places the notchless pill dead centre in the menu bar, shrinking it (symmetrically, so it
    /// stays centred) until it clears every obstruction: app menus on the left, status items on the
    /// right. Returns `nil` when even the minimum pill would collide, and the pill hides (§4.3).
    /// Real notches are never moved: the hardware decides where they are.
    public func placed(avoiding obstructions: [CGRect]) -> NotchGeometry? {
        guard kind == .pill else { return self }
        let cx = rect.midX
        var halfWidth = rect.width / 2
        for o in obstructions where o.minY < rect.maxY && o.maxY > rect.minY { // same strip as the pill
            if o.maxX <= cx {
                halfWidth = min(halfWidth, cx - o.maxX - Self.pillClearance)
            } else if o.minX >= cx {
                halfWidth = min(halfWidth, o.minX - cx - Self.pillClearance)
            } else {
                return nil // an item straddles the centre
            }
        }
        guard halfWidth * 2 >= Self.minimumPillWidth else { return nil }
        var g = self
        g.rect = CGRect(x: cx - halfWidth, y: rect.minY, width: halfWidth * 2, height: rect.height)
        return g
    }
}

extension CGRect {
    /// Snaps every edge to the nearest device pixel, so a 1x/2x/3x screen never gets a
    /// half-covered pixel row (which shows as a grey hairline next to the notch).
    public func pixelAligned(scale: CGFloat) -> CGRect {
        guard scale > 0 else { return self }
        let minX = (self.minX * scale).rounded() / scale
        let minY = (self.minY * scale).rounded() / scale
        let maxX = (self.maxX * scale).rounded() / scale
        let maxY = (self.maxY * scale).rounded() / scale
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

#if canImport(AppKit)
import AppKit

extension ScreenMetrics {
    @MainActor
    public init(screen: NSScreen) {
        let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
        self.init(
            frame: screen.frame,
            safeAreaTop: screen.safeAreaInsets.top,
            auxiliaryTopLeft: screen.auxiliaryTopLeftArea,
            auxiliaryTopRight: screen.auxiliaryTopRightArea,
            menuBarHeight: menuBar > 0 ? menuBar : NSStatusBar.system.thickness,
            backingScale: screen.backingScaleFactor
        )
        menuBarAutoHides = menuBar <= 0
        displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
#endif
