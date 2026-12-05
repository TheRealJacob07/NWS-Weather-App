import Foundation

/// A compact api.weather.gov client that builds a `WidgetSnapshot` on its
/// own. Widgets use it to refresh between app launches, and the Watch app
/// uses it as its main data source. It intentionally does less than the
/// app's `WeatherService` (no nearby-station humidity fallback, no
/// detailed alert text) to stay fast inside a widget's time budget.
nonisolated struct NWSLiteClient: Sendable {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 2 * 1024 * 1024, diskCapacity: 8 * 1024 * 1024)
        config.timeoutIntervalForRequest = 15
        config.httpAdditionalHeaders = ["User-Agent": "OpenWx (weather.jacobseastrunk.com)"]
        return URLSession(configuration: config)
    }()

    enum ClientError: Error { case badResponse, noForecast }

    /// Fetches forecast, hourly, alerts, latest observation, AQI and UV for
    /// a coordinate. `previous` supplies values to keep when an optional
    /// feed fails (AQI/UV/sun times).
    func fetchSnapshot(latitude: Double, longitude: Double, previous: WidgetSnapshot? = nil) async throws -> WidgetSnapshot {
        let lat = String(format: "%.4f", latitude)
        let lon = String(format: "%.4f", longitude)
        let point: PointResponse = try await fetch("https://api.weather.gov/points/\(lat),\(lon)")
        let props = point.properties
        let timeZone = props.timeZone.flatMap(TimeZone.init(identifier:)) ?? .current

        async let forecastTask: ForecastResponse = fetch(props.forecast)
        async let hourlyTask: ForecastResponse = fetch(props.forecastHourly)
        async let alertsTask: AlertResponse? = try? fetch("https://api.weather.gov/alerts/active?point=\(lat),\(lon)")
        async let observationTask: ObservationProperties? = latestObservation(stationsURL: props.observationStations)
        async let aqiTask: Int? = airQuality(lat: lat, lon: lon)
        async let sunTask: SunInfo? = sunInfo(lat: lat, lon: lon)

        let forecast = try await forecastTask
        let hourlyResponse = try await hourlyTask
        let alerts = await alertsTask
        let observation = await observationTask
        let aqi = await aqiTask
        let sun = await sunTask

        guard let period = forecast.properties.periods.first else { throw ClientError.noForecast }

        let daily = Self.makeDaily(forecast.properties.periods, hourly: hourlyResponse.properties.periods, timeZone: timeZone)
        let hourly = Self.makeHourly(hourlyResponse.properties.periods, timeZone: timeZone)
        let today = daily.first
        let firstAlert = alerts?.features.first?.properties

        var alertEnds: String?
        if let raw = firstAlert?.ends ?? firstAlert?.expires, let date = Self.iso.date(from: raw) {
            let f = DateFormatter()
            f.dateFormat = "EEE h:mm a"
            f.timeZone = timeZone
            alertEnds = "Until \(f.string(from: date))"
        }

        let observedTemp = observation?.temperature?.value.map(Self.fahrenheit)
        let feelsC = observation?.heatIndex?.value ?? observation?.windChill?.value ?? observation?.temperature?.value

        return WidgetSnapshot(
            locationName: props.relativeLocation.properties.city,
            temperature: observedTemp ?? hourly.first?.temperature ?? period.temperature,
            high: today?.high ?? (period.isDaytime ? period.temperature : nil),
            low: today?.low ?? (period.isDaytime ? nil : period.temperature),
            shortForecast: hourlyResponse.properties.periods.first?.shortForecast ?? period.shortForecast,
            isDaytime: hourlyResponse.properties.periods.first?.isDaytime ?? period.isDaytime,
            precipChance: Int((period.probabilityOfPrecipitation?.value ?? 0).rounded()),
            alertEvent: firstAlert?.event,
            alertCount: alerts?.features.count ?? 0,
            aqi: aqi ?? previous?.aqi,
            uvIndex: sun?.uv ?? previous?.uvIndex,
            updated: Date(),
            feelsLike: feelsC.map { "\(Self.fahrenheit($0))°" },
            humidity: observation?.relativeHumidity?.value.map { "\(Int($0.rounded()))%" },
            wind: Self.windText(observation),
            hourly: hourly,
            latitude: latitude,
            longitude: longitude,
            daily: daily,
            alertSeverity: firstAlert?.severity,
            alertEnds: alertEnds,
            detailedForecast: period.detailedForecast,
            sunrise: sun?.sunrise ?? previous?.sunrise,
            sunset: sun?.sunset ?? previous?.sunset
        )
    }

    // MARK: - Builders

    private static let iso = ISO8601DateFormatter()

    private static func makeHourly(_ periods: [Period], timeZone: TimeZone) -> [WidgetSnapshot.HourlyEntry] {
        let f = DateFormatter()
        f.dateFormat = "ha"
        f.timeZone = timeZone
        let now = Date()
        // Skip hours that have already ended (the feed can lag an hour).
        let upcoming = periods.filter { p in
            guard let start = iso.date(from: p.startTime) else { return true }
            return start.addingTimeInterval(3600) > now
        }
        return upcoming.prefix(24).enumerated().map { offset, p in
            let date = iso.date(from: p.startTime)
            return .init(
                label: offset == 0 ? "Now" : date.map(f.string(from:)) ?? p.name,
                temperature: p.temperature,
                precipChance: Int((p.probabilityOfPrecipitation?.value ?? 0).rounded()),
                shortForecast: p.shortForecast,
                isDaytime: p.isDaytime,
                date: date
            )
        }
    }

    private static func makeDaily(_ periods: [Period], hourly: [Period], timeZone: TimeZone) -> [WidgetSnapshot.DailyEntry] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var groups: [(day: Date, periods: [Period])] = []
        for p in periods {
            guard let date = iso.date(from: p.startTime) else { continue }
            let day = calendar.startOfDay(for: date)
            if let last = groups.indices.last, groups[last].day == day {
                groups[last].periods.append(p)
            } else {
                groups.append((day, [p]))
            }
        }
        let f = DateFormatter()
        f.dateFormat = "EEE"
        f.timeZone = timeZone
        return groups.prefix(7).enumerated().compactMap { offset, group in
            let dayP = group.periods.first(where: \.isDaytime)
            let nightP = group.periods.first(where: { !$0.isDaytime })
            guard let primary = dayP ?? nightP else { return nil }
            let hourlyTemps = hourly.compactMap { p -> Int? in
                guard let d = iso.date(from: p.startTime), calendar.startOfDay(for: d) == group.day else { return nil }
                return p.temperature
            }
            return .init(
                dayName: offset == 0 ? "Today" : f.string(from: group.day),
                high: dayP?.temperature ?? hourlyTemps.max(),
                low: nightP?.temperature ?? hourlyTemps.min(),
                shortForecast: primary.shortForecast,
                precipChance: Int((primary.probabilityOfPrecipitation?.value ?? 0).rounded()),
                isDaytime: dayP != nil
            )
        }
    }

    private static func fahrenheit(_ celsius: Double) -> Int { Int((celsius * 9 / 5 + 32).rounded()) }

    private static func windText(_ obs: ObservationProperties?) -> String? {
        guard let obs, let speed = obs.windSpeed?.value else { return nil }
        let isMS = obs.windSpeed?.unitCode?.contains("m_s") == true
        let mph = isMS ? speed * 2.23694 : speed * 0.621371
        var text = "\(Int(mph.rounded())) mph"
        if let deg = obs.windDirection?.value {
            let dirs = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
            let n = (deg.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
            text += " \(dirs[Int((n + 22.5) / 45) % 8])"
        }
        return text
    }

    // MARK: - Optional feeds

    private func latestObservation(stationsURL: String) async -> ObservationProperties? {
        guard let stations: StationsResponse = try? await fetch(stationsURL),
              let first = stations.observationStations.first,
              let latest: ObservationResponse = try? await fetch("\(first)/observations/latest") else { return nil }
        // Ignore stale readings (station outages) older than 3 hours.
        if let date = Self.iso.date(from: latest.properties.timestamp), date < Date().addingTimeInterval(-3 * 3600) {
            return nil
        }
        return latest.properties
    }

    private func airQuality(lat: String, lon: String) async -> Int? {
        struct Payload: Decodable { struct Current: Decodable { let us_aqi: Double? }; let current: Current }
        let url = "https://air-quality-api.open-meteo.com/v1/air-quality?latitude=\(lat)&longitude=\(lon)&current=us_aqi"
        guard let payload: Payload = try? await fetch(url, accept: "application/json"),
              let value = payload.current.us_aqi else { return nil }
        return Int(value.rounded())
    }

    private struct SunInfo { let uv: Double?; let sunrise: Date?; let sunset: Date? }

    private func sunInfo(lat: String, lon: String) async -> SunInfo? {
        struct Payload: Decodable {
            struct Current: Decodable { let uv_index: Double? }
            struct Daily: Decodable { let sunrise: [Double]; let sunset: [Double] }
            let current: Current
            let daily: Daily
        }
        let url = "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)"
            + "&current=uv_index&daily=sunrise,sunset&forecast_days=1&timeformat=unixtime&timezone=auto"
        guard let payload: Payload = try? await fetch(url, accept: "application/json") else { return nil }
        return SunInfo(
            uv: payload.current.uv_index,
            sunrise: payload.daily.sunrise.first.map(Date.init(timeIntervalSince1970:)),
            sunset: payload.daily.sunset.first.map(Date.init(timeIntervalSince1970:))
        )
    }

    private func fetch<T: Decodable>(_ urlString: String, accept: String = "application/geo+json") async throws -> T {
        guard let url = URL(string: urlString) else { throw ClientError.badResponse }
        var request = URLRequest(url: url)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse, 200..<300 ~= http.statusCode else {
            throw ClientError.badResponse
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    // MARK: - NWS payloads

    private struct PointResponse: Decodable {
        struct Properties: Decodable {
            let forecast: String
            let forecastHourly: String
            let observationStations: String
            let timeZone: String?
            let relativeLocation: Relative
        }
        struct Relative: Decodable {
            struct Props: Decodable { let city: String; let state: String }
            let properties: Props
        }
        let properties: Properties
    }

    private struct Quantity: Decodable {
        let value: Double?
        let unitCode: String?
    }

    private struct Period: Decodable {
        let name: String
        let startTime: String
        let isDaytime: Bool
        let temperature: Int
        let shortForecast: String
        let detailedForecast: String?
        let probabilityOfPrecipitation: Quantity?
    }

    private struct ForecastResponse: Decodable {
        struct Properties: Decodable { let periods: [Period] }
        let properties: Properties
    }

    private struct StationsResponse: Decodable { let observationStations: [String] }

    private struct ObservationResponse: Decodable { let properties: ObservationProperties }

    private struct ObservationProperties: Decodable {
        let timestamp: String
        let temperature: Quantity?
        let heatIndex: Quantity?
        let windChill: Quantity?
        let relativeHumidity: Quantity?
        let windDirection: Quantity?
        let windSpeed: Quantity?
    }

    private struct AlertResponse: Decodable {
        struct Feature: Decodable {
            struct Props: Decodable {
                let event: String
                let severity: String?
                let ends: String?
                let expires: String?
            }
            let properties: Props
        }
        let features: [Feature]
    }
}
