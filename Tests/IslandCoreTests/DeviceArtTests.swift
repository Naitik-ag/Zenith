import Testing
@testable import IslandCore

@Suite("Device art")
struct DeviceArtTests {
    @Test func appleAndBeats() {
        #expect(DeviceArt.kind(name: "AirPods Pro") == .airpodsPro)
        #expect(DeviceArt.kind(name: "AirPods Max") == .airpodsMax)
        #expect(DeviceArt.kind(name: "AirPods 4") == .airpods4)
        #expect(DeviceArt.kind(name: "Powerbeats Pro") == .beatsPowerbeats)
        #expect(DeviceArt.kind(name: "Beats Studio Buds +") == .beatsBuds)
        #expect(DeviceArt.kind(name: "Beats Studio Pro") == .beatsHeadphones)
    }

    @Test func otherBrands() {
        #expect(DeviceArt.kind(name: "OPPO Enco Air5 Pro") == .earbuds)
        #expect(DeviceArt.kind(name: "Galaxy Buds2 Pro") == .earbuds)
        #expect(DeviceArt.kind(name: "WH-1000XM5") == .headphones)
        #expect(DeviceArt.kind(name: "JBL Flip 6") == .speaker)
        #expect(DeviceArt.kind(name: "Mystery Device") == .headphones)
    }

    @Test func wired() {
        #expect(DeviceArt.kind(name: "USB-C to 3.5mm Headphone Jack Adapter", wired: true) == .wiredEarphones)
        #expect(DeviceArt.wiredTitle("USB-C to 3.5mm Headphone Jack Adapter") == "Earphones")
        #expect(DeviceArt.wiredTitle("Moondrop Dawn Pro") == "Moondrop Dawn Pro")
        #expect(DeviceArt.symbol(.wiredEarphones) == "earpods")
    }
}
