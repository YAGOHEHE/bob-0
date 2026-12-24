import Foundation
import NimbusCore
import NimbusWeather
import Testing

/// Lo que usa la app, sin `@testable`: si deja de ser público, no compila.
@Suite struct ScreenTests {
    struct Fixed: WeatherReading {
        func search(_ text: String) async throws -> [WeatherPlace] { [madrid] }
        func forecast(for place: WeatherPlace, now: Date) async throws -> Forecast { Forecast(place: place, fetchedAt: now, hours: [], days: []) }
    }
    let tokyo = WeatherPlace(name: "Tokio", region: "Tokio", country: "Japón", latitude: 35.69, longitude: 139.69, timeZone: "Asia/Tokyo")

    /// Tres días en la ciudad, desde el 23.
    func forecast(_ place: WeatherPlace, hours: [HourForecast] = []) -> Forecast {
        let days = (23...25).map { DayForecast(date: place.calendar.date(from: DateComponents(year: 2026, month: 12, day: $0))!, high: Double($0)) }
        return Forecast(place: place, fetchedAt: at(12, 23, 12), hours: hours, days: days)
    }

    @Test func appCanBuildEverythingItDraws() async throws {
        let state = WeatherState(place: madrid, forecast: forecast(madrid), problem: .offline)
        #expect(state.forecast?.days.count == 3)
        #expect(EventWeather(id: "a", sky: .rain, temperature: 9, phrase: "Llueve durante Física", note: "Llueve").sky == .rain)
        let store = WeatherStore(directory: nil, reader: Fixed())
        await store.choose(madrid)
        #expect(await store.refresh(now: at(12, 23, 12)).forecast?.place == madrid)
    }

    @Test func todayIsNotTheFirstRowAfterMidnight() {
        let f = forecast(madrid)
        #expect(f.today(now: at(12, 23, 23, 59))?.high == 23)
        #expect(f.today(now: at(12, 24, 0, 1))?.high == 24)
        #expect(f.comingDays(now: at(12, 24, 0, 1)).map(\.high) == [24, 25])
        #expect(f.today(now: at(12, 26, 0, 1)) == nil)
    }

    /// A las 18:00 de Madrid ya es el día siguiente en Tokio, y su día empieza a las 16:00 de Madrid.
    @Test func daysFollowTheCityNotTheMac() {
        let f = forecast(tokyo)
        #expect(f.today(now: at(12, 23, 18))?.high == 24)
        #expect(f.days[1].date == at(12, 23, 16))
        #expect(tokyo.calendar.component(.day, from: f.days[1].date) == 24)
        #expect(madridCalendar.component(.day, from: f.days[1].date) == 23)
    }

    /// Santiago de Chile cambia la hora a medianoche: el 6 de septiembre empieza a la 1:00.
    @Test func dayWithoutMidnight() throws {
        let santiago = WeatherPlace(name: "Santiago", latitude: -33.45, longitude: -70.67, timeZone: "America/Santiago")
        let noon = santiago.calendar.date(from: DateComponents(year: 2026, month: 9, day: 6, hour: 12))!
        let start = santiago.calendar.startOfDay(for: noon)
        #expect(santiago.calendar.component(.hour, from: start) == 1)
        let f = Forecast(place: santiago, fetchedAt: noon, hours: [], days: [DayForecast(date: start, high: 20)])
        #expect(f.today(now: noon)?.high == 20)
    }

    @Test func conditionsRightNow() {
        let rows = [HourForecast(time: at(12, 23, 12), temperature: 10, code: 61, isDay: true),
                    HourForecast(time: at(12, 23, 13), temperature: 14, code: 2, isDay: true),
                    HourForecast(time: at(12, 23, 14), temperature: 15, code: 63, isDay: true)]
        let f = forecast(madrid, hours: rows)
        // La lluvia de la fila de las 12 cayó de 11 a 12.
        #expect(f.conditions(at: at(12, 23, 11, 40)) == Conditions(sky: .rain, temperature: 10, isDay: true))
        #expect(f.conditions(at: at(12, 23, 12)) == Conditions(sky: .partlyCloudy, temperature: 10, isDay: true))
        #expect(f.conditions(at: at(12, 23, 12, 20)) == Conditions(sky: .partlyCloudy, temperature: 10, isDay: true))
        #expect(f.conditions(at: at(12, 23, 13, 40))?.sky == .rain)
        // Pasada la última fila ya no se sabe si llueve.
        #expect(f.conditions(at: at(12, 23, 14, 10)) == Conditions(sky: nil, temperature: 15, isDay: true))
        #expect(f.conditions(at: at(12, 23, 15, 1)) == nil)
        #expect(forecast(madrid).conditions(at: at(12, 23, 12)) == nil)
    }

    @Test func freshness() {
        let f = forecast(madrid)
        #expect(f.isFresh(now: at(12, 23, 18)))
        #expect(!f.isFresh(now: at(12, 23, 18, 1)))
        #expect(f.isFresh(now: at(12, 23, 11)))
        #expect(!f.isFresh(now: at(12, 23, 10, 59)))
    }

    @Test func placeDetail() {
        #expect(madrid.detail == "Comunidad de Madrid, España")
        #expect(tokyo.detail == "Japón")
        #expect(WeatherPlace(name: "X", latitude: 0, longitude: 0, timeZone: "UTC").detail == "")
    }

    /// Lo que pide https://open-meteo.com/en/licence: enlace junto a los datos, licencia y decir que hay cambios.
    @Test func credit() {
        #expect(WeatherCredit.text.contains("Open-Meteo.com"))
        #expect(WeatherCredit.url.absoluteString == "https://open-meteo.com/")
        #expect(WeatherCredit.licence == "CC BY 4.0")
        #expect(WeatherCredit.licenceURL.absoluteString == "https://creativecommons.org/licenses/by/4.0/")
        #expect(!WeatherCredit.changes.isEmpty)
        // Cada nombre, con su enlace: el de GeoNames no lleva a Open-Meteo.
        #expect(WeatherCredit.places.contains("GeoNames") && !WeatherCredit.places.contains("Open-Meteo"))
        #expect(WeatherCredit.placesURL.absoluteString == "https://www.geonames.org/")
        #expect(WeatherCredit.source == "Open-Meteo.com")
    }
}
