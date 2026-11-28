import AppKit
import IslandCore

/// The pointer location, nudged inside the screen at the top edge (see `PointerClamp`).
@MainActor
enum Pointer {
    static var location: CGPoint { PointerClamp.clamped(NSEvent.mouseLocation, screens: NSScreen.screens.map(\.frame)) }
}
