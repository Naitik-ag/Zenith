import Foundation

/// Which picture a headphone, earbud or speaker gets in its connect alert. Names are matched
/// loosely (brands name things inconsistently); unknown devices fall back to headphones.
public enum DeviceArt {
    public enum Kind: String, Sendable, Equatable {
        case airpods, airpods3, airpods4, airpodsPro, airpodsMax
        case beatsBuds, beatsPowerbeats, beatsFit, beatsHeadphones
        /// True-wireless earbuds with stems (OPPO Enco Air, Galaxy Buds, Pixel Buds…).
        case earbuds
        /// Wired earphones and IEMs (USB-C or the headphone jack).
        case wiredEarphones
        case headphones
        case speaker
    }

    public static func kind(name: String, wired: Bool = false) -> Kind {
        if wired { return .wiredEarphones }
        let n = name.lowercased()
        if n.contains("airpods max") { return .airpodsMax }
        if n.contains("airpods pro") { return .airpodsPro }
        if n.contains("airpods 4") { return .airpods4 }
        if n.contains("airpods 3") || n.contains("airpods (3") { return .airpods3 }
        if n.contains("airpods") { return .airpods }
        if n.contains("powerbeats") { return .beatsPowerbeats }
        if n.contains("beats fit") { return .beatsFit }
        if n.contains("beats") && (n.contains("buds") || n.contains("solo buds")) { return .beatsBuds }
        if n.contains("beats") { return .beatsHeadphones }
        let buds = ["buds", "enco", "pods", "tws", "ear (", "nothing ear", "wf-", "elite", "liberty", "soundcore", "earfun", "freebuds"]
        if buds.contains(where: n.contains) { return .earbuds }
        let speakers = ["speaker", "soundlink", "jbl", "boom", "homepod", "flip", "charge", "soundbar", "sonos", "echo"]
        if speakers.contains(where: n.contains) { return .speaker }
        return .headphones
    }

    public static func symbol(_ k: Kind) -> String {
        switch k {
        case .airpods: "airpods"
        case .airpods3: "airpods.gen3"
        case .airpods4: "airpods.gen4"
        case .airpodsPro: "airpodspro"
        case .airpodsMax: "airpodsmax"
        case .beatsBuds: "beats.studiobuds"
        case .beatsPowerbeats: "beats.powerbeats.pro"
        case .beatsFit: "beats.fitpro"
        case .beatsHeadphones: "beats.headphones"
        case .earbuds: "earbuds"
        case .wiredEarphones: "earpods"
        case .headphones: "headphones"
        case .speaker: "hifispeaker.fill"
        }
    }

    public static func symbol(name: String, wired: Bool = false) -> String { symbol(kind(name: name, wired: wired)) }

    /// "USB-C to 3.5mm Headphone Jack Adapter" says what's in the port, not what's in your ears.
    public static func wiredTitle(_ name: String) -> String {
        let n = name.lowercased()
        if n.contains("adapter") || n.contains("jack") || n.contains("headphones") || n == "usb audio" || n.contains("usb audio device") {
            return "Earphones"
        }
        return name
    }

    /// Activity ids for device alerts start with this, so the ears draw them as device art.
    public static let idPrefix = "device."
}
