import Foundation
import IslandCore
import os

/// Today's weather from Open-Meteo (no key, no account). Opt-in: the city the user types in Settings
/// is looked up once; forecasts then send only coordinates rounded to ~1 km (ADR 0012).
///
/// Cost: no timers. A fetch happens when the panel opens and the last one is over 30 minutes old,
/// so a Mac nobody's looking at makes no requests at all.
@MainActor
public final class WeatherProvider {
    public private(set) var snapshot: WeatherSnapshot?
    public var onUpdate: (WeatherSnapshot?) -> Void = { _ in }
    private var place: WeatherRules.Place?
    private var task: Task<Void, Never>?
    private let session: URLSession
    private let log = Logger(subsystem: "dev.debz.zenith", category: "weather")

    public init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        config.httpAdditionalHeaders = ["User-Agent": "Zenith (macOS)"]
        session = URLSession(configuration: config)
    }

    /// System Settings › Language & Region › Temperature (not just the measurement system).
    public var fahrenheit: Bool { UnitTemperature(forLocale: .current, usage: .weather) == .fahrenheit }

    public func start(place: WeatherRules.Place?) {
        self.place = place
        refreshIfStale()
    }

    public func stop() {
        task?.cancel()
        task = nil
        place = nil
        snapshot = nil
        onUpdate(nil)
    }

    /// Called when the panel opens (the only time weather is looked at).
    public func refreshIfStale() {
        guard let place, task == nil, WeatherRules.isStale(snapshot) else { return }
        task = Task { @MainActor [weak self] in
            defer { self?.task = nil }
            guard let self else { return }
            var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
            c.queryItems = [
                .init(name: "latitude", value: String(WeatherRules.rounded(place.latitude))),
                .init(name: "longitude", value: String(WeatherRules.rounded(place.longitude))),
                .init(name: "current", value: "temperature_2m,weather_code,is_day"),
                .init(name: "daily", value: "temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
                .init(name: "forecast_days", value: "1"),
                .init(name: "timezone", value: "auto"),
                .init(name: "temperature_unit", value: self.fahrenheit ? "fahrenheit" : "celsius"),
            ]
            do {
                let (data, response) = try await self.session.data(from: c.url!)
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      let s = WeatherRules.parseForecast(data, place: place.name, fahrenheit: self.fahrenheit) else {
                    self.log.error("weather: bad response")
                    return
                }
                self.snapshot = s
                self.onUpdate(s)
            } catch {
                self.log.error("weather: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Looks up a typed city name (Settings). Only the name is sent.
    public static func lookUp(_ city: String) async -> WeatherRules.Place? {
        let trimmed = city.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: trimmed), .init(name: "count", value: "1"),
                        .init(name: "language", value: Locale.current.language.languageCode?.identifier ?? "en"),
                        .init(name: "format", value: "json")]
        guard let url = c.url, let (data, _) = try? await URLSession(configuration: .ephemeral).data(from: url) else { return nil }
        return WeatherRules.parsePlace(data)
    }
}
