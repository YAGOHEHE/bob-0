import LocalAuthentication
import NimbusAI
import NimbusCore
import NimbusWeather
import SwiftUI
import UserNotifications

/// Lo que se abre encima de la app: los Ajustes y la entrada en Google.
enum PadPanel: Equatable {
    case home, thisPad, renewal, notices, noticesDenied, city, look, ai
    case connect, changeID, googleSteps, transfer
}

/// Ajustes del iPad: una portada con cinco bloques, y cada uno se abre.
struct PadSettingsView: View {
    @Bindable var model: AppModel
    var start: PadPanel
    var close: () -> Void
    var go: (Screen) -> Void
    var ask: () -> Void
    /// Por dónde se ha ido entrando.
    @State private var path: [PadPanel] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var page: PadPanel { path.last ?? start }

    var body: some View {
        ZStack {
            content(page)
                .id(page)
                .transition(.opacity)
        }
        .animation(.easeOut(duration: reduceMotion ? 0.15 : 0.22), value: page)
        // En un contenedor: suelta, la marca caería en cada botón y VoiceOver solo llegaría al último.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private func open(_ page: PadPanel) { path.append(page) }
    private func back() { if path.isEmpty { close() } else { path.removeLast() } }

    @ViewBuilder private func content(_ page: PadPanel) -> some View {
        switch page {
        case .home: PadHome(model: model, open: open, back: back, go: go, ask: ask)
        case .thisPad: ThisPad(model: model, open: open, back: back, go: go, ask: ask)
        case .renewal:
            PadTemplate(tone: .paper, title: "Cómo se renueva", titleSize: 70, primary: "Entendido", bar: PadBar(go: go, ask: ask), onPrimary: back) {
                PadSteps(steps: ["Enlaza el iPad con tu Mac una vez y déjalos en la misma wifi.",
                                 "El Mac lo renueva solo desde tres días antes, si lo activaste allí.",
                                 "O pulsa «Renovar Bob-0» en el Mac. No borres la app: perderías tus cosas."])
            }
        case .notices: NoticesPage(model: model, denied: { open(.noticesDenied) }, back: back, go: go, ask: ask)
        case .noticesDenied:
            PadTemplate(tone: .yellow, title: "No puedo\navisarte.", detail: "Tienes apagados los avisos de Bob-0 en los Ajustes del iPad.",
                        primary: "Abrir Ajustes", secondary: "Ahora no", bar: PadBar(go: go, ask: ask),
                        onPrimary: { model.openLocationSettings(); back() }, onSecondary: back) { EmptyView() }
        case .city: CityPage(model: model, back: back, go: go, ask: ask)
        case .look: LookPage(model: model, back: back, go: go, ask: ask)
        case .ai: AIPage(model: model.aiSettings, back: back, go: go, ask: ask)
        case .connect:
            PadConnectView(model: model, done: back, later: back, steps: { open(.googleSteps) }, transfer: { open(.transfer) },
                           changeID: { open(.changeID) })
        case .changeID:
            PadConnectView(model: model, changesID: true, done: back, later: back, steps: { open(.googleSteps) }, transfer: { open(.transfer) })
        case .googleSteps: PadGoogleSteps(model: model, done: back)
        case .transfer: PadTransferView(done: back)
        }
    }
}

// MARK: - Portada

private struct PadHome: View {
    @Bindable var model: AppModel
    var open: (PadPanel) -> Void
    var back: () -> Void
    var go: (Screen) -> Void
    var ask: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        PadPage(title: "Ajustes", titleSize: 108, wideTop: 204, back: back, go: go, ask: ask) { wide in
            VStack(spacing: 16) {
                if wide {
                    HStack(spacing: 16) { reading(height: 270); notices(height: 270).frame(maxWidth: 420) }
                    tiles(height: 188, art: 0.7)
                } else {
                    reading(height: 304)
                    notices(height: 176)
                    tiles(height: width == .compact ? 150 : 252, art: width == .compact ? 0.6 : 1)
                }
            }
        }
    }

    private func reading(height: CGFloat) -> some View {
        PadBlock(tone: .paper, minHeight: height, spacing: 8) {
            PadText(headline, 84, theme.titleWeight, lines: 1).accessibilityAddTraits(.isHeader)
            PadText(PadSettingsHooks.expiry.map { "Bob-0 \($0.validUntil().lowercasedFirst)." } ?? "Este iPad no dice cuándo caduca Bob-0.",
                    28, color: theme.paper2)
            Spacer(minLength: 4)
            PadRow {
                if model.connection == .connected {
                    PadButton(title: model.isRefreshing ? "Leyendo" : "Volver a leer", height: 78) { Task { await model.refresh() } }
                        .disabled(model.isRefreshing)
                } else {
                    PadButton(title: "Conectar Google", height: 78) { open(.connect) }
                }
                PadButton(title: "Este iPad", kind: .paper, height: 78, size: 25, width: 264, chevron: true) { open(.thisPad) }
            }
            .padding(.horizontal, -8)
        }
    }

    private var headline: String {
        if model.snapshot?.isSample == true { return "Ejemplo" }
        switch model.connection {
        case .notConnected: return "Sin Google"
        case .connecting: return "Conectando"
        case .needsReconnect: return "Me falta Google"
        case .connected: break
        }
        guard let read = model.snapshot?.statuses.values.compactMap(\.lastSuccess).max() else { return "Sin leer aún" }
        return "Leído " + TimeText(calendar: .autoupdatingCurrent).moment(read, now: model.environment.now())
    }

    private func notices(height: CGFloat) -> some View {
        PadBlock(tone: .yellow, minHeight: height) {
            HStack(alignment: .center, spacing: 16) {
                Button { open(.notices) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) {
                            PadText("Avisos", 66, theme.titleWeight, lines: 1)
                            Chevron(size: 40)
                        }
                        PadText(model.settings.padNotices ? quiet(model.settings) : "Apagados.", 25, lines: 2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                PadSwitch(title: "Avisos", isOn: model.settings.padNotices) { on in
                    Task { if await !PadSettingsHooks.setNotices(on) { open(.noticesDenied) } }
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func tiles(height: CGFloat, art: CGFloat = 1) -> some View {
        PadRow {
            Tile(tone: .veil, caption: "Ciudad", value: model.placeChoice.place?.name ?? "Sin elegir", height: height, artScale: art, ink: Theme.color.eye) {
                SkyTile()
            } action: { open(.city) }
            Tile(tone: .mint, caption: "Aspecto", value: model.settings.look.title, height: height, artScale: art) {
                ZStack(alignment: .topLeading) {
                    Circle().fill(Theme.light.ground[0]).frame(width: 84, height: 84).offset(x: 24, y: 26)
                    Circle().fill(Theme.color.ground[0]).frame(width: 88, height: 88).offset(x: 74, y: 24)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } action: { open(.look) }
            Tile(tone: .paper, caption: "Pienso con", value: model.aiSettings.config.provider.spec.name, height: height, artScale: art,
                 ink: theme.eye, fill: theme.body) {
                PersonaTile()
            } action: { open(.ai) }
        }
    }

    private func quiet(_ settings: AppSettings) -> String {
        guard settings.quietFrom != settings.quietTo else { return "Sin horas de silencio." }
        return "Callados de \(clock(settings.quietFrom)) a \(clock(settings.quietTo))."
    }
    private func clock(_ minutes: Int) -> String { "\(minutes / 60):\(String(format: "%02d", minutes % 60))" }
}

/// Uno de los tres bloques de abajo.
private struct Tile<Art: View>: View {
    var tone: Tone
    var caption: String
    var value: String
    var height: CGFloat
    /// En apaisado los bloques son más bajos y el dibujo se encoge.
    var artScale: CGFloat = 1
    var ink: Color?
    var fill: Color?
    @ViewBuilder var art: Art
    var action: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.isPadNarrow) private var isNarrow

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottomLeading) {
                if let fill { fill }
                // El cielo llena el bloque: no se encoge.
                art.scaleEffect(caption == "Ciudad" ? 1 : artScale, anchor: .topLeading)
                    // En una ventana estrecha el bloque es bajo y ancho: el dibujo va al lado de la letra.
                    .offset(x: isNarrow && caption != "Ciudad" ? 170 : 0, y: isNarrow && caption != "Ciudad" ? 4 : 0)
                VStack(alignment: .leading, spacing: 0) {
                    PadText(caption, 22, 560, lines: 1)
                    PadText(value, 46, theme.titleWeight, lines: 1)
                }
                .padding(.horizontal, 26).padding(.bottom, 22)
                Chevron().padding(22).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
            .frame(maxWidth: .infinity).frame(height: height)
            .foregroundStyle(ink ?? theme.paint(tone).ink)
            .background { if fill == nil { BlockBackground(tone: tone, radius: 36) } }
            .clipShape(RoundedRectangle(cornerRadius: theme.isLight ? 48 : 36, style: .circular))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(caption): \(value)")
        .accessibilityAddTraits(.isButton)
    }
}

private struct SkyTile: View {
    var body: some View {
        ZStack {
            if let url = Bundle.main.url(forResource: "claros-dia", withExtension: "webp"), let photo = UIImage(contentsOfFile: url.path) {
                Color.clear.overlay { Image(uiImage: photo).resizable().scaledToFill() }.clipped()
            }
            // Para que la letra se lea sobre una nube blanca.
            LinearGradient(colors: [Color(red: 0.08, green: 0.15, blue: 0.33).opacity(0.5), Color(red: 0.08, green: 0.15, blue: 0.33).opacity(0.68)],
                           startPoint: .top, endPoint: .bottom)
        }
        .accessibilityHidden(true)
    }
}

/// Los dos ojos en su cabeza casi negra.
private struct PersonaTile: View {
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            Circle().frame(width: 72, height: 72)
            Circle().frame(width: 72, height: 72).offset(y: -6)
        }
        .foregroundStyle(theme.eye)
        .padding(.leading, 26).padding(.top, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

extension AppSettings.Look {
    var title: String {
        switch self {
        case .automatic: "Automático"
        case .color: "Color"
        case .light: "Claro"
        }
    }
}

extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

// MARK: - Este iPad

private struct ThisPad: View {
    var model: AppModel
    var open: (PadPanel) -> Void
    var back: () -> Void
    var go: (Screen) -> Void
    var ask: () -> Void
    @State private var confirms = false
    @Environment(\.theme) private var theme

    var body: some View {
        PadPage(title: "Este iPad", back: back, go: go, ask: ask) { wide in
            PadBlock(tone: .paper, minHeight: wide ? 440 : 394, spacing: 0) {
                if let expiry = PadSettingsHooks.expiry {
                    PadText("Bob-0 vale hasta el", 28, color: theme.paper2)
                    PadText(String(expiry.validUntil().dropFirst("Vale hasta el ".count)), 100, theme.titleWeight, lines: 1).frame(height: 112)
                } else {
                    PadText("Bob-0 en este iPad", 28, color: theme.paper2)
                    PadText("Sin fecha", 100, theme.titleWeight, lines: 1).frame(height: 112)
                }
                PadText("Si lo activas en el Mac, se renueva sola desde tres días antes, en la misma wifi.", 26).padding(.top, 12)
                Spacer(minLength: 18)
                PadButton(title: "Cómo se renueva", kind: .paper) { open(.renewal) }.padding(.horizontal, -10)
            }
            PadBlock(tone: .pink, minHeight: wide ? 440 : 354, spacing: 18) {
                PadText(googleTitle, 66, theme.titleWeight, lines: wide ? 2 : 1).accessibilityAddTraits(.isHeader)
                // Con un fallo se dice el fallo: los dos no caben sin esconder «Desconectar».
                PadText(model.connectionError ?? googleDetail, 26)
                Spacer(minLength: 8)
                Group {
                    if wide { VStack(spacing: 12) { googleButtons } } else { PadRow { googleButtons } }
                }
                .padding(.horizontal, -10)
            }
        }
        // No `confirmationDialog`: en el iPad sale del borde de la vista, que aquí es toda la pantalla, y no se ve.
        .alert("¿Desconectar este iPad?", isPresented: $confirms) {
            Button("Desconectar y borrar", role: .destructive) {
                PadSettingsHooks.cameFromMac = false
                Task { await model.disconnect() }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se borra de este iPad lo leído, las tareas hechas, las reservas y los borradores. En tu cuenta de Google no se borra nada.")
        }
    }

    @ViewBuilder private var googleButtons: some View {
        if model.connection != .connected {
            PadButton(title: "Conectar Google", height: 76) { open(.connect) }
        }
        if canDisconnect {
            PadButton(title: "Desconectar este iPad", kind: .soft) { confirms = true }
        }
    }

    /// También sin conexión: si queda algo de una cuenta, así se puede empezar con otra.
    private var canDisconnect: Bool {
        model.connection != .notConnected || model.environment.workStore?.loadWork().owner != nil
    }

    private var googleTitle: String {
        switch model.connection {
        case .connected: "Conectado a Google"
        case .needsReconnect: "Me falta Google"
        case .connecting: "Conectando"
        case .notConnected: "Sin Google"
        }
    }

    private var googleDetail: String {
        switch model.connection {
        case .connected:
            "Si lo desconectas, borro de este iPad lo leído, tus tareas hechas, tus reservas y los borradores. El Mac se queda igual."
        case .needsReconnect: "El permiso ha caducado. Vuelve a conectar: no se pierde nada."
        case .connecting: "Da el permiso en la ventana de Google."
        case .notConnected: "Sin él no puedo leer tu correo, tu calendario ni tus clases."
        }
    }
}

// MARK: - Avisos

private struct NoticesPage: View {
    @Bindable var model: AppModel
    var denied: () -> Void
    var back: () -> Void
    var go: (Screen) -> Void
    var ask: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        PadPage(title: "Avisos", back: back, go: go, ask: ask) { wide in
            PadBlock(tone: .yellow, minHeight: wide ? 440 : 340, spacing: 20) {
                HStack {
                    PadText(model.settings.padNotices ? "Activados" : "Apagados", 66, theme.titleWeight, lines: 1)
                    Spacer()
                    PadSwitch(title: "Avisos", isOn: model.settings.padNotices) { on in
                        Task { if await !PadSettingsHooks.setNotices(on) { denied() } }
                    }
                }
                PadText("Antes de salir, el día de cada entrega y cuando te cabe una sesión.", 26)
                PadText("Sin asuntos de correo en la pantalla bloqueada.", 26)
                PadText("El correo nuevo no suena al momento: se ve al abrir Bob-0.", 26)
            }
            PadBlock(tone: .paper, minHeight: wide ? 440 : 340, spacing: 18) {
                HStack {
                    PadText("Silencio", 66, theme.titleWeight, lines: 1)
                    Spacer()
                    PadSwitch(title: "No avisar a ciertas horas", isOn: isQuiet) { on in
                        model.settings.quietFrom = on ? 22 * 60 + 30 : 0
                        model.settings.quietTo = on ? 7 * 60 + 30 : 0
                    }
                }
                if isQuiet {
                    hour("Desde", \.quietFrom)
                    hour("Hasta", \.quietTo)
                } else {
                    PadText("Aviso a cualquier hora.", 26)
                }
                Spacer(minLength: 8)
                if let until = model.settings.mutedUntil, until > Date() {
                    PadButton(title: "Quitar el silencio", kind: .paper) { model.mute(for: nil) }
                } else {
                    PadButton(title: "Callar 1 hora", kind: .paper) { model.mute(for: 60) }
                }
            }
        }
    }

    private var isQuiet: Bool { model.settings.quietFrom != model.settings.quietTo }

    private func hour(_ title: String, _ key: WritableKeyPath<AppSettings, Int>) -> some View {
        let date = Binding<Date>(
            get: { Calendar.current.date(bySettingHour: model.settings[keyPath: key] / 60, minute: model.settings[keyPath: key] % 60, second: 0, of: Date()) ?? Date() },
            set: { model.settings[keyPath: key] = Calendar.current.component(.hour, from: $0) * 60 + Calendar.current.component(.minute, from: $0) })
        return HStack {
            PadText(title, 30, 620).accessibilityHidden(true)
            Spacer(minLength: 8)
            DatePicker(title, selection: date, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .environment(\.locale, Locale(identifier: "es_ES"))
                // El bloque es papel claro también en Color.
                .environment(\.colorScheme, .light)
                // El de serie mide 34 de alto: así llega a 48, como lo demás que se toca.
                .scaleEffect(1.4, anchor: .trailing)
                // La letra de la app no crece con la del sistema; si creciera solo esta, las dos horas se pisaban.
                .dynamicTypeSize(.large)
        }
        .frame(minHeight: 56)
    }
}

// MARK: - Ciudad

private struct CityPage: View {
    var model: AppModel
    var back: () -> Void
    var go: (Screen) -> Void
    var ask: () -> Void
    @State private var search = CitySearch()
    @FocusState private var isTyping: Bool
    @Environment(\.theme) private var theme

    private var choice: PlaceChoice { model.placeChoice }
    private var isAutomatic: Bool { choice.mode == .automatic }

    var body: some View {
        PadPage(title: "Ciudad", back: back, go: go, ask: ask) { wide in
            PadBlock(tone: .paper, minHeight: wide ? 440 : 280, spacing: 14) {
                // Sin ciudad, nadie la ha elegido.
                if isAutomatic || choice.place != nil { PadText(isAutomatic ? "Según dónde estés" : "Elegida por ti", 28, color: theme.paper2) }
                PadText(model.isLocating ? "Buscando" : choice.place?.name ?? "Sin elegir", 84, theme.titleWeight, lines: 2)
                if let notice = choice.notice { PadText(notice, 24, 620) }
                PadText("Tu ubicación se envía a Apple y a Open-Meteo, redondeada a 1 km.", 22, color: theme.paper2)
                Spacer(minLength: 8)
                PadRow(spacing: 12) {
                    if isAutomatic {
                        PadButton(title: "Elegirla yo", kind: .paper) { Task { await model.stopUsingLocation() } }
                        if model.locationStatus == .denied || model.locationStatus == .servicesOff {
                            PadButton(title: "Abrir Ajustes") { model.openLocationSettings() }
                        } else {
                            PadButton(title: "Buscar otra vez") { Task { await model.useMyLocation() } }
                        }
                    } else {
                        PadButton(title: "Usar mi ubicación") { Task { await model.useMyLocation() } }
                    }
                }
                .padding(.horizontal, -10)
            }
            PadBlock(tone: .cream, minHeight: wide ? 440 : 280, spacing: 14) {
                PadText("Otra ciudad", 52, theme.titleWeight, lines: 1)
                PadRow(spacing: 12) {
                    TextField("", text: $search.query, prompt: Text("Nombre").foregroundStyle(theme.paint(.cream).ink2))
                        .font(.app(28)).submitLabel(.search).onSubmit(run).focused($isTyping)
                        .padding(.horizontal, 26).frame(height: 70)
                        .background(theme.ink.opacity(0.08), in: Capsule(style: .circular))
                        .accessibilityLabel("Buscar ciudad")
                    PadButton(title: "Buscar", height: 70, size: 25, width: 160, action: run).disabled(!search.canSearch)
                }
                if search.isSearching { PadText("Buscando ciudades…", 24) }
                if let why = search.problem { PadText(why, 24, 620) }
                if let found = search.found {
                    if found.isEmpty { PadText(CitySearch.nothing, 24) }
                    ForEach(found.prefix(5), id: \.self) { place in
                        PadButton(title: [place.name, place.detail].filter { !$0.isEmpty }.joined(separator: " · "), kind: .paper, height: 62, size: 23) {
                            search.clear()
                            Task { await model.chooseCity(place) }
                        }
                    }
                }
                Spacer(minLength: 0)
                PadText("Lo que escribas se envía a Open-Meteo.", 20, color: theme.paint(.cream).ink2)
                PadRow {
                    PadWebLink(title: WeatherCredit.places, url: WeatherCredit.placesURL, size: 17)
                    PadWebLink(title: WeatherCredit.source, url: WeatherCredit.url, size: 17)
                    PadWebLink(title: WeatherCredit.licence, url: WeatherCredit.licenceURL, size: 17)
                }
            }
            .id(PadField.block)
        }
        .onDisappear { search.cancel() }
        .onChange(of: search.result) { _, said in if let said { AccessibilityNotification.Announcement(said).post() } }
    }

    private func run() {
        // Sin teclado: tapaba las ciudades encontradas.
        isTyping = false
        search.run { try await model.searchCities($0) }
    }
}

// MARK: - Aspecto

private struct LookPage: View {
    @Bindable var model: AppModel
    var back: () -> Void
    var go: (Screen) -> Void
    var ask: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        PadPage(title: "Aspecto", back: back, go: go, ask: ask) { wide in
            PadBlock(tone: .mint, minHeight: 394, spacing: wide ? 11 : 16) {
                PadText(model.settings.look.title, 84, theme.titleWeight, lines: 1)
                PadText(model.settings.look == .automatic ? "Claro u oscuro, como esté el iPad."
                        : model.settings.look == .color ? "Verde y oscuro." : "Claro y suave.", 26)
                Spacer(minLength: 20)
                ForEach(AppSettings.Look.allCases, id: \.self) { look in
                    let current = model.settings.look == look
                    PadButton(title: look.title, kind: current ? .main : .soft, isCurrent: current) { model.settings.look = look }
                        .padding(.horizontal, -10)
                }
            }
        }
    }
}

// MARK: - IA

private struct AIPage: View {
    @Bindable var model: AISettingsModel
    var back: () -> Void
    var go: (Screen) -> Void
    var ask: () -> Void
    @State private var confirms = false
    @FocusState private var isTyping: Bool
    @Environment(\.theme) private var theme

    private var provider: AIProvider { model.config.provider }
    private var spec: AIProvider.Spec { model.config.spec(for: provider) }
    /// Sin código, iPadOS no cifra lo que se guarda en el llavero.
    @State private var hasPasscode = LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)

    var body: some View {
        PadPage(title: "Pienso con", titleSize: 76, back: back, go: go, ask: ask) { wide in
            VStack(spacing: 16) { who; key }
            VStack(spacing: 16) { sent; spent }
        }
        .alert("¿Quitar la clave de \(spec.name)?", isPresented: $confirms) {
            Button("Quitar", role: .destructive) { model.remove() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se borra de este iPad. En la web de \(spec.name) sigue activa hasta que la quites allí.")
        }
        .onChange(of: model.status) { _, status in
            if case .good(let text) = status { AccessibilityNotification.Announcement(text).post() }
            if case .bad(let text) = status { AccessibilityNotification.Announcement(text).post() }
        }
    }

    private var who: some View {
        PadBlock(tone: .paper, spacing: 14) {
            HStack(spacing: 12) {
                ForEach(AIProvider.allCases, id: \.self) { p in
                    PadButton(title: p.spec.name, kind: p == provider ? .main : .paper, height: 70, isCurrent: p == provider) { model.config.provider = p }
                }
            }
            .padding(.horizontal, -10)
            ForEach(spec.models) { m in
                let current = model.config.model(for: provider).id == m.id
                choice("\(m.id) · \(m.hint)", current) { model.config.setModel(m.id, for: provider) }
            }
            if provider == .minimax {
                PadText("Web donde creaste la clave", 22, color: theme.paper2)
                HStack(spacing: 12) {
                    ForEach(MiniMaxServer.allCases, id: \.self) { server in
                        let current = model.config.minimaxServer == server
                        PadButton(title: server == .china ? "\(server.domain) (China)" : server.domain, kind: current ? .main : .paper,
                                  height: 60, size: 21, isCurrent: current) { model.config.minimaxServer = server }
                    }
                }
                .padding(.horizontal, -10)
            }
        }
    }

    private var key: some View {
        PadBlock(tone: .cream, spacing: 14) {
            PadText("Clave", 44, theme.titleWeight)
            if let saved = model.savedKey {
                PadText("Guardada en el llavero: \(saved)", 24)
                HStack(spacing: 12) {
                    PadButton(title: "Comprobar", height: 62, size: 23) { Task { await model.check() } }.disabled(model.status == .checking)
                    PadButton(title: "Quitar", kind: .paper, height: 62, size: 23) { confirms = true }
                }
            }
            PadRow(spacing: 12) {
                SecureField("", text: $model.draft, prompt: Text(model.savedKey == nil ? "Pégala aquí" : "Otra clave").foregroundStyle(theme.paint(.cream).ink2))
                    .font(.app(24)).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .onSubmit(save).focused($isTyping)
                    .padding(.horizontal, 24).frame(height: 66)
                    .background(theme.ink.opacity(0.08), in: Capsule(style: .circular))
                    .accessibilityLabel("Clave de \(spec.name)")
                PadButton(title: "Guardar", height: 66, size: 23, width: 150, action: save)
                    .disabled(model.draft.isEmpty || model.status == .checking)
            }
            switch model.status {
            case .idle: EmptyView()
            case .checking: PadText("Comprobando", 22)
            case .good(let text), .bad(let text): PadText(text, 22, 620)
            }
            if !hasPasscode { PadText("Este iPad no tiene código de desbloqueo. Ponle uno: sin él, la clave no queda bien guardada.", 22, 620) }
            PadWebLink(title: "Conseguir una clave", url: spec.keyPage)
        }
        .id(PadField.block)
    }

    private func save() {
        isTyping = false
        Task { await model.save() }
    }

    private var sent: some View {
        PadBlock(tone: .mint, spacing: 10) {
            PadText("Qué se envía", 44, theme.titleWeight)
            ForEach(AIData.allCases, id: \.self) { data in
                let on = model.config.allowed(for: provider).contains(data)
                choice(label(data), on) { model.config.allow(data, !on, for: provider) }
            }
            PadText("Lo que marcas como hecho, los borradores y los envíos sin confirmar no se envían nunca.", 19)
            PadText(privacy, 19)
            PadWebLink(title: "Privacidad de \(spec.name)", url: spec.privacyPage)
        }
    }

    private var spent: some View {
        PadBlock(tone: .paper, spacing: 14) {
            PadText("Este mes, \(money(model.spentUSD)) USD", 36, theme.titleWeight, lines: 1)
            if model.usesPlan { PadText("Con la clave de tu plan es orientativo: cada pregunta gasta la cuota.", 20, color: theme.paper2) }
            HStack(spacing: 12) {
                PadText("Tope: \(Int(model.config.monthlyCapUSD)) USD", 26, 620)
                Spacer()
                PadButton(title: "−1", kind: .paper, height: 56, size: 26, width: 90) { model.config.monthlyCapUSD = max(0, model.config.monthlyCapUSD - 1) }
                    .accessibilityLabel("Bajar el tope")
                PadButton(title: "+1", kind: .paper, height: 56, size: 26, width: 90) { model.config.monthlyCapUSD = min(100, model.config.monthlyCapUSD + 1) }
                    .accessibilityLabel("Subir el tope")
            }
            if model.spentUSD >= model.config.monthlyCapUSD { PadText("Has llegado al tope: no hago más preguntas este mes.", 22, 620) }
        }
    }

    private func choice(_ title: String, _ isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.system(size: 28)).accessibilityHidden(true)
                PadText(title, 23, isOn ? 640 : 520)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func label(_ data: AIData) -> String {
        switch data {
        case .calendar: "Calendario"
        case .tasks: "Tareas de clase"
        case .courses: "Tus cursos"
        case .mail: "Correos: nombre, asunto y un fragmento"
        }
    }

    private var privacy: String {
        switch provider {
        case .claude: "Por defecto, Anthropic no entrena con lo que envías y lo borra a los 30 días, con excepciones."
        case .minimax where model.config.minimaxServer == .china:
            "Se envía a minimax.cn. Sus condiciones piden usarlo dentro de China continental, y su política dice que guarda los datos allí y que puede usarlos para mejorar o entrenar sus modelos."
        case .minimax: "Se envía a minimax.io. MiniMax puede usarlo para mejorar sus servicios. Lo guarda en Estados Unidos, sin plazo fijo de borrado."
        }
    }

    private func money(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "es_ES"))) }
}
