import Foundation
import NimbusAI
import NimbusCore
import NimbusGoogle
import NimbusWeather
import SwiftUI
import Testing

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Madrid")!
    c.locale = Locale(identifier: "es_ES")
    return c
}()

private func at(_ h: Int, _ m: Int = 0, day: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2027, month: 1, day: 12 + day, hour: h, minute: m))!
}

private final class Auth: AuthControlling, @unchecked Sendable {
    var current: GoogleAuth.State = .connected
    var hasClientFile: Bool { true }
    func importClientFile(_ url: URL) throws {}
    func state() async throws -> GoogleAuth.State { current }
    func connect() async throws -> Set<GoogleScope> { current = .connected; return Set(GoogleScope.reading) }
    func disconnect() async throws -> Bool { current = .notConnected; return true }
}

private final class Reader: GoogleReading, @unchecked Sendable {
    var events: [DayEvent] = []
    var mails: [MailItem] = []
    var assignments: [Assignment] = []
    func refresh(previous: Snapshot?, now: Date, calendar: Calendar) async -> Snapshot {
        let ok = SourceStatus(state: .ok, lastSuccess: now)
        return Snapshot(generatedAt: now, events: events, assignments: assignments, mails: mails, statuses: [.calendar: ok, .classroom: ok, .gmail: ok])
    }
}

private let course = Course(name: "Lógica", totalLessons: 100, doneLessons: 3)
private let mail = MailItem(id: "gmail-id-19af", threadID: "hilo-77", fromName: "García", fromAddress: "garcia@example.com", subject: "Tutoría",
                            snippet: "EXTRACTO ¿Te viene bien el jueves?", date: at(12), url: URL(string: "https://mail.google.com/x"))

private struct SlowKeys: AIKeyStoring {
    func key(for provider: AIProvider) throws -> APIKey? {
        Thread.sleep(forTimeInterval: 0.4)
        return provider == .claude ? try APIKey("sk-ant-inventada-0000") : nil
    }
    func save(_ key: APIKey, for provider: AIProvider) throws {}
    func delete(for provider: AIProvider) throws {}
}

/// Una app con disco en una carpeta temporal. Cada `open` es como volver a abrirla.
@MainActor private final class Phone {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nimbus-\(UUID().uuidString)")
    let auth = Auth()
    let reader = Reader()
    var now = at(13)
    var keys: (any AIKeyStoring)?
    var reloads: [Set<WidgetKind>] = []
    private(set) var app: AppModel!
    private(set) var window: WindowModel!
    var store: FileStore { FileStore(directory: folder.appendingPathComponent("datos")) }
    var group: FileStore { FileStore(directory: folder.appendingPathComponent("grupo")) }
    var inbox: WidgetInbox { WidgetInbox(group: group.directory) }
    var deck: WidgetDeck? { group.loadWidgetDeck() }

    init(courses: [Course] = [course]) throws {
        var settings = AppSettings()
        settings.courses = courses
        try FileStore(directory: folder.appendingPathComponent("datos")).save(settings)
    }

    func build() {
        var env = AppEnvironment(auth: auth, reader: reader)
        env.store = store
        env.workStore = store
        env.widgetStore = group
        if let keys { env.aiKeys = keys }
        env.now = { [weak self] in self?.now ?? .distantPast }
        env.calendar = { calendar }
        env.reloadWidgets = { [weak self] in self?.reloads.append($0) }
        app = AppModel(environment: env)
        window = WindowModel(app: app)
    }

    @discardableResult func open() async -> AppModel {
        build()
        await app.startAndWait()
        await publish()
        return app
    }

    /// Deja que la ventana se entere de lo cambiado y que se publique.
    func publish() async {
        for _ in 0..<3 {
            await Task.yield()
            await app.widgets?.settle()
        }
    }

    func press(_ kind: WidgetAction.Kind, id: UUID = UUID()) throws -> WidgetAction {
        let action = WidgetAction(id: id, kind: kind, at: Date())
        try inbox.drop(action)
        return action
    }

    var done: Int? { app.settings.courses.first?.doneLessons }

    deinit { try? FileManager.default.removeItem(at: folder) }
}

@MainActor @Suite struct WidgetPublisherTests {
    // MARK: Publicar

    @Test func mandaLaUltimaPeticion() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nimbus-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        var reloads = 0
        let publisher = WidgetPublisher(store: FileStore(directory: folder), delay: .zero, now: at(13)) { _ in reloads += 1 }
        func input(_ name: String) -> WidgetPublisher.Input {
            var settings = AppSettings()
            settings.courses = [Course(id: course.id, name: name, totalLessons: 3)]
            return WidgetPublisher.Input(snapshot: SampleData.snapshot(now: at(13), calendar: calendar), settings: settings, weather: WeatherState(),
                                         isConnected: true, calendar: calendar, now: at(13))
        }
        // La segunda llega cuando la primera ya está en marcha.
        publisher.request {
            publisher.request { input("Segunda") }
            return input("Primera")
        }
        await publisher.settle()
        await publisher.settle()
        #expect(publisher.deck?.courses.map(\.name) == ["Segunda"] && reloads == 1)
        publisher.request { input("Segunda") }
        await publisher.settle()
        #expect(reloads == 1)
    }

    @Test func lasPeticionesSeguidasEsperan() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nimbus-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let publisher = WidgetPublisher(store: FileStore(directory: folder), delay: .milliseconds(50), now: at(13)) { _ in }
        var gathered = 0
        for _ in 0..<5 {
            publisher.request {
                gathered += 1
                return nil
            }
        }
        await publisher.settle()
        #expect(gathered == 1 && publisher.deck == nil)
    }

    @Test func seRehaceCadaHoraYAlCambiarElDia() {
        let first = WidgetPublisher.Input(settings: AppSettings(), weather: WeatherState(), isConnected: true, calendar: calendar, now: at(23, 30))
        func later(_ date: Date) -> Bool {
            var next = first
            next.now = date
            return next.isSame(as: first)
        }
        #expect(later(at(23, 59)) && !later(at(0, 1, day: 1)) && !later(at(0, 30, day: 1)) && !later(at(23)))
    }

    @Test func loHechoEnLaVentanaLlegaALosWidgets() async throws {
        let phone = try Phone()
        phone.reader.assignments = [Assignment(id: "a", courseID: "1", courseName: "Cálculo", title: "Problemas", due: at(23, 59), state: .pending)]
        await phone.open()
        func due() -> String? { if case .task(let t)? = phone.deck?.due.value(at: phone.now) { t.title } else { nil } }
        #expect(due() == "Problemas")
        phone.reloads = []
        phone.window.finishTask("a")
        await phone.publish()
        #expect(due() == nil && phone.reloads.last?.contains(.due) == true && phone.reloads.last?.contains(.weather) == false)
    }

    @Test func enElArchivoNoHayNadaQueNoSeEnsene() async throws {
        let phone = try Phone()
        phone.reader.mails = [mail]
        phone.reader.events = [DayEvent(id: "evento-google-1", title: "Física", start: at(15), end: at(16), location: "https://meet.example.com/abc",
                                        url: URL(string: "https://calendar.google.com/e"), calendarID: "yo@example.com", calendarName: "yo@example.com")]
        phone.reader.assignments = [Assignment(id: "tarea-google-9", courseID: "curso-google-3", courseName: "Cálculo", title: "Problemas", due: at(23, 59), state: .pending)]
        await phone.open()
        phone.window.keep("BORRADOR sin enviar", for: mail.id)
        await phone.publish()
        let text = try String(contentsOf: phone.group.directory.appendingPathComponent("widget.json"), encoding: .utf8)
        #expect(text.contains("Física") && text.contains("Problemas"))
        for secret in ["example.com", "google.com", "https:", "gmail-id-19af", "hilo-77", "evento-google-1", "tarea-google-9", "curso-google-3", "EXTRACTO", "BORRADOR"] {
            #expect(!text.contains(secret), "\(secret)")
        }
        // Al desconectar, ni eso.
        await phone.app.disconnect()
        let after = try String(contentsOf: phone.group.directory.appendingPathComponent("widget.json"), encoding: .utf8)
        #expect(phone.deck?.isConnected == false)
        for gone in ["Física", "Problemas", "García", "Tutoría", WidgetLink.key(for: mail.id)] { #expect(!after.contains(gone), "\(gone)") }
    }

    /// Lo que antes comprobaban el pie y las frases del widget viejo: si falta una fuente, se dice y no se afirma que no hay nada.
    @Test func conUnaFuenteSinLeerNoSeAfirmaNada() {
        for missing in [[Source.calendar], [.classroom], [.gmail], [.calendar, .classroom, .gmail]] {
            var statuses: [Source: SourceStatus] = [:]
            for source in [Source.calendar, .classroom, .gmail] {
                statuses[source] = missing.contains(source) ? SourceStatus(state: .failed("x")) : SourceStatus(state: .ok, lastSuccess: at(13))
            }
            let deck = WidgetDeckMaker.make(snapshot: Snapshot(generatedAt: at(13), statuses: statuses), settings: AppSettings(), work: WorkBook(), weatherNotes: [:],
                                            weather: Track([], until: at(13)), isConnected: true, applied: [], now: at(13), calendar: calendar)
            func says(_ kind: WidgetKind) -> SayPiece? {
                if case .say(let s) = WidgetState(kind, deck: deck, now: at(13), calendar: calendar).content { s } else { nil }
            }
            for (kind, source) in [(WidgetKind.next, Source.calendar), (.free, .calendar), (.day, .calendar), (.week, .calendar), (.due, .classroom), (.waiting, .gmail)] {
                let title = says(kind)?.title
                if missing.contains(source) { #expect(title == "No lo sé" && says(kind)?.detail?.isEmpty == false, "\(kind) sin \(source)") }
                // Quien te espera sale de las tres: con cualquiera sin leer, no se sabe.
                else if missing.count == 1 && kind != .waiting { #expect(title != "No lo sé", "\(kind) sin \(missing)") }
            }
        }
    }

    // MARK: Lo pulsado

    @Test func unaPulsacionSeApuntaUnaVezAunqueLaAppMuera() async throws {
        let phone = try Phone()
        let action = try phone.press(.lessonDone(course.id))
        await phone.open()
        #expect(phone.done == 4 && phone.store.loadSettings().courses.first?.doneLessons == 4)
        #expect(phone.deck?.applied == [action.id] && phone.deck?.courses.first?.done == 4 && phone.inbox.pending().isEmpty)
        // Como si hubiera muerto antes de borrar el archivo.
        try phone.inbox.drop(action)
        await phone.open()
        #expect(phone.done == 4 && phone.inbox.pending().isEmpty)
        // Pasados dos minutos ya no va en el deck.
        phone.now = at(14, 30)
        await phone.app.tick()
        await phone.publish()
        #expect(phone.deck?.applied == [])
    }

    @Test func alAbrirLaVentanaYEnCadaTickTambien() async throws {
        let phone = try Phone()
        await phone.open()
        _ = try phone.press(.lessonDone(course.id))
        phone.window.windowDidOpen()
        #expect(phone.done == 4 && phone.deck?.courses.first?.done == 4 && phone.inbox.pending().isEmpty)
        _ = try phone.press(.lessonDone(course.id))
        await phone.app.tick()
        #expect(phone.done == 5)
    }

    @Test func deshacerQuitaJustoEsa() async throws {
        let phone = try Phone()
        await phone.open()
        let first = try phone.press(.lessonDone(course.id))
        phone.app.applyWidgetPresses()
        _ = try phone.press(.lessonUndone(course.id, of: first.id))
        phone.app.applyWidgetPresses()
        #expect(phone.done == 3 && phone.inbox.pending().isEmpty)
        // Dos veces no.
        _ = try phone.press(.lessonUndone(course.id, of: first.id))
        phone.app.applyWidgetPresses()
        #expect(phone.done == 3)
        // La que no se conoce, tampoco.
        _ = try phone.press(.lessonUndone(course.id, of: UUID()))
        phone.app.applyWidgetPresses()
        #expect(phone.done == 3 && phone.inbox.pending().isEmpty)
    }

    /// Lo del widget se deshace por su id; la cuenta de la ventana es otra y ninguna pisa a la otra.
    @Test func lasCuentasDelWidgetYDeLaVentanaNoSeMezclan() async throws {
        let phone = try Phone()
        await phone.open()
        let first = try phone.press(.lessonDone(course.id))
        phone.app.applyWidgetPresses()
        #expect(phone.done == 4 && phone.app.undoableCourses.isEmpty)
        phone.app.showSample()
        phone.app.hideSample()
        _ = try phone.press(.lessonUndone(course.id, of: first.id))
        phone.app.applyWidgetPresses()
        #expect(phone.done == 3)

        let second = try phone.press(.lessonDone(course.id))
        phone.app.applyWidgetPresses()
        await phone.open()
        phone.app.markLessonDone(course.id)
        _ = try phone.press(.lessonUndone(course.id, of: second.id))
        phone.app.applyWidgetPresses()
        #expect(phone.done == 4)
        phone.app.undoLesson(course.id)
        #expect(phone.done == 3)
    }

    /// La app muere con los ajustes guardados y sin el deck: los ids van con los ajustes.
    @Test func siMuereAntesDeGuardarElDeckNoSeCuentaDosVeces() async throws {
        let phone = try Phone()
        await phone.open()
        let before = try #require(phone.deck)
        let actions = try [phone.press(.lessonDone(course.id)), phone.press(.lessonDone(course.id))]
        phone.app.applyWidgetPresses()
        #expect(phone.done == 5 && phone.store.loadSettings().appliedPresses.sorted { $0.uuidString < $1.uuidString } == actions.map(\.id).sorted { $0.uuidString < $1.uuidString })
        try phone.group.save(before)
        for action in actions { try phone.inbox.drop(action) }
        await phone.open()
        #expect(phone.done == 5 && phone.deck?.courses.first?.done == 5 && phone.inbox.pending().isEmpty)
        #expect(Set(phone.deck?.applied ?? []) == Set(actions.map(\.id)))
    }

    @Test func losIdsApuntadosTienenTopeYSeLeenConTolerancia() async throws {
        let phone = try Phone()
        await phone.open()
        for _ in 0..<(AppSettings.appliedPressesLimit + 10) { _ = try phone.press(.lessonDone(course.id)) }
        phone.app.applyWidgetPresses()
        phone.app.applyWidgetPresses()
        #expect(phone.app.settings.appliedPresses.count == AppSettings.appliedPressesLimit)
        let odd = #"{"appliedPresses":["no-es-un-id","00000000-0000-4000-8000-000000000009"],"userName":"Alex"}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(odd.utf8))
        #expect(settings.appliedPresses.count == 1 && settings.userName == "Alex")
    }

    @Test func seDeshaceTrasVolverAAbrirYConLaAppCerrada() async throws {
        let phone = try Phone()
        let first = try phone.press(.lessonDone(course.id))
        await phone.open()
        // Con la app cerrada, el widget ya lo cuenta sobre lo guardado.
        let undo = WidgetAction(kind: .lessonUndone(course.id, of: first.id), at: Date())
        #expect(phone.deck?.counting([undo]).courses.first?.done == 3)
        try phone.inbox.drop(undo)
        await phone.open()
        #expect(phone.done == 3 && phone.deck?.courses.first?.done == 3)
    }

    @Test func conElCursoBorradoSeTiraYHayTopePorVuelta() async throws {
        let phone = try Phone()
        await phone.open()
        phone.reloads = []
        _ = try phone.press(.lessonDone(UUID()))
        phone.app.applyWidgetPresses()
        #expect(phone.done == 3 && phone.inbox.pending().isEmpty && phone.reloads == [[.course]])
        for _ in 0..<(WidgetPublisher.pressesPerRound + 10) { _ = try phone.press(.lessonDone(course.id)) }
        phone.app.applyWidgetPresses()
        #expect(phone.done == 3 + WidgetPublisher.pressesPerRound && phone.inbox.pending().count == 10)
        phone.app.applyWidgetPresses()
        #expect(phone.done == 13 + WidgetPublisher.pressesPerRound && phone.inbox.pending().isEmpty)
    }

    @Test func conElEjemploNoSeApuntaNada() async throws {
        let phone = try Phone()
        await phone.open()
        phone.app.showSample()
        await phone.publish()
        let sample = try #require(phone.app.settings.courses.first)
        _ = try phone.press(.lessonDone(sample.id))
        let real = try phone.press(.lessonDone(course.id))
        phone.app.applyWidgetPresses()
        #expect(phone.app.settings.courses.first?.doneLessons == sample.doneLessons && phone.inbox.pending() == [real])
        phone.app.hideSample()
        await phone.app.tick()
        #expect(phone.done == 4 && phone.inbox.pending().isEmpty)
    }

    @Test func desconectarNoPierdeLoPulsado() async throws {
        let phone = try Phone()
        await phone.open()
        _ = try phone.press(.lessonDone(course.id))
        await phone.app.disconnect()
        await phone.app.tick()
        #expect(phone.done == 4)
    }

    // MARK: El cielo

    @Test func elCieloSeReveleUnaVezYSobranLasQueNoSalen() async throws {
        let phone = try Phone()
        await phone.open()
        let stale = phone.group.directory.appendingPathComponent("cielo-vieja.png")
        try Data([1]).write(to: stale)
        let clock = ContinuousClock(), start = clock.now
        phone.app.showSample()
        await phone.publish()
        let took = clock.now - start
        let deck = try #require(phone.deck)
        let names = Set(deck.weather.beats.compactMap { if case .sky(let sky) = $0.value { sky.image } else { nil } })
        #expect(!names.isEmpty && names.count <= WidgetSky.limit && names.allSatisfy(WidgetDeckReader.isPhotoName))
        var bytes = 0, dates: [Date] = []
        for name in names {
            let path = phone.group.directory.appendingPathComponent(name).path
            let attributes = try FileManager.default.attributesOfItem(atPath: path)
            #expect(attributes[.posixPermissions] as? Int == 0o600)
            bytes += attributes[.size] as? Int ?? 0
            dates.append(try #require(attributes[.modificationDate] as? Date))
            #expect(WidgetDeckReader.photo(name, in: phone.group.directory)?.representations.first?.pixelsWide == 340)
        }
        print("CIELO \(names.count) fotos, \(bytes / 1024) KB, \(took) en publicar")
        #expect(!FileManager.default.fileExists(atPath: stale.path))
        // Con otro cambio, las mismas fotos sin volver a revelarlas.
        phone.app.settings.userName = "Alex"
        await phone.publish()
        let again = try names.map { try #require(FileManager.default.attributesOfItem(atPath: phone.group.directory.appendingPathComponent($0).path)[.modificationDate] as? Date) }
        #expect(again == dates)
    }

    /// Con el mismo tiempo, el widget del Tiempo se recarga como mucho una vez por hora aunque se lea cada media.
    @Test func elTiempoNoSeRecargaCadaCuarto() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nimbus-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        var reloads = 0
        let publisher = WidgetPublisher(store: FileStore(directory: folder), delay: .zero, now: at(10)) { if $0.contains(.weather) { reloads += 1 } }
        let place = SampleWeather.place
        let hours = (0..<48).map { HourForecast(time: at(0).addingTimeInterval(Double($0) * 3600), temperature: Double(10 + $0 % 2 * 4), code: 3, rainProbability: 0, precipitation: 0) }
        // A mediodía, para que no amanezca entre medias y cambie la frase.
        for minute in stride(from: 5, through: 6 * 60, by: 5) {
            let now = at(10).addingTimeInterval(Double(minute) * 60)
            // Se lee a y 5 y a y 35: a esas horas los grados de en punto y los del momento no coinciden.
            let read = at(10).addingTimeInterval(Double((minute - 5) / 30 * 30 + 5) * 60)
            let weather = WeatherState(place: place, forecast: Forecast(place: place, fetchedAt: read, hours: hours, days: []))
            publisher.request { WidgetPublisher.Input(settings: AppSettings(), weather: weather, isConnected: true, calendar: calendar, now: now) }
            await publisher.settle()
        }
        // La primera y una por cada hora que pasa.
        #expect(reloads >= 1 && reloads <= 7, "\(reloads)")
    }

    // MARK: Enlaces

    private func ready() async throws -> Phone {
        let phone = try Phone()
        phone.reader.mails = [mail]
        phone.reader.events = [DayEvent(id: "e", title: "Física", start: at(15), end: at(16))]
        await phone.open()
        return phone
    }

    @Test func cadaEnlaceLlevaASuSitio() async throws {
        let phone = try await ready()
        let window: WindowModel = phone.window
        for (link, screen) in [(WidgetLink.week, Screen.week), (.weather, .weather), (.courses, .courses), (.today, .today)] {
            window.open(link)
            #expect(window.screen == screen, "\(link)")
        }
        window.open(.week)
        window.open(.window)
        #expect(window.screen == .week)
        window.open(.course(course.id))
        #expect(window.screen == .courses && window.courseInFront == course.id)
        window.open(.course(UUID()))
        #expect(window.screen == .courses && window.courseInFront == nil)
        window.open(.ask)
        #expect(window.screen == .assistant && window.assistant == .ask(""))
        for key in QuestionPiece.Key.allCases {
            window.open(.question(key))
            let name = switch key { case .now: "now"; case .clash: "clash"; case .plan: "plan"; case .course: "course"; case .study: "study" }
            let asks = window.suggestions.contains { "\($0.kind)".hasPrefix(name) }
            if asks, case .local = window.assistantModel.step {} else { #expect(!asks, "\(key)") }
            #expect(window.assistantModel.asking == nil && window.assistantModel.asked.isEmpty)
        }
        window.open(.reply(key: WidgetLink.key(for: mail.id)))
        #expect(window.screen == .assistant && window.assistant == .reply(mailID: mail.id, at: nil))
        #expect(window.sending == .idle)
        window.open(.reply(key: "0000000000000000"))
        #expect(window.screen == .today)
    }

    @Test func unEnlaceNoPierdeNadaAMedias() async throws {
        let phone = try await ready()
        phone.reader.assignments = [Assignment(id: "a", courseID: "1", courseName: "Cálculo", title: "Problemas", due: at(23, 59, day: 2), state: .pending)]
        await phone.app.refresh()
        await phone.publish()
        let window: WindowModel = phone.window
        window.planWeek()
        let proposed = window.week
        #expect(proposed.isProposing)
        window.open(.reply(key: WidgetLink.key(for: mail.id)))
        let draft = try #require(window.draft(for: mail.id))
        window.assistantModel.enter(window.assistant)
        window.assistantModel.write("A medias", in: draft)
        for link in [WidgetLink.today, .courses, .ask, .week, .window] { window.open(link) }
        window.assistantModel.flush()
        #expect(window.week.isProposing && window.assistantModel.text(for: draft) == "A medias")
        #expect(phone.store.loadWork().drafts[mail.id] == "A medias" && phone.store.loadWork().reserved.isEmpty && window.sending == .idle)
    }

    @Test func elEnlaceDeEstudiarAbreLoQueToca() async throws {
        let plan = Course(name: "Huerto en un año", totalLessons: 0, minutesPerLesson: 60, steps: [StudyStep(title: "Sembrar", sessions: 4)])
        let phone = try Phone(courses: [plan])
        await phone.open()
        let url = try #require(URL(string: "nimbus://panel/preguntar/estudiar"))
        let link = try #require(WidgetLink(url))
        #expect(link == .question(.study))
        phone.window.open(link)
        #expect(phone.window.screen == .assistant && phone.window.assistantModel.step == .local(.study(plan.id)) && phone.window.assistantModel.asked.isEmpty)
    }

    @Test func elEnlaceDeUnCursoCierraElPlanDeOtro() async throws {
        let plan = Course(name: "Huerto en un año", totalLessons: 0, minutesPerLesson: 60, steps: [StudyStep(title: "Sembrar", sessions: 4)])
        let phone = try Phone(courses: [plan, course])
        await phone.open()
        phone.window.openPlan(plan.id)
        phone.window.open(.course(plan.id))
        #expect(phone.window.plan?.courseID == plan.id)
        phone.window.open(.course(course.id))
        #expect(phone.window.plan == nil && phone.window.courseInFront == course.id)
    }

    @Test func unEnlaceNoBorraLoEscritoEnHoySemanaNiTiempo() async throws {
        let phone = try await ready()
        let window: WindowModel = phone.window
        window.todayQuestion = "¿Me da tiempo a"
        window.weekQuestion = "Planifica"
        window.citySearch.query = "Vald"
        for link in [WidgetLink.week, .weather, .courses, .today] { window.open(link) }
        #expect(window.todayQuestion == "¿Me da tiempo a" && window.weekQuestion == "Planifica" && window.citySearch.query == "Vald")
    }

    @Test func soloUnaClavePegadaSujetaLosEnlaces() async throws {
        let phone = try await ready()
        let window: WindowModel = phone.window
        let assistant = window.assistantModel
        func connect(_ provider: AIProvider) {
            window.open(.ask)
            assistant.enter(window.assistant)
            assistant.choose(provider)
        }
        // Sin nada pegado, el enlace sigue.
        connect(.claude)
        await assistantIdle(assistant)
        #expect(assistant.step == .key(.claude))
        window.open(.weather)
        #expect(window.screen == .weather)
        // Salir a mano deja el paso como al principio.
        connect(.claude)
        await assistantIdle(assistant)
        window.go(.today)
        assistant.leave()
        #expect(assistant.step == .suggestions)
        // Con algo pegado, no se sale.
        connect(.claude)
        await assistantIdle(assistant)
        assistant.settings.draft = "clave-inventada"
        window.open(.weather)
        #expect(window.screen == .assistant && assistant.step == .key(.claude) && assistant.settings.draft == "clave-inventada")
        assistant.leave()
    }

    /// En «¿En qué web…?» el proveedor ya está cambiado: el enlace lo devuelve.
    @Test func unEnlaceEnLaWebDejaLaIADeAntes() async throws {
        let phone = try await ready()
        let window: WindowModel = phone.window
        let assistant = window.assistantModel
        window.open(.ask)
        assistant.enter(window.assistant)
        assistant.choose(.minimax)
        await assistantIdle(assistant)
        #expect(assistant.step == .web && assistant.provider == .minimax)
        window.open(.question(.now))
        #expect(assistant.step == .local(.now) && assistant.provider == .claude)
    }

    /// El llavero tarda (macOS pidiendo permiso) y la IA elegida ya está puesta: salir devuelve la de antes.
    @Test func salirMientrasElLlaveroContestaDejaLaIADeAntes() async throws {
        for byLink in [true, false] {
            let phone = try Phone()
            phone.keys = SlowKeys()
            await phone.open()
            let window: WindowModel = phone.window
            let assistant = window.assistantModel
            window.open(.ask)
            assistant.enter(window.assistant)
            func keyRead() async { for _ in 0..<400 where !assistant.isReady { try? await Task.sleep(for: .milliseconds(5)) } }
            await keyRead()
            #expect(assistant.isReady && assistant.provider == .claude)
            assistant.choose(.minimax)
            #expect(assistant.step == .reading && assistant.provider == .minimax)
            if byLink {
                window.open(.weather)
                #expect(window.screen == .weather)
            } else {
                window.go(.today)
                assistant.leave()
            }
            #expect(assistant.step == .suggestions && assistant.provider == .claude)
            await keyRead()
            #expect(assistant.isReady && assistant.provider == .claude)
        }
    }

    // MARK: Sesión en marcha y saltos

    @Test func sesionHechaEnElWidgetCierraLaQueEstaEnMarcha() async throws {
        let plan = Course(name: "Huerto en un año", totalLessons: 0, doneLessons: 2, minutesPerLesson: 60, steps: [StudyStep(title: "Sembrar", sessions: 40)])
        for isParked in [false, true] {
            let phone = try Phone(courses: [plan])
            await phone.open()
            let taskID = "course:\(plan.id.uuidString)"
            phone.window.startTask(taskID)
            phone.window.setMinutes(25, task: taskID)
            #expect(phone.store.loadWork().session?.taskID == taskID)
            if isParked { phone.window.leaveTask() }
            let pressed = try phone.press(.lessonDone(plan.id))
            phone.app.applyWidgetPresses()
            await phone.publish()
            #expect(phone.done == 3 && phone.store.loadWork().session == nil && phone.store.loadWork().left[taskID] == nil)
            _ = try phone.press(.lessonUndone(plan.id, of: pressed.id))
            phone.app.applyWidgetPresses()
            await phone.publish()
            let book = phone.store.loadWork()
            #expect(phone.done == 2 && book.session == nil && book.left[taskID] == 25 * 60 && book.pressLeft.isEmpty, "\(isParked)")
        }
    }

    @Test func unSaltoNoSeRestaDesdeElWidgetSalvoQueSeDeshaga() async throws {
        for undoesJump in [false, true] {
            let phone = try await ready()
            let pressed = try phone.press(.lessonDone(course.id))
            phone.app.applyWidgetPresses()
            let back = try #require(phone.app.setLessonsDone(course.id, 20))
            if undoesJump { back() }
            _ = try phone.press(.lessonUndone(course.id, of: pressed.id))
            phone.app.applyWidgetPresses()
            await phone.publish()
            #expect(phone.done == (undoesJump ? 3 : 20))
            if !undoesJump {
                back()
                #expect(phone.done == 4)
            }
        }
    }

    @Test func elSaltoSigueValiendoAlVolverAAbrir() async throws {
        for fromSettings in [false, true] {
            let plan = Course(name: "Huerto en un año", totalLessons: 0, doneLessons: 3, steps: (1...75).map { StudyStep(title: "Paso \($0)", sessions: 1) })
            let phone = try Phone(courses: [plan, course])
            await phone.open()
            let pressed = try phone.press(.lessonDone(plan.id))
            let other = try phone.press(.lessonDone(course.id))
            phone.app.applyWidgetPresses()
            if fromSettings {
                var edited = phone.app.settings.courses[0]
                edited.setDone(20, at: .distantPast)
                phone.app.settings.update(edited)
            } else {
                _ = try #require(phone.app.setLessonsDone(plan.id, 20))
            }
            await phone.publish()
            let saved = phone.store.loadSettings()
            #expect(saved.courses[0].doneLessons == 20 && saved.courses[0].steps.count == 75 && saved.locked(of: plan.id).contains(pressed.id))
            await phone.open()
            _ = try phone.press(.lessonUndone(plan.id, of: pressed.id))
            // El salto es de un curso: lo del otro se sigue pudiendo deshacer.
            _ = try phone.press(.lessonUndone(course.id, of: other.id))
            phone.app.applyWidgetPresses()
            await phone.publish()
            #expect(phone.app.settings.courses.map(\.doneLessons) == [20, 3], "\(fromSettings)")
        }
    }

    @Test func loOlvidadoAlArrancarSinCuentaSeGuarda() async throws {
        let phone = try Phone()
        var settings = phone.store.loadSettings()
        settings.settle("Botánica")
        try phone.store.save(settings)
        phone.auth.current = .notConnected
        await phone.open()
        #expect(phone.app.settings.settledCourses.isEmpty && phone.store.loadSettings().settledCourses.isEmpty)
        #expect(phone.store.loadSettings().courses == settings.courses)
    }

    private func assistantIdle(_ assistant: AssistantModel) async {
        for _ in 0..<400 where assistant.step == .reading { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func sinCuentaSoloSeAbreLaVentana() async throws {
        let phone = try Phone()
        phone.auth.current = .notConnected
        await phone.open()
        let before = phone.window.screen
        for link in [WidgetLink.week, .ask, .question(.now), .course(course.id)] {
            phone.window.open(link)
            #expect(phone.window.screen == before, "\(link)")
        }
    }

    @Test func unEnlaceQueLlegaAntesDeArrancarSeSigueDespues() async throws {
        let phone = try Phone()
        try phone.store.save(Snapshot(generatedAt: at(12), statuses: [.calendar: .init(state: .ok, lastSuccess: at(12))]))
        phone.build()
        phone.window.open(.weather)
        #expect(phone.window.screen != .weather)
        await phone.app.startAndWait()
        #expect(phone.window.screen == .weather)
    }
}
