import IslandCore
import XCTest

final class IslandMaterialTests: XCTestCase {
    func testFrostedBecomesGlass() {
        XCTAssertEqual(IslandMaterial(stored: "frosted"), .glass)
        XCTAssertEqual(IslandMaterial(stored: "blur"), .blur)
        XCTAssertEqual(IslandMaterial(stored: nil), .black)
        XCTAssertEqual(IslandMaterial.allCases, [.black, .glass, .blur])
    }

    func testEveryStyleHasTheSameStops() {
        for m in IslandMaterial.allCases {
            XCTAssertEqual(m.tintStops.count, IslandMaterial.stopCount, "\(m)")
            XCTAssertEqual(m.tintStops.first?.position, 0)
            XCTAssertEqual(m.tintStops.last?.position, 1)
        }
    }

    func testBlurIsStillAStraightFade() {
        // Unchanged from 1.0: 0.95 under the band to 0.22 at the bottom, linear.
        for s in IslandMaterial.blur.tintStops {
            XCTAssertEqual(s.alpha, 0.95 - 0.73 * s.position, accuracy: 1e-9)
        }
    }

    func testGlassClearsFasterThanBlur() {
        func alpha(_ m: IslandMaterial, at p: Double) -> Double {
            let s = m.tintStops
            let i = s.lastIndex { $0.position <= p } ?? 0
            guard i + 1 < s.count else { return s[i].alpha }
            let f = (p - s[i].position) / (s[i + 1].position - s[i].position)
            return s[i].alpha + f * (s[i + 1].alpha - s[i].alpha)
        }
        XCTAssertEqual(alpha(.glass, at: 0), 1, "starts black under the band")
        XCTAssertLessThan(alpha(.glass, at: 0.4), alpha(.blur, at: 0.4) - 0.3, "clear by the middle, while Blur is still dark")
        XCTAssertGreaterThan(IslandMaterial.glass.rimOpacity, 0)
        XCTAssertEqual(IslandMaterial.blur.rimOpacity, 0)
    }
}
