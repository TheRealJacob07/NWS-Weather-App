import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Configuration

enum AccessoryInfo: String, AppEnum {
    case temperature, highLow, conditions, precipitation, feelsLike, wind, airQuality, uvIndex

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Information"
    static let caseDisplayRepresentations: [AccessoryInfo: DisplayRepresentation] = [
        .temperature: "Temperature",
        .highLow: "High & Low",
        .conditions: "Conditions",
        .precipitation: "Chance of Rain",
        .feelsLike: "Feels Like",
        .wind: "Wind",
        .airQuality: "Air Quality",
        .uvIndex: "UV Index"
    ]
}

struct AccessoryIntent: RecommendableIntent {
    static let title: LocalizedStringResource = "Weather"
    static let description = IntentDescription("Pick what the complication shows.")

    @Parameter(title: "Show", default: .temperature)
    var info: AccessoryInfo

    init() {}
    init(info: AccessoryInfo) { self.info = info }

    static var recommended: [(intent: AccessoryIntent, description: String)] {
        [
            (.init(info: .temperature), "Temperature"),
            (.init(info: .highLow), "High & Low"),
            (.init(info: .conditions), "Conditions"),
            (.init(info: .precipitation), "Chance of Rain"),
            (.init(info: .feelsLike), "Feels Like"),
            (.init(info: .wind), "Wind"),
            (.init(info: .airQuality), "Air Quality"),
            (.init(info: .uvIndex), "UV Index")
        ]
    }
}

struct ChartAccessoryIntent: RecommendableIntent {
    static let title: LocalizedStringResource = "Forecast Chart"
    static let description = IntentDescription("Hourly temperature or rain chances.")

    @Parameter(title: "Chart", default: .temperature)
    var metric: ChartMetric

    init() {}
    init(metric: ChartMetric) { self.metric = metric }

    static var recommended: [(intent: ChartAccessoryIntent, description: String)] {
        [(.init(metric: .temperature), "Temperature"), (.init(metric: .precipitation), "Rain Chance")]
    }
}

enum ChartMetric: String, AppEnum {
    case temperature, precipitation

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Chart"
    static let caseDisplayRepresentations: [ChartMetric: DisplayRepresentation] = [
        .temperature: "Temperature",
        .precipitation: "Chance of Rain"
    ]
}

// MARK: - Conditions accessory (Lock Screen + Watch complications)

struct ConditionsAccessoryWidget: Widget {
    let kind = "OpenWxAccessory"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: AccessoryIntent.self, provider: WeatherProvider<AccessoryIntent>()) { entry in
            AccessoryView(entry: entry)
                .containerBackground(for: .widget) { AccessoryWidgetBackground() }
        }
        .configurationDisplayName("Weather at a Glance")
        .description("Temperature, rain, wind, air quality and more.")
        .supportedFamilies(Self.families)
    }

    static var families: [WidgetFamily] {
        #if os(watchOS)
        [.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner]
        #else
        [.accessoryCircular, .accessoryRectangular, .accessoryInline]
        #endif
    }
}

struct AccessoryView: View {
    let entry: WeatherEntry<AccessoryIntent>
    @Environment(\.widgetFamily) private var family

    private var s: WidgetSnapshot { entry.data }
    private var info: AccessoryInfo { entry.configuration.info }

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .accessoryInline: inline
        #if os(watchOS)
        case .accessoryCorner: corner
        #endif
        default: circular
        }
    }

    // MARK: Circular

    @ViewBuilder private var circular: some View {
        switch info {
        case .temperature, .highLow:
            let lo = Double(min(s.low ?? s.temperature, s.temperature))
            let hi = Double(max(s.high ?? s.temperature, s.temperature))
            Gauge(value: Double(s.temperature), in: lo...max(hi, lo + 1)) {
                Image(systemName: s.symbolName)
            } currentValueLabel: {
                Text("\(s.temperature)°")
            } minimumValueLabel: {
                Text(s.low.map { "\($0)" } ?? "")
            } maximumValueLabel: {
                Text(s.high.map { "\($0)" } ?? "")
            }
            .gaugeStyle(.accessoryCircular)
            .tint(Gradient(colors: [WeatherTheme.temperatureColor(Int(lo)), WeatherTheme.temperatureColor(Int(hi))]))
        case .conditions:
            VStack(spacing: 0) {
                Image(systemName: s.symbolName)
                    .font(.title3)
                    .symbolRenderingMode(.multicolor)
                    .widgetAccentable()
                Text("\(s.temperature)°").font(.system(.headline, design: .rounded))
            }
        case .precipitation:
            Gauge(value: Double(s.precipChance), in: 0...100) {
                Image(systemName: "umbrella.fill")
            } currentValueLabel: {
                Text("\(s.precipChance)")
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(WeatherTheme.precipBlue)
        case .feelsLike:
            Gauge(value: Double(s.feelsLikeValue ?? s.temperature), in: -10...110) {
                Text("FEELS")
            } currentValueLabel: {
                Text("\(s.feelsLikeValue ?? s.temperature)°")
            }
            .gaugeStyle(.accessoryCircular)
            .tint(Gradient(colors: [.blue, .cyan, .green, .yellow, .orange, .red]))
        case .wind:
            VStack(spacing: 0) {
                Image(systemName: "wind").font(.caption).widgetAccentable()
                Text(s.windSpeedOnly?.replacingOccurrences(of: " mph", with: "") ?? "--")
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                Text(s.windDirection ?? "mph").font(.system(size: 9, weight: .medium))
            }
        case .airQuality:
            Gauge(value: Double(min(s.aqi ?? 0, 300)), in: 0...300) {
                Text("AQI")
            } currentValueLabel: {
                Text(s.aqi.map(String.init) ?? "--")
            }
            .gaugeStyle(.accessoryCircular)
            .tint(Gradient(colors: [.green, .yellow, .orange, .red, .purple]))
        case .uvIndex:
            Gauge(value: min(s.uvIndex ?? 0, 11), in: 0...11) {
                Text("UV")
            } currentValueLabel: {
                Text(s.uvIndex.map { "\(Int($0.rounded()))" } ?? "--")
            }
            .gaugeStyle(.accessoryCircular)
            .tint(Gradient(colors: [.green, .yellow, .orange, .red, .purple]))
        }
    }

    // MARK: Rectangular

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Image(systemName: s.symbolName)
                    .symbolRenderingMode(.multicolor)
                    .widgetAccentable()
                Text("\(s.temperature)°")
                    .font(.system(.headline, design: .rounded))
                Text(s.locationName)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(rectangularLine)
                .font(.caption)
                .lineLimit(1)
            Text(rectangularDetail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var rectangularLine: String {
        switch info {
        case .precipitation: return "Rain \(s.precipChance)%"
        case .wind: return "Wind \(s.wind ?? "--")"
        case .airQuality: return "AQI \(s.aqi.map(String.init) ?? "--") · \(s.aqiCategory ?? "")"
        case .uvIndex: return "UV \(s.uvIndex.map { "\(Int($0.rounded()))" } ?? "--") · \(s.uvCategory ?? "")"
        case .feelsLike: return "Feels like \(s.feelsLike ?? "--")"
        default: return s.shortForecast
        }
    }

    private var rectangularDetail: String {
        if let alert = s.alertEvent { return "⚠︎ \(alert)" }
        return s.headline == s.shortForecast ? s.highLowText : s.headline
    }

    // MARK: Inline

    private var inline: some View {
        let text: String
        switch info {
        case .precipitation: text = "\(s.temperature)° · Rain \(s.precipChance)%"
        case .wind: text = "\(s.temperature)° · \(s.wind ?? "--")"
        case .airQuality: text = "\(s.temperature)° · AQI \(s.aqi.map(String.init) ?? "--")"
        case .uvIndex: text = "\(s.temperature)° · UV \(s.uvIndex.map { "\(Int($0.rounded()))" } ?? "--")"
        case .feelsLike: text = "\(s.temperature)° · Feels \(s.feelsLike ?? "--")"
        case .highLow: text = "\(s.temperature)° \(s.highLowText)"
        default: text = "\(s.temperature)° \(s.shortForecast)"
        }
        return Label(text, systemImage: s.symbolName)
    }

    // MARK: Corner (watchOS)

    #if os(watchOS)
    private var corner: some View {
        let lo = Double(min(s.low ?? s.temperature, s.temperature))
        let hi = Double(max(s.high ?? s.temperature, s.temperature))
        return Text(info == .precipitation ? "\(s.precipChance)%" : "\(s.temperature)°")
            .font(.system(.title3, design: .rounded).weight(.semibold))
            .widgetCurvesContent()
            .widgetLabel {
                if info == .precipitation {
                    Gauge(value: Double(s.precipChance), in: 0...100) {
                        Text("Rain")
                    }
                    .tint(WeatherTheme.precipBlue)
                } else {
                    Gauge(value: Double(s.temperature), in: lo...max(hi, lo + 1)) {
                        Text("Temp")
                    } currentValueLabel: {
                        Text("\(s.temperature)")
                    } minimumValueLabel: {
                        Text(s.low.map { "\($0)" } ?? "")
                    } maximumValueLabel: {
                        Text(s.high.map { "\($0)" } ?? "")
                    }
                    .tint(Gradient(colors: [WeatherTheme.temperatureColor(Int(lo)), WeatherTheme.temperatureColor(Int(hi))]))
                }
            }
    }
    #endif
}

// MARK: - Hourly chart accessory

struct ChartAccessoryWidget: Widget {
    let kind = "OpenWxChartAccessory"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: ChartAccessoryIntent.self, provider: WeatherProvider<ChartAccessoryIntent>()) { entry in
            ChartAccessoryView(entry: entry)
                .containerBackground(for: .widget) { AccessoryWidgetBackground() }
        }
        .configurationDisplayName("Hourly Chart")
        .description("The next 8 hours of temperature or rain chances.")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct ChartAccessoryView: View {
    let entry: WeatherEntry<ChartAccessoryIntent>

    var body: some View {
        let s = entry.data
        let hours = Array(s.hourlyEntries.prefix(8))
        let isRain = entry.configuration.metric == .precipitation
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: isRain ? "umbrella.fill" : s.symbolName)
                    .symbolRenderingMode(isRain ? .hierarchical : .multicolor)
                    .widgetAccentable()
                Text(isRain ? "Rain \(s.precipChance)%" : "\(s.temperature)°")
                    .font(.system(.headline, design: .rounded))
                Spacer(minLength: 0)
                Text(isRain ? (s.nextPrecipHour?.label ?? "Dry") : s.highLowText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            MiniHourlyChart(hours: hours, showPrecipitation: isRain)
        }
    }
}

/// Lightweight sparkline (no Swift Charts) so it renders in tinted modes.
struct MiniHourlyChart: View {
    let hours: [WidgetSnapshot.HourlyEntry]
    let showPrecipitation: Bool

    var body: some View {
        GeometryReader { geo in
            if hours.count > 1 {
                if showPrecipitation {
                    HStack(alignment: .bottom, spacing: 2) {
                        ForEach(Array(hours.enumerated()), id: \.offset) { _, hour in
                            Capsule()
                                .fill(WeatherTheme.precipBlue.opacity(hour.precipChance > 0 ? 1 : 0.25))
                                .frame(height: max(2, geo.size.height * Double(hour.precipChance) / 100))
                                .widgetAccentable()
                        }
                    }
                } else {
                    let temps = hours.map(\.temperature)
                    let lo = Double(temps.min() ?? 0), hi = Double(max(temps.max() ?? 1, Int(lo) + 1))
                    let step = geo.size.width / Double(hours.count - 1)
                    Path { path in
                        for (i, t) in temps.enumerated() {
                            let pt = CGPoint(
                                x: Double(i) * step,
                                y: geo.size.height - (Double(t) - lo) / (hi - lo) * (geo.size.height - 4) - 2
                            )
                            i == 0 ? path.move(to: pt) : path.addLine(to: pt)
                        }
                    }
                    .stroke(
                        LinearGradient(
                            colors: temps.map(WeatherTheme.temperatureColor),
                            startPoint: .leading, endPoint: .trailing
                        ),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
                    )
                    .widgetAccentable()
                }
            }
        }
    }
}
