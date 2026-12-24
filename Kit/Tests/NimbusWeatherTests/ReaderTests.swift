import Foundation
import Testing
@testable import NimbusWeather

@Suite struct ReaderTests {
    let now = Date(timeIntervalSince1970: 1_798_036_600)

    @Test func realResponseSample() async throws {
        let server = FakeServer(.fixture("madrid"))
        let f = try await server.reader.forecast(for: madrid, now: now)
        #expect(f.hours.count == 30)
        #expect(f.days.count == 3)
        #expect(f.fetchedAt == now)
        #expect(f.hours[0].time == at(12, 23, 0))
        #expect(f.hours[0].temperature == 6.4)
        #expect(f.hours[0].sky == .partlyCloudy)
        #expect(f.hours[0].isDay == false)
        #expect(f.days[0].date == at(12, 23, 0))
        #expect(f.days[0].high == 12.7)
        #expect(f.days[0].low == 2.7)
        #expect(f.days[0].sky == .cloudy)
        #expect(f.days[1].sky == .fog)
        #expect(madridCalendar.component(.hour, from: f.days[0].sunrise!) == 8)
    }

    @Test func requestCarriesNothingPersonal() async throws {
        let server = FakeServer(.fixture("madrid"))
        _ = try await server.reader.forecast(for: madrid, now: now)
        let request = try #require(server.requests.first)
        #expect(request.url?.absoluteString == "https://api.open-meteo.com/v1/forecast?latitude=40.42&longitude=-3.70&hourly=temperature_2m,weather_code,precipitation_probability,precipitation,is_day&daily=temperature_2m_max,temperature_2m_min,weather_code,sunrise,sunset&timezone=Europe%2FMadrid&timeformat=unixtime&forecast_days=7")
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "weather-client/1.0")
        #expect(request.value(forHTTPHeaderField: "Accept-Language") == "es")
        #expect(request.httpShouldHandleCookies == false)
        #expect(!(request.url?.absoluteString.contains("Comunidad") ?? true))
    }

    @Test func search() async throws {
        let server = FakeServer(.fixture("ciudades"))
        let found = try await server.reader.search("  Madrid ")
        #expect(found.map(\.country) == ["España", "Colombia"])
        #expect(found[0] == madrid)
        #expect(found[0].latitude == 40.42 && found[0].longitude == -3.7)
        #expect(server.requests.first?.url?.absoluteString == "https://geocoding-api.open-meteo.com/v1/search?name=Madrid&count=10&language=es&format=json")
    }

    @Test func searchSpecialCharactersAndShortText() async throws {
        let server = FakeServer(.text(#"{"generationtime_ms":0.2}"#))
        #expect(try await server.reader.search("a") == [])
        #expect(server.requests.isEmpty)
        #expect(try await server.reader.search("A Coruña & +") == [])
        #expect(server.requests.first?.url?.query(percentEncoded: true)?.hasPrefix("name=A%20Coru%C3%B1a%20%26%20%2B&") == true)
        server.answer(.text("{}"))
        await #expect(throws: WeatherError.badResponse) { try await server.reader.search("Lugo") }
    }

    @Test func wmoCodes() {
        let cases: [(Int, Sky?)] = [(0, .clear), (1, .clear), (2, .partlyCloudy), (3, .cloudy), (45, .fog), (48, .fog), (51, .rain), (67, .rain),
                                    (71, .snow), (77, .snow), (80, .rain), (82, .rain), (85, .snow), (86, .snow), (95, .storm), (97, .storm), (99, .storm), (4, nil), (-1, nil)]
        for (code, sky) in cases { #expect(Sky(code: code) == sky, "código \(code)") }
    }

    @Test func nullsUnevenListsAndWrongTypes() async throws {
        let t = 1_797_980_400
        let server = FakeServer(.text("""
        {"utc_offset_seconds":3600,
         "hourly":{"time":[\(t),\(t + 3600),null,\(t + 10800),\(t + 14400)],
                   "temperature_2m":[1.5,null,3,"x"],"weather_code":[1e300,61],"precipitation_probability":[250,70],
                   "precipitation":[-1,0.4],"is_day":null},
         "daily":{"time":[\(t),\(t + 86400)],"temperature_2m_max":[null],"sunrise":[0,null],"weather_code":[3]}}
        """))
        let f = try await server.reader.forecast(for: madrid, now: now)
        // Las filas sin ningún dato y sin hora se quedan fuera.
        #expect(f.hours.count == 2)
        #expect(f.hours[0] == HourForecast(time: at(12, 23, 0), temperature: 1.5))
        #expect(f.hours[1] == HourForecast(time: at(12, 23, 1), code: 61, rainProbability: 70, precipitation: 0.4))
        #expect(f.days == [DayForecast(date: at(12, 23, 0), code: 3)])
    }

    @Test(arguments: [(3, 29), (10, 25)]) func daysAroundClockChange(month: Int, day: Int) async throws {
        // El servicio pone los días con el desfase del momento de la petición, también pasado el cambio.
        let offset = month == 3 ? 3600 : 7200
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let times = (-1...1).map { delta in
            Int(utc.date(from: DateComponents(year: 2026, month: month, day: day + delta))!.timeIntervalSince1970) - offset
        }
        let server = FakeServer(.text("""
        {"utc_offset_seconds":\(offset),"daily":{"time":\(times),"weather_code":[0,1,2]}}
        """))
        let f = try await server.reader.forecast(for: madrid, now: now)
        #expect(f.days.map(\.date) == [at(month, day - 1, 0), at(month, day, 0), at(month, day + 1, 0)])
    }

    @Test(arguments: [
        (Reply(error: .timedOut), WeatherError.timeout),
        (Reply(error: .notConnectedToInternet), .offline),
        (Reply(error: .cannotFindHost), .offline),
        (Reply(status: 429, headers: ["Retry-After": "120"]), .rateLimited(retryAfter: 120)),
        (Reply(status: 429), .rateLimited(retryAfter: nil)),
        (Reply(status: 400, body: Data(#"{"error":true,"reason":"x"}"#.utf8)), .server(status: 400)),
        (Reply(status: 503), .server(status: 503)),
        (Reply.text("<html>"), .badResponse),
        (Reply.text("[]"), .badResponse),
        (Reply.text("{}"), .badResponse),
        (Reply.text(#"{"hourly":{"time":[]},"daily":{}}"#), .badResponse),
        (Reply(body: Data(repeating: 32, count: WeatherReader.maxBytes + 1)), .tooLarge),
        (Reply(headers: ["Content-Length": "900000"], body: Data("{}".utf8)), .tooLarge),
    ] as [(Reply, WeatherError)])
    func failures(reply: Reply, expected: WeatherError) async {
        let server = FakeServer(reply)
        await #expect(throws: expected) { try await server.reader.forecast(for: madrid, now: now) }
        #expect(expected.errorDescription?.hasSuffix(".") == true)
    }

    @Test func readAt() {
        let f = Forecast(place: madrid, fetchedAt: at(12, 23, 15, 5), hours: [], days: [])
        #expect(f.readAt(now: at(12, 23, 18), calendar: madridCalendar) == "Leído a las 15:05")
        #expect(f.readAt(now: at(12, 24, 1), calendar: madridCalendar) == "Leído ayer a las 15:05")
        #expect(f.readAt(now: at(12, 27, 1), calendar: madridCalendar) == "Leído el 23/12 a las 15:05")
        let early = Forecast(place: madrid, fetchedAt: at(12, 23, 1), hours: [], days: [])
        #expect(early.readAt(now: at(12, 23, 2), calendar: madridCalendar) == "Leído a la 1:00")
    }
}
