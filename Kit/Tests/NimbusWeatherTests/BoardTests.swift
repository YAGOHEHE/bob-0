import Foundation
import NimbusCore
@testable import NimbusWeather
import Testing

private let boardPlace = SampleWeather.place
private var boardCalendar: Calendar { boardPlace.calendar }

private func at(_ h: Int, _ m: Int = 0, day: Int = 0) -> Date {
    boardCalendar.date(from: DateComponents(year: 2026, month: 10, day: 14 + day, hour: h, minute: m))!
}

/// Las filas de un día: `codes[i]` es el código de la fila de la hora i.
private func forecast(_ codes: [Int: Int], probability: Int = 90, rain: Double = 1, tomorrow: Int = 0, fetched: Date = at(13), skip: Set<Int> = []) -> Forecast {
    let hours = (0...24).filter { !skip.contains($0) }.map { h in
        let code = codes[h] ?? 0
        let wet = code >= 51
        return HourForecast(time: at(h), temperature: Double(10 + h), code: code, rainProbability: wet ? probability : 0, precipitation: wet ? rain : 0)
    }
    let days = [DayForecast(date: at(0), high: 21, code: 0), DayForecast(date: at(0, day: 1), high: 18, code: tomorrow)]
    return Forecast(place: boardPlace, fetchedAt: fetched, hours: hours, days: days)
}

private func event(_ title: String, _ from: Date, _ to: Date, busy: Bool = true, response: DayEvent.Response = .accepted) -> DayEvent {
    DayEvent(id: title, title: title, start: from, end: to, isBusy: busy, response: response)
}

private func today(_ f: Forecast, _ events: [DayEvent] = [], now: Date = at(13, 5)) -> WeatherToday {
    WeatherToday(forecast: f, events: events, now: now)
}

@Suite struct AstronomyTests {
    @Test func theSunOfMadridInOctober() throws {
        let times = try #require(Astronomy.sunTimes(latitude: 40.42, longitude: -3.70, dayStart: at(0)))
        #expect(abs(times.rise - (8 * 60 + 24)) <= 4)
        #expect(abs(times.set - (19 * 60 + 37)) <= 4)
        let noon = Astronomy.sunAltitude(latitude: 40.42, longitude: -3.70, date: at(14))
        #expect(abs(noon - 41) < 1.5)
        #expect(Astronomy.sunAltitude(latitude: 40.42, longitude: -3.70, date: at(2)) < -20)
    }

    @Test func thePolarNightHasNoSunrise() {
        let start = Date(timeIntervalSince1970: 1_797_724_800) // 21 de diciembre de 2026
        #expect(Astronomy.sunTimes(latitude: 78, longitude: 15, dayStart: start) == nil)
    }

    @Test(arguments: [
        (1_726_626_840.0, 0.5),   // llena, 18-9-2024 02:34 UTC
        (1_738_154_160.0, 0.0),   // nueva, 29-1-2025 12:36 UTC
        (1_712_600_460.0, 0.0),   // nueva, 8-4-2024 18:21 UTC (eclipse)
        (1_741_935_300.0, 0.5),   // llena, 14-3-2025 06:55 UTC
    ]) func knownMoons(time: Double, phase: Double) {
        let got = Astronomy.moonPhase(Date(timeIntervalSince1970: time))
        let off = abs(got - phase)
        #expect(min(off, 1 - off) < 0.035)
    }
}

@Suite struct WeatherPhraseTests {
    @Test func rainThatCatchesYouLeaving() {
        let t = today(forecast([18: 61, 19: 61]), [event("Física", at(15, 30), at(17))])
        #expect(t.phrase(at: t.now) == "Llueve al salir de Física")
    }

    @Test func rainOnTheWayThere() {
        let t = today(forecast([16: 61, 17: 61]), [event("Física", at(15, 30), at(17))])
        #expect(t.phrase(at: t.now) == "Llueve al ir a Física")
    }

    @Test func rainWithNoPlans() {
        let t = today(forecast([18: 61]))
        #expect(t.phrase(at: t.now) == "Llueve a las\u{a0}17:00")
        #expect(t.phrase(at: 17 * 60 + 10) == "Llueve hasta las\u{a0}18:00")
        #expect(t.phrase(at: 18 * 60 + 30) == "Ya no llueve")
    }

    @Test func unlikelyRainIsOnlyPossible() {
        let t = today(forecast([18: 61], probability: 55))
        #expect(t.phrase(at: t.now) == "Puede llover a las\u{a0}17:00")
    }

    @Test func aRainCodeWithoutWaterIsNotRain() {
        let t = today(forecast([18: 61], probability: 20, rain: 0))
        #expect(t.phrase(at: t.now) == "Hoy no llueve")
        #expect(t.sky(at: 17 * 60) == .cloudy)
    }

    @Test func duringAPlanWithRain() {
        let t = today(forecast([17: 61]), [event("Física", at(15, 30), at(17))])
        #expect(t.phrase(at: 16 * 60 + 30) == "Física con lluvia")
    }

    @Test func clearSkyUntilSunset() {
        let t = today(forecast([:]))
        #expect(t.phrase(at: t.now)?.hasPrefix("Sol hasta las") == true)
    }

    @Test func beforeSunriseItSaysWhenItComes() {
        #expect(today(forecast([:]), now: at(6, 30)).phrase(at: 6 * 60 + 30)?.hasPrefix("Amanece a las") == true)
    }

    @Test func theEveningTalksAboutTomorrow() {
        #expect(today(forecast([:], tomorrow: 61)).phrase(at: 22 * 60) == "Mañana llueve")
        #expect(today(forecast([:], tomorrow: 3)).phrase(at: 22 * 60) == "Mañana no llueve")
    }

    @Test func missingHoursSayNothing() {
        let t = today(forecast([:], skip: [17, 18]))
        #expect(t.phrase(at: t.now) == nil)
    }

    @Test func longTitlesAreCut() {
        let title = "Introducción a las ecuaciones diferenciales en derivadas parciales"
        let t = today(forecast([18: 61]), [event(title, at(15, 30), at(17))])
        let phrase = t.phrase(at: t.now) ?? ""
        #expect(phrase.hasPrefix("Llueve al salir de «Introducción…»"))
        #expect(phrase.count < 55)
    }

    @Test func rainThatStartsAndStopsDuringAPlanDoesNotWetTheWayOut() {
        // Llueve de 16:00 a 18:00 y se sale a las 22:00.
        let t = today(forecast([17: 61, 18: 61]), [event("Congreso", at(15, 30), at(22))])
        #expect(t.phrase(at: t.now) == "Llueve a las\u{a0}16:00")
    }

    @Test func rainThatStartsJustAfterClassWetsTheWayOut() {
        let t = today(forecast([18: 61]), [event("Física", at(15, 30), at(16, 50))])
        #expect(t.phrase(at: t.now) == "Llueve al salir de Física")
    }

    @Test func aVideoCallDoesNotGetWet() {
        var call = event("Tutoría", at(15, 30), at(17))
        call.location = "https://meet.example.com/abc"
        let t = today(forecast([18: 61]), [call])
        #expect(t.phrase(at: t.now) == "Llueve a las\u{a0}17:00")
        #expect(t.plans.map(\.title) == ["Tutoría"])
    }

    @Test func aRainyMorningIsNotForgotten() {
        let t = today(forecast([8: 61, 9: 61, 16: 3]))
        #expect(t.phrase(at: t.now) == "Hoy ya no llueve")
    }

    @Test func reservedTimeIsOnTheArcButNotInThePhrase() {
        let study = WeatherPlan(id: "r", title: "Informe", start: 16 * 60, end: 17 * 60, goesOut: false, isReserved: true)
        let t = WeatherToday(forecast: forecast([18: 61]), events: [event("Cena", at(21), at(22))], reserved: [study], now: at(13, 5))
        #expect(t.plans.map(\.id) == ["r", "Cena"])
        #expect(t.phrase(at: t.now) == "Llueve a las\u{a0}17:00")
    }

    @Test func onlyRealPlans() {
        let t = today(forecast([:]), [
            event("Libre", at(10), at(11), busy: false), event("No voy", at(12), at(13), response: .declined),
            event("Sí", at(16), at(17)), event("Ayer", at(10, day: -1), at(11, day: -1)),
        ])
        #expect(t.plans.map(\.title) == ["Sí"])
    }
}

@Suite struct WeatherBoardTests {
    @Test func theFourStates() {
        #expect(WeatherBoard.make(WeatherState(), events: [], now: at(13)) == .noPlace)
        #expect(WeatherBoard.make(WeatherState(place: boardPlace), events: [], now: at(13)) == .loading(boardPlace))
        guard case .failed(_, _, let retry) = WeatherBoard.make(WeatherState(place: boardPlace, problem: .offline), events: [], now: at(13)) else { return #expect(Bool(false)) }
        #expect(retry)
        guard case .ready(let ready) = WeatherBoard.make(WeatherState(place: boardPlace, forecast: forecast([:])), events: [], now: at(13, 5)) else { return #expect(Bool(false)) }
        #expect(ready.readAt == nil)
        #expect(ready.days.map(\.name) == ["jueves"])
    }

    @Test func anOldReadingSaysWhenItIsFrom() {
        let state = WeatherState(place: boardPlace, forecast: forecast([:], fetched: at(9, 10)), problem: .offline)
        guard case .ready(let ready) = WeatherBoard.make(state, events: [], now: at(13, 5)) else { return #expect(Bool(false)) }
        #expect(ready.readAt == "De las 9:10")
        guard case .failed(_, let message, _) = WeatherBoard.make(state, events: [], now: at(23)) else { return #expect(Bool(false)) }
        #expect(message.contains("Leído a las 9:10"))
    }

    @Test func nowAndLaterTemperatures() {
        let t = today(forecast([:]))
        #expect(t.temperature(at: t.now) == 23)
        #expect(t.temperature(at: 17 * 60 + 30) == 28)
    }

    @Test func theSampleRainsAfterPhysics() {
        let state = SampleWeather.state(now: at(13, 5))
        guard case .ready(let ready) = WeatherBoard.make(state, events: [event("Física", at(15, 30), at(17))], now: at(13, 5)) else { return #expect(Bool(false)) }
        #expect(ready.today.phrase(at: ready.today.now) == "Llueve al salir de Física")
        #expect(ready.days.count == 4)
    }
}

/// Los días raros: el del cambio de hora y los de los polos.
@Suite struct OddDayTests {
    private func day(_ place: WeatherPlace, _ y: Int, _ mo: Int, _ d: Int, code: Int = 0) -> (Forecast, Date) {
        let start = place.calendar.date(from: DateComponents(year: y, month: mo, day: d))!
        let hours = (0...25).map { HourForecast(time: start.addingTimeInterval(Double($0) * 3600), temperature: Double($0), code: code) }
        return (Forecast(place: place, fetchedAt: start, hours: hours, days: []), start)
    }

    @Test(arguments: [(3, 28), (10, 31)]) func theClockIsRightWhenTheHourChanges(month: Int, day d: Int) throws {
        let (f, _) = day(boardPlace, 2027, month, d)
        func on(_ h: Int, _ m: Int = 0) -> Date { boardCalendar.date(from: DateComponents(year: 2027, month: month, day: d, hour: h, minute: m))! }
        let t = WeatherToday(forecast: f, events: [event("Cálculo", on(9), on(10, 30))], now: on(13, 5))
        #expect(t.now == 13 * 60 + 5)
        #expect(t.plans.map(\.start) == [9 * 60])
        #expect(t.date(at: 13 * 60 + 5) == on(13, 5))
        // El sol más alto, entre la una y las tres del reloj.
        let top = try #require((0..<1440).max { t.altitude(at: Double($0)) < t.altitude(at: Double($1)) })
        #expect((12 * 60 + 30...14 * 60 + 45).contains(top))
        // Ninguna hora sin leer: la que se salta el reloj no deja un hueco.
        #expect((0..<24).allSatisfy { t.sky(at: $0 * 60) != nil })
        #expect(WeatherToday(forecast: f, events: [], now: on(1, 10)).phrase(at: 70) != nil)
    }

    @Test(arguments: [(6, true), (12, false)]) func whereTheSunNeitherRisesNorSets(month: Int, isDay: Bool) {
        let place = WeatherPlace(name: "Longyearbyen", latitude: 78.22, longitude: 15.65, timeZone: "Arctic/Longyearbyen")
        let (f, start) = day(place, 2026, month, 21)
        for hour in [3, 12, 22] {
            let t = WeatherToday(forecast: f, events: [], now: start.addingTimeInterval(Double(hour) * 3600))
            #expect(!t.hasSunTimes)
            #expect(t.isDay(at: Double(t.now)) == isDay)
            let phrase = t.phrase(at: t.now) ?? ""
            #expect(!phrase.contains("Amanece") && !phrase.contains("Sol hasta"))
        }
    }

    @Test func yesterdaysReadingSaysSo() {
        let state = WeatherState(place: boardPlace, forecast: forecast([:], fetched: at(22, 40, day: -1)), problem: .offline)
        guard case .ready(let ready) = WeatherBoard.make(state, events: [], now: at(1, 5)) else { return #expect(Bool(false)) }
        #expect(ready.readAt == "De ayer a las 22:40")
    }
}
