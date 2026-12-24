import Foundation

public protocol WeatherReading: Sendable {
    func search(_ text: String) async throws -> [WeatherPlace]
    func forecast(for place: WeatherPlace, now: Date) async throws -> Forecast
}

/// Lee Open-Meteo: sin clave, y sin nada de la app ni de quien la usa en las peticiones.
public struct WeatherReader: WeatherReading {
    static let maxBytes = 512 * 1024
    static let timeout: TimeInterval = 15
    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session { self.session = session; return }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 30
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        self.session = URLSession(configuration: configuration)
    }

    /// Buscador de ciudades. Con menos de 2 letras no se pregunta: el servicio no devuelve nada.
    public func search(_ text: String) async throws -> [WeatherPlace] {
        // Una tilde suelta, como en un nombre copiado de un archivo, puede no coincidir.
        let name = String(text.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        guard name.count >= 2 else { return [] }
        let data = try await get(host: "geocoding-api.open-meteo.com", path: "/v1/search",
                                 query: [("name", name), ("count", "10"), ("language", "es"), ("format", "json")])
        guard let body = try? JSONDecoder().decode(SearchBody.self, from: data),
              body.results != nil || body.generationtime_ms != nil else { throw WeatherError.badResponse }
        return Self.distinct((body.results ?? []).compactMap(\.value))
    }

    /// Hay muchos pueblos con el mismo nombre en la misma región: esos llevan municipio y provincia. Sin repetidos.
    private static func distinct(_ results: [SearchBody.Result]) -> [WeatherPlace] {
        let found = results.compactMap { r in r.place.map { (place: $0, result: r) } }
        var seen = Set<WeatherPlace>()
        return found.compactMap { item in
            var place = item.place
            if found.contains(where: { $0.place != place && $0.place.name == place.name && $0.place.detail == place.detail }) {
                let closer = [item.result.admin3, item.result.admin2].compactMap { $0 }.filter { !$0.isEmpty && $0 != place.name }
                if !closer.isEmpty { place.region = closer.joined(separator: ", ") }
            }
            return seen.insert(place).inserted ? place : nil
        }
    }

    public func forecast(for place: WeatherPlace, now: Date) async throws -> Forecast {
        let data = try await get(host: "api.open-meteo.com", path: "/v1/forecast", query: Self.forecastQuery(place))
        return try Self.parse(data, place: place, now: now)
    }

    static func forecastQuery(_ place: WeatherPlace) -> [(String, String)] {
        // `unixtime` porque las horas en texto llevan un desfase fijo que no sabe de cambios de hora.
        [("latitude", String(format: "%.2f", place.latitude)),
         ("longitude", String(format: "%.2f", place.longitude)),
         ("hourly", "temperature_2m,weather_code,precipitation_probability,precipitation,is_day"),
         ("daily", "temperature_2m_max,temperature_2m_min,weather_code,sunrise,sunset"),
         ("timezone", place.timeZone),
         ("timeformat", "unixtime"),
         ("forecast_days", "7")]
    }

    private func get(host: String, path: String, query: [(String, String)]) async throws -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~,")
        var c = URLComponents()
        c.scheme = "https"
        c.host = host
        c.path = path
        c.percentEncodedQueryItems = query.map { URLQueryItem(name: $0.0, value: $0.1.addingPercentEncoding(withAllowedCharacters: allowed)) }
        guard let url = c.url else { throw WeatherError.badResponse }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: Self.timeout)
        request.httpShouldHandleCookies = false
        // Sin estas dos, el sistema pone el nombre de la app y los idiomas del Mac.
        request.setValue("weather-client/1.0", forHTTPHeaderField: "User-Agent")
        request.setValue("es", forHTTPHeaderField: "Accept-Language")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (bytes, response) = try await session.bytes(for: request)
            defer { bytes.task.cancel() }
            guard let http = response as? HTTPURLResponse else { throw WeatherError.badResponse }
            if http.statusCode == 429 {
                let wait = http.value(forHTTPHeaderField: "Retry-After").flatMap { TimeInterval($0.trimmingCharacters(in: .whitespaces)) }
                throw WeatherError.rateLimited(retryAfter: wait.flatMap { $0.isFinite ? max(0, $0) : nil })
            }
            guard (200..<300).contains(http.statusCode) else { throw WeatherError.server(status: http.statusCode) }
            guard http.expectedContentLength <= Int64(Self.maxBytes) else { throw WeatherError.tooLarge }
            var data = Data()
            for try await byte in bytes {
                guard data.count < Self.maxBytes else { throw WeatherError.tooLarge }
                data.append(byte)
            }
            return data
        } catch let error as URLError {
            switch error.code {
            case .cancelled: throw CancellationError()
            case .timedOut: throw WeatherError.timeout
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
                 .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff,
                 // Un wifi que pide entrar por su página se mete en medio y el cifrado no cuadra.
                 .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasUnknownRoot,
                 .serverCertificateHasBadDate, .serverCertificateNotYetValid:
                throw WeatherError.offline
            default: throw WeatherError.badResponse
            }
        }
    }

    static func parse(_ data: Data, place: WeatherPlace, now: Date) throws -> Forecast {
        guard let body = try? JSONDecoder().decode(ForecastBody.self, from: data) else { throw WeatherError.badResponse }

        var seen = Set<Date>()
        var hours: [HourForecast] = []
        if let h = body.hourly {
            for i in (h.time ?? []).indices {
                guard let time = date(h.time, i), seen.insert(time).inserted else { continue }
                let probability = integer(h.precipitation_probability, i).flatMap { (0...100).contains($0) ? $0 : nil }
                let hour = HourForecast(time: time, temperature: number(h.temperature_2m, i), code: integer(h.weather_code, i),
                                        rainProbability: probability,
                                        precipitation: number(h.precipitation, i).flatMap { $0 >= 0 ? $0 : nil },
                                        isDay: integer(h.is_day, i).map { $0 != 0 })
                // Una hora sin ningún dato no es una hora leída.
                if hour != HourForecast(time: time) { hours.append(hour) }
            }
        }

        var days: [DayForecast] = []
        if let d = body.daily, let zone = TimeZone(identifier: place.timeZone),
           let offset = body.utc_offset_seconds, abs(offset) <= 18 * 3600, let utc = TimeZone(secondsFromGMT: 0) {
            var fixed = Calendar(identifier: .gregorian)
            fixed.timeZone = utc
            var local = fixed
            local.timeZone = zone
            for i in (d.time ?? []).indices {
                // El día que quiere decir el servicio sale con su desfase fijo; tras un cambio de hora, la zona real daría la víspera.
                guard let time = date(d.time, i),
                      let start = local.date(from: fixed.dateComponents([.year, .month, .day], from: time.addingTimeInterval(TimeInterval(offset))))
                else { continue }
                var day = DayForecast(date: start, high: number(d.temperature_2m_max, i), low: number(d.temperature_2m_min, i),
                                      code: integer(d.weather_code, i), sunrise: date(d.sunrise, i), sunset: date(d.sunset, i))
                // Sin noche o sin día, el servicio pone las dos medianoches: ni sale ni se pone.
                if let up = day.sunrise, let down = day.sunset, !(1..<86400).contains(down.timeIntervalSince(up)) {
                    day.sunrise = nil; day.sunset = nil
                }
                if day != DayForecast(date: start) { days.append(day) }
            }
        }

        guard !hours.isEmpty || !days.isEmpty else { throw WeatherError.badResponse }
        return Forecast(place: place, fetchedAt: now, hours: hours.sorted { $0.time < $1.time }, days: days.sorted { $0.date < $1.date })
    }

    private static func number(_ list: [Lossy<Double>]?, _ i: Int) -> Double? {
        guard let list, list.indices.contains(i), let v = list[i].value, v.isFinite else { return nil }
        return v
    }
    private static func integer(_ list: [Lossy<Double>]?, _ i: Int) -> Int? {
        number(list, i).flatMap { Int(exactly: $0.rounded()) }
    }
    /// Cero o fechas disparatadas cuentan como que no hay dato.
    private static func date(_ list: [Lossy<Double>]?, _ i: Int) -> Date? {
        number(list, i).flatMap { $0 > 0 && $0 < 4_000_000_000 ? Date(timeIntervalSince1970: $0) : nil }
    }
}

/// Un elemento nulo o de otro tipo no tira la respuesta entera.
private struct Lossy<T: Decodable & Sendable>: Decodable, Sendable {
    var value: T?
    init(from decoder: Decoder) { value = try? T(from: decoder) }
}

private struct ForecastBody: Decodable {
    struct Hourly: Decodable {
        var time, temperature_2m, weather_code, precipitation_probability, precipitation, is_day: [Lossy<Double>]?
    }
    struct Daily: Decodable {
        var time, temperature_2m_max, temperature_2m_min, weather_code, sunrise, sunset: [Lossy<Double>]?
    }
    var utc_offset_seconds: Int?
    var hourly: Hourly?
    var daily: Daily?
}

private struct SearchBody: Decodable {
    struct Result: Decodable, Sendable {
        var name: String
        var latitude: Double
        var longitude: Double
        var timezone: String?
        var admin1: String?
        var admin2: String?
        var admin3: String?
        var country: String?

        /// Sin una zona horaria válida no se sabría en qué hora leer.
        var place: WeatherPlace? {
            guard let timezone, TimeZone(identifier: timezone) != nil,
                  abs(latitude) <= 90, abs(longitude) <= 180, !name.isEmpty else { return nil }
            return WeatherPlace(name: name, region: admin1, country: country, latitude: latitude, longitude: longitude, timeZone: timezone)
        }
    }
    var results: [Lossy<Result>]?
    var generationtime_ms: Double?
}
