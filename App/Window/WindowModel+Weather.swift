import Foundation
import NimbusCore
import NimbusWeather

// Lo que la pantalla del tiempo lee y pide. El sitio y la previsión son de `AppModel`; aquí se añade el ejemplo y las ciudades recientes.

extension SavedPlace {
    init(_ place: WeatherPlace) {
        self.init(name: place.name, region: place.region, country: place.country, latitude: place.latitude, longitude: place.longitude, timeZone: place.timeZone)
    }

    var place: WeatherPlace { WeatherPlace(name: name, region: region, country: country, latitude: latitude, longitude: longitude, timeZone: timeZone) }

    func isSame(as other: WeatherPlace) -> Bool { latitude == other.latitude && longitude == other.longitude && name == other.name }

    /// Los grados solo valen mientras la lectura sea reciente.
    func temperature(at now: Date) -> (degrees: Int, sky: Sky?)? {
        guard let temperature, let readAt, (-3600...Forecast.maximumAge).contains(now.timeIntervalSince(readAt)) else { return nil }
        return (Int(temperature.rounded()), sky.flatMap(Sky.init(rawValue:)))
    }
}

extension WindowModel {
    static let recentCitiesLimit = 6

    var isWeatherSample: Bool { app.snapshot?.isSample == true }
    /// Con el ejemplo puesto, el tiempo también es inventado: ni red ni el sitio de verdad.
    var weatherState: WeatherState { isWeatherSample ? SampleWeather.state(now: now) : app.weather }
    var weatherBoard: WeatherBoard { .make(weatherState, events: app.plan?.events ?? [], reserved: reservedToday, now: now) }

    /// Los ratos que se han reservado hoy para las tareas.
    private var reservedToday: [WeatherPlan] {
        (week.days.first(where: \.isToday)?.items ?? []).filter { $0.kind == .reserved }
            .map { WeatherPlan(id: $0.id, title: $0.title, start: $0.from, end: $0.to, goesOut: false, isReserved: true) }
    }

    /// Lo que se ve es de donde está el Mac. Con la búsqueda cancelada sigue a la vista la ciudad de antes, y no lo es.
    var isShowingMyLocation: Bool {
        guard !isWeatherSample, app.placeChoice.mode == .automatic, let mine = app.placeChoice.automatic else { return false }
        return weatherState.place == mine
    }

    /// Las elegidas antes, sin la que se está viendo.
    var recentCities: [SavedPlace] {
        let current = weatherState.place
        return app.settings.recentPlaces.filter { saved in current.map { !saved.isSame(as: $0) } ?? true }
    }

    func chooseCity(_ place: WeatherPlace) async {
        guard !isWeatherSample else { return }
        // La que se deja se queda en la lista, también si se eligió en Ajustes.
        if let previous = app.placeChoice.manual { rememberCity(previous) }
        rememberCity(place)
        await app.chooseCity(place)
        rememberWeather()
    }

    func useMyLocation() async {
        guard !isWeatherSample else { return }
        if let previous = app.placeChoice.manual { rememberCity(previous) }
        await app.useMyLocation()
    }

    func stopUsingLocation() async {
        guard !isWeatherSample else { return }
        await app.stopUsingLocation()
    }

    func cancelLocating() { app.cancelLocating() }
    func openLocationSettings() { app.openLocationSettings() }
    func retryWeather() async { await app.refreshWeather() }

    /// Apunta los grados de la ciudad que se está viendo, si es de las elegidas. No pide nada de las demás.
    func rememberWeather() {
        guard !isWeatherSample, let place = app.weather.place, let forecast = app.weather.forecast, forecast.place == place,
              let i = app.settings.recentPlaces.firstIndex(where: { $0.isSame(as: place) }),
              let conditions = forecast.conditions(at: now), let temperature = conditions.temperature else { return }
        var saved = app.settings.recentPlaces[i]
        saved.temperature = temperature
        saved.sky = conditions.sky?.rawValue
        saved.readAt = forecast.fetchedAt
        if app.settings.recentPlaces[i] != saved { app.settings.recentPlaces[i] = saved }
    }

    private func rememberCity(_ place: WeatherPlace) {
        var list = app.settings.recentPlaces
        let old = list.first { $0.isSame(as: place) }
        list.removeAll { $0.isSame(as: place) }
        list.insert(old ?? SavedPlace(place), at: 0)
        // Una de más para que, sin contar la que se ve, queden seis.
        app.settings.recentPlaces = Array(list.prefix(Self.recentCitiesLimit + 1))
    }
}
