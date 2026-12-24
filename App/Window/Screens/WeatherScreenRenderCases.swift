import NimbusCore
import NimbusWeather
import SwiftUI

/// La pantalla del tiempo para `--render`. Todo inventado. Nombres: `tiempo-pantalla-<tamaño>-<color|claro>-<estado>`.
enum WeatherScreenRenderCases {
    static var calendar: Calendar { SampleWeather.place.calendar }

    static func at(_ h: Int, _ m: Int = 0, day: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: 14 + day, hour: h, minute: m))!
    }

    static let now = at(13, 5)

    /// El día del prototipo: Madrid, nubes y claros y lluvia por la tarde. `code` fuerza un clima todo el día.
    static func state(code: Int? = nil, temperatureShift: Double = 0, problem: WeatherError? = nil, readAt: Date = now) -> WeatherState {
        let temps: [Double] = [12, 12, 11, 11, 11, 10, 10, 10, 11, 12, 14, 16, 18, 19, 20, 21, 20, 18, 16, 15, 14, 14, 13, 12, 12]
        let codes = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 2, 2, 2, 2, 3, 61, 63, 61, 3, 3, 2, 0]
        let hours = temps.indices.map { i in
            let c = code ?? codes[i]
            let wet = c >= 51 && c != 45
            return HourForecast(time: at(i), temperature: temps[i] + temperatureShift, code: c, rainProbability: wet ? 85 : 10, precipitation: wet ? 1.4 : 0)
        }
        let days = [(21.0, code ?? 61), (18, 2), (20, 0), (22, 0), (19, 61)].enumerated().map { i, d in
            DayForecast(date: at(0, day: i), high: d.0 + temperatureShift, code: d.1)
        }
        let place = SampleWeather.place
        return WeatherState(place: place, forecast: Forecast(place: place, fetchedAt: readAt, hours: hours, days: days), problem: problem)
    }

    static func events(long: Bool = false) -> [DayEvent] {
        func event(_ id: String, _ title: String, _ from: Date, _ to: Date) -> DayEvent { DayEvent(id: id, title: title, start: from, end: to) }
        return [
            event("c", "Cálculo", at(9), at(10, 30)),
            event("f", long ? "Introducción a las ecuaciones diferenciales en derivadas parciales" : "Física", at(15, 30), at(17)),
            event("e", long ? "Entrenamiento del equipo de la facultad en el pabellón" : "Entrenamiento", at(18), at(19, 30)),
        ]
    }

    @MainActor static func model(_ weather: WeatherState, events: [DayEvent] = events(), placeChoice: PlaceChoice? = nil, locationStatus: LocationStatus = .notAsked,
                      locating: Bool = false, recents: [SavedPlace] = [], sample: Bool = false, status: StatusPill? = nil, reserved: [WeekItem] = [], now: Date = now) -> WindowModel {
        var settings = AppSettings()
        settings.recentPlaces = recents
        let plan = DayPlan(day: at(0), headline: "", detail: "", events: events)
        let app = AppModel(testing: Snapshot(generatedAt: now, isSample: sample), plan: plan, settings: settings, connection: .connected,
                           connectionError: nil, hasClientFile: true, isRefreshing: false, weather: weather, placeChoice: placeChoice,
                           locationStatus: locationStatus, isLocating: locating)
        let today = WeekDay(date: at(0), number: 1, short: "", long: "", isToday: true, items: reserved)
        return WindowModel(testing: app, now: now, screen: .weather, week: WeekBoard(days: [today]), status: status)
    }

    static func reserved() -> [WeekItem] {
        [WeekItem(id: "r", kind: .reserved, title: "Problemas de Álgebra", short: "Problemas", tone: .paper, from: 20 * 60 + 15, to: 21 * 60, phrase: "")]
    }

    static func manyEvents() -> [DayEvent] {
        (0..<12).map { i in
            DayEvent(id: "m\(i)", title: ["Laboratorio", "Tutoría", "Física", "Reunión con el grupo"][i % 4], start: at(9 + i), end: at(9 + i, 45))
        }
    }

    static func recents() -> [SavedPlace] {
        func city(_ name: String, _ lat: Double, _ lon: Double, _ t: Double?, _ sky: Sky) -> SavedPlace {
            SavedPlace(name: name, latitude: lat, longitude: lon, timeZone: "Europe/Madrid", temperature: t, sky: t == nil ? nil : sky.rawValue,
                       readAt: t == nil ? nil : at(12, 30))
        }
        return [city("Sevilla", 37.39, -5.99, 25, .clear), city("A Coruña", 43.37, -8.4, 16, .cloudy), city("Bilbao", 43.26, -2.93, 14, .rain),
                city("Valencia", 39.47, -0.38, 19, .storm), city("Lleida", 41.62, 0.62, 9, .fog), city("Vielha", 42.7, 0.8, nil, .snow)]
    }

    @MainActor static func view(_ model: WindowModel, width: CGFloat, height: CGFloat, dark: Bool, preview: WeatherPreview = WeatherPreview()) -> AnyView {
        AnyView(StageView(model: model)
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .environment(\.isRendering, true)
            .environment(\.weatherPreview, preview)
            .renderAppearance(dark: dark))
    }

    static let sizes: [(String, CGFloat, CGFloat)] = [("pequena", 420, 600), ("mediana", 760, 600), ("grande", 1240, 780)]

    @MainActor static func all() -> [(name: String, view: AnyView)] {
        var cases: [(String, AnyView)] = []
        func add(_ state: String, _ make: @escaping () -> WindowModel, sizes: [(String, CGFloat, CGFloat)] = sizes, looks: [Bool] = [true, false],
                 preview: WeatherPreview = WeatherPreview()) {
            for (size, width, height) in sizes {
                for dark in looks {
                    cases.append(("tiempo-pantalla-\(size)-\(dark ? "color" : "claro")-\(state)",
                                  view(make(), width: width, height: height, dark: dark, preview: preview)))
                }
            }
        }
        let low: [(String, CGFloat, CGFloat)] = [("minima", 400, 520)]
        let medium: [(String, CGFloat, CGFloat)] = [("mediana", 760, 600)]

        add("normal", { model(state()) }, sizes: sizes + low)
        add("despejado", { model(state(code: 0, temperatureShift: 6)) })
        add("lluvia", { model(state(code: 63, temperatureShift: -5)) })
        add("niebla", { model(state(code: 45, temperatureShift: -10)) }, sizes: sizes)
        add("nieve", { model(state(code: 73, temperatureShift: -22)) }, sizes: sizes)
        add("tormenta", { model(state(code: 95)) }, sizes: medium)
        add("nublado", { model(state(code: 3)) }, sizes: medium)
        add("noche", { model(state()) }, sizes: sizes, preview: WeatherPreview(minute: 22 * 60 + 10))
        add("atardecer", { model(state(code: 2)) }, sizes: medium, preview: WeatherPreview(minute: 19 * 60 + 25))
        add("amanecer", { model(state(code: 0, readAt: at(6, 20)), now: at(6, 30)) }, sizes: sizes, looks: [true])
        add("largos", { model(state(), events: events(long: true)) }, sizes: sizes + low)
        add("viejo", { model(state(problem: .offline, readAt: at(9, 10))) }, sizes: medium)
        add("con-estado", { model(state(), status: StatusPill(text: "No he podido leer Classroom ni Gmail.", actionTitle: "Reintentar", action: .retry)) },
            sizes: sizes + low)
        add("ejemplo", { model(WeatherState(), sample: true, status: StatusPill(text: "Ejemplo", actionTitle: "Quitar", action: .leaveSample)) }, sizes: sizes)
        add("sin-sitio", { model(WeatherState()) }, sizes: sizes + low)
        add("leyendo", { model(WeatherState(place: SampleWeather.place)) }, sizes: medium)
        add("sin-datos", { model(WeatherState(place: SampleWeather.place, problem: .offline)) }, sizes: sizes + low)
        add("reservado", { model(state(), reserved: reserved()) }, sizes: medium + low)
        add("muchos", { model(state(), events: manyEvents()) }, sizes: medium + low)
        add("frio", { model(state(code: 73, temperatureShift: -31)) }, sizes: medium + low)
        add("madrugada", { model(state(code: 2, readAt: at(0, 5)), now: at(0, 20)) }, sizes: medium + low)
        add("falla", { model(WeatherState(place: SampleWeather.place, problem: .server(status: 503))) }, sizes: medium + low)
        add("sin-plan", { model(state(), events: []) }, sizes: medium)

        let panel = WeatherPreview(showsPanel: true)
        func automatic(found: Bool = true, problem: LocationError? = nil) -> PlaceChoice {
            var choice = PlaceChoice(manual: SampleWeather.place)
            choice.useAutomatic()
            if found {
                choice.located(Coordinate(latitude: 40.07, longitude: -2.14)!, name: PlaceName(name: "Cuenca", region: "Castilla-La Mancha", country: "España"),
                               macTimeZone: "Europe/Madrid", now: now)
            }
            if let problem { choice.failed(problem, now: now) }
            return choice
        }
        add("panel", { model(state(), recents: recents()) }, sizes: sizes + low, preview: panel)
        add("panel-buscando", { model(state(), placeChoice: automatic(found: false), locationStatus: .searching, locating: true, recents: recents()) },
            sizes: medium, preview: panel)
        add("panel-encontrada", { model(state(), placeChoice: automatic(), recents: recents()) }, sizes: medium, preview: panel)
        add("panel-sin-permiso", { model(state(), placeChoice: automatic(found: false, problem: .denied), locationStatus: .denied, recents: recents()) },
            sizes: sizes + low, preview: panel)
        add("panel-apagada", { model(state(), placeChoice: automatic(problem: .servicesOff), locationStatus: .servicesOff) }, sizes: medium, preview: panel)
        add("panel-sin-conexion", { model(state(problem: .offline, readAt: at(12, 50)), recents: recents()) }, sizes: medium, preview: panel)
        add("panel-sin-sitio", { model(WeatherState()) }, sizes: medium, preview: panel)
        add("panel-ejemplo", { model(WeatherState(), sample: true) }, sizes: medium, preview: panel)
        let found = [WeatherPlace(name: "Vilanova", region: "Celanova, Provincia de Ourense", country: "España", latitude: 42.17, longitude: -7.95, timeZone: "Europe/Madrid"),
                     WeatherPlace(name: "Vilanova i la Geltrú", region: "Cataluña", country: "España", latitude: 41.22, longitude: 1.72, timeZone: "Europe/Madrid")]
        add("panel-resultados", { model(state(), recents: recents()) }, sizes: medium,
            preview: WeatherPreview(showsPanel: true, search: CitySearch(query: "Vilanova", found: found)))
        add("panel-muchos", { model(state()) }, sizes: low,
            preview: WeatherPreview(showsPanel: true, search: CitySearch(query: "Vila", found: Array(repeating: found, count: 5).flatMap { $0 })))
        add("panel-buscando-ciudad", { model(state()) }, sizes: medium,
            preview: WeatherPreview(showsPanel: true, search: CitySearch(query: "Lugo", isSearching: true)))
        add("panel-nada", { model(state()) }, sizes: medium, preview: WeatherPreview(showsPanel: true, search: CitySearch(query: "zzxx", found: [])))

        // Para medir el contraste: cada clima a doce horas, con letras y sin ellas.
        for (name, code) in [("despejado", 0), ("claros", 2), ("nublado", 3), ("lluvia", 63), ("tormenta", 95), ("niebla", 45), ("nieve", 73)] {
            for minute in [515, 570, 645, 700, 785, 900, 990, 1050, 1090, 1165, 1200, 1330] {
                for (suffix, hidden) in [("con", false), ("sin", true)] {
                    let p = WeatherPreview(minute: minute, hidesInk: hidden)
                    cases.append((String(format: "contraste-%@-%04d-%@", name, minute, suffix), view(model(state(code: code)), width: 760, height: 600, dark: true, preview: p)))
                }
            }
        }
        return cases
    }
}
