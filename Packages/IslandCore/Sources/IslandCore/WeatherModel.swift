import Foundation

/// Today's weather for the idle panel (Open-Meteo; ADR 0012).
public struct WeatherSnapshot: Equatable, Sendable {
    public var place: String
    public var temperature: Double
    public var high: Double
    public var low: Double
    /// WMO weather interpretation code.
    public var code: Int
    public var isDay: Bool
    /// Today's highest chance of precipitation, 0…100.
    public var precipitationChance: Int?
    public var fahrenheit: Bool
    public var fetchedAt: Date

    public init(place: String, temperature: Double, high: Double, low: Double, code: Int, isDay: Bool,
                precipitationChance: Int?, fahrenheit: Bool, fetchedAt: Date = Date()) {
        self.place = place
        self.temperature = temperature
        self.high = high
        self.low = low
        self.code = code
        self.isDay = isDay
        self.precipitationChance = precipitationChance
        self.fahrenheit = fahrenheit
        self.fetchedAt = fetchedAt
    }

    public var symbol: String { WeatherRules.symbol(code: code, isDay: isDay) }
    public var condition: String { WeatherRules.condition(code: code) }
    public var temperatureText: String { WeatherRules.degrees(temperature) }
    public var rangeText: String { "↑\(WeatherRules.degrees(high)) ↓\(WeatherRules.degrees(low))" }
    /// Older than 3 h (after sleep, overnight): hidden until the fresh fetch lands, so a stale
    /// number never shows and then jumps.
    public var isOld: Bool { Date().timeIntervalSince(fetchedAt) > 3 * 3600 }
}

public enum WeatherRules {
    /// Refresh at most this often (and only when the panel is used).
    public static let maxAge: TimeInterval = 30 * 60

    public static func isStale(_ s: WeatherSnapshot?, now: Date = Date()) -> Bool {
        guard let s else { return true }
        return now.timeIntervalSince(s.fetchedAt) > maxAge
    }

    public static func degrees(_ t: Double) -> String { "\(Int(t.rounded()))°" }

    /// Coordinates are rounded to ~1 km before they leave the Mac.
    public static func rounded(_ v: Double) -> Double { (v * 100).rounded() / 100 }

    /// SF Symbols for WMO codes (https://open-meteo.com/en/docs, "WMO Weather interpretation codes").
    public static func symbol(code: Int, isDay: Bool) -> String {
        switch code {
        case 0: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51, 53, 55, 56, 57: "cloud.drizzle.fill"
        case 61, 63, 66, 80, 81: "cloud.rain.fill"
        case 65, 67, 82: "cloud.heavyrain.fill"
        case 71, 73, 75, 77, 85, 86: "cloud.snow.fill"
        case 95: "cloud.bolt.fill"
        case 96, 99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }

    public static func condition(code: Int) -> String {
        switch code {
        case 0: "Clear"
        case 1: "Mostly clear"
        case 2: "Partly cloudy"
        case 3: "Cloudy"
        case 45, 48: "Fog"
        case 51, 53, 55: "Drizzle"
        case 56, 57: "Icy drizzle"
        case 61, 63: "Rain"
        case 65: "Heavy rain"
        case 66, 67: "Icy rain"
        case 71, 73: "Snow"
        case 75: "Heavy snow"
        case 77: "Snow grains"
        case 80, 81: "Showers"
        case 82: "Heavy showers"
        case 85, 86: "Snow showers"
        case 95: "Storm"
        case 96, 99: "Hailstorm"
        default: "—"
        }
    }

    /// "Rain likely" lines only when it matters (≥ 30%).
    public static func precipitationText(_ chance: Int?) -> String? {
        guard let c = chance, c >= 30 else { return nil }
        return "\(c)% chance of rain"
    }

    /// Parses Open-Meteo's forecast response.
    public static func parseForecast(_ data: Data, place: String, fahrenheit: Bool, now: Date = Date()) -> WeatherSnapshot? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let current = root["current"] as? [String: Any],
              let daily = root["daily"] as? [String: Any],
              let t = (current["temperature_2m"] as? NSNumber)?.doubleValue,
              let code = (current["weather_code"] as? NSNumber)?.intValue,
              let hi = (daily["temperature_2m_max"] as? [NSNumber])?.first?.doubleValue,
              let lo = (daily["temperature_2m_min"] as? [NSNumber])?.first?.doubleValue else { return nil }
        let isDay = ((current["is_day"] as? NSNumber)?.intValue ?? 1) == 1
        let rain = (daily["precipitation_probability_max"] as? [Any])?.first.flatMap { ($0 as? NSNumber)?.intValue }
        return WeatherSnapshot(place: place, temperature: t, high: hi, low: lo, code: code, isDay: isDay,
                               precipitationChance: rain, fahrenheit: fahrenheit, fetchedAt: now)
    }

    public struct Place: Equatable, Sendable {
        public var name: String
        public var latitude: Double
        public var longitude: Double
        public init(name: String, latitude: Double, longitude: Double) {
            self.name = name
            self.latitude = latitude
            self.longitude = longitude
        }
    }

    /// Parses Open-Meteo's geocoding response: "Berlin, Germany".
    public static func parsePlace(_ data: Data) -> Place? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let first = (root["results"] as? [[String: Any]])?.first,
              let name = first["name"] as? String,
              let lat = (first["latitude"] as? NSNumber)?.doubleValue,
              let lon = (first["longitude"] as? NSNumber)?.doubleValue else { return nil }
        let country = first["country"] as? String
        return Place(name: [name, country].compactMap { $0 }.joined(separator: ", "), latitude: lat, longitude: lon)
    }
}
