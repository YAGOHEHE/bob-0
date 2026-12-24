import Foundation
import NimbusCore
import NimbusGoogle
import NimbusWeather
import Testing

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Madrid")!
    return c
}()
private func at(_ h: Int, _ m: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2027, month: 1, day: 12, hour: h, minute: m))! }
private let madrid = WeatherPlace(name: "Madrid", country: "España", latitude: 40.42, longitude: -3.7, timeZone: "Europe/Madrid")
private let lugo = WeatherPlace(name: "Lugo", country: "España", latitude: 43.01, longitude: -7.55, timeZone: "Europe/Madrid")

private struct Connected: AuthControlling {
    var hasClientFile: Bool { true }
    func importClientFile(_ url: URL) throws {}
    func state() async throws -> GoogleAuth.State { .connected }
    func connect() async throws -> Set<GoogleScope> { [] }
    func disconnect() async throws -> Bool { true }
}
private struct OneLesson: GoogleReading {
    func refresh(previous: Snapshot?, now: Date, calendar: Calendar) async -> Snapshot {
        Snapshot(generatedAt: now, events: [DayEvent(id: "f", title: "Física", start: at(15), end: at(16))],
                 statuses: [.calendar: SourceStatus(state: .ok, lastSuccess: now)])
    }
}
/// Llueve de 16 a 17.
private final class Rainy: WeatherReading, @unchecked Sendable {
    private let lock = NSLock()
    private var places: [String] = []
    var asked: [String] { lock.withLock { places } }
    func search(_ text: String) async throws -> [WeatherPlace] { [madrid, lugo] }
    func forecast(for place: WeatherPlace, now: Date) async throws -> Forecast {
        lock.withLock { places.append(place.name) }
        // La primera ciudad tarda más que la segunda.
        if place == madrid { try await Task.sleep(for: .milliseconds(150)) }
        let hours = (0..<24).map { i -> HourForecast in
            let wet = i == 17
            return HourForecast(time: at(0) + Double(i) * 3600, temperature: 10, code: wet ? 61 : 0, rainProbability: wet ? 90 : 0, precipitation: wet ? 1 : 0)
        }
        return Forecast(place: place, fetchedAt: now, hours: hours, days: [])
    }
}

@MainActor @Suite struct WeatherModelTests {
    private func model(_ reader: Rainy) -> AppModel {
        var env = AppEnvironment(auth: Connected(), reader: OneLesson())
        env.weatherReader = reader
        env.weatherStore = WeatherStore(directory: nil, reader: reader)
        env.now = { at(13) }
        env.calendar = { calendar }
        return AppModel(environment: env)
    }

    @Test func sinCiudadNoSePreguntaNada() async {
        let reader = Rainy(), model = model(reader)
        await model.startAndWait()
        #expect(reader.asked.isEmpty && model.weather.place == nil && model.eventWeather.isEmpty)
    }

    @Test func elegirCiudadLeeYCruzaLosEventos() async throws {
        let reader = Rainy(), model = model(reader)
        await model.startAndWait()
        let found = try await model.searchCities("Madrid")
        await model.chooseCity(found[0])
        #expect(model.eventWeather["f"]?.phrase == "Llueve al salir de Física")
        await model.tick()
        #expect(reader.asked == ["Madrid"])
        await model.chooseCity(nil)
        #expect(model.weather == WeatherState() && model.eventWeather.isEmpty)
    }

    @Test func cambiarDeprisaDejaLaUltima() async {
        let reader = Rainy(), model = model(reader)
        await model.startAndWait()
        async let first: Void = model.chooseCity(madrid)
        try? await Task.sleep(for: .milliseconds(50))
        async let second: Void = model.chooseCity(lugo)
        _ = await (first, second)
        #expect(model.weather.place == lugo && model.weather.forecast?.place == lugo)
        #expect(model.weather.problem == nil)
    }

    @Test func elEjemploNoLlevaTiempoDeVerdad() async {
        let reader = Rainy(), model = model(reader)
        await model.startAndWait()
        await model.chooseCity(madrid)
        model.showSample()
        #expect(model.eventWeather.isEmpty)
        model.hideSample()
        #expect(!model.eventWeather.isEmpty)
    }
}
