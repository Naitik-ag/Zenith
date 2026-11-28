import CoreGraphics
import Testing
@testable import IslandCore

/// Fixtures captured from real hardware (`NSScreen` dumps).
enum Fixtures {
    /// 14" MacBook Pro (M1 Pro), default "looks like 1728 × 1117", macOS 27.2.
    static let mbp14 = ScreenMetrics(
        frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
        safeAreaTop: 32,
        auxiliaryTopLeft: CGRect(x: 0, y: 1085, width: 771.5, height: 32),
        auxiliaryTopRight: CGRect(x: 956.5, y: 1085, width: 771.5, height: 32),
        menuBarHeight: 33,
        backingScale: 2
    )

    /// Notchless 27" external display placed above-right of the laptop (non-zero origin).
    static let external = ScreenMetrics(
        frame: CGRect(x: 1728, y: 400, width: 2560, height: 1440),
        safeAreaTop: 0,
        auxiliaryTopLeft: nil,
        auxiliaryTopRight: nil,
        menuBarHeight: 25,
        backingScale: 2
    )
}

@Suite("Notch geometry")
struct NotchGeometryTests {
    @Test func notchRectMatchesAuxiliaryGap() {
        let g = NotchGeometry.compute(for: Fixtures.mbp14)
        #expect(g.kind == .notch)
        #expect(g.rect == CGRect(x: 771.5, y: 1085, width: 185, height: 32))
        #expect(g.rect.maxY == Fixtures.mbp14.frame.maxY)
        #expect(g.midX == 864) // centred on the 1728pt-wide screen
    }

    @Test func notchlessScreenGetsCentredPill() {
        let g = NotchGeometry.compute(for: Fixtures.external)
        #expect(g.kind == .pill)
        #expect(g.rect.midX == Fixtures.external.frame.midX)
        #expect(g.rect.maxY == Fixtures.external.frame.maxY)
        #expect(g.height == 25)
        #expect(g.width == NotchGeometry.pillWidth)
    }

    @Test func inconsistentAuxiliaryAreasFallBackToPill() {
        var m = Fixtures.mbp14
        m.auxiliaryTopRight = CGRect(x: 700, y: 1085, width: 1028, height: 32) // overlaps left area
        #expect(NotchGeometry.compute(for: m).kind == .pill)

        m = Fixtures.mbp14
        m.auxiliaryTopLeft = nil
        #expect(NotchGeometry.compute(for: m).kind == .pill)
    }

    @Test func rectsSnapToDevicePixels() {
        var m = Fixtures.mbp14
        m.auxiliaryTopLeft = CGRect(x: 0, y: 1085, width: 771.3, height: 32)
        let g = NotchGeometry.compute(for: m)
        #expect(g.rect.minX == 771.5) // 1542.6 px → 1543 px
        let oneX = CGRect(x: 10.4, y: 0, width: 5.2, height: 1).pixelAligned(scale: 1)
        #expect(oneX == CGRect(x: 10, y: 0, width: 6, height: 1))
    }
}
