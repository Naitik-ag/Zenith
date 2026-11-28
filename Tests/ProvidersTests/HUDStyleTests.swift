import Foundation
import IslandCore
@testable import Providers
@testable import IslandUI
import XCTest

final class HUDStyleTests: XCTestCase {
    func testValueText() {
        let v = LevelState(kind: .volume, value: 0.625, decibels: -14.2)
        XCTAssertNil(HUDStyle(value: .none).valueText(for: v))
        XCTAssertEqual(HUDStyle(value: .percent).valueText(for: v), "63%")
        XCTAssertEqual(HUDStyle(value: .decibels).valueText(for: v), "\u{2212}14 dB")
        XCTAssertEqual(HUDStyle(value: .decibels).valueText(for: LevelState(kind: .volume, value: 0.3, muted: true)), "−∞ dB")
        // Brightness has no dB: decibels falls back to a percentage.
        XCTAssertEqual(HUDStyle(value: .decibels).valueText(for: LevelState(kind: .brightness, value: 0.5)), "50%")
        // A device that doesn't report dB falls back to a percentage (no empty slot).
        XCTAssertEqual(HUDStyle(value: .decibels).valueText(for: LevelState(kind: .volume, value: 0.5)), "50%")
    }

    func testLabelAndEarWidth() {
        let v = LevelState(kind: .volume, value: 0.5, deviceName: "AirPods Pro")
        XCTAssertEqual(HUDStyle(label: .title).labelText(for: v), "Sound")
        XCTAssertEqual(HUDStyle(label: .device).labelText(for: v), "AirPods Pro")
        XCTAssertEqual(HUDStyle(label: .device).labelText(for: LevelState(kind: .volume, value: 0.5)), "Sound")
        XCTAssertNil(HUDStyle(label: .none).labelText(for: v))
    }

    @MainActor
    func testEarWidthIsMeasured() {
        let short = LevelState(kind: .volume, value: 0.5, deviceName: "AirPods")
        let long = LevelState(kind: .volume, value: 0.5, deviceName: "LG UltraFine Display Audio")
        let base = HUDMetrics.earWidth(style: HUDStyle(), level: short)
        XCTAssertGreaterThan(HUDMetrics.earWidth(style: HUDStyle(label: .device), level: long), HUDMetrics.earWidth(style: HUDStyle(label: .device), level: short))
        XCTAssertGreaterThanOrEqual(HUDMetrics.earWidth(style: HUDStyle(value: .percent), level: short), base)
        XCTAssertLessThanOrEqual(HUDMetrics.earWidth(style: HUDStyle(label: .device), level: LevelState(kind: .volume, value: 0.5, deviceName: String(repeating: "Very long name ", count: 10))), 200)
        XCTAssertGreaterThanOrEqual(HUDMetrics.earWidth(style: HUDStyle(label: .none), level: short), 64)
    }

    func testDeviceNameDropsOwner() {
        XCTAssertEqual(SystemVolume.tidyName("Debz’s AirPods Pro"), "AirPods Pro")
        XCTAssertEqual(SystemVolume.tidyName("Anna's AirPods Max"), "AirPods Max")
        XCTAssertEqual(SystemVolume.tidyName("MacBook Pro Speakers"), "MacBook Pro Speakers")
    }

    func testCodableRoundTrip() throws {
        let s = HUDStyle(color: .colored, glow: true, gradient: true, label: .device, value: .decibels, overshoot: false)
        let back = try JSONDecoder().decode(HUDStyle.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
    }

    @MainActor
    func testLinkedAndPerKindStyles() {
        let d = UserDefaults(suiteName: "zenith.tests.\(UUID().uuidString)")!
        let prefs = ZenithPreferences(defaults: d)
        XCTAssertTrue(prefs.linkHUDStyles)
        prefs.setHUDStyle(HUDStyle(color: .accent), for: .brightness)
        XCTAssertEqual(prefs.hudStyle(for: .volume).color, .accent)      // linked: applies to all
        XCTAssertEqual(prefs.hudStyle(for: .keyboard).color, .accent)
        prefs.linkHUDStyles = false
        prefs.setHUDStyle(HUDStyle(color: .colored), for: .keyboard)
        XCTAssertEqual(prefs.hudStyle(for: .keyboard).color, .colored)
        XCTAssertEqual(prefs.hudStyle(for: .volume).color, .accent)
        // Persisted.
        let reloaded = ZenithPreferences(defaults: d)
        XCTAssertFalse(reloaded.linkHUDStyles)
        XCTAssertEqual(reloaded.hudStyle(for: .keyboard).color, .colored)
    }
}
