import Foundation
import NimbusCore
@testable import NimbusWeather
import Testing

/// Tres días de horas en Madrid, con la puesta a las 18:00 y el amanecer a las 8:30.
private func forecast(_ day: (Int) -> Date, wet: Set<Int> = [], missing: Set<Int> = [], sun: Bool = true) -> Forecast {
    let zero = day(0)
    var hours: [HourForecast] = []
    for h in -24...48 where !missing.contains(h) {
        let time: Date = zero.addingTimeInterval(Double(h) * 3600)
        let rains = wet.contains(h)
        // La más fría, a las 7 de mañana (la fila 31).
        let degrees = Double(4 + abs(h - 31))
        hours.append(HourForecast(time: time, temperature: degrees, code: rains ? 61 : 0, rainProbability: rains ? 90 : 0, precipitation: rains ? 1 : 0))
    }
    var days: [DayForecast] = []
    for n in -1...2 {
        let start: Date = day(n)
        let rise: Date? = sun ? madridCalendar.date(bySettingHour: 8, minute: 30, second: 0, of: start) : nil
        let set: Date? = sun ? madridCalendar.date(bySettingHour: 18, minute: 0, second: 0, of: start) : nil
        days.append(DayForecast(date: start, low: 1, code: 0, sunrise: rise, sunset: set))
    }
    return Forecast(place: madrid, fetchedAt: zero, hours: hours, days: days)
}
private func october(_ n: Int) -> Date { at(10, 14 + n, 0) }

private func weather(_ f: Forecast, _ now: Date) -> WeatherToday { WeatherToday(forecast: f, events: [], now: now) }

@Suite struct NightTests {
    @Test func deDiaEsLaNocheQueViene() throws {
        let t = weather(forecast(october), at(10, 14, 13))
        let n = try #require(t.night)
        #expect(n.start == 18 * 60 && n.end == 24 * 60 + 8 * 60 + 30)
        #expect(n.low == 4 && n.lowAt == 24 * 60 + 7 * 60)
        #expect(n.temperature(at: 24 * 60 + 7 * 60) == 4 && n.sky(at: 26 * 60) == .clear)
        #expect(n.phrase(at: 25 * 60) == "Amanece a las\u{a0}8:30")
        #expect(n.contains(n.start) && !n.contains(n.start - 1))
    }

    @Test func deMadrugadaEsLaQueEmpezoAyer() throws {
        let n = try #require(weather(forecast(october), at(10, 14, 2)).night)
        #expect(n.start == -6 * 60 && n.end == 8 * 60 + 30)
        #expect(n.temperature(at: -60) != nil && n.sky(at: -1) == .clear && n.lowAt != nil)
    }

    @Test func lluviaDeNoche() throws {
        // Las filas 26 y 27 cuentan la lluvia de la 1 a las 3 de mañana.
        let n = try #require(weather(forecast(october, wet: [26, 27]), at(10, 14, 21)).night)
        #expect(n.phrase(at: 24 * 60 + 10) == "Llueve a la\u{a0}1:00")
        #expect(n.phrase(at: 25 * 60 + 30) == "Llueve hasta las\u{a0}3:00")
        #expect(n.phrase(at: 28 * 60) == "Amanece a las\u{a0}8:30")
    }

    @Test func sinDatosNoSeInventa() throws {
        // Sin las horas de la noche, la mínima es la del día, sin hora, y no hay frase.
        let n = try #require(weather(forecast(october, missing: Set(24...48)), at(10, 14, 13)).night)
        #expect(n.low == 1 && n.lowAt == nil && n.temperature(at: 27 * 60) == nil && n.phrase(at: 27 * 60) == nil)
        let empty = weather(Forecast(place: madrid, fetchedAt: october(0), hours: [], days: []), at(10, 14, 13))
        // Sin previsión, el sol se calcula igual.
        #expect(empty.night?.low == nil && empty.night?.temperature(at: 22 * 60) == nil && empty.rainSpells.isEmpty)
    }

    @Test func elCambioDeHoraDeNoche() throws {
        func march(_ n: Int) -> Date { madridCalendar.date(byAdding: .day, value: n, to: at(3, 28, 0))! }
        let n = try #require(weather(forecast(march), at(3, 28, 20)).night)
        // Amanece a las 8:30 del reloj de mañana, y la hora que no existe no deja hueco.
        #expect(n.end == 24 * 60 + 8 * 60 + 30)
        #expect((24...32).allSatisfy { n.temperature(at: $0 * 60) != nil })
    }

    @Test func losTramosDeLluvia() {
        let t = weather(forecast(october, wet: [18, 19]), at(10, 14, 13))
        #expect(t.rainSpells.map { [$0.start, $0.end] } == [[17 * 60, 19 * 60]])
    }
}
