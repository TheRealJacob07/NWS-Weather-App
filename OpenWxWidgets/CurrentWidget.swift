import AppIntents
import SwiftUI
import WidgetKit

enum CurrentDetail: String, AppEnum {
    case headline, highLow, feelsLike, precipitation, wind, humidity, airQuality, uvIndex

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Detail"
    static let caseDisplayRepresentations: [CurrentDetail: DisplayRepresentation] = [
        .headline: "Forecast Summary",
        .highLow: "High & Low",
        .feelsLike: "Feels Like",
        .precipitation: "Chance of Rain",
        .wind: "Wind",
        .humidity: "Humidity",
        .airQuality: "Air Quality",
        .uvIndex: "UV Index"
    ]
}

struct CurrentIntent: RecommendableIntent {
    static let title: LocalizedStringResource = "Current Conditions"
    static let description = IntentDescription("Choose a style and the extra detail to show.")

    @Parameter(title: "Style", default: .sky)
    var style: WidgetStyle

    @Parameter(title: "Detail", default: .highLow)
    var detail: CurrentDetail

    init() {}
}

struct CurrentWidget: Widget {
    let kind = "OpenWxCurrent"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: CurrentIntent.self, provider: WeatherProvider<CurrentIntent>()) { entry in
            CurrentWidgetView(entry: entry)
        }
        .configurationDisplayName("Current Conditions")
        .description("Temperature and conditions, with your choice of style and detail.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct CurrentWidgetView: View {
    let entry: WeatherEntry<CurrentIntent>
    @Environment(\.widgetFamily) private var family

    private var s: WidgetSnapshot { entry.data }
    private var palette: WidgetPalette { WidgetPalette(style: entry.configuration.style, snapshot: s) }

    var body: some View {
        Group {
            if entry.isEmpty {
                EmptyWidgetView(palette: palette)
            } else {
                switch family {
                case .systemMedium: medium
                case .systemLarge: large
                default: small
                }
            }
        }
        .widgetBackground(palette)
    }

    // MARK: Pieces

    private var bigTemperature: some View {
        Text("\(s.temperature)°")
            .font(.system(size: family == .systemSmall ? 46 : 50, weight: .light, design: .rounded))
            .foregroundStyle(palette.tintsTemperature ? WeatherTheme.temperatureColor(s.temperature) : palette.primary)
            .minimumScaleFactor(0.6)
            .lineLimit(1)
            .contentTransition(.numericText())
    }

    private var detailText: String {
        switch entry.configuration.detail {
        case .headline: return s.headline
        case .highLow: return s.highLowText
        case .feelsLike: return "Feels like \(s.feelsLike ?? "--")"
        case .precipitation: return "Rain \(s.precipChance)%"
        case .wind: return "Wind \(s.wind ?? "--")"
        case .humidity: return "Humidity \(s.humidity ?? "--")"
        case .airQuality: return "AQI \(s.aqi.map(String.init) ?? "--") \(s.aqiCategory ?? "")"
        case .uvIndex: return "UV \(s.uvIndex.map { "\(Int($0.rounded()))" } ?? "--") \(s.uvCategory ?? "")"
        }
    }

    private var detailIcon: String {
        switch entry.configuration.detail {
        case .headline: return "text.alignleft"
        case .highLow: return "thermometer.medium"
        case .feelsLike: return "thermometer.variable"
        case .precipitation: return "umbrella.fill"
        case .wind: return "wind"
        case .humidity: return "humidity.fill"
        case .airQuality: return "aqi.medium"
        case .uvIndex: return "sun.max.trianglebadge.exclamationmark.fill"
        }
    }

    // MARK: Small

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            LocationHeader(snapshot: s, palette: palette)
            bigTemperature
            Spacer(minLength: 0)
            WeatherIconView(name: s.symbolName, size: 22)
                .padding(.bottom, 3)
            Text(s.shortForecast)
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.primary)
                .lineLimit(1)
            HStack(spacing: 3) {
                if entry.configuration.detail != .highLow && entry.configuration.detail != .headline {
                    Image(systemName: detailIcon).font(.system(size: 9))
                }
                Text(detailText).lineLimit(entry.configuration.detail == .headline ? 2 : 1)
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(palette.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: Medium

    private var medium: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    LocationHeader(snapshot: s, palette: palette, font: .subheadline.weight(.semibold))
                    bigTemperature
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    WeatherIconView(name: s.symbolName, size: 22)
                    Text(s.shortForecast)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.primary)
                        .lineLimit(1)
                    Text(detailText)
                        .font(.caption)
                        .foregroundStyle(palette.secondary)
                        .lineLimit(1)
                }
            }
            if s.alertEvent != nil {
                AlertStrip(snapshot: s)
            }
            HStack(spacing: 0) {
                ForEach(Array(s.hourlyEntries.prefix(6).enumerated()), id: \.offset) { _, hour in
                    HourColumn(hour: hour, palette: palette, showPrecip: s.alertEvent == nil)
                }
            }
        }
    }

    // MARK: Large

    private var large: some View {
        VStack(alignment: .leading, spacing: 8) {
            medium
            Rectangle()
                .fill(palette.tile)
                .frame(height: 1)
            Text(s.headline)
                .font(.caption.weight(.medium))
                .foregroundStyle(palette.secondary)
                .lineLimit(1)
            VStack(spacing: 7) {
                let range = s.weeklyRange
                ForEach(Array(s.dailyEntries.prefix(s.alertEvent == nil ? 5 : 4).enumerated()), id: \.offset) { index, day in
                    DayRow(day: day, range: range, palette: palette, current: index == 0 ? s.temperature : nil)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

#Preview(as: .systemSmall) {
    CurrentWidget()
} timeline: {
    WeatherEntry(date: .now, snapshot: .placeholder, configuration: CurrentIntent())
}
