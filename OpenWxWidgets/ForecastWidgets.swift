import AppIntents
import Charts
import SwiftUI
import WidgetKit

// MARK: - Hourly

struct HourlyIntent: RecommendableIntent {
    static let title: LocalizedStringResource = "Hourly Forecast"
    static let description = IntentDescription("A chart of the next 12 hours.")

    @Parameter(title: "Style", default: .midnight)
    var style: WidgetStyle

    @Parameter(title: "Chart", default: .temperature)
    var metric: ChartMetric

    init() {}
}

struct HourlyWidget: Widget {
    let kind = "OpenWxHourly"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: HourlyIntent.self, provider: WeatherProvider<HourlyIntent>()) { entry in
            HourlyWidgetView(entry: entry)
        }
        .configurationDisplayName("Hourly Chart")
        .description("Temperature or rain chances over the next 12 hours.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct HourlyWidgetView: View {
    let entry: WeatherEntry<HourlyIntent>
    @Environment(\.widgetFamily) private var family

    private var s: WidgetSnapshot { entry.data }
    private var palette: WidgetPalette { WidgetPalette(style: entry.configuration.style, snapshot: s) }
    private var isRain: Bool { entry.configuration.metric == .precipitation }
    private var hours: [WidgetSnapshot.HourlyEntry] { Array(s.hourlyEntries.prefix(12)) }

    var body: some View {
        Group {
            if entry.isEmpty {
                EmptyWidgetView(palette: palette)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    header
                    chart
                    if family == .systemLarge {
                        HStack(spacing: 0) {
                            ForEach(Array(hours.prefix(6).enumerated()), id: \.offset) { _, hour in
                                HourColumn(hour: hour, palette: palette)
                            }
                        }
                        Text(s.detailedForecast ?? s.headline)
                            .font(.caption)
                            .foregroundStyle(palette.secondary)
                            .lineLimit(3)
                    }
                }
            }
        }
        .widgetBackground(palette)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            LocationHeader(snapshot: s, palette: palette)
            Spacer()
            WeatherIconView(name: s.symbolName, size: 14)
            Text("\(s.temperature)°")
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(palette.primary)
            Text(isRain ? (s.nextPrecipHour.map { "Rain \($0.label)" } ?? "No rain soon") : s.highLowText)
                .font(.caption)
                .foregroundStyle(palette.secondary)
        }
    }

    @ViewBuilder private var chart: some View {
        if isRain {
            styled(rainChart, domain: 0...110)
        } else {
            styled(temperatureChart, domain: chartFloor...chartCeiling)
        }
    }

    private var rainChart: some View {
        Chart(Array(hours.enumerated()), id: \.offset) { index, hour in
            BarMark(
                x: .value("Hour", index),
                y: .value("Rain", hour.precipChance),
                width: .fixed(14)
            )
            .foregroundStyle(palette.precip.gradient)
            .cornerRadius(3)
            .annotation(position: .top, spacing: 2) {
                if hour.precipChance >= 10, index.isMultiple(of: 2) {
                    Text("\(hour.precipChance)")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(palette.secondary)
                }
            }
        }
    }

    private var temperatureChart: some View {
        Chart(Array(hours.enumerated()), id: \.offset) { index, hour in
            AreaMark(
                x: .value("Hour", index),
                yStart: .value("Base", chartFloor),
                yEnd: .value("Temp", hour.temperature)
            )
            .interpolationMethod(.catmullRom)
            .foregroundStyle(LinearGradient(
                colors: [WeatherTheme.temperatureColor(hour.temperature).opacity(0.35), .clear],
                startPoint: .top, endPoint: .bottom
            ))
            LineMark(x: .value("Hour", index), y: .value("Temp", hour.temperature))
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                .foregroundStyle(LinearGradient(
                    colors: hours.map { WeatherTheme.temperatureColor($0.temperature) },
                    startPoint: .leading, endPoint: .trailing
                ))
            PointMark(x: .value("Hour", index), y: .value("Temp", hour.temperature))
                .symbolSize(index.isMultiple(of: 3) ? 18 : 0)
                .foregroundStyle(palette.primary)
                .annotation(position: .top, spacing: 2) {
                    if index.isMultiple(of: 3) {
                        Text("\(hour.temperature)°")
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .foregroundStyle(palette.primary)
                    }
                }
        }
    }

    private func styled(_ chart: some View, domain: ClosedRange<Int>) -> some View {
        chart
        .chartYScale(domain: domain)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: Array(stride(from: 0, to: hours.count, by: 3))) { value in
                AxisValueLabel {
                    if let i = value.as(Int.self), i < hours.count {
                        Text(hours[i].label)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(palette.secondary)
                    }
                }
            }
        }
        .widgetAccentable()
    }

    private var chartFloor: Int { (hours.map(\.temperature).min() ?? 0) - 4 }
    private var chartCeiling: Int { (hours.map(\.temperature).max() ?? 100) + 5 }
}

// MARK: - Daily

struct DailyIntent: RecommendableIntent {
    static let title: LocalizedStringResource = "Daily Forecast"
    static let description = IntentDescription("The week ahead.")

    @Parameter(title: "Style", default: .sky)
    var style: WidgetStyle

    init() {}
}

struct DailyWidget: Widget {
    let kind = "OpenWxDaily"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: DailyIntent.self, provider: WeatherProvider<DailyIntent>()) { entry in
            DailyWidgetView(entry: entry)
        }
        .configurationDisplayName("7-Day Forecast")
        .description("Highs, lows and rain chances for the week.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct DailyWidgetView: View {
    let entry: WeatherEntry<DailyIntent>
    @Environment(\.widgetFamily) private var family

    private var s: WidgetSnapshot { entry.data }
    private var palette: WidgetPalette { WidgetPalette(style: entry.configuration.style, snapshot: s) }

    var body: some View {
        Group {
            if entry.isEmpty {
                EmptyWidgetView(palette: palette)
            } else if family == .systemLarge {
                large
            } else {
                medium
            }
        }
        .widgetBackground(palette)
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                LocationHeader(snapshot: s, palette: palette)
                Spacer()
                Text("\(s.temperature)° · \(s.shortForecast)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)
            }
            HStack(spacing: 4) {
                ForEach(Array(s.dailyEntries.prefix(5).enumerated()), id: \.offset) { _, day in
                    VStack(spacing: 4) {
                        Text(day.dayName == "Today" ? "Today" : day.dayName)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(palette.secondary)
                        WeatherIconView(name: day.symbolName, size: 20)
                            .frame(height: 24)
                        Text(day.precipChance >= 20 ? "\(day.precipChance)%" : " ")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(palette.precip)
                        Text(day.high.map { "\($0)°" } ?? "--")
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(palette.primary)
                        Text(day.low.map { "\($0)°" } ?? "--")
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(palette.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(palette.tile, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    LocationHeader(snapshot: s, palette: palette, font: .subheadline.weight(.semibold))
                    Text("\(s.temperature)°")
                        .font(.system(size: 40, weight: .light, design: .rounded))
                        .foregroundStyle(palette.tintsTemperature ? WeatherTheme.temperatureColor(s.temperature) : palette.primary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    WeatherIconView(name: s.symbolName, size: 22)
                    Text(s.shortForecast).font(.caption.weight(.semibold)).foregroundStyle(palette.primary)
                    Text(s.highLowText).font(.caption).foregroundStyle(palette.secondary)
                }
            }
            AlertStrip(snapshot: s)
            let range = s.weeklyRange
            VStack(spacing: 0) {
                ForEach(Array(s.dailyEntries.prefix(7).enumerated()), id: \.offset) { index, day in
                    DayRow(day: day, range: range, palette: palette, current: index == 0 ? s.temperature : nil)
                        .frame(maxHeight: .infinity)
                }
            }
        }
    }
}

// MARK: - Details

struct DetailsIntent: RecommendableIntent {
    static let title: LocalizedStringResource = "Weather Details"
    static let description = IntentDescription("Feels like, wind, humidity, UV and air quality.")

    @Parameter(title: "Style", default: .midnight)
    var style: WidgetStyle

    init() {}
}

struct DetailsWidget: Widget {
    let kind = "OpenWxDetails"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: DetailsIntent.self, provider: WeatherProvider<DetailsIntent>()) { entry in
            DetailsWidgetView(entry: entry)
        }
        .configurationDisplayName("Weather Details")
        .description("A grid of current conditions: feels like, wind, humidity, UV and air quality.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct DetailsWidgetView: View {
    let entry: WeatherEntry<DetailsIntent>
    @Environment(\.widgetFamily) private var family

    private var s: WidgetSnapshot { entry.data }
    private var palette: WidgetPalette { WidgetPalette(style: entry.configuration.style, snapshot: s) }

    private struct Tile: Identifiable {
        let id: String
        let icon: String
        let value: String
        let color: Color
    }

    private var tiles: [Tile] {
        [
            Tile(id: "Feels", icon: "thermometer.medium", value: s.feelsLike ?? "--",
                 color: WeatherTheme.temperatureColor(s.feelsLikeValue ?? s.temperature)),
            Tile(id: "Rain", icon: "umbrella.fill", value: "\(s.precipChance)%", color: palette.precip),
            Tile(id: "Wind", icon: "wind", value: s.windSpeedOnly ?? "--", color: .mint),
            Tile(id: "Humidity", icon: "humidity.fill", value: s.humidity ?? "--", color: .cyan),
            Tile(id: "UV", icon: "sun.max.fill", value: s.uvIndex.map { "\(Int($0.rounded())) \(s.uvCategory ?? "")" } ?? "--",
                 color: WeatherTheme.uvColor(s.uvIndex ?? 0)),
            Tile(id: "AQI", icon: "aqi.medium", value: s.aqi.map { "\($0) \(s.aqiCategory ?? "")" } ?? "--",
                 color: WeatherTheme.aqiColor(s.aqi ?? 0))
        ]
    }

    var body: some View {
        Group {
            if entry.isEmpty {
                EmptyWidgetView(palette: palette)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        LocationHeader(snapshot: s, palette: palette)
                        Spacer(minLength: 0)
                        WeatherIconView(name: s.symbolName, size: 13)
                        Text("\(s.temperature)°")
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(palette.primary)
                    }
                    let columns = family == .systemSmall ? 2 : 3
                    let shown = family == .systemSmall ? Array(tiles.prefix(4)) : tiles
                    Grid(horizontalSpacing: 5, verticalSpacing: 5) {
                        ForEach(0..<(shown.count / columns), id: \.self) { row in
                            GridRow {
                                ForEach(shown[(row * columns)..<((row + 1) * columns)]) { tile in
                                    tileView(tile)
                                }
                            }
                        }
                    }
                }
            }
        }
        .widgetBackground(palette)
    }

    private func tileView(_ tile: Tile) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 3) {
                Image(systemName: tile.icon)
                    .foregroundStyle(tile.color)
                    .widgetAccentable()
                Text(tile.id.uppercased())
            }
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(palette.secondary)
            Text(tile.value)
                .font(.system(.footnote, design: .rounded).weight(.semibold))
                .foregroundStyle(palette.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, 7)
        .background(palette.tile, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}
