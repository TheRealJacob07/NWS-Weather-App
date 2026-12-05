import AppIntents
import SwiftUI
import UIKit
import WidgetKit

/// The look of a home-screen widget, chosen in the widget's Edit menu.
enum WidgetStyle: String, AppEnum {
    case sky, midnight, thermal, paper, system

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Style"
    static let caseDisplayRepresentations: [WidgetStyle: DisplayRepresentation] = [
        .sky: DisplayRepresentation(title: "Sky", subtitle: "Changes with the weather"),
        .midnight: DisplayRepresentation(title: "Midnight", subtitle: "Dark with bright accents"),
        .thermal: DisplayRepresentation(title: "Thermal", subtitle: "Colored by temperature"),
        .paper: DisplayRepresentation(title: "Paper", subtitle: "Clean and light"),
        .system: DisplayRepresentation(title: "Minimal", subtitle: "Matches Light/Dark Mode")
    ]
}

/// Colors and background for a style + current conditions.
struct WidgetPalette {
    let style: WidgetStyle
    let snapshot: WidgetSnapshot

    var primary: Color {
        switch style {
        case .paper: return Color(red: 0.10, green: 0.12, blue: 0.16)
        case .system: return .primary
        default: return .white
        }
    }

    var secondary: Color {
        switch style {
        case .paper: return Color(red: 0.10, green: 0.12, blue: 0.16).opacity(0.6)
        case .system: return .secondary
        default: return .white.opacity(0.75)
        }
    }

    /// Fill for inset tiles and track backgrounds.
    var tile: Color {
        switch style {
        case .paper: return .black.opacity(0.05)
        case .system: return Color(uiColor: .tertiarySystemFill)
        case .midnight: return .white.opacity(0.08)
        default: return .white.opacity(0.16)
        }
    }

    var accent: Color {
        switch style {
        case .midnight: return WeatherTheme.temperatureColor(snapshot.temperature)
        case .paper, .system: return Color(red: 0.16, green: 0.47, blue: 0.95)
        default: return .white
        }
    }

    /// Rain-chance color with enough contrast on this style's background.
    var precip: Color {
        switch style {
        case .sky, .thermal: return Color(red: 0.84, green: 0.94, blue: 1.0)
        case .paper: return Color(red: 0.10, green: 0.45, blue: 0.90)
        case .system: return Color(uiColor: .systemBlue)
        case .midnight: return WeatherTheme.precipBlue
        }
    }

    /// Whether the big temperature should be tinted by its value.
    var tintsTemperature: Bool { style == .midnight }

    @ViewBuilder var background: some View {
        switch style {
        case .sky:
            LinearGradient(colors: WeatherTheme.gradient(for: snapshot.condition), startPoint: .top, endPoint: .bottom)
        case .midnight:
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.05, green: 0.06, blue: 0.10), Color(red: 0.09, green: 0.10, blue: 0.16)],
                    startPoint: .top, endPoint: .bottom
                )
                RadialGradient(
                    colors: [WeatherTheme.accent(for: snapshot.condition).opacity(0.30), .clear],
                    center: .topTrailing, startRadius: 0, endRadius: 180
                )
            }
        case .thermal:
            let base = WeatherTheme.temperatureColor(snapshot.temperature)
            ZStack {
                base
                LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.40)], startPoint: .top, endPoint: .bottom)
            }
        case .paper:
            LinearGradient(
                colors: [Color(red: 0.99, green: 0.99, blue: 1.0), Color(red: 0.93, green: 0.95, blue: 0.98)],
                startPoint: .top, endPoint: .bottom
            )
        case .system:
            Color(uiColor: .systemBackground)
        }
    }
}

// MARK: - Shared building blocks

struct WeatherIconView: View {
    let name: String
    var size: CGFloat = 20

    var body: some View {
        Image(systemName: name)
            .symbolRenderingMode(.multicolor)
            .font(.system(size: size))
            .widgetAccentable()
    }
}

struct LocationHeader: View {
    let snapshot: WidgetSnapshot
    let palette: WidgetPalette
    var font: Font = .caption.weight(.semibold)

    var body: some View {
        HStack(spacing: 3) {
            Text(snapshot.locationName)
                .lineLimit(1)
            Image(systemName: "location.fill")
                .font(.system(size: 8))
            if snapshot.alertCount > 0 {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(WeatherTheme.alertColor(snapshot.alertSeverity))
                    .widgetAccentable()
            }
        }
        .font(font)
        .foregroundStyle(palette.primary)
    }
}

struct AlertStrip: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        if let event = snapshot.alertEvent {
            HStack(spacing: 5) {
                Image(systemName: "exclamationmark.triangle.fill")
                Text(event).lineLimit(1)
                if snapshot.alertCount > 1 {
                    Text("+\(snapshot.alertCount - 1)").opacity(0.8)
                }
                Spacer(minLength: 0)
                if let ends = snapshot.alertEnds {
                    Text(ends).lineLimit(1).opacity(0.85)
                }
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(WeatherTheme.alertColor(snapshot.alertSeverity).opacity(0.9), in: Capsule())
            .widgetAccentable()
        }
    }
}

struct HourColumn: View {
    let hour: WidgetSnapshot.HourlyEntry
    let palette: WidgetPalette
    var showPrecip = true

    var body: some View {
        VStack(spacing: 3) {
            Text(hour.label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(palette.secondary)
            WeatherIconView(name: hour.symbolName, size: 17)
                .frame(height: 20)
            Text("\(hour.temperature)°")
                .font(.system(.footnote, design: .rounded).weight(.semibold))
                .foregroundStyle(palette.primary)
            if showPrecip {
                Text(hour.precipChance >= 20 ? "\(hour.precipChance)%" : " ")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(palette.precip)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct DayRow: View {
    let day: WidgetSnapshot.DailyEntry
    let range: ClosedRange<Int>
    let palette: WidgetPalette
    var current: Int?

    var body: some View {
        HStack(spacing: 8) {
            Text(day.dayName)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(palette.primary)
                .frame(width: 44, alignment: .leading)
            WeatherIconView(name: day.symbolName, size: 15)
                .frame(width: 22)
            Text(day.precipChance >= 20 ? "\(day.precipChance)%" : "")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(palette.precip)
                .frame(width: 28, alignment: .leading)
            Text(day.low.map { "\($0)°" } ?? "--")
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(palette.secondary)
                .frame(width: 30, alignment: .trailing)
            WeatherRangeBar(
                low: day.low ?? day.high ?? range.lowerBound,
                high: day.high ?? day.low ?? range.upperBound,
                range: range,
                current: current
            )
            Text(day.high.map { "\($0)°" } ?? "--")
                .font(.system(.footnote, design: .rounded).weight(.semibold))
                .foregroundStyle(palette.primary)
                .frame(width: 30, alignment: .trailing)
        }
    }
}

struct EmptyWidgetView: View {
    let palette: WidgetPalette

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "cloud.sun.fill")
                .symbolRenderingMode(.multicolor)
                .font(.title2)
            Text("Open OpenWx to load your forecast")
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(palette.primary)
        }
    }
}

extension View {
    /// Applies the style's background as the widget container background.
    func widgetBackground(_ palette: WidgetPalette) -> some View {
        containerBackground(for: .widget) { palette.background }
    }
}
