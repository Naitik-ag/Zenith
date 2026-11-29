import CoreGraphics
import Foundation
import Testing
@testable import IslandCore

@Suite("File tray rules")
struct ShelfRulesTests {
    let a = URL(fileURLWithPath: "/tmp/zenith-a.txt")
    let b = URL(fileURLWithPath: "/tmp/zenith-b.png")
    let c = URL(fileURLWithPath: "/tmp/zenith-c")

    @Test func newestFirstInDropOrder() {
        let one = ShelfRules.adding([a], to: [])
        let two = ShelfRules.adding([b, c], to: one)
        #expect(two.map(\.url) == [b, c, a])
    }

    @Test func droppingAgainMovesToFrontKeepingIdentity() {
        let first = ShelfRules.adding([a, b], to: [])
        let again = ShelfRules.adding([b], to: first)
        #expect(again.map(\.url) == [b, a])
        #expect(again[0].id == first[1].id)
    }

    @Test func duplicatesInOneDropCollapse() {
        let dotted = URL(fileURLWithPath: "/tmp/./zenith-a.txt")
        #expect(ShelfRules.adding([a, dotted, a], to: []).count == 1)
    }

    @Test func ignoresNonFileURLs() {
        #expect(ShelfRules.adding([URL(string: "https://example.com")!], to: []).isEmpty)
    }

    @Test func capped() {
        let many = (0..<50).map { URL(fileURLWithPath: "/tmp/zenith-\($0)") }
        let tray = ShelfRules.adding(many, to: [])
        #expect(tray.count == ShelfRules.capacity)
        #expect(tray.first?.url == many.first)
    }

    @Test func nearNotchZone() {
        // 1512 × 982 screen, notch centred at 756, top edge at y = 982.
        #expect(ShelfRules.isNearNotch(CGPoint(x: 756, y: 970), notchMidX: 756, top: 982))
        #expect(ShelfRules.isNearNotch(CGPoint(x: 1000, y: 920), notchMidX: 756, top: 982))
        #expect(!ShelfRules.isNearNotch(CGPoint(x: 756, y: 880), notchMidX: 756, top: 982))   // too far down
        #expect(!ShelfRules.isNearNotch(CGPoint(x: 1200, y: 975), notchMidX: 756, top: 982))  // too far sideways
    }

    @Test func summaries() {
        #expect(ShelfRules.summary(files: 1, folders: 0) == "1 file")
        #expect(ShelfRules.summary(files: 3, folders: 0) == "3 files")
        #expect(ShelfRules.summary(files: 0, folders: 2) == "2 folders")
        #expect(ShelfRules.summary(files: 2, folders: 1) == "3 items")
    }
}
