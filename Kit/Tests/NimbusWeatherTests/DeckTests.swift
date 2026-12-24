import Foundation
import NimbusCore
@testable import NimbusWeather
import Testing

private let now = SampleWeather.place.calendar.date(from: DateComponents(year: 2026, month: 10, day: 14, hour: 13, minute: 5))!
private func hour(_ h: Int, _ m: Int = 0) -> Date { SampleWeather.place.calendar.date(from: DateComponents(year: 2026, month: 10, day: 14, hour: h, minute: m))! }
private func track(_ state: WeatherState, _ events: [DayEvent] = []) -> Track<WeatherPiece> {
    WeatherDeck.track(state, events: events, now: now, calendar: SampleWeather.place.calendar) { _, t in
        WeatherDeck.Look(image: "cielo-\(Int(t.timeIntervalSince1970)).png", top: [0, 0, 0], bottom: [1, 1, 1])
    }
}
private func sky(_ p: WeatherPiece?) -> SkyPiece? { if case .sky(let s) = p { s } else { nil } }
private func said(_ p: WeatherPiece?) -> SayPiece? { if case .say(let s) = p { s } else { nil } }

@Suite struct WeatherDeckTests {
    @Test func unaEntradaPorHoraMientrasValga() throws {
        let t = track(SampleWeather.state(now: now), [DayEvent(id: "f", title: "Física", start: hour(15, 30), end: hour(17, 50))])
        // Las 6 h de validez, a la hora en punto y hacia abajo.
        #expect(t.until == hour(19))
        #expect(t.beats.map(\.from) == [now] + (14...18).map { hour($0) })
        let first = try #require(sky(t.value(at: now)))
        #expect(first.degrees == 19 && first.line == "Llueve al salir de Física" && first.place == "Madrid" && first.image != nil)
        // El tramo de ahora, con la foto del comienzo de su hora.
        #expect(first.image == "cielo-\(Int(hour(13).timeIntervalSince1970)).png")
        #expect(t.value(at: t.until) == nil)
    }

    @Test func laLineaCabeYNoLlevaEnlaces() throws {
        for title in ["Reunión del departamento de matemáticas aplicadas", "Clase https://zoom.example/j/1?pwd=X", "yo@example.com"] {
            let t = track(SampleWeather.state(now: now), [DayEvent(id: "f", title: title, start: hour(15, 30), end: hour(17, 50))])
            for beat in t.beats {
                let line = try #require(sky(beat.value)).line
                #expect(line.count <= 34 && !line.contains("@") && !line.contains("://"), "\(line)")
            }
        }
    }

    @Test func sinCiudadSinDatosYVieja() {
        #expect(said(track(WeatherState()).value(at: now)) == SayPiece(title: "Elige tu ciudad", detail: "Se elige en Tiempo."))
        #expect(said(track(WeatherState(place: SampleWeather.place)).value(at: now))?.title == "Leyendo el tiempo")
        #expect(said(track(WeatherState(place: SampleWeather.place, problem: .offline)).value(at: now)) == SayPiece(title: "Sin datos", detail: "No hay conexión para leer el tiempo."))
        var old = SampleWeather.state(now: now)
        old.forecast?.fetchedAt = now.addingTimeInterval(-7 * 3600)
        #expect(said(track(old).value(at: now))?.detail == "El tiempo de Madrid está sin actualizar.")
    }
}
