import NimbusCore
import SwiftUI
import UniformTypeIdentifiers

enum SettingsTab: Hashable, CaseIterable { case general, notices, accounts, courses, weather, ai }

/// Ajustes con controles de Mac. Todo cambio va a `model.settings` o a un método de AppModel.
struct SettingsView: View {
    @Bindable var model: AppModel
    var calendar: Calendar
    @State private var tab: SettingsTab
    @State private var selection: Course.ID?
    private let citySearch: CitySearch

    static let size = CGSize(width: 520, height: 540)

    /// Lo que se avisa antes de quitar un curso.
    static func lost(isPlan: Bool) -> String {
        isPlan ? "Se pierde el plan entero, con sus pasos y el avance apuntado. No se puede deshacer." : "Se pierde el avance apuntado."
    }

    /// `citySearch` solo se pasa para dibujar estados concretos.
    init(model: AppModel, tab: SettingsTab = .general, calendar: Calendar = .current, selectedCourse: Course.ID? = nil, citySearch: CitySearch? = nil) {
        self.model = model; self.calendar = calendar; self.citySearch = citySearch ?? CitySearch()
        _tab = State(initialValue: tab)
        _selection = State(initialValue: selectedCourse ?? model.courseToFill)
    }

    var body: some View {
        #if os(iOS)
        // El iPad tiene sus propios Ajustes: de estos solo usa los cursos. «Cuentas» habla del Mac y manda a retirar el permiso.
        CourseSettings(model: model, calendar: calendar, selection: $selection)
        #else
        TabView(selection: $tab) {
            GeneralSettings(model: model)
                .tabItem { Label("General", systemImage: "gearshape") }.tag(SettingsTab.general)
            NoticeSettings(model: model, calendar: calendar)
                .tabItem { Label("Avisos", systemImage: "bell") }.tag(SettingsTab.notices)
            AccountSettings(model: model, calendar: calendar)
                .tabItem { Label("Cuentas", systemImage: "person.crop.circle") }.tag(SettingsTab.accounts)
            CourseSettings(model: model, calendar: calendar, selection: $selection)
                .tabItem { Label("Cursos", systemImage: "book") }.tag(SettingsTab.courses)
            WeatherSettings(model: model, search: citySearch)
                .tabItem { Label("Tiempo", systemImage: "cloud.sun") }.tag(SettingsTab.weather)
            AISettingsView(model: model.aiSettings)
                .tabItem { Label("IA", systemImage: "text.bubble") }.tag(SettingsTab.ai)
        }
        .padding(.top, 8)
        .frame(width: Self.size.width, height: Self.size.height)
        #endif
    }
}

private struct GeneralSettings: View {
    @Bindable var model: AppModel
    #if os(macOS)
    static let device = "Mac"
    #else
    static let device = "iPad"
    #endif
    var body: some View {
        Form {
            Section {
                TextField("Tu nombre", text: $model.settings.userName, prompt: Text("Sin nombre")).accessibilityLabel("Tu nombre")
                TextField("Nombre del personaje", text: $model.settings.agentName, prompt: Text(AppName.text)).accessibilityLabel("Nombre del personaje")
            } footer: {
                Text("Si dejas tu nombre en blanco, saluda sin él.").foregroundStyle(Palette.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                Picker("Aspecto", selection: $model.settings.look) {
                    Text("Automático").tag(AppSettings.Look.automatic)
                    Text("Color").tag(AppSettings.Look.color)
                    Text("Claro").tag(AppSettings.Look.light)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("Automático sigue a tu \(Self.device): Color en oscuro y Claro en claro.").foregroundStyle(Palette.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            #if os(macOS)
            Section {
                Toggle("Abrir al iniciar sesión", isOn: $model.settings.launchAtLogin).accessibilityLabel("Abrir al iniciar sesión")
            }
            MascotSettings(model: model)
            #endif
        }
        .formStyle(.grouped)
    }
}

private struct MascotSettings: View {
    @Bindable var model: AppModel
    var body: some View {
        Section {
            Toggle("\(AppName.text) en el escritorio", isOn: $model.settings.mascot).accessibilityLabel("\(AppName.spoken) en el escritorio")
            if model.settings.mascot {
                Picker("Con una ventana delante", selection: $model.settings.mascotFront) {
                    Text("Se asoma por arriba").tag(MascotFront.peek)
                    Text("Siempre encima").tag(MascotFront.above)
                    Text("Se queda detrás").tag(MascotFront.behind)
                }
            }
        } header: {
            Text("En el escritorio")
        } footer: {
            if model.settings.mascot {
                Text("Se arrastra a donde quieras. Si la ventana llega hasta arriba no hay sitio para asomarse y se queda detrás.")
                    .foregroundStyle(Palette.secondary).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

extension AppSettings {
    /// Si hay algo que salga por la muesca y, por tanto, que elegir por dónde.
    var picksOutlet: Bool { notchNotices || greetsOnReturn }
}

private struct NoticeSettings: View {
    @Bindable var model: AppModel
    var calendar: Calendar

    private var quiet: Binding<Bool> {
        Binding(get: { model.settings.quietFrom != model.settings.quietTo },
                set: { on in
                    var s = model.settings
                    if on { s.quietFrom = AppSettings().quietFrom; s.quietTo = AppSettings().quietTo }
                    else { s.quietTo = s.quietFrom }
                    model.settings = s
                })
    }

    /// El ajuste son minutos desde medianoche; el control pide una fecha.
    private func time(_ key: WritableKeyPath<AppSettings, Int>) -> Binding<Date> {
        // Un día sin cambio de hora, para que todas las horas existan.
        let base = calendar.date(from: DateComponents(year: 2001, month: 1, day: 15))!
        return Binding(get: { calendar.date(byAdding: .minute, value: model.settings[keyPath: key], to: base)! },
                       set: { model.settings[keyPath: key] = calendar.component(.hour, from: $0) * 60 + calendar.component(.minute, from: $0) })
    }

    var body: some View {
        Form {
            Section("Saludo") {
                Toggle("Saludar cuando vuelves", isOn: $model.settings.greetsOnReturn).accessibilityLabel("Saludar cuando vuelves")
                Stepper(value: $model.settings.greetingHours, in: 1...24, step: 1) {
                    LabeledContent("Tras estar fuera", value: hoursText(model.settings.greetingHours))
                }
                .disabled(!model.settings.greetsOnReturn)
                .accessibilityValue(hoursText(model.settings.greetingHours))
            }
            #if os(macOS)
            Section {
                Toggle("Avisos en la muesca", isOn: $model.settings.notchNotices).accessibilityLabel("Avisos en la muesca")
                // El saludo sale por el mismo sitio: se elige también con los avisos apagados.
                if model.settings.picksOutlet {
                    Picker("Salen en", selection: $model.settings.noticeOutlet) {
                        Text("Atoll").tag(NoticeOutlet.atoll)
                        Text("La muesca, sin Atoll").tag(NoticeOutlet.own)
                    }
                    LabeledContent("Prueba") {
                        Button("Enseñar uno de prueba") { model.tryNotice() }.disabled(model.isTryingNotice)
                    }
                }
            } footer: {
                if model.settings.picksOutlet {
                    // Atoll se abre, se cierra o dice que no sin que nada lo anuncie: se vuelve a mirar.
                    TimelineView(.periodic(from: .now, by: 2)) { _ in
                        Text(outletNote).foregroundStyle(Palette.secondary).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            #endif
            Section("Horas de silencio") {
                Toggle("No avisar a ciertas horas", isOn: quiet).accessibilityLabel("No avisar a ciertas horas")
                if quiet.wrappedValue {
                    DatePicker("Desde", selection: time(\.quietFrom), displayedComponents: .hourAndMinute)
                    DatePicker("Hasta", selection: time(\.quietTo), displayedComponents: .hourAndMinute)
                }
                if let until = model.settings.mutedUntil {
                    // Se repinta cada minuto para que no siga diciendo «en silencio» cuando ya ha pasado.
                    TimelineView(.everyMinute) { context in
                        if until > context.date {
                            LabeledContent("En silencio hasta \(TimeText(calendar: calendar).until(until, now: context.date))") {
                                Button("Quitar") { model.settings.mutedUntil = nil }
                            }
                        } else { muteButton }
                    }
                } else { muteButton }
            }
        }
        .formStyle(.grouped)
        .environment(\.calendar, calendar)
        .environment(\.timeZone, calendar.timeZone)
        .environment(\.locale, Locale(identifier: "es_ES"))
    }

    #if os(macOS)
    private var outletNote: String {
        if model.settings.noticeOutlet == .own { return "En una pantalla sin muesca salen pegados arriba, en el centro." }
        switch model.atollStatus {
        case .ready: return "Los ojos salen a la izquierda, encima de la portada si suena algo. Mientras se ve un aviso, Atoll guarda su texto en este Mac sin cifrar; el asunto de los correos no se le da. Con una app a pantalla completa salen sin él, porque puede estar escondido."
        case .closed:
            let meanwhile = model.settings.mascot ? "los dice \(AppName.text) desde el escritorio o, si no está a la vista, la muesca" : "salen sin él"
            return "Atoll no está abierto. Mientras tanto \(meanwhile)."
        case .blocked: return "Atoll no deja avisar a \(AppName.text): actívalo en los ajustes de Atoll, en el apartado de extensiones, donde sale como \(Bundle.main.bundleIdentifier ?? "local.nimbus.app"). Después pulsa «Enseñar uno de prueba»; mientras tanto salen sin él."
        }
    }
    #endif

    private var muteButton: some View {
        LabeledContent("Ahora mismo") { Button("Silenciar 1 hora") { model.mute(for: 60) } }
    }

    private func hoursText(_ h: Double) -> String {
        h == 1 ? "1 hora" : "\(h.formatted(.number.locale(Locale(identifier: "es_ES")))) horas"
    }
}

private struct AccountSettings: View {
    let model: AppModel
    var calendar: Calendar
    @State private var choosingFile = false
    @State private var fileError: String?
    @State private var confirmsErase = false

    private var isSample: Bool { model.snapshot?.isSample == true }
    private var warnsAboutIPad: Bool {
        #if os(macOS)
        model.settings.pad.sentAt != nil
        #else
        false
        #endif
    }

    var body: some View {
        Form {
            if isSample {
                Section {
                    LabeledContent {
                        Button("Quitar ejemplo") { model.hideSample() }
                    } label: {
                        HStack { SampleBadge(); Text("Estás viendo datos inventados.") }
                    }
                }
            }
            Section("Google") {
                LabeledContent("Archivo de credenciales") {
                    HStack {
                        if model.hasClientFile { Text("Guardado").foregroundStyle(Palette.secondary) }
                        Button(model.hasClientFile ? "Cambiar…" : "Elegir archivo…") { choosingFile = true }
                    }
                }
                if !model.hasClientFile {
                    Text("Es un archivo que descargas de tu proyecto de Google. La guía explica cómo crearlo, paso a paso.")
                        .font(.callout).foregroundStyle(Palette.secondary)
                }
                LabeledContent("Guía") { Button("Cómo conseguirlo") { model.openGuide() } }
                if let fileError { problem(fileError) }
                LabeledContent("Cuenta") { account }
                if let error = model.connectionError {
                    problem(error)
                    if error.contains("myaccount.google.com/permissions") {
                        Button("Abrir permisos de Google") { model.perform(.openURL(AppModel.permissionsURL)) }
                    }
                }
            }
            #if os(macOS)
            IPadSection(model: model, calendar: calendar)
            #endif
            if !isSample && model.connection != .notConnected {
                Section {
                    ForEach([Source.calendar, .classroom, .gmail], id: \.self) { source in
                        LabeledContent(source.displayName) {
                            Text(status(of: source)).foregroundStyle(Palette.secondary).multilineTextAlignment(.trailing)
                        }
                    }
                    LabeledContent("Coursera") { Text("Sus fechas llegan por Calendar").foregroundStyle(Palette.secondary) }
                } header: {
                    Text("Qué se lee")
                }
            }
            Section {
                LabeledContent("Datos") {
                    Button("Desconectar y borrar datos…", role: .destructive) { confirmsErase = true }
                        .disabled(model.connection == .notConnected && !model.connectionIsUnknown && (model.snapshot == nil || isSample))
                }
            } footer: {
                Text("Retira el permiso en Google y borra del Mac el acceso, lo leído y lo que has decidido en la ventana: tareas hechas, reservas y borradores. Se quedan tus ajustes, tus cursos, la ciudad del tiempo, el archivo de credenciales y la clave de la IA.")
                    .foregroundStyle(Palette.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            // Con sandbox, el archivo elegido solo se puede leer entre estas dos llamadas.
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do { try model.importClientFile(url); fileError = nil }
            catch { fileError = (error as? LocalizedError)?.errorDescription ?? "No he podido leer ese archivo." }
        }
        #if os(macOS)
        // Con las cosas en un iPad, desconectar lo desconecta también: se dice antes.
        .sheet(isPresented: Binding(get: { confirmsErase && model.settings.pad.sentAt != nil }, set: { confirmsErase = $0 })) {
            DisconnectWarning(disconnect: { confirmsErase = false; Task { await model.disconnect() } }, cancel: { confirmsErase = false })
        }
        #endif
        .confirmationDialog("¿Desconectar Google y borrar lo leído?", isPresented: Binding(get: { confirmsErase && !warnsAboutIPad }, set: { confirmsErase = $0 })) {
            Button("Desconectar y borrar", role: .destructive) { Task { await model.disconnect() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("En tu cuenta de Google no se borra nada.")
        }
    }

    @ViewBuilder private var account: some View {
        HStack {
            switch model.connection {
            case .notConnected where model.connectionIsUnknown:
                Text(model.connectionError == nil ? "Comprobando" : "No se sabe").foregroundStyle(Palette.secondary)
            case .notConnected:
                Text("Sin conectar").foregroundStyle(Palette.secondary)
                Button("Conectar Google") { Task { await model.connect() } }.disabled(!model.hasClientFile)
            case .connecting:
                ProgressView().controlSize(.small).accessibilityHidden(true)
                Text("Esperando el permiso").foregroundStyle(Palette.secondary)
                Button("Cancelar") { model.cancelConnect() }
            case .connected:
                Text(model.accountAddress ?? "Conectada").foregroundStyle(Palette.secondary)
                    .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                // Para marcar una casilla que se quedó sin marcar.
                if missingPermission { Button("Volver a conectar") { Task { await model.connect() } } }
            case .needsReconnect:
                Text("El permiso ya no vale").foregroundStyle(Palette.secondary)
                Button("Volver a conectar") { Task { await model.connect() } }.disabled(!model.hasClientFile)
            }
        }
    }

    private var missingPermission: Bool { model.snapshot?.statuses.values.contains { $0.state == .missingPermission } == true }

    private func status(of source: Source) -> String {
        guard let s = model.snapshot?.statuses[source] else { return "Aún sin leer" }
        let format = TimeText(calendar: calendar)
        let read = s.lastSuccess.map { "Leído el \(format.day($0)) \(format.at($0))" }
        switch s.state {
        case .ok: return read ?? "Leído"
        case .notConnected: return "Sin conectar"
        case .offline: return "Sin conexión" + (read.map { ". \($0)" } ?? "")
        case .needsReconnect: return "Pide volver a conectar"
        case .missingPermission: return "Falta el permiso"
        case .failed(let why): return why + (read.map { " \($0)" } ?? "")
        case .partial(let why): return why
        }
    }

    private func problem(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(Palette.warning)
    }
}

/// Los de añadir, quitar y ordenar: en el iPad, con sitio para el dedo.
private struct ListButtonSize: ViewModifier {
    func body(content: Content) -> some View {
        #if os(macOS)
        content.frame(width: 14, height: 14)
        #else
        content.frame(width: 44, height: 44).contentShape(Rectangle())
        #endif
    }
}

private struct CourseSettings: View {
    #if !os(macOS)
    /// Lo que crece la letra del sistema: 20 con la de siempre.
    @ScaledMetric(relativeTo: .body) private var rowText: CGFloat = 20
    private var numberWidth: CGFloat { rowText * 3 }
    #else
    private let numberWidth: CGFloat = 60
    #endif
    @Bindable var model: AppModel
    var calendar: Calendar
    @Binding var selection: Course.ID?
    @State private var confirmsDelete = false
    @FocusState private var isFillingLessons: Bool

    private var courses: [Course] { model.settings.courses }
    private var index: Int? { courses.firstIndex { $0.id == selection } }

    var body: some View {
        VStack(spacing: 0) {
            if model.snapshot?.isSample == true {
                HStack(spacing: 8) {
                    SampleBadge()
                    Text("Lo que cambies aquí no se guarda.").font(.callout).foregroundStyle(Palette.secondary)
                    Spacer()
                }
                .padding(.horizontal, 20).padding(.top, 12)
            }
            VStack(spacing: 6) {
                List(selection: $selection) {
                    ForEach(courses) { course in
                        HStack {
                            Text(course.name.isEmpty ? "Curso sin nombre" : course.name).lineLimit(1).truncationMode(.tail).help(course.name)
                            Spacer(minLength: 12)
                            Text(summary(course)).foregroundStyle(Palette.secondary).monospacedDigit().fixedSize()
                        }
                        .tag(course.id)
                        .accessibilityElement(children: .combine)
                        .accessibilityAction(named: "Subir") { move(course.id, by: -1) }
                        .accessibilityAction(named: "Bajar") { move(course.id, by: 1) }
                    }
                    .onMove { model.settings.courses.move(fromOffsets: $0, toOffset: $1) }
                }
                #if os(macOS)
                .listStyle(.bordered(alternatesRowBackgrounds: true))
                .frame(height: 130)
                #else
                // Filas de 44, y más con letra grande: con el alto del Mac se veían dos cursos y medio.
                .contentMargins(.vertical, 8, for: .scrollContent)
                // Con el teclado en apaisado se encoge: con seis cursos tapaba el nombre que se está escribiendo.
                .frame(minHeight: 60, maxHeight: min(CGFloat(min(max(courses.count, 2), 6)) * (24 + rowText) + 16, 360))
                #endif
                .overlay { if courses.isEmpty { Text("Ningún curso todavía").foregroundStyle(Palette.secondary) } }
                #if os(macOS)
                .onDeleteCommand { if index != nil { confirmsDelete = true } }
                #endif
                .accessibilityLabel("Cursos, en el orden en que salen")

                HStack(spacing: 6) {
                    Button { add() } label: { Image(systemName: "plus").modifier(ListButtonSize()) }
                        .accessibilityLabel("Añadir curso").help("Añadir curso")
                    Button { confirmsDelete = true } label: { Image(systemName: "minus").modifier(ListButtonSize()) }
                        .disabled(index == nil).accessibilityLabel("Quitar curso").help("Quitar curso")
                    Spacer()
                    Button { selection.map { move($0, by: -1) } } label: { Image(systemName: "chevron.up").modifier(ListButtonSize()) }
                        .disabled(index == nil || index == 0)
                        .keyboardShortcut(.upArrow, modifiers: .command)
                        .accessibilityLabel("Subir curso").help("Subir curso")
                    Button { selection.map { move($0, by: 1) } } label: { Image(systemName: "chevron.down").modifier(ListButtonSize()) }
                        .disabled(index == nil || index == courses.count - 1)
                        .keyboardShortcut(.downArrow, modifiers: .command)
                        .accessibilityLabel("Bajar curso").help("Bajar curso")
                }
            }
            .padding(.horizontal, 20).padding(.top, 12)
            #if !os(macOS)
            .layoutPriority(1)
            #endif

            if let i = index {
                editor(courses[i])
                    #if !os(macOS)
                    .frame(minHeight: 110)
                    #endif
            } else {
                Text(courses.isEmpty ? "Añade los cursos que haces por tu cuenta. El avance lo apuntas tú." : "Elige un curso para cambiarlo.")
                    .foregroundStyle(Palette.secondary).multilineTextAlignment(.center)
                    .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        #if os(macOS)
        .confirmationDialog(deleteTitle, isPresented: $confirmsDelete) { deleteButtons } message: { Text(SettingsView.lost(isPlan: isPlanSelected)) }
        #else
        // Colgada de una vista que llena la hoja, la pregunta del Mac saldría fuera y no se vería.
        .alert(deleteTitle, isPresented: $confirmsDelete) { deleteButtons } message: { Text(SettingsView.lost(isPlan: isPlanSelected)) }
        #endif
    }

    private var deleteTitle: String { isPlanSelected ? "¿Quitar este plan?" : "¿Quitar este curso?" }

    @ViewBuilder private var deleteButtons: some View {
        Button("Quitar", role: .destructive) { remove() }
        Button("Cancelar", role: .cancel) {}
    }

    private var isPlanSelected: Bool { index.map { courses[$0].isPlan } == true }

    /// El plan que ya lo incluye. Uno que ya no está cuenta como ninguno.
    private func parent(_ course: Binding<Course>) -> Binding<Course.ID?> {
        Binding(get: { course.wrappedValue.partOf.flatMap { id in courses.contains { $0.id == id && $0.isPlan } ? id : nil } },
                set: { course.wrappedValue.partOf = $0 })
    }

    private func editor(_ course: Course) -> some View {
        let c = binding(course)
        return Form {
            Section {
                TextField("Nombre", text: c.name).accessibilityLabel("Nombre")
                if course.isPlan {
                    // Sale de los pasos del plan.
                    LabeledContent("Sesiones", value: "\(course.totalLessons)")
                } else {
                    number("Lecciones", value: c.totalLessons, range: 0...2000)
                        .focused($isFillingLessons)
                }
                number("Hechas", value: done(c), range: 0...max(0, course.totalLessons))
                number("Minutos por \(course.isPlan ? "sesión" : "lección")", value: c.minutesPerLesson, range: 5...600, step: 5)
                if !course.isPlan && (course.partOf != nil || courses.contains(where: \.isPlan)) {
                    Picker("Dentro de", selection: parent(c)) {
                        Text("Ninguno").tag(Course.ID?.none)
                        ForEach(courses.filter(\.isPlan)) { plan in
                            Text(plan.name.isEmpty ? "Curso sin nombre" : plan.name).tag(Course.ID?.some(plan.id))
                        }
                    }
                    .accessibilityLabel("Dentro de")
                }
                Toggle("En pausa", isOn: c.isPaused).accessibilityLabel("En pausa")
                Toggle("Tiene fecha orientativa", isOn: Binding(
                    get: { c.wrappedValue.suggestedDate != nil },
                    set: { c.wrappedValue.suggestedDate = $0 ? calendar.date(byAdding: .day, value: 7, to: Date()) : nil }))
                    .accessibilityLabel("Tiene fecha orientativa")
                if course.suggestedDate != nil {
                    DatePicker("Fecha", selection: Binding(get: { c.wrappedValue.suggestedDate ?? Date() }, set: { c.wrappedValue.suggestedDate = $0 }), displayedComponents: .date)
                        .environment(\.calendar, calendar)
                        .environment(\.locale, Locale(identifier: "es_ES"))
                }
            }
        }
        .formStyle(.grouped)
        // Sin esto, un campo a medio escribir pasaría al curso que se elija después.
        .id(course.id)
        .task {
            guard model.courseToFill == course.id else { return }
            // Hasta que la ventana no está delante, el campo no puede tomar el teclado.
            try? await Task.sleep(for: .milliseconds(150))
            model.courseToFill = nil
            isFillingLessons = true
        }
    }

    private func done(_ course: Binding<Course>) -> Binding<Int> {
        Binding(get: { course.wrappedValue.doneLessons },
                set: { done in
                    var new = course.wrappedValue
                    new.setDone(done, at: model.environment.now())
                    course.wrappedValue = new
                })
    }

    private func number(_ title: String, value: Binding<Int>, range: ClosedRange<Int>, step: Int = 1) -> some View {
        let clamped = Binding(get: { value.wrappedValue }, set: { value.wrappedValue = min(range.upperBound, max(range.lowerBound, $0)) })
        return LabeledContent(title) {
            HStack(spacing: 4) {
                TextField(title, value: clamped, format: .number.grouping(.never)).labelsHidden().multilineTextAlignment(.trailing).frame(width: numberWidth)
                Stepper(title, value: clamped, in: range, step: step).labelsHidden()
            }
        }
    }

    /// Por identificador y no por posición: la lista se puede reordenar o borrar mientras se edita.
    private func binding(_ course: Course) -> Binding<Course> {
        Binding(get: { model.settings.courses.first { $0.id == course.id } ?? course },
                set: { new in
                    var new = new
                    // Recortar porque hay menos lecciones no es corregir el avance.
                    new.setDone(min(new.doneLessons, max(0, new.totalLessons)), at: model.environment.now(), byHand: false)
                    model.settings.update(new)
                })
    }

    private func summary(_ c: Course) -> String {
        let count = c.totalLessons > 0 ? "\(min(c.doneLessons, c.totalLessons)) de \(c.totalLessons)\(c.isPlan ? " sesiones" : "")" : "Sin lecciones"
        return c.isPaused ? "En pausa · \(count)" : count
    }
    private func add() {
        let course = Course(name: "Curso nuevo", totalLessons: 10)
        model.settings.courses.append(course)
        selection = course.id
    }
    private func remove() {
        guard let i = index else { return }
        model.settings.courses.remove(at: i)
        selection = courses.isEmpty ? nil : courses[min(i, courses.count - 1)].id
    }
    private func move(_ id: Course.ID, by delta: Int) {
        guard let i = courses.firstIndex(where: { $0.id == id }), courses.indices.contains(i + delta) else { return }
        model.settings.courses.swapAt(i, i + delta)
    }
}
