import NimbusCore
import NimbusWeather
import SwiftUI

/// Dónde: usar la ubicación del Mac o elegir ciudad. El permiso se pide solo desde su botón.
struct WeatherPanel: View {
    var model: WindowModel
    var search: CitySearch
    var maxHeight: CGFloat
    /// Se abre con el cursor en el buscador; si no, en el botón de la ubicación.
    var startsWriting = true
    var close: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.isRendering) private var isRendering
    @FocusState private var focused: Int?

    @Environment(\.isPad) private var isPad
    private var width: CGFloat { isPad ? 340 : 292 }
    /// En el iPad, nada de letra por debajo de 17 ni de botones por debajo de 44.
    private func type(_ size: CGFloat) -> CGFloat { isPad ? max(TallStage.smallestText, size) : size }
    private func touch(_ height: CGFloat) -> CGFloat { isPad ? max(TallStage.smallestTouch, height) : height }
    #if os(macOS)
    private static let device = "Mac", settings = "Abrir Ajustes del Sistema"
    #else
    private static let device = "iPad", settings = "Abrir Ajustes"
    #endif

    private var choice: PlaceChoice { model.app.placeChoice }
    private var automatic: Bool { choice.mode == .automatic }
    private var searching: Bool { automatic && model.app.isLocating }
    /// Encontrada y puesta. Tras cancelar la primera búsqueda no hay ninguna, y no se dice que se esté usando.
    private var isUsing: Bool { automatic && !searching && choice.problem == nil && choice.automatic != nil }
    private var blocked: Bool { automatic && (choice.problem == .denied || choice.problem == .servicesOff) }

    /// Lo que se le dice a la persona sobre su ubicación o la red.
    private var note: String? {
        if model.isWeatherSample { return "Con el ejemplo puesto no se busca ciudad ni se usa tu ubicación." }
        if automatic && !searching {
            if choice.problem == .denied { return "No tengo permiso para ver dónde estás. Elige una ciudad o cámbialo en Ajustes." }
            if choice.problem == .servicesOff { return "La ubicación está apagada en este \(Self.device). Elige una ciudad o enciéndela en Ajustes." }
            if let notice = choice.notice { return notice }
        }
        let weather = model.app.weather
        if weather.problem == .offline, let place = weather.place {
            let from = weather.forecast.map { " \($0.readAt(now: model.now, calendar: model.calendar))." } ?? ""
            return "Sin conexión. Se queda \(place.name).\(from)"
        }
        return nil
    }

    private var query: String { search.query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Mientras se escribe, las recientes que empiezan así.
    private var recents: [SavedPlace] {
        let typed = Self.plain(query)
        guard !typed.isEmpty else { return model.recentCities }
        return model.recentCities.filter { city in
            let name = Self.plain(city.name)
            return name.hasPrefix(typed) || name.split(separator: " ").contains { $0.hasPrefix(typed) }
        }
    }

    private static func plain(_ text: String) -> String { text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES")) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let note {
                Text(note).font(.app(type(16), 520)).lineSpacing(1).fixedSize(horizontal: false, vertical: true)
                    .padding(EdgeInsets(top: 6, leading: 14, bottom: 2, trailing: 12))
            }
            if model.isWeatherSample {
                Button("Quitar el ejemplo") { model.app.hideSample(); close() }.buttonStyle(.pill(.normal, height: 44, fills: true))
            } else {
                location
                field
                results
            }
        }
        .foregroundStyle(theme.paint(.paper).ink)
        .padding(10)
        .frame(width: width, alignment: .leading)
        .background(BlockBackground(tone: .paper, radius: 28))
        // Con más filas de las que caben, se desplaza la lista y no el panel.
        .frame(maxHeight: maxHeight, alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ubicación")
        .accessibilitySortPriority(9)
        .task {
            guard !isRendering else { return }
            focused = startsWriting && !blocked ? 1 : 0
        }
        .onEscape(perform: close)
        // Las flechas recorren el panel: el botón, el campo y las filas.
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            guard let current = focused else { return .ignored }
            let last = 1 + (search.found?.count ?? (search.isSearching || search.problem != nil ? 0 : recents.count + (search.canSearch ? 1 : 0)))
            focused = min(max(current + (press.key == .downArrow ? 1 : -1), 0), last)
            return .handled
        }
        .onChange(of: search.result) { _, result in if let result { AccessibilityNotification.Announcement(result).post() } }
        .onChange(of: model.app.locationNews) { _, news in if let news { AccessibilityNotification.Announcement(news).post() } }
    }

    // MARK: La ubicación

    @ViewBuilder private var location: some View {
        if blocked {
            Button(Self.settings) { model.openLocationSettings() }.buttonStyle(.pill(.normal, height: 44, fontSize: type(16), fills: true))
                .focused($focused, equals: 0)
        } else {
            Button {
                if searching { return }
                if isUsing {
                    Task { await model.stopUsingLocation() }
                } else {
                    Task {
                        await model.useMyLocation()
                        // Encontrada: el panel se quita. Si no, se queda diciendo por qué.
                        if model.app.placeChoice.problem == nil && model.app.placeChoice.automatic != nil && !model.app.isLocating { close() }
                    }
                }
            } label: {
                HStack(spacing: 11) {
                    LocationArrow().fill(theme.accentInk).frame(width: 16, height: 16)
                    Text(searching ? "Buscando dónde estás…" : isUsing ? "Usando tu ubicación" : "Usar mi ubicación")
                        .font(.app(17, 640))
                    Spacer(minLength: 0)
                    if isUsing { Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)) }
                }
                .foregroundStyle(theme.accentInk)
                .padding(.horizontal, 17)
                .frame(height: 46)
                .background(theme.accent, in: Capsule(style: .circular))
                .contentShape(Capsule(style: .circular))
            }
            .buttonStyle(.plain)
            .focusShape(Capsule(style: .circular))
            .focused($focused, equals: 0)
            .accessibilityAddTraits(isUsing ? .isSelected : [])
            .accessibilityHint(isUsing ? "Deja de usarla" : "")
            if searching {
                Button("Cancelar") { model.cancelLocating() }.buttonStyle(.pill(.veil, height: touch(38), fontSize: type(15), fills: true))
                    .environment(\.theme, plainVeil)
            }
        }
    }

    /// Un velo de la tinta del papel, para lo que va dentro del panel.
    private var line: Color { theme.paint(.paper).ink.opacity(0.08) }
    private var plainVeil: Theme {
        var t = theme
        t.veil = line
        t.over = theme.paint(.paper).ink
        return t
    }

    // MARK: Buscar

    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .semibold)).opacity(0.7).accessibilityHidden(true)
            // El texto de ayuda va aparte: el del sistema no sigue el color del papel.
            TextField("", text: Binding(get: { search.query }, set: { write($0) }))
                .textFieldStyle(.plain)
                .background(alignment: .leading) {
                    if search.query.isEmpty { Text("Buscar ciudad").font(.app(17, 520)).foregroundStyle(theme.paint(.paper).ink2).accessibilityHidden(true) }
                }
                .font(.app(17, 520))
                .focused($focused, equals: 1)
                .onSubmit(find)
                .accessibilityLabel("Buscar ciudad")
                .accessibilityHint("Pulsa Intro para buscar")
        }
        .padding(.horizontal, 15)
        .frame(height: touch(42))
        .background(line, in: Capsule(style: .circular))
        .overlay { if focused == 1 { Capsule(style: .circular).strokeBorder(theme.paint(.paper).ink, lineWidth: 2.5) } }
    }

    /// Lo encontrado era de otras letras: al cambiar el texto se quita.
    private func write(_ text: String) {
        guard text != search.query else { return }
        if search.found != nil || search.problem != nil || search.isSearching { search.clear() }
        search.query = text
    }

    private func find() { search.run { try await model.app.searchCities($0) } }

    private func hint(_ text: String) -> some View {
        Text(text).font(.app(type(15), 520)).foregroundStyle(theme.paint(.paper).ink2).fixedSize(horizontal: false, vertical: true)
            .padding(EdgeInsets(top: 2, leading: 12, bottom: 2, trailing: 12))
    }

    @ViewBuilder private var results: some View {
        if search.isSearching {
            hint("Buscando…")
        } else if let problem = search.problem {
            hint(problem)
        } else if let found = search.found {
            if found.isEmpty {
                hint(CitySearch.nothing)
            } else {
                list {
                    ForEach(Array(found.enumerated()), id: \.offset) { i, place in
                        row(i, name: place.name, detail: place.detail, temperature: nil) { choose(place) }
                    }
                }
                HStack(spacing: 4) {
                    Link(destination: WeatherCredit.placesURL) { Text(WeatherCredit.places).underline() }
                    Text("·").accessibilityHidden(true)
                    Link(destination: WeatherCredit.url) { Text(WeatherCredit.source).underline() }
                }
                .font(.app(type(12), 520))
                .buttonStyle(.plain)
                .foregroundStyle(theme.paint(.paper).ink2)
                .padding(.leading, 12)
            }
        } else {
            let cities = recents
            if !cities.isEmpty {
                let temperatures = cities.map { $0.temperature(at: model.now) }
                let hasGlyphs = temperatures.contains { $0?.sky != nil }
                list {
                    ForEach(Array(cities.enumerated()), id: \.offset) { i, city in
                        row(i, name: city.name, detail: "", temperature: temperatures[i], hasGlyphs: hasGlyphs) { choose(city.place) }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Últimas ciudades")
            }
            // Escribir no pregunta nada a internet: se busca con Intro o con este botón.
            if search.canSearch {
                Button(action: find) {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .semibold))
                        Text("Buscar «\(query)»").font(.app(type(16), 620)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(theme.paint(.paper).ink)
                    .padding(.leading, 15)
                    .padding(.trailing, 14)
                    .frame(height: touch(38))
                    .contentShape(Capsule(style: .circular))
                }
                .buttonStyle(RowStyle(line: line))
                .focusShape(Capsule(style: .circular))
                .focused($focused, equals: 2 + cities.count)
            }
        }
    }

    @ViewBuilder private func list(@ViewBuilder rows: () -> some View) -> some View {
        let content = VStack(spacing: 0, content: rows)
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }.scrollIndicators(.automatic)
        }
    }

    private func row(_ i: Int, name: String, detail: String, temperature: (degrees: Int, sky: Sky?)?, hasGlyphs: Bool = false, action: @escaping () -> Void) -> some View {
        let ink = theme.paint(.paper).ink
        return Button(action: action) {
            HStack(spacing: 12) {
                if let sky = temperature?.sky {
                    SkyGlyph(sky: sky, size: 24, cloud: theme.isLight ? WeatherInk(isDark: true, isLightLook: true).cloud : Color(.sRGB, red: 0.55, green: 0.54, blue: 0.53),
                             sun: WeatherInk(isDark: true, isLightLook: true).sun, water: WeatherInk(isDark: true, isLightLook: true).water)
                } else if hasGlyphs {
                    Color.clear.frame(width: 24, height: 24)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).font(.app(type(16), 520)).lineLimit(1)
                    if !detail.isEmpty { Text(detail).font(.app(type(12), 520)).foregroundStyle(theme.paint(.paper).ink2).lineLimit(1) }
                }
                Spacer(minLength: 0)
                if let t = temperature?.degrees { Text("\(t)°".replacingOccurrences(of: "-", with: "−")).font(.app(type(16), 640)).monospacedDigit() }
            }
            .foregroundStyle(ink)
            .padding(.leading, 12)
            .padding(.trailing, 14)
            .frame(height: detail.isEmpty ? touch(38) : isPad ? 56 : 44)
            .contentShape(Capsule(style: .circular))
        }
        .buttonStyle(RowStyle(line: line))
        .focusShape(Capsule(style: .circular))
        .focused($focused, equals: 2 + i)
        .accessibilityLabel([name, detail, temperature?.sky?.label.lowercased(), temperature.map { "\($0.degrees) \(abs($0.degrees) == 1 ? "grado" : "grados")" }]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
    }

    private func choose(_ place: WeatherPlace) {
        close()
        Task {
            await model.chooseCity(place)
            AccessibilityNotification.Announcement("\(place.name).").post()
        }
    }

    private struct RowStyle: ButtonStyle {
        var line: Color
        func makeBody(configuration: Configuration) -> some View { Row(line: line, configuration: configuration) }
        private struct Row: View {
            var line: Color
            var configuration: Configuration
            @State private var isHovering = false
            var body: some View {
                configuration.label
                    .background(isHovering || configuration.isPressed ? line : .clear, in: Capsule(style: .circular))
                    .onHover { isHovering = $0 }
            }
        }
    }
}
