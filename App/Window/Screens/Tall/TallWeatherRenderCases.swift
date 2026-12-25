import AppKit
import NimbusCore
import NimbusWeather
import SwiftUI

/// Tiempo en vertical para `--render`: las fotos 30 a 33 y los casos sin foto. Todo inventado; miércoles 14 de enero.
@MainActor enum TallWeatherRenderCases {
    typealias F = RenderFixtures
    typealias R = TallRenderCases

    static func at(_ hour: Int, _ minute: Int = 0) -> Date { R.now.addingTimeInterval(Double(hour * 60 + minute - (13 * 60 + 5)) * 60) }

    static let place = WeatherPlace(name: "Madrid", region: "", country: "España", latitude: 40.4, longitude: -3.7, timeZone: "Europe/Madrid")

    /// El día de las fotos: 19° ahora, 21° por la tarde y lluvia de las 17:00 a las 20:00; de noche baja a 4° a las 7:00.
    /// `code`: el mismo cielo a todas horas. `shift`: grados de más o de menos.
    static func forecast(now: Date = R.now, code: Int? = nil, shift: Double = 0, rain: Range<Int> = 18..<21) -> Forecast {
        let midnight = F.calendar.startOfDay(for: now)
        let evening: [Int: Double] = [21: 10, 22: 10, 23: 9, 24: 8, 25: 8, 26: 7, 27: 7, 28: 6, 29: 6, 30: 5, 31: 4, 32: 5]
        let hours = (0..<120).map { h in
            let day = h % 24
            let t: Double = h >= 21 && h <= 32 ? evening[h] ?? 10 : day < 14 ? 19 : day < 17 ? 21 : 17
            // A las 21:30 de `31` ya no llueve: la lluvia acaba a las 21.
            let wet = rain.contains(h)
            let c = code ?? (wet ? 61 : 2)
            let falls = c >= 51
            return HourForecast(time: midnight.addingTimeInterval(Double(h) * 3600), temperature: t + shift, code: c,
                                rainProbability: falls ? 80 : 5, precipitation: falls ? 1 : 0, isDay: day > 8 && day < 19)
        }
        let days = [(21.0, 2), (18, 2), (20, 0), (22, 0), (19, 61)].enumerated().map { i, d in
            let date = F.calendar.date(byAdding: .day, value: i, to: midnight)!
            // El sol de las fotos: sale a las 8:37 (mañana, 8:36) y se pone a las 18:12.
            return DayForecast(date: date, high: d.0 + shift, low: 4 + shift, code: code ?? d.1,
                               sunrise: date.addingTimeInterval(Double(i == 0 ? 517 : 516) * 60), sunset: date.addingTimeInterval(1092 * 60))
        }
        return Forecast(place: place, fetchedAt: now, hours: hours, days: days)
    }

    static func model(now: Date = R.now, weather: WeatherState? = nil, events: [DayEvent]? = nil, sample: Bool = false,
                      status: StatusPill? = nil) -> WindowModel {
        let base = R.model(now: now)
        var plan = base.app.plan
        if let events { plan?.events = events }
        let app = AppModel(testing: Snapshot(generatedAt: now, isSample: sample), plan: plan, settings: base.app.settings, connection: .connected,
                           connectionError: nil, hasClientFile: true, isRefreshing: false,
                           weather: weather ?? WeatherState(place: place, forecast: forecast(now: now)), environment: base.app.environment)
        return WindowModel(testing: app, now: now, screen: .weather, status: status)
    }

    private static func events(long: Bool = false, many: Bool = false) -> [DayEvent] {
        func event(_ id: String, _ title: String, _ from: Int, _ to: Int) -> DayEvent { DayEvent(id: id, title: title, start: at(from), end: at(to)) }
        if many {
            return (0..<12).map { event("m\($0)", ["Laboratorio", "Tutoría", "Física", "Reunión con el grupo"][$0 % 4], 9 + $0, 10 + $0) }
        }
        return [event("f", long ? "Introducción a las ecuaciones diferenciales en derivadas parciales" : "Física", 15, 17),
                event("e", long ? "Entrenamiento del equipo de la facultad en el pabellón" : "Entrenamiento", 18, 19)]
    }

    static func all() -> [(name: String, view: AnyView)] {
        var cases: [(String, AnyView)] = []
        func add(_ name: String, _ model: WindowModel, size: CGSize = R.vertical, dark: Bool = true, preview: WeatherPreview = WeatherPreview()) {
            cases.append(("alto-tiempo-\(name)", AnyView(R.stage(model, size: size, dark: dark).environment(\.weatherPreview, preview))))
        }
        // Las cuatro fotos.
        add("30", model())
        add("31", model(now: at(21, 30)))
        add("32", model(now: at(17, 20)))
        add("33", model(), dark: false)

        add("noche-claro", model(now: at(21, 30)), dark: false)
        add("lluvia-claro", model(now: at(17, 20)), dark: false)
        add("arrastrado", model(), preview: WeatherPreview(minute: 16 * 60))
        add("a-la-noche", model(), preview: WeatherPreview(minute: 23 * 60))
        add("tras-medianoche", model(), preview: WeatherPreview(minute: 27 * 60))
        add("madrugada", model(now: at(0, 20)))
        add("amanecer", model(), preview: WeatherPreview(minute: 8 * 60 + 40))
        add("largos", model(events: events(long: true)))
        add("muchos", model(events: events(many: true)))
        add("sin-plan", model(events: []))
        add("frio", model(weather: WeatherState(place: place, forecast: forecast(code: 73, shift: -31))))
        add("niebla", model(weather: WeatherState(place: place, forecast: forecast(code: 45, shift: -9))))
        add("tormenta", model(weather: WeatherState(place: place, forecast: forecast(code: 95))))
        add("despejado", model(weather: WeatherState(place: place, forecast: forecast(code: 0, shift: 6))))
        var far = place
        far.name = "Santa María de la Alameda de la Sierra"
        var stale = forecast(now: at(9, 10))
        stale.place = far
        add("viejo", model(weather: WeatherState(place: far, forecast: stale, problem: .offline)))
        add("estado", model(status: StatusPill(text: "No he podido leer Classroom ni Gmail.", actionTitle: "Reintentar", action: .retry)))
        add("sin-sitio", model(weather: WeatherState()))
        add("leyendo", model(weather: WeatherState(place: place)))
        add("sin-datos", model(weather: WeatherState(place: place, problem: .offline)))
        add("panel", model(), preview: WeatherPreview(showsPanel: true))
        for (name, size) in [("mini", CGSize(width: 744, height: 1133)), ("13", CGSize(width: 1024, height: 1366))] {
            add(name, model(), size: size)
            add("\(name)-noche", model(now: at(21, 30)), size: size)
            add("\(name)-largos", model(events: events(long: true)), size: size)
        }
        return cases
    }
}
