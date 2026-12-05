import Foundation
import CoreLocation
import WidgetKit

/// App-side bridge from the forecast models to the shared `WidgetSnapshot`
/// consumed by the home-screen widgets and the Apple Watch app.
extension WidgetSnapshot {
    static func save(
        forecast: ForecastSummary?,
        coordinate: CLLocationCoordinate2D?,
        observation: CurrentObservationSummary? = nil,
        hourly: [HourlyForecastSummary] = [],
        daily: [DailyForecastSummary] = [],
        alerts: [WeatherAlertSummary],
        aqi: Int?,
        sun: SunSnapshot?
    ) {
        guard let forecast else { return }
        let snapshot = WidgetSnapshot(
            locationName: forecast.locationName,
            temperature: observation?.temperatureValue ?? forecast.temperature,
            high: forecast.high,
            low: forecast.low,
            shortForecast: hourly.first?.shortForecast ?? forecast.shortForecast,
            isDaytime: hourly.first?.isDaytime ?? forecast.isDaytime,
            precipChance: forecast.precipChance,
            alertEvent: alerts.first?.event,
            alertCount: alerts.count,
            aqi: aqi,
            uvIndex: sun?.uvIndex,
            updated: Date(),
            feelsLike: observation?.feelsLike == "--" ? nil : observation?.feelsLike,
            humidity: observation?.humidity == "--" ? nil : observation?.humidity,
            wind: observation.flatMap { $0.windSpeed == "--" ? nil : "\($0.windSpeed) \($0.windDirection)" },
            hourly: hourly.prefix(24).map {
                HourlyEntry(
                    label: $0.timeLabel,
                    temperature: $0.temperature,
                    precipChance: $0.precipChance,
                    shortForecast: $0.shortForecast,
                    isDaytime: $0.isDaytime,
                    date: $0.date
                )
            },
            latitude: coordinate?.latitude,
            longitude: coordinate?.longitude,
            daily: daily.map {
                DailyEntry(
                    dayName: $0.dayName,
                    high: $0.high,
                    low: $0.low,
                    shortForecast: $0.shortForecast,
                    precipChance: $0.precipChance,
                    isDaytime: $0.isDaytime
                )
            },
            alertSeverity: alerts.first?.severity.rawValue,
            alertEnds: alerts.first?.endsText,
            detailedForecast: forecast.detailedForecast,
            sunrise: sun?.sunrise,
            sunset: sun?.sunset
        )

        SnapshotStore.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
        WatchBridge.shared.send(snapshot)
    }
}
