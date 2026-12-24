import NimbusWeather
import SwiftUI

/// El tiempo para `--render`. Todo inventado.
enum WeatherRenderCases {
    static let city = WeatherPlace(name: "Vilanova", region: "Celanova, Provincia de Ourense", country: "España", latitude: 42.17, longitude: -7.95, timeZone: "Europe/Madrid")
    static let other = WeatherPlace(name: "Vilanova", region: "Vimianzo, Provincia de La Coruña", country: "España", latitude: 43.04, longitude: -9.01, timeZone: "Europe/Madrid")

    static func state(problem: WeatherError? = nil, readAt: Date = RenderFixtures.at(12, 50), code: Int = 61) -> WeatherState {
        let hours = (0..<24).map { HourForecast(time: RenderFixtures.at($0), temperature: 11.6, code: code, rainProbability: 80, precipitation: 1, isDay: true) }
        let day = DayForecast(date: RenderFixtures.at(0), high: 13.4, low: -0.3, code: code)
        return WeatherState(place: city, forecast: Forecast(place: city, fetchedAt: readAt, hours: hours, days: [day]), problem: problem)
    }

    @MainActor static func all() -> [(name: String, view: AnyView)] {
        typealias F = RenderFixtures
        var cases: [(String, AnyView)] = []
        func line(_ name: String, _ s: WeatherState, both: Bool = false) {
            for dark in both ? [false, true] : [false] {
                let v = WeatherLine(weather: s, now: F.now, calendar: F.calendar).padding(20).frame(width: 380, alignment: .leading)
                    .background(Palette.surface).foregroundStyle(Palette.text)
                cases.append(("tiempo-\(name)\(dark ? "-oscuro" : "")", AnyView(v.renderAppearance(dark: dark))))
            }
        }
        line("lluvia", state(), both: true)
        line("sin-conexion", state(problem: .offline, readAt: F.at(9, 5)))
        line("viejo", state(problem: .offline, readAt: F.at(5)))
        line("recien-elegida", WeatherState(place: city))
        // Uno por imagen: al quitar una vista se corta su búsqueda.
        func settings(_ name: String, _ model: AppModel, search: @autoclosure @MainActor () -> CitySearch? = nil, whole: Bool = false) {
            for dark in [false, true] {
                // La entera, sin pestañas, para ver lo que queda bajo el borde de la ventana.
                let v = whole
                    ? AnyView(WeatherSettings(model: model, search: search() ?? CitySearch()).frame(width: SettingsView.size.width, height: 640))
                    : AnyView(SettingsView(model: model, tab: .weather, calendar: F.calendar, citySearch: search()))
                cases.append(("ajustes-tiempo-\(name)\(dark ? "-oscuro" : "")", AnyView(v.renderAppearance(dark: dark))))
            }
        }
        func automatic(found: Bool = true, named: Bool = true, problem: LocationError? = nil, manual: WeatherPlace? = nil) -> PlaceChoice {
            var choice = PlaceChoice(manual: manual)
            choice.useAutomatic()
            if found {
                choice.located(Coordinate(latitude: 40.07, longitude: -2.14)!,
                               name: named ? PlaceName(name: "Cuenca", region: "Castilla-La Mancha", country: "España") : nil,
                               macTimeZone: "Europe/Madrid", now: F.now)
            }
            if let problem { choice.failed(problem, now: F.now) }
            return choice
        }
        func model(_ choice: PlaceChoice, _ status: LocationStatus = .notAsked, locating: Bool = false, weather problem: WeatherError? = nil) -> AppModel {
            F.model(weather: WeatherState(place: choice.place, problem: problem), placeChoice: choice, locationStatus: status, isLocating: locating)
        }
        settings("sin-ciudad", F.model())
        settings("con-ciudad", F.model(weather: state()))
        settings("buscando", model(automatic(found: false), .searching, locating: true))
        settings("encontrada", model(automatic()))
        settings("sin-permiso", model(automatic(found: false, problem: .denied, manual: city), .denied))
        settings("apagada", model(automatic(problem: .servicesOff), .servicesOff))
        settings("sin-conexion", model(automatic(named: false), weather: .offline))
        settings("falta-permiso", model(automatic(found: false, problem: .notAsked)))
        settings("sin-respuesta", model(automatic(found: false, problem: .timeout)))
        settings("cancelada", model(automatic(found: false)))
        settings("resultados", F.model(weather: state()), search: CitySearch(query: "Vilanova", found: [city, other]), whole: true)
        settings("buscando-ciudad", F.model(), search: CitySearch(query: "Lugo", isSearching: true))
        settings("nada", F.model(), search: CitySearch(query: "zzxx", found: []))
        settings("busqueda-sin-conexion", F.model(), search: CitySearch(query: "Lugo", problem: CitySearch.message(for: WeatherError.offline)))
        return cases
    }
}
