import SwiftUI

/// Colors shared by the widgets and the Watch app.
nonisolated enum WeatherTheme {
    /// Two-stop sky gradient for a condition.
    static func gradient(for condition: WeatherCondition) -> [Color] {
        switch condition {
        case .clear: return [Color(red: 0.20, green: 0.55, blue: 0.96), Color(red: 0.42, green: 0.76, blue: 1.00)]
        case .partlyCloudy: return [Color(red: 0.27, green: 0.52, blue: 0.84), Color(red: 0.55, green: 0.72, blue: 0.90)]
        case .cloudy: return [Color(red: 0.38, green: 0.46, blue: 0.56), Color(red: 0.58, green: 0.65, blue: 0.73)]
        case .rain: return [Color(red: 0.18, green: 0.28, blue: 0.44), Color(red: 0.33, green: 0.45, blue: 0.60)]
        case .storm: return [Color(red: 0.14, green: 0.12, blue: 0.27), Color(red: 0.35, green: 0.28, blue: 0.52)]
        case .snow: return [Color(red: 0.45, green: 0.58, blue: 0.75), Color(red: 0.76, green: 0.84, blue: 0.93)]
        case .fog: return [Color(red: 0.45, green: 0.48, blue: 0.53), Color(red: 0.68, green: 0.70, blue: 0.73)]
        case .wind: return [Color(red: 0.20, green: 0.50, blue: 0.62), Color(red: 0.45, green: 0.72, blue: 0.78)]
        case .clearNight: return [Color(red: 0.04, green: 0.07, blue: 0.20), Color(red: 0.13, green: 0.20, blue: 0.42)]
        case .cloudyNight: return [Color(red: 0.10, green: 0.12, blue: 0.20), Color(red: 0.24, green: 0.27, blue: 0.38)]
        }
    }

    /// A single accent color for a condition (used for tinted chrome).
    static func accent(for condition: WeatherCondition) -> Color {
        switch condition {
        case .clear: return .yellow
        case .partlyCloudy: return Color(red: 1.0, green: 0.78, blue: 0.35)
        case .cloudy, .cloudyNight, .fog: return Color(white: 0.85)
        case .rain: return Color(red: 0.45, green: 0.75, blue: 1.0)
        case .storm: return Color(red: 0.75, green: 0.55, blue: 1.0)
        case .snow: return .white
        case .wind: return .mint
        case .clearNight: return Color(red: 0.75, green: 0.80, blue: 1.0)
        }
    }

    /// Temperature hue matching the app's range bars.
    static func temperatureColor(_ fahrenheit: Int) -> Color {
        switch fahrenheit {
        case ..<15: return Color(red: 0.62, green: 0.80, blue: 0.96)
        case ..<32: return Color(red: 0.40, green: 0.71, blue: 0.93)
        case ..<45: return Color(red: 0.33, green: 0.78, blue: 0.87)
        case ..<58: return Color(red: 0.45, green: 0.84, blue: 0.60)
        case ..<70: return Color(red: 0.75, green: 0.86, blue: 0.39)
        case ..<80: return Color(red: 0.99, green: 0.80, blue: 0.31)
        case ..<92: return Color(red: 0.98, green: 0.59, blue: 0.26)
        default: return Color(red: 0.95, green: 0.36, blue: 0.28)
        }
    }

    static let precipBlue = Color(red: 0.35, green: 0.68, blue: 1.0)
    /// Rain color that stays readable on blue/colored sky backgrounds.
    static let precipLight = Color(red: 0.80, green: 0.92, blue: 1.0)

    static func aqiColor(_ aqi: Int) -> Color {
        switch aqi {
        case ..<51: return .green
        case ..<101: return .yellow
        case ..<151: return .orange
        case ..<201: return .red
        case ..<301: return .purple
        default: return Color(red: 0.5, green: 0, blue: 0.15)
        }
    }

    static func uvColor(_ uv: Double) -> Color {
        switch uv {
        case ..<3: return .green
        case ..<6: return .yellow
        case ..<8: return .orange
        case ..<11: return .red
        default: return .purple
        }
    }

    static func alertColor(_ severity: String?) -> Color {
        switch severity?.lowercased() {
        case "extreme": return Color(red: 0.75, green: 0.05, blue: 0.35)
        case "severe": return .red
        case "moderate": return .orange
        default: return .yellow
        }
    }
}

/// Capsule showing a day's low→high inside the week's range, filled with the
/// temperature gradient (Apple Weather / Carrot-style range bar).
struct WeatherRangeBar: View {
    let low: Int
    let high: Int
    let range: ClosedRange<Int>
    var current: Int?
    var height: CGFloat = 5

    var body: some View {
        GeometryReader { geo in
            let span = Double(range.upperBound - range.lowerBound)
            let start = Double(low - range.lowerBound) / span
            let end = Double(high - range.lowerBound) / span
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule()
                    .fill(LinearGradient(
                        colors: [WeatherTheme.temperatureColor(low), WeatherTheme.temperatureColor(high)],
                        startPoint: .leading, endPoint: .trailing
                    ))
                    .frame(width: max(height, geo.size.width * (end - start)))
                    .offset(x: geo.size.width * start)
                if let current {
                    let x = Double(current - range.lowerBound) / span
                    Circle()
                        .fill(.white)
                        .overlay(Circle().stroke(.black.opacity(0.35), lineWidth: 1))
                        .frame(width: height + 2, height: height + 2)
                        .offset(x: geo.size.width * min(max(x, 0), 1) - (height + 2) / 2)
                }
            }
        }
        .frame(height: height)
    }
}
