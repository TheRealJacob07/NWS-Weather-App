import Charts
import SwiftUI

// MARK: - Now

struct NowPage: View {
    let snapshot: WidgetSnapshot
    @AppStorage("showQuips") private var showQuips = true

    private var hour: Int { Calendar.current.component(.hour, from: Date()) }

    var body: some View {
        ScrollView {
            VStack(spacing: 2) {
                Text(snapshot.locationName)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)

                HStack(alignment: .center, spacing: 6) {
                    Image(systemName: snapshot.symbolName)
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 38))
                        .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                    Text("\(snapshot.temperature)°")
                        .font(.system(size: 58, weight: .semibold, design: .rounded))
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                        .contentTransition(.numericText())
                }

                Text(snapshot.shortForecast)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                HStack(spacing: 10) {
                    if let high = snapshot.high {
                        Label("\(high)°", systemImage: "arrow.up").foregroundStyle(WeatherTheme.temperatureColor(high))
                    }
                    if let low = snapshot.low {
                        Label("\(low)°", systemImage: "arrow.down").foregroundStyle(WeatherTheme.temperatureColor(low))
                    }
                    Label("\(snapshot.precipChance)%", systemImage: "umbrella.fill")
                        .foregroundStyle(WeatherTheme.precipLight)
                }
                .font(.system(.footnote, design: .rounded).weight(.semibold))
                .labelStyle(CompactLabelStyle())
                .padding(.top, 2)

                if let alert = snapshot.alertEvent {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text(alert).lineLimit(2)
                    }
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity)
                    .background(WeatherTheme.alertColor(snapshot.alertSeverity), in: RoundedRectangle(cornerRadius: 10))
                    .padding(.top, 6)
                } else if showQuips {
                    Text(snapshot.condition.quip(temperature: snapshot.temperature, hour: hour))
                        .font(.caption)
                        .italic()
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.top, 6)
                }

                Text(snapshot.headline)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
                    .opacity(snapshot.alertEvent == nil ? 1 : 0)
            }
            .frame(maxWidth: .infinity)
        }
        .skyBackground(snapshot)
    }
}

private struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.icon.font(.system(size: 9, weight: .bold))
            configuration.title
        }
    }
}

// MARK: - Hourly

struct HourlyPage: View {
    let snapshot: WidgetSnapshot

    private var hours: [WidgetSnapshot.HourlyEntry] { Array(snapshot.hourlyEntries.prefix(12)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                PageTitle(title: "Hourly", subtitle: snapshot.nextPrecipHour.map { "Rain \($0.label)" } ?? "No rain soon")

                Chart {
                    ForEach(Array(hours.enumerated()), id: \.offset) { index, hour in
                        BarMark(
                            x: .value("Hour", index),
                            yStart: .value("Base", chartFloor),
                            yEnd: .value("Rain", Double(hour.precipChance) / 100 * chartSpan * 0.7 + chartFloor),
                            width: .fixed(7)
                        )
                        .foregroundStyle(WeatherTheme.precipLight.opacity(hour.precipChance > 0 ? 0.35 : 0))
                        LineMark(x: .value("Hour", index), y: .value("Temp", hour.temperature))
                            .interpolationMethod(.catmullRom)
                            .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                            .foregroundStyle(LinearGradient(
                                colors: hours.map { WeatherTheme.temperatureColor($0.temperature) },
                                startPoint: .leading, endPoint: .trailing
                            ))
                        if index.isMultiple(of: 3) {
                            PointMark(x: .value("Hour", index), y: .value("Temp", hour.temperature))
                                .symbolSize(14)
                                .foregroundStyle(.white)
                                .annotation(position: .top, spacing: 1) {
                                    Text("\(hour.temperature)°").font(.system(size: 9, weight: .bold, design: .rounded))
                                }
                        }
                    }
                }
                .chartYScale(domain: chartFloor...(chartFloor + chartSpan))
                .chartYAxis(.hidden)
                .chartXAxis {
                    AxisMarks(values: Array(stride(from: 0, to: hours.count, by: 3))) { value in
                        AxisValueLabel {
                            if let i = value.as(Int.self), i < hours.count {
                                Text(hours[i].label).font(.system(size: 9))
                            }
                        }
                    }
                }
                .frame(height: 90)

                ForEach(Array(hours.enumerated()), id: \.offset) { _, hour in
                    HStack {
                        Text(hour.label)
                            .font(.system(.footnote, design: .rounded).weight(.medium))
                            .frame(width: 42, alignment: .leading)
                        Image(systemName: hour.symbolName)
                            .symbolRenderingMode(.multicolor)
                            .frame(width: 24)
                        Text(hour.precipChance >= 10 ? "\(hour.precipChance)%" : "")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(WeatherTheme.precipLight)
                        Spacer()
                        Text("\(hour.temperature)°")
                            .font(.system(.body, design: .rounded).weight(.semibold))
                            .foregroundStyle(WeatherTheme.temperatureColor(hour.temperature))
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .skyBackground(snapshot)
    }

    private var chartFloor: Double { Double((hours.map(\.temperature).min() ?? 0) - 6) }
    private var chartSpan: Double { Double((hours.map(\.temperature).max() ?? 100) + 8) - chartFloor }
}

// MARK: - Daily

struct DailyPage: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                PageTitle(title: "7-Day", subtitle: snapshot.highLowText)
                let range = snapshot.weeklyRange
                ForEach(Array(snapshot.dailyEntries.enumerated()), id: \.offset) { index, day in
                    VStack(spacing: 4) {
                        HStack(spacing: 6) {
                            Text(day.dayName)
                                .font(.footnote.weight(.semibold))
                                .frame(width: 44, alignment: .leading)
                            Image(systemName: day.symbolName)
                                .symbolRenderingMode(.multicolor)
                                .frame(width: 22)
                            if day.precipChance >= 20 {
                                Text("\(day.precipChance)%")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(WeatherTheme.precipLight)
                            }
                            Spacer()
                            Text(day.low.map { "\($0)°" } ?? "--")
                                .foregroundStyle(.white.opacity(0.7))
                            Text(day.high.map { "\($0)°" } ?? "--")
                                .fontWeight(.semibold)
                        }
                        .font(.system(.footnote, design: .rounded))
                        WeatherRangeBar(
                            low: day.low ?? day.high ?? range.lowerBound,
                            high: day.high ?? day.low ?? range.upperBound,
                            range: range,
                            current: index == 0 ? snapshot.temperature : nil,
                            height: 4
                        )
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .skyBackground(snapshot)
    }
}

// MARK: - Details

struct DetailsPage: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                PageTitle(title: "Details", subtitle: nil)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    DetailTile(icon: "thermometer.medium", title: "Feels Like", value: snapshot.feelsLike ?? "--",
                               color: WeatherTheme.temperatureColor(snapshot.feelsLikeValue ?? snapshot.temperature))
                    DetailTile(icon: "humidity.fill", title: "Humidity", value: snapshot.humidity ?? "--", color: .cyan)
                    DetailTile(icon: "wind", title: "Wind", value: snapshot.windSpeedOnly ?? "--",
                               detail: snapshot.windDirection, color: .mint)
                    DetailTile(icon: "umbrella.fill", title: "Rain", value: "\(snapshot.precipChance)%",
                               color: WeatherTheme.precipLight)
                    DetailTile(icon: "sun.max.fill", title: "UV Index",
                               value: snapshot.uvIndex.map { "\(Int($0.rounded()))" } ?? "--",
                               detail: snapshot.uvCategory, color: WeatherTheme.uvColor(snapshot.uvIndex ?? 0))
                    DetailTile(icon: "aqi.medium", title: "Air Quality",
                               value: snapshot.aqi.map(String.init) ?? "--",
                               detail: snapshot.aqiCategory, color: WeatherTheme.aqiColor(snapshot.aqi ?? 0))
                    if let sunrise = snapshot.sunrise {
                        DetailTile(icon: "sunrise.fill", title: "Sunrise",
                                   value: sunrise.formatted(date: .omitted, time: .shortened), color: .orange)
                    }
                    if let sunset = snapshot.sunset {
                        DetailTile(icon: "sunset.fill", title: "Sunset",
                                   value: sunset.formatted(date: .omitted, time: .shortened), color: .pink)
                    }
                }
                if let detailed = snapshot.detailedForecast, !detailed.isEmpty {
                    Text(detailed)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.top, 4)
                }
                Text("Updated \(snapshot.updated.formatted(date: .omitted, time: .shortened)) · NWS")
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .skyBackground(snapshot)
    }
}

private struct DetailTile: View {
    let icon: String
    let title: String
    let value: String
    var detail: String?
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 3) {
                Image(systemName: icon).foregroundStyle(color)
                Text(title.uppercased())
            }
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(.white.opacity(0.75))
            Text(value)
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            if let detail {
                Text(detail).font(.system(size: 10)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct PageTitle: View {
    let title: String
    let subtitle: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.headline)
            Spacer()
            if let subtitle {
                Text(subtitle).font(.caption2).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
            }
        }
    }
}
