#if DEBUG
import NimbusAI
import NimbusCore
import NimbusWeather
import SwiftUI

/// Ensayos en el simulador: `--rehearse 01` abre la app entera, con sus gestos y su reloj andando, en el día inventado de esa foto.
/// Sin red, sin permisos y sin guardar nada. `--at 2026-01-14T14:59:40` cambia la hora de salida.
@MainActor enum PadRehearsal {
    /// Los nombres de las fotos de `vertical/final/png`, y algunos días que no la tienen.
    enum Day: String {
        case normal = "01", due = "02", full = "03", nothing = "04", single = "04b", night = "05", running = "06"
        case loaded = "11", fullToday = "11b", monday = "12", mondayClash = "12c", sunday = "13"
        /// Como 01, pero al enviar la respuesta falla.
        case failing = "10b"
        /// Como 01, con una IA de mentira que contesta lo del dibujo 25 a lo que se escriba. Con «tres», «larga» o «falla», eso.
        case answering = "25"
        case nightFree = "noche", noHour = "sin-hora", empty = "vacio", crowded = "muchos", long = "largos", sample = "estado", expiring = "caduca"
    }

    private static let arguments = ProcessInfo.processInfo.arguments
    private static func value(_ name: String) -> String? {
        arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }

    /// Lo que se abriría en la web, a otra pantalla.
    static var opens: ((Screen) -> Void)?
    static let day = value("--rehearse").flatMap(Day.init)
    /// El aviso de que caduca, que en el simulador no tiene permiso que leer.
    static var expiry: Expiry? { day == .expiring ? Expiry(date(16, 13, 5)) : nil }

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "es_ES")
        calendar.firstWeekday = 2
        return calendar
    }()

    private static func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 1, day: day, hour: hour, minute: minute))!
    }

    private static func event(_ id: String, _ title: String, _ day: Int, _ hour: Int, _ minute: Int, _ minutes: Int) -> DayEvent {
        let start = date(day, hour, minute)
        return DayEvent(id: id, title: title, start: start, end: start.addingTimeInterval(Double(minutes) * 60))
    }

    /// Los tres de los dibujos 20 a 27: uno con fecha, uno sin ella y un plan de un año.
    private static func courses(_ now: Date) -> [Course] {
        let first = ["Escalas y coordenadas", "Curvas de nivel", "Rumbo directo e inverso", "Lectura guiada 4.1 a 4.6 del manual de cartografía", "Repaso de la semana y cuaderno al día"]
        let steps = first.map { StudyStep(phase: "Fase 1", section: "Semana 1", title: $0, practice: $0.hasPrefix("Rumbo") ? "Tres ejercicios cortos en el cuaderno" : "") }
            + (2...52).map { StudyStep(phase: "Fase 1", section: "Semana \($0)", title: "Lectura de mapas \($0)", sessions: 5) }
        return SampleData.courses(now: now, calendar: calendar).prefix(2)
            + [Course(id: UUID(uuidString: "00000000-0000-4000-8000-000000000009")!, name: "Cartografía en un año", totalLessons: 0, doneLessons: 2, steps: steps)]
    }

    /// Lo que no cabe en el modelo.
    static func prepare(_ window: WindowModel) {
        guard day == .answering else { return }
        let keys = MemoryAIKeys(), store = AIStore(directory: nil)
        try? keys.save(APIKey("clave-inventada"), for: store.config.provider)
        window.assistantMemo = AssistantModel(window, settings: AISettingsModel(store: store, keys: keys) { _, _ in }, asker: { Answering() })
    }

    private struct Answering: AssistantAsking {
        func ask(_ question: String, kind: AskKind, snapshot: Snapshot, courses: [Course], now: Date, calendar: Calendar) async throws -> AIReply {
            try await Task.sleep(for: .seconds(2))
            if question.contains("falla") { throw AIError.offline }
            let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: 13, minute: 30))!
            let report = snapshot.assignments.first { $0.title.hasPrefix("Informe") }?.id ?? ""
            var reply = AIReply(text: "El jueves, tras Historia. Tienes libre hasta las 16:00, y el informe se entrega ese mismo día.",
                                proposals: [.calendarBlock(title: "Informe de laboratorio", start: start, end: start.addingTimeInterval(5400), forID: report)],
                                sent: SentData(summary: "2 tareas y 5 eventos", lines: [.init(title: "Informe de laboratorio", detail: "Física, para el jueves", tone: .yellow)], raw: "Inventado."))
            if question.contains("tres") {
                if let mail = snapshot.mails.first { reply.proposals.append(.draftReply(mailID: mail.id, text: "Hola, García: me viene mejor a las 17:30.")) }
                if let task = snapshot.assignments.first { reply.proposals.append(.markDone(.task, id: task.id)) }
            }
            if question.contains("larga") {
                reply.proposals = []
                reply.text = String(repeating: "Empieza por los problemas del tema 7 que se entregan hoy mismo y que son los que más te cuestan, luego descansa un rato. ", count: 6)
            }
            return reply
        }
        func reset() async {}
    }

    static func model() -> AppModel? {
        guard let day else { return nil }
        var start = switch day {
        case .due: date(14, 15, 10)
        case .night, .nightFree: date(14, 21, 30)
        case .running: date(14, 13, 40)
        case .monday, .mondayClash: date(12, 8, 5)
        case .sunday: date(18, 13, 5)
        default: date(14, 13, 5)
        }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        if let at = value("--at").flatMap(format.date) { start = at }
        let launch = Date()

        // El horario es siempre el del miércoles 14.
        var snapshot = SampleData.snapshot(now: date(14, 13, 5), calendar: calendar)
        snapshot.isSample = day == .sample
        snapshot.generatedAt = start
        for source in Source.allCases { snapshot.statuses[source] = SourceStatus(state: .ok, lastSuccess: start) }
        // Lo que se abre va a otra pantalla y no a la web: así se ve si algo se pulsa sin querer.
        for i in snapshot.events.indices { snapshot.events[i].url = URL(string: "https://ensayo.invalid/tiempo") }
        for i in snapshot.assignments.indices { snapshot.assignments[i].url = URL(string: "https://ensayo.invalid/cursos") }
        var book = SampleData.work
        // En las fotos solo espera uno, menos con el día lleno.
        if ![.full, .crowded, .sample].contains(day) {
            snapshot.mails = Array(snapshot.mails.prefix(1))
            for i in snapshot.events.indices { snapshot.events[i].response = .accepted }
        }
        switch day {
        case .full, .fullToday:
            snapshot.events += [event("h1", "Álgebra lineal", 14, 16, 0, 60), event("h2", "Repaso", 14, 18, 30, 60), event("h3", "Cena con Sam", 14, 20, 0, 90)]
        case .loaded:
            snapshot.events += [event("j1", "Cálculo", 15, 9, 0, 90), event("j2", "Laboratorio de Física", 15, 12, 0, 120),
                                event("j3", "Álgebra lineal", 15, 14, 30, 60), event("j4", "Entrenamiento", 15, 18, 0, 90)]
        case .nothing, .nightFree:
            snapshot.assignments = []; snapshot.mails = []
        case .single, .monday: snapshot.mails = []
        // Con un correo que no es de ejemplo no se finge el envío, y aquí no hay con qué enviar.
        case .failing: for i in snapshot.mails.indices { snapshot.mails[i].id = "ensayo-\(i)" }
        case .running:
            book.session = WorkSession(taskID: "sample-hoja", startedAt: date(14, 13, 5), seconds: 5400)
            // `--last-face blocks`: en el reloj le toca La cara.
            book.lastFace = value("--last-face")
        case .sunday:
            snapshot.events = snapshot.events.filter { $0.start < date(18, 0) } + [event("e1", "Ensayo", 18, 17, 0, 90), event("e2", "Cálculo", 19, 9, 0, 90)]
        case .noHour: snapshot.events = []
        case .empty: snapshot.events = []; snapshot.assignments = []; snapshot.mails = []
        case .crowded:
            for hour in 8..<20 { snapshot.events.append(event("m\(hour)", ["Seminario", "Reunión de grupo", "Prácticas"][hour % 3], 15, hour, 0, 50)) }
            for hour in 14..<21 { snapshot.events.append(event("n\(hour)", ["Taller", "Repaso de óptica"][hour % 2], 14, hour, 0, 55)) }
        case .long:
            snapshot.events = snapshot.events.map { event in
                var event = event
                if event.title == "Física" { event.title = "Introducción al procesamiento de señales" }
                if event.title == "Entrenamiento" { event.title = "Entrenamiento con el equipo de baloncesto" }
                return event
            }
            snapshot.assignments[0].title = "Informe de laboratorio de óptica geométrica y ondulatoria"
        default: break
        }

        let store = Work(book)
        var env = AppEnvironment.inert
        env.now = { start.addingTimeInterval(Date().timeIntervalSince(launch)) }
        env.calendar = { calendar }
        env.workStore = store
        env.keepsWorkWithoutAccount = true
        // Como en la app de verdad: así se dicen los textos del iPad.
        env.mayRevoke = false
        env.marksUnsentReplies = true
        env.openURL = { opens?($0.lastPathComponent == "cursos" ? .courses : .weather) }
        env.isInBackground = { UIApplication.shared.applicationState == .background }
        var settings = AppSettings()
        if ![.nothing, .nightFree, .empty].contains(day) { settings.courses = courses(start) }

        // Lo de los dibujos 30 a 32: llueve de 17 a 20 (cada hora trae lo caído en la anterior) y de noche baja a 4.
        let place = WeatherPlace(name: "Madrid", region: "", country: "España", latitude: 40.4, longitude: -3.7, timeZone: "Europe/Madrid")
        let evening: [Double] = [10, 10, 9, 8, 8, 7, 7, 6, 6, 5, 4, 5]
        let hours = (0..<120).map { h in
            let hour = h % 24, rains = (18..<21).contains(h)
            return HourForecast(time: date(14, 0).addingTimeInterval(Double(h) * 3600),
                                temperature: (21..<33).contains(h) ? evening[h - 21] : hour < 14 ? 19 : hour < 17 ? 21 : 17, code: rains ? 61 : 2,
                                rainProbability: rains ? 80 : 5, precipitation: rains ? 1 : 0, isDay: hour > 8 && hour < 19)
        }
        let days = [(21.0, 2), (18, 2), (20, 0), (22, 0), (19, 61)].enumerated().map { i, day in
            DayForecast(date: date(14 + i, 0), high: day.0, low: 4, code: day.1, sunrise: date(14 + i, 8, i == 0 ? 37 : 36), sunset: date(14 + i, 18, 12))
        }
        let weather = WeatherState(place: place, forecast: Forecast(place: place, fetchedAt: start, hours: hours, days: days))
        return AppModel(testing: snapshot, plan: DayPlanner().plan(snapshot, settings: settings, now: start, calendar: calendar), settings: settings,
                        connection: .connected, connectionError: nil, hasClientFile: true, isRefreshing: false, weather: weather, environment: env)
    }

    /// El cuaderno del ensayo, en memoria.
    private final class Work: WorkStoring, @unchecked Sendable {
        private var book: WorkBook
        init(_ book: WorkBook) { self.book = book }
        func loadWork() -> WorkBook { book }
        func save(_ w: WorkBook) throws { book = w }
    }
}
#endif
