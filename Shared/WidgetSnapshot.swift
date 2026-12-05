import Foundation

/// Everything the widgets, the Watch app and its complications need to draw
/// a forecast, in one Codable value. The iPhone app writes it after every
/// forecast load; widgets and the Watch read it back from the shared App
/// Group container (and refresh it themselves with `NWSLiteClient` when it
/// goes stale).
///
/// Fields added after v1 are optional so older stored snapshots still decode.
nonisolated struct WidgetSnapshot: Codable, Sendable, Equatable {
    static let appGroupID = "group.com.jacobseastrunk.openwx"
    static let storageKey = "widget_snapshot_v1"

    var locationName: String
    var temperature: Int
    var high: Int?
    var low: Int?
    var shortForecast: String
    var isDaytime: Bool
    var precipChance: Int
    var alertEvent: String?
    var alertCount: Int
    var aqi: Int?
    var uvIndex: Double?
    var updated: Date
    var feelsLike: String?
    var humidity: String?
    var wind: String?
    var hourly: [HourlyEntry]?

    // v2
    var latitude: Double?
    var longitude: Double?
    var daily: [DailyEntry]?
    var alertSeverity: String?
    var alertEnds: String?
    var detailedForecast: String?
    var sunrise: Date?
    var sunset: Date?

    struct HourlyEntry: Codable, Sendable, Equatable, Hashable {
        var label: String
        var temperature: Int
        var precipChance: Int
        var shortForecast: String?
        var isDaytime: Bool?
        var date: Date?

        var symbolName: String {
            WeatherIcon.name(for: shortForecast ?? "", isDaytime: isDaytime ?? true)
        }
    }

    struct DailyEntry: Codable, Sendable, Equatable, Hashable {
        var dayName: String
        var high: Int?
        var low: Int?
        var shortForecast: String
        var precipChance: Int
        var isDaytime: Bool

        var symbolName: String {
            WeatherIcon.name(for: shortForecast, isDaytime: true)
        }
    }

    // MARK: - Derived values

    var highLowText: String {
        var parts: [String] = []
        if let high { parts.append("H:\(high)°") }
        if let low { parts.append("L:\(low)°") }
        return parts.joined(separator: " ")
    }

    var symbolName: String { WeatherIcon.name(for: shortForecast, isDaytime: isDaytime) }

    var condition: WeatherCondition { WeatherCondition(forecastText: shortForecast, isDaytime: isDaytime) }

    var hourlyEntries: [HourlyEntry] { hourly ?? [] }
    var dailyEntries: [DailyEntry] { daily ?? [] }

    var hasCoordinate: Bool { latitude != nil && longitude != nil }

    /// Wind speed alone ("12 mph") from the combined "12 mph SW" string.
    var windSpeedOnly: String? {
        guard let wind else { return nil }
        let parts = wind.split(separator: " ")
        guard parts.count >= 2 else { return wind }
        return parts.prefix(2).joined(separator: " ")
    }

    var windDirection: String? {
        guard let wind, let last = wind.split(separator: " ").last,
              last.allSatisfy(\.isLetter), last.count <= 3 else { return nil }
        return String(last)
    }

    /// Feels-like as a number for gauges.
    var feelsLikeValue: Int? {
        guard let feelsLike else { return nil }
        return Int(feelsLike.filter { $0.isNumber || $0 == "-" })
    }

    var humidityValue: Int? {
        guard let humidity else { return nil }
        return Int(humidity.filter(\.isNumber))
    }

    /// Next hour whose precip chance crosses 40%, used for "Rain likely at 3PM".
    var nextPrecipHour: HourlyEntry? {
        hourlyEntries.dropFirst().first { $0.precipChance >= 40 }
    }

    /// One plain-language line that sums up the next few hours.
    var headline: String {
        if let alertEvent { return alertEvent }
        if precipChance >= 50 {
            let kind = condition.precipitationNoun
            return "\(kind) likely now · \(precipChance)%"
        }
        if let next = nextPrecipHour {
            return "\(condition.precipitationNoun(for: next.shortForecast)) around \(next.label) · \(next.precipChance)%"
        }
        if let high, let low, isDaytime {
            return "\(shortForecast). High \(high)°, low tonight \(low)°."
        }
        return shortForecast
    }

    var aqiCategory: String? {
        guard let aqi else { return nil }
        switch aqi {
        case ..<51: return "Good"
        case ..<101: return "Moderate"
        case ..<151: return "Sensitive"
        case ..<201: return "Unhealthy"
        case ..<301: return "Very Unhealthy"
        default: return "Hazardous"
        }
    }

    var uvCategory: String? {
        guard let uvIndex else { return nil }
        switch uvIndex {
        case ..<3: return "Low"
        case ..<6: return "Moderate"
        case ..<8: return "High"
        case ..<11: return "Very High"
        default: return "Extreme"
        }
    }

    /// Lowest low / highest high across the daily list, for range bars.
    var weeklyRange: ClosedRange<Int> {
        let lows = dailyEntries.compactMap { $0.low ?? $0.high }
        let highs = dailyEntries.compactMap { $0.high ?? $0.low }
        let lo = min(lows.min() ?? low ?? temperature, temperature)
        let hi = max(highs.max() ?? high ?? temperature, temperature)
        return lo...max(hi, lo + 1)
    }

    // MARK: - Placeholder

    static let placeholder = WidgetSnapshot(
        locationName: "Cupertino",
        temperature: 72,
        high: 78,
        low: 58,
        shortForecast: "Mostly Sunny",
        isDaytime: true,
        precipChance: 10,
        alertEvent: nil,
        alertCount: 0,
        aqi: 34,
        uvIndex: 6,
        updated: Date(),
        feelsLike: "74°",
        humidity: "41%",
        wind: "9 mph NW",
        hourly: [
            .init(label: "Now", temperature: 72, precipChance: 0, shortForecast: "Sunny", isDaytime: true),
            .init(label: "2PM", temperature: 74, precipChance: 0, shortForecast: "Sunny", isDaytime: true),
            .init(label: "3PM", temperature: 76, precipChance: 5, shortForecast: "Mostly Sunny", isDaytime: true),
            .init(label: "4PM", temperature: 77, precipChance: 10, shortForecast: "Partly Cloudy", isDaytime: true),
            .init(label: "5PM", temperature: 76, precipChance: 20, shortForecast: "Partly Cloudy", isDaytime: true),
            .init(label: "6PM", temperature: 73, precipChance: 30, shortForecast: "Chance Showers", isDaytime: true),
            .init(label: "7PM", temperature: 69, precipChance: 40, shortForecast: "Chance Showers", isDaytime: false),
            .init(label: "8PM", temperature: 66, precipChance: 25, shortForecast: "Mostly Cloudy", isDaytime: false),
            .init(label: "9PM", temperature: 64, precipChance: 10, shortForecast: "Partly Cloudy", isDaytime: false),
            .init(label: "10PM", temperature: 62, precipChance: 5, shortForecast: "Mostly Clear", isDaytime: false),
            .init(label: "11PM", temperature: 61, precipChance: 0, shortForecast: "Clear", isDaytime: false),
            .init(label: "12AM", temperature: 60, precipChance: 0, shortForecast: "Clear", isDaytime: false)
        ],
        latitude: 37.3230,
        longitude: -122.0322,
        daily: [
            .init(dayName: "Today", high: 78, low: 58, shortForecast: "Mostly Sunny", precipChance: 10, isDaytime: true),
            .init(dayName: "Sat", high: 74, low: 56, shortForecast: "Partly Cloudy", precipChance: 20, isDaytime: true),
            .init(dayName: "Sun", high: 66, low: 54, shortForecast: "Showers", precipChance: 70, isDaytime: true),
            .init(dayName: "Mon", high: 63, low: 50, shortForecast: "Thunderstorms", precipChance: 60, isDaytime: true),
            .init(dayName: "Tue", high: 69, low: 52, shortForecast: "Mostly Cloudy", precipChance: 20, isDaytime: true),
            .init(dayName: "Wed", high: 75, low: 55, shortForecast: "Sunny", precipChance: 0, isDaytime: true),
            .init(dayName: "Thu", high: 80, low: 59, shortForecast: "Sunny", precipChance: 0, isDaytime: true)
        ],
        detailedForecast: "Mostly sunny, with a high near 78. Northwest wind around 9 mph.",
        sunrise: Calendar.current.date(bySettingHour: 7, minute: 4, second: 0, of: Date()),
        sunset: Calendar.current.date(bySettingHour: 16, minute: 51, second: 0, of: Date())
    )
}

// MARK: - Storage

/// Reads and writes the snapshot in the App Group container shared by the
/// app and its extensions on the same device.
nonisolated enum SnapshotStore {
    private static var defaults: UserDefaults? { UserDefaults(suiteName: WidgetSnapshot.appGroupID) }

    static func load() -> WidgetSnapshot? {
        guard let data = defaults?.data(forKey: WidgetSnapshot.storageKey) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    static func save(_ snapshot: WidgetSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults?.set(data, forKey: WidgetSnapshot.storageKey)
    }

    static func encode(_ snapshot: WidgetSnapshot) -> Data? { try? JSONEncoder().encode(snapshot) }
    static func decode(_ data: Data) -> WidgetSnapshot? { try? JSONDecoder().decode(WidgetSnapshot.self, from: data) }
}
