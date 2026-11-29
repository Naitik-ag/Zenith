import Foundation
import Testing
@testable import IslandCore

@Suite("Weather")
struct WeatherRulesTests {
    @Test func parsesForecast() throws {
        let json = #"{"current":{"temperature_2m":23.6,"weather_code":2,"is_day":1},"daily":{"temperature_2m_max":[27.1],"temperature_2m_min":[17.4],"precipitation_probability_max":[40]}}"#
        let s = try #require(WeatherRules.parseForecast(Data(json.utf8), place: "Berlin, Germany", fahrenheit: false))
        #expect(s.temperatureText == "24°")
        #expect(s.rangeText == "↑27° ↓17°")
        #expect(s.symbol == "cloud.sun.fill")
        #expect(s.condition == "Partly cloudy")
        #expect(WeatherRules.precipitationText(s.precipitationChance) == "40% chance of rain")
    }

    @Test func missingRainChanceAndNight() throws {
        let json = #"{"current":{"temperature_2m":-3,"weather_code":0,"is_day":0},"daily":{"temperature_2m_max":[1],"temperature_2m_min":[-6],"precipitation_probability_max":[null]}}"#
        let s = try #require(WeatherRules.parseForecast(Data(json.utf8), place: "Oslo", fahrenheit: false))
        #expect(s.symbol == "moon.stars.fill")
        #expect(s.precipitationChance == nil)
        #expect(WeatherRules.precipitationText(10) == nil)
    }

    @Test func rejectsGarbage() {
        #expect(WeatherRules.parseForecast(Data("{}".utf8), place: "x", fahrenheit: false) == nil)
        #expect(WeatherRules.parsePlace(Data(#"{"results":[]}"#.utf8)) == nil)
    }

    @Test func parsesPlace() {
        let json = #"{"results":[{"name":"Kolkata","latitude":22.56263,"longitude":88.36304,"country":"India"}]}"#
        #expect(WeatherRules.parsePlace(Data(json.utf8)) == .init(name: "Kolkata, India", latitude: 22.56263, longitude: 88.36304))
    }

    @Test func staleness() {
        let now = Date()
        let s = WeatherSnapshot(place: "x", temperature: 1, high: 1, low: 1, code: 0, isDay: true, precipitationChance: nil, fahrenheit: false, fetchedAt: now.addingTimeInterval(-31 * 60))
        #expect(WeatherRules.isStale(nil))
        #expect(WeatherRules.isStale(s, now: now))
        #expect(!WeatherRules.isStale(s, now: now.addingTimeInterval(-2 * 60)))
    }

    @Test func coordinatesAreCoarsened() {
        #expect(WeatherRules.rounded(22.56263) == 22.56)
        #expect(WeatherRules.rounded(-0.004) == 0)
    }
}
