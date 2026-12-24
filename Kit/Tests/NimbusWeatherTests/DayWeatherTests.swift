import Foundation
import NimbusCore
import Testing
@testable import NimbusWeather

@Suite struct DayWeatherTests {
    /// Horas reales seguidas desde medianoche. `wet` son las filas (hora en que acaban, contadas desde medianoche) con lluvia.
    func forecast(_ month: Int = 12, _ day: Int = 23, wet: Set<Int> = [], code: Int = 61, probability: Int? = 80, amount: Double = 1, fetched: Date? = nil) -> Forecast {
        let midnight = at(month, day, 0)
        let hours = (0..<30).map { i in
            HourForecast(time: midnight + Double(i) * 3600, temperature: Double(i), code: wet.contains(i) ? code : 0,
                         rainProbability: wet.contains(i) ? probability : 0, precipitation: wet.contains(i) ? amount : 0, isDay: true)
        }
        return Forecast(place: madrid, fetchedAt: fetched ?? at(month, day, 7), hours: hours, days: [])
    }
    func event(_ title: String, _ start: Date, _ end: Date, allDay: Bool = false, busy: Bool = true,
               response: DayEvent.Response = .accepted, source: Source = .calendar) -> DayEvent {
        DayEvent(id: title, source: source, title: title, start: start, end: end, isAllDay: allDay, isBusy: busy, response: response)
    }
    func run(_ events: [DayEvent], _ f: Forecast, now: Date = at(12, 23, 8)) -> [EventWeather] {
        DayWeather.events(events, forecast: f, now: now, calendar: madridCalendar)
    }
    var physics: DayEvent { event("Física", at(12, 23, 12), at(12, 23, 14)) }
    var training: DayEvent { event("Entrenamiento", at(12, 23, 18), at(12, 23, 19, 30)) }

    @Test func goodWeatherSaysNothing() {
        let r = run([physics], forecast())
        #expect(r == [EventWeather(id: "Física", sky: .clear, temperature: 12, phrase: nil)])
    }

    @Test func rainOnTheWayOut() {
        // La fila de las 15 cubre de 14 a 15, justo al salir.
        let r = run([physics], forecast(wet: [15]))
        #expect(r.first?.phrase == "Llueve al salir de Física")
        #expect(r.first?.sky == .rain)
    }

    @Test func rainDuring() {
        #expect(run([training], forecast(wet: [19])).first?.phrase == "Llueve durante Entrenamiento")
        // Ya llovía al entrar: no es cosa de la salida.
        #expect(run([physics], forecast(wet: [13, 14, 15])).first?.phrase == "Llueve durante Física")
        // Empieza a mitad y sigue al salir: importa la salida.
        #expect(run([physics], forecast(wet: [14, 15])).first?.phrase == "Llueve al salir de Física")
    }

    @Test func rainOutsideTheEventSaysNothing() {
        // La fila de las 12 es de 11 a 12, y la de las 16 de 15 a 16.
        #expect(run([physics], forecast(wet: [12, 16])).first?.phrase == nil)
    }

    @Test func thresholds() {
        let cases: [(Int?, Double, Bool)] = [(50, 0.2, true), (49, 5, false), (90, 0.1, false), (nil, 0.2, true), (nil, 0.1, false)]
        for (probability, amount, expected) in cases {
            let phrase = run([physics], forecast(wet: [13], probability: probability, amount: amount)).first?.phrase
            #expect((phrase != nil) == expected, "\(String(describing: probability)) % y \(amount) mm")
        }
    }

    @Test func snowAndStorm() {
        #expect(run([physics], forecast(wet: [13], code: 73)).first?.phrase == "Nieva durante Física")
        #expect(run([physics], forecast(wet: [15], code: 95)).first?.phrase == "Hay tormenta al salir de Física")
    }

    @Test func allDayDeclinedPastAndTomorrowAreOut() {
        let events = [event("Fiesta", at(12, 23, 0), at(12, 24, 0), allDay: true),
                      event("No voy", at(12, 23, 12), at(12, 23, 13), response: .declined),
                      event("Ya pasó", at(12, 23, 6), at(12, 23, 7)),
                      event("Mañana", at(12, 24, 12), at(12, 24, 13))]
        #expect(run(events, forecast(wet: Set(0..<30))).isEmpty)
    }

    @Test func freeAndCourseraEventsHaveSkyButNoPhrase() {
        let events = [event("Libre", at(12, 23, 12), at(12, 23, 13), busy: false),
                      event("Plazo", at(12, 23, 12), at(12, 23, 13), source: .coursera)]
        let r = run(events, forecast(wet: [13]))
        #expect(r.map(\.sky) == [.rain, .rain])
        #expect(r.allSatisfy { $0.phrase == nil })
    }

    @Test func oneSpellIsToldOnce() {
        let a = event("A", at(12, 23, 9), at(12, 23, 10)), b = event("B", at(12, 23, 10), at(12, 23, 11))
        let c = event("C", at(12, 23, 17), at(12, 23, 18))
        #expect(run([c, b, a], forecast(wet: [10, 11, 12, 18])).map(\.phrase) == ["Llueve durante A", nil, "Llueve durante C"])
    }

    @Test func eventInProgressLooksFromNow() {
        // Llovió antes pero ya no: al salir a las 14 sí.
        let r = run([physics], forecast(wet: [13, 15], fetched: at(12, 23, 13)), now: at(12, 23, 13, 10))
        #expect(r.first?.phrase == "Llueve al salir de Física")
    }

    @Test func beyondTheForecastOrStaleSaysNothing() {
        let late = event("Cena", at(12, 23, 21), at(12, 23, 22))
        var short = forecast()
        short.hours = Array(short.hours.prefix(12))
        #expect(run([late], short).isEmpty)
        #expect(run([physics], forecast(wet: [13], fetched: at(12, 23, 1)), now: at(12, 23, 8)).isEmpty)
    }

    /// Octubre: las 2:00 pasan dos veces. Marzo: las 2:00 no existen. Con instantes reales no se corre ninguna hora.
    @Test(arguments: [(10, 25, 13), (3, 29, 11)]) func clockChange(month: Int, day: Int, rowAtNoon: Int) {
        let e = event("Física", at(month, day, 10), at(month, day, 12))
        // `rowAtNoon` es cuántas horas reales van de medianoche a las 12:00; la siguiente fila es la de la salida.
        let r = DayWeather.events([e], forecast: forecast(month, day, wet: [rowAtNoon + 1]), now: at(month, day, 8), calendar: madridCalendar)
        #expect(r.first?.phrase == "Llueve al salir de Física")
        #expect(r.first?.temperature == Double(rowAtNoon - 2))
        let dry = DayWeather.events([e], forecast: forecast(month, day, wet: [rowAtNoon + 2]), now: at(month, day, 8), calendar: madridCalendar)
        #expect(dry.first?.phrase == nil)
    }
}
