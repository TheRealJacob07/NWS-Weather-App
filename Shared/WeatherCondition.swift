import Foundation

/// SF Symbol for NWS forecast text. Mirrors the app's `WeatherSymbol` but
/// lives in the shared folder so widgets and the Watch don't need app code.
nonisolated enum WeatherIcon {
    static func name(for forecastText: String, isDaytime: Bool) -> String {
        let text = forecastText.lowercased()
        if text.contains("thunder") || text.contains("storm") { return "cloud.bolt.rain.fill" }
        if text.contains("snow") || text.contains("blizzard") { return "cloud.snow.fill" }
        if text.contains("sleet") || text.contains("ice") || text.contains("freezing") { return "cloud.sleet.fill" }
        if text.contains("drizzle") { return "cloud.drizzle.fill" }
        if text.contains("rain") || text.contains("shower") {
            return isDaytime ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        }
        if text.contains("fog") || text.contains("haze") || text.contains("mist") || text.contains("smoke") {
            return "cloud.fog.fill"
        }
        if text.contains("wind") || text.contains("breezy") || text.contains("blustery") { return "wind" }
        if text.contains("partly") || text.contains("mostly sunny") || text.contains("mostly clear") {
            return isDaytime ? "cloud.sun.fill" : "cloud.moon.fill"
        }
        if text.contains("mostly cloudy") || text.contains("cloud") || text.contains("overcast") {
            return "cloud.fill"
        }
        return isDaytime ? "sun.max.fill" : "moon.stars.fill"
    }
}

/// A coarse sky condition used to pick backgrounds and copy.
nonisolated enum WeatherCondition: String, Sendable {
    case clear, partlyCloudy, cloudy, rain, storm, snow, fog, wind
    case clearNight, cloudyNight

    init(forecastText: String, isDaytime: Bool) {
        let text = forecastText.lowercased()
        if text.contains("thunder") || text.contains("storm") { self = .storm }
        else if text.contains("snow") || text.contains("sleet") || text.contains("ice")
                    || text.contains("freezing") || text.contains("blizzard") { self = .snow }
        else if text.contains("rain") || text.contains("shower") || text.contains("drizzle") { self = .rain }
        else if text.contains("fog") || text.contains("haze") || text.contains("mist") || text.contains("smoke") { self = .fog }
        else if text.contains("wind") || text.contains("breezy") || text.contains("blustery") { self = .wind }
        else if text.contains("mostly cloudy") || text.contains("overcast") || text == "cloudy" {
            self = isDaytime ? .cloudy : .cloudyNight
        } else if text.contains("partly") || text.contains("cloud") {
            self = isDaytime ? .partlyCloudy : .cloudyNight
        } else {
            self = isDaytime ? .clear : .clearNight
        }
    }

    var precipitationNoun: String {
        switch self {
        case .storm: return "Storms"
        case .snow: return "Snow"
        default: return "Rain"
        }
    }

    func precipitationNoun(for text: String?) -> String {
        guard let text else { return "Rain" }
        return WeatherCondition(forecastText: text, isDaytime: true).precipitationNoun
    }

    /// Short, friendly one-liners for the Watch's "personality" line.
    /// Picked deterministically from the hour so it doesn't flicker on redraw.
    func quip(temperature: Int, hour: Int) -> String {
        let lines: [String]
        switch self {
        case .clear:
            lines = temperature >= 90
                ? ["It's a furnace out there. Hydrate.", "The sun is showing off again.", "Shade is your best friend today."]
                : ["Blue skies. Go touch some grass.", "Sunglasses weather, officially.", "Not a cloud worth mentioning."]
        case .clearNight:
            lines = ["Clear skies. Great night for stargazing.", "The moon has the sky to itself.", "Quiet, clear and calm."]
        case .partlyCloudy:
            lines = ["Some clouds, some sun. Fair compromise.", "The clouds can't quite commit.", "Partly sunny, partly not."]
        case .cloudy, .cloudyNight:
            lines = ["Gray blanket overhead.", "The sky forgot to change out of pajamas.", "Clouds: 1, Sun: 0."]
        case .rain:
            lines = ["Umbrella. Don't argue.", "Wet out there. Plan accordingly.", "Puddle season is open."]
        case .storm:
            lines = ["Thunder's rolling. Stay inside if you can.", "Storm mode. Keep an eye on alerts.", "Loud skies today. Be safe."]
        case .snow:
            lines = ["Snow! Bundle up.", "Flakes are flying. Drive slow.", "Winter is making a statement."]
        case .fog:
            lines = ["Can't see a thing. Headlights on.", "Pea soup out there.", "The world went low-res."]
        case .wind:
            lines = ["Hold onto your hat.", "Breezy enough to rearrange your hair.", "The wind has opinions today."]
        }
        if temperature <= 20, self != .snow {
            return ["Dangerously cold. Layers, then more layers.", "Frostbite weather. Cover up."][hour % 2]
        }
        return lines[hour % lines.count]
    }
}
