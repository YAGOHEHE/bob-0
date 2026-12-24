import NimbusWeather
import SwiftUI

/// La pestaña «Tiempo»: usar la ubicación o elegir una ciudad.
struct WeatherSettings: View {
    let model: AppModel
    @State private var search: CitySearch

    init(model: AppModel, search: CitySearch) {
        self.model = model
        _search = State(initialValue: search)
    }

    private var choice: PlaceChoice { model.placeChoice }
    private var isAutomatic: Bool { choice.mode == .automatic }

    var body: some View {
        Form {
            Section {
                Toggle("Usar mi ubicación", isOn: Binding(
                    get: { isAutomatic },
                    set: { on in Task { if on { await model.useMyLocation() } else { await model.stopUsingLocation() } } }))
                    .accessibilityLabel("Usar mi ubicación")
                if isAutomatic { location }
            } footer: {
                note("Tu ubicación se envía a Apple (nombre de la ciudad) y a Open-Meteo (tiempo), redondeada a 1 km más o menos.")
            }
            Section("Ciudad") {
                city
                LabeledContent(choice.place == nil ? "Buscar ciudad" : "Cambiar de ciudad") {
                    HStack {
                        TextField("Ciudad", text: $search.query, prompt: Text("Nombre")).labelsHidden().frame(width: 180).onSubmit(run)
                        Button("Buscar", action: run).disabled(!search.canSearch)
                    }
                }
                if search.isSearching {
                    LabeledContent {
                        Button("Cancelar") { search.cancel() }.accessibilityLabel("Cancelar la búsqueda de ciudades")
                    } label: {
                        busy("Buscando ciudades…")
                    }
                }
                if let why = search.problem { problem(why) }
                if let found = search.found {
                    if found.isEmpty { Text(CitySearch.nothing).foregroundStyle(Palette.secondary) }
                    ForEach(found, id: \.self) { place in
                        LabeledContent {
                            Button("Elegir") { choose(place) }.accessibilityLabel(["Elegir \(place.name)", place.detail].filter { !$0.isEmpty }.joined(separator: ", "))
                        } label: {
                            name(of: place)
                        }
                    }
                }
            }
            Section {
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    note("Al buscar, lo que escribas se envía a Open-Meteo.")
                    HStack(spacing: 4) {
                        Link(WeatherCredit.places, destination: WeatherCredit.placesURL)
                        Text("·").accessibilityHidden(true)
                        Link(WeatherCredit.source, destination: WeatherCredit.url)
                        Text("·").accessibilityHidden(true)
                        Link(WeatherCredit.licence, destination: WeatherCredit.licenceURL)
                    }
                    .foregroundStyle(Palette.link)
                }
            }
        }
        .formStyle(.grouped)
        .onDisappear { search.cancel() }
        // VoiceOver no se entera solo de que ha cambiado el resultado.
        .onChange(of: search.result) { _, said in announce(said) }
        .onChange(of: model.locationNews) { _, said in announce(said) }
    }

    private func announce(_ text: String?) {
        if let text { AccessibilityNotification.Announcement(text).post() }
    }

    /// Cómo va la ubicación automática.
    @ViewBuilder private var location: some View {
        if model.isLocating {
            LabeledContent {
                Button("Cancelar") { model.cancelLocating() }.accessibilityLabel("Cancelar la búsqueda de tu ubicación")
            } label: {
                busy("Buscando tu ubicación…")
            }
        } else if model.locationStatus == .denied || choice.problem == .denied {
            blocked(.denied)
        } else if model.locationStatus == .servicesOff || choice.problem == .servicesOff {
            blocked(.servicesOff)
        } else if choice.problem == .notAsked {
            problem(choice.notice ?? "")
            LabeledContent("Permiso") { Button("Dar permiso") { locate() } }
        } else if let notice = choice.notice {
            problem(notice)
            LabeledContent("Ubicación") { Button("Reintentar") { locate() } }
        } else if let place = choice.automatic {
            LabeledContent {
                // Sin conexión no hay tiempo ni, a veces, nombre.
                if model.weather.problem == .offline { Button("Reintentar") { locate() } }
                else { Text("Encontrada").foregroundStyle(Palette.secondary) }
            } label: {
                name(of: place)
            }
            weatherProblem
        } else {
            LabeledContent("Aún sin tu ubicación") { Button("Buscar otra vez") { locate() } }
        }
    }

    /// Sin permiso o con la localización apagada: se arregla en Ajustes del Sistema.
    @ViewBuilder private func blocked(_ why: LocationError) -> some View {
        // La frase de «sigo con…» solo si ya consta el fallo.
        problem((choice.problem == why ? choice.notice : why.errorDescription) ?? "")
        LabeledContent("Localización") {
            HStack {
                Button("Reintentar") { locate() }
                Button("Abrir Ajustes del Sistema") { model.openLocationSettings() }
            }
        }
    }

    /// La ciudad elegida a mano. En automática solo sale mientras no haya otra.
    @ViewBuilder private var city: some View {
        if let place = choice.place, !isAutomatic || choice.automatic == nil {
            LabeledContent {
                if !isAutomatic {
                    HStack {
                        if model.weather.problem == .offline { Button("Reintentar") { Task { await model.refreshWeather() } } }
                        Button("Quitar") { choose(nil) }
                    }
                }
            } label: {
                name(of: place)
            }
            weatherProblem
        }
    }

    @ViewBuilder private var weatherProblem: some View {
        if let why = model.weather.problem?.errorDescription { problem(why) }
    }

    @ViewBuilder private func name(of place: WeatherPlace) -> some View {
        Text(place.name)
        if !place.detail.isEmpty { Text(place.detail) }
    }

    private func busy(_ text: String) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small).accessibilityHidden(true)
            Text(text)
        }
    }

    private func problem(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(Palette.warning)
    }

    private func note(_ text: String) -> some View {
        Text(text).foregroundStyle(Palette.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func locate() { Task { await model.useMyLocation() } }

    private func run() { search.run { try await model.searchCities($0) } }

    private func choose(_ place: WeatherPlace?) {
        search.clear()
        Task { await model.chooseCity(place) }
    }
}
