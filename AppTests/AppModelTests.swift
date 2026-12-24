import Foundation
import NimbusCore
import NimbusGoogle
import Testing

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Madrid")!
    return c
}()

private func at(_ h: Int, _ m: Int = 0, day: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2027, month: 1, day: 12 + day, hour: h, minute: m))!
}

private final class FakeAuth: AuthControlling, @unchecked Sendable {
    var stateFails = false
    var stateDelay: Duration = .zero
    var disconnectDelay: Duration = .zero
    var disconnects = 0
    /// El archivo nuevo es de otro cliente.
    var importsOtherClient = false
    var retired = 0
    private var orphan = false
    func retireForeignSession() async -> Bool {
        guard orphan else { return true }
        orphan = false
        retired += 1
        return revoked
    }
    var current: GoogleAuth.State = .connected
    var hasClientFile = true
    var connectError: (any Error)?
    var connectWaits = false
    var revoked = true
    func importClientFile(_ url: URL) throws {
        hasClientFile = true
        if importsOtherClient && current == .connected { current = .notConnected; orphan = true }
    }
    func state() async throws -> GoogleAuth.State {
        try? await Task.sleep(for: stateDelay)
        if stateFails { throw KeychainError(status: -25308) }
        return current
    }
    func connect() async throws -> Set<GoogleScope> {
        if connectWaits {
            do { try await Task.sleep(for: .seconds(30)) } catch { throw GoogleError.cancelled }
        }
        if let connectError { throw connectError }
        current = .connected
        return Set(GoogleScope.allCases)
    }
    func disconnect() async throws -> Bool {
        disconnects += 1
        try? await Task.sleep(for: disconnectDelay)
        current = .notConnected
        return revoked
    }
}

private final class FakeReader: GoogleReading, @unchecked Sendable {
    var calls = 0
    var previous: [Snapshot?] = []
    var delay: Duration = .zero
    var events: [DayEvent] = []
    var mails: [MailItem] = []
    func refresh(previous: Snapshot?, now: Date, calendar: Calendar) async -> Snapshot {
        calls += 1
        self.previous.append(previous)
        try? await Task.sleep(for: delay)
        let ok = SourceStatus(state: .ok, lastSuccess: now)
        return Snapshot(generatedAt: now, events: events, mails: mails, statuses: [.calendar: ok, .classroom: ok, .gmail: ok])
    }
}

/// Un AppModel con disco en una carpeta temporal y todo lo demás de mentira.
/// El modelo retiene al arnés (y no al revés), porque alguna tarea suya puede acabar después de la prueba.
@MainActor private final class Harness {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nimbus-\(UUID().uuidString)")
    let auth = FakeAuth()
    let reader = FakeReader()
    var now = at(13)
    var shown: [Notice] = []
    var outcome = NoticeOutcome.expired
    var reloads: [Set<WidgetKind>] = []
    var opened: [URL] = []
    var loginCalls: [Bool] = []
    var loginFails = false
    var locked = false
    var idle: TimeInterval = 0
    var store: FileStore { FileStore(directory: folder.appendingPathComponent("data")) }
    var widgets: FileStore { FileStore(directory: folder.appendingPathComponent("group")) }

    func model() -> AppModel {
        var env = AppEnvironment(auth: auth, reader: reader)
        env.store = store
        env.widgetStore = widgets
        env.now = { [self] in now }
        env.calendar = { calendar }
        env.showNotice = { [self] notice, _ in shown.append(notice); return outcome }
        env.reloadWidgets = { [self] in reloads.append($0) }
        env.openURL = { [self] in opened.append($0) }
        env.isScreenLocked = { [self] in locked }
        env.idleSeconds = { [self] in idle }
        env.setLoginItem = { [self] on in
            if loginFails { throw CocoaError(.featureUnsupported) }
            loginCalls.append(on)
        }
        return AppModel(environment: env)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }
}

@MainActor private func settle(_ model: AppModel) async {
    await model.noticeTask?.value
}

private func waitingTitle(_ deck: WidgetDeck?) -> String? {
    if case .say(let say)? = deck?.waiting.value(at: deck?.waiting.beats.first?.from ?? .now) { say.title } else { nil }
}

private let mail = MailItem(id: "m", threadID: "t", fromName: "García", fromAddress: "garcia@example.com", subject: "Jueves", snippet: "", date: at(12))

@MainActor @Suite struct AppModelTests {
    @Test func arranqueLeeGuardaYPlanifica() async {
        let h = Harness()
        h.reader.events = [DayEvent(id: "a", title: "Física", start: at(15), end: at(16))]
        let model = h.model()
        await model.startAndWait()
        #expect(model.connection == .connected)
        #expect(model.plan?.events.count == 1)
        #expect(h.store.loadSnapshot()?.events.count == 1)
        await model.widgets?.settle()
        #expect(h.widgets.loadWidgetDeck()?.isConnected == true)
        #expect(!model.isRefreshing)
    }

    @Test func noSolapaLecturas() async {
        let h = Harness()
        let model = h.model()
        await model.startAndWait()
        h.reader.delay = .milliseconds(100)
        async let a: Void = model.refresh()
        async let b: Void = model.refresh()
        _ = await (a, b)
        #expect(h.reader.calls == 2)
    }

    @Test func leeCadaCincoMinutos() async {
        let h = Harness()
        let model = h.model()
        await model.startAndWait()
        h.now = at(13, 2)
        await model.tick()
        #expect(h.reader.calls == 1)
        h.now = at(13, 5)
        await model.tick()
        #expect(h.reader.calls == 2)
    }

    @Test func losWidgetsSoloSeRecarganSiCambiaAlgo() async {
        let h = Harness()
        let model = h.model()
        await model.startAndWait()
        await model.widgets?.settle()
        #expect(h.reloads.first == Set(WidgetKind.allCases))
        let first = h.reloads.count
        for minute in 1...20 {
            h.now = at(13, minute)
            await model.tick()
            await model.widgets?.settle()
        }
        #expect(h.reloads.count == first, "\(h.reloads.dropFirst(first))")
        h.reader.events = [DayEvent(id: "a", title: "Física", start: at(18), end: at(19))]
        h.now = at(13, 30)
        await model.tick()
        await model.widgets?.settle()
        #expect(h.reloads.count == first + 1)
        #expect(h.reloads.last?.isSuperset(of: [.next, .free, .day, .today, .week]) == true && h.reloads.last?.isDisjoint(with: [.waiting, .due, .course, .countdown]) == true)
        // Sin cambios, pero lo leído cambia de hora.
        h.now = at(14, 35)
        await model.tick()
        await model.widgets?.settle()
        #expect(h.reloads.count == first + 2 && h.reloads.last?.contains(.course) == false)
    }

    @Test func avisaUnaVezYLoRecuerda() async {
        let h = Harness()
        h.reader.mails = [mail]
        let model = h.model()
        await model.startAndWait()
        await settle(model)
        #expect(h.shown.map(\.kind) == [.mail])
        #expect(h.store.loadShownNotices().count == 1)
        h.now = at(13, 30)
        await model.tick()
        await settle(model)
        #expect(h.shown.count == 1)
    }

    @Test func loQueNoSeVeNoSeDaPorAvisado() async {
        let h = Harness()
        h.reader.mails = [mail]
        h.outcome = .notShown
        let model = h.model()
        await model.startAndWait()
        await settle(model)
        #expect(h.store.loadShownNotices().isEmpty)
        h.outcome = .expired
        h.now = at(13, 1)
        await model.tick()
        await settle(model)
        #expect(h.shown.count == 2)
        #expect(h.store.loadShownNotices().count == 1)
    }

    @Test func silenciadoNoAvisaNiSaluda() async {
        let h = Harness()
        let model = h.model()
        await model.startAndWait()
        model.mute(for: 60)
        h.reader.mails = [mail]
        h.now = at(13, 10)
        await model.tick()
        await model.greet(.sameDay)
        await settle(model)
        #expect(h.shown.isEmpty)
        model.mute(for: nil)
        #expect(model.settings.mutedUntil == nil)
    }

    @Test func saludaDespuesDeLeer() async {
        let h = Harness()
        let model = h.model()
        await model.startAndWait()
        await model.greet(.sameDay)
        await settle(model)
        #expect(h.shown.map(\.kind) == [.greeting])
        #expect(h.reader.calls == 2)
    }

    @Test func siLaLecturaTardaElSaludoNoCuentaLoViejo() async {
        let h = Harness()
        let auth = h.auth, reader = h.reader
        var env = AppEnvironment(auth: auth, reader: reader)
        env.now = { at(13) }
        env.calendar = { calendar }
        env.greetingPatience = .milliseconds(20)
        var shown: [Notice] = []
        env.showNotice = { n, _ in shown.append(n); return .expired }
        let model = AppModel(environment: env)
        await model.startAndWait()
        reader.delay = .milliseconds(500)
        await model.greet(.sameDay)
        await model.noticeTask?.value
        #expect(shown.last?.detail == "Todavía estoy leyendo tu día.")
    }

    @Test func conLaVentanaALaVistaNoAvisa() async {
        let h = Harness()
        let model = h.model()
        await model.startAndWait()
        model.isWindowInSight = true
        h.reader.mails = [mail]
        h.now = at(13, 10)
        await model.tick()
        await settle(model)
        #expect(h.shown.isEmpty)
    }

    @Test func desconectarBorraLoLeidoYConservaLosCursos() async {
        let h = Harness()
        h.reader.mails = [mail]
        let model = h.model()
        await model.startAndWait()
        await settle(model)
        model.settings.courses = [Course(name: "Lógica", totalLessons: 3)]
        h.auth.revoked = false
        await model.disconnect()
        #expect(model.connection == .notConnected)
        #expect(model.snapshot == nil)
        #expect(h.store.loadSnapshot() == nil)
        #expect(h.store.loadShownNotices().isEmpty)
        #expect(h.store.loadSettings().courses.count == 1)
        #expect(h.widgets.loadWidgetDeck()?.isConnected == false)
        #expect(waitingTitle(h.widgets.loadWidgetDeck()) == "Sin conectar")
        #expect(model.connectionError?.contains("myaccount.google.com/permissions") == true)
    }

    @Test func unaLecturaQueLlegaTrasDesconectarSeTira() async {
        let h = Harness()
        let model = h.model()
        await model.startAndWait()
        h.reader.delay = .milliseconds(100)
        let reading = Task { await model.refresh() }
        try? await Task.sleep(for: .milliseconds(20))
        await model.disconnect()
        await reading.value
        #expect(model.snapshot == nil)
        #expect(h.store.loadSnapshot() == nil)
        #expect(!model.isRefreshing)
    }

    @Test func sinPermisoNoSeConservaLoGuardado() async throws {
        let h = Harness()
        try h.store.save(Snapshot(generatedAt: at(9), mails: [mail]))
        h.auth.current = .notConnected
        let model = h.model()
        await model.startAndWait()
        #expect(model.snapshot == nil)
        #expect(h.store.loadSnapshot() == nil)
        #expect(h.reader.calls == 0)
    }

    @Test func conectarEmpiezaSinDatosAnteriores() async throws {
        let h = Harness()
        h.auth.current = .needsReconnect
        try h.store.save(Snapshot(generatedAt: at(9), mails: [mail]))
        let model = h.model()
        await model.startAndWait()
        await model.connect()
        #expect(model.connection == .connected)
        #expect(h.reader.previous.last! == nil)
    }

    @Test func cancelarLaConexionNoDaError() async {
        let h = Harness()
        h.auth.current = .notConnected
        h.auth.connectWaits = true
        let model = h.model()
        await model.startAndWait()
        let connecting = Task { await model.connect() }
        try? await Task.sleep(for: .milliseconds(30))
        #expect(model.connection == .connecting)
        model.cancelConnect()
        await connecting.value
        #expect(model.connection == .notConnected)
        #expect(model.connectionError == nil)
    }

    @Test func elErrorAlConectarSeExplica() async {
        let h = Harness()
        h.auth.current = .notConnected
        h.auth.connectError = GoogleAuth.ConnectError.denied
        let model = h.model()
        await model.startAndWait()
        await model.connect()
        #expect(model.connectionError == "No has dado el permiso.")
    }

    @Test func elEjemploNoSeGuardaNiPisaLoTuyo() async {
        let h = Harness()
        h.auth.current = .notConnected
        let model = h.model()
        await model.startAndWait()
        let mine = [Course(name: "Lógica", totalLessons: 3)]
        model.settings.courses = mine
        model.showSample()
        #expect(model.snapshot?.isSample == true)
        #expect(model.settings.courses == SampleData.courses(now: at(13), calendar: calendar))
        model.markLessonDone(SampleData.courses(now: at(13), calendar: calendar)[0].id)
        model.settings.userName = "Alex"
        #expect(h.store.loadSettings().courses == mine)
        #expect(h.store.loadSettings().userName == "Alex")
        #expect(h.store.loadSnapshot() == nil)
        await model.widgets?.settle()
        #expect(h.widgets.loadWidgetDeck()?.isSample == true)
        await model.tick()
        #expect(h.shown.isEmpty)
        model.hideSample()
        #expect(model.settings.courses == mine)
        #expect(model.snapshot == nil)
        await model.widgets?.settle()
        #expect(h.widgets.loadWidgetDeck()?.isSample == false)
    }

    /// Como con --sample: el ejemplo se pide antes de que termine de arrancar.
    @Test func ejemploPedidoAlArrancar() async throws {
        let h = Harness()
        let mine = [Course(name: "Lógica", totalLessons: 3)]
        var settings = AppSettings()
        settings.courses = mine
        try h.store.save(settings)
        let model = h.model()
        model.start()
        model.showSample()
        for _ in 0..<100 where model.plan == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.snapshot?.isSample == true)
        #expect(model.plan != nil)
        #expect(h.reader.calls == 0)
        #expect(h.store.loadSettings().courses == mine)
        model.hideSample()
        #expect(model.settings.courses == mine)
    }

    @Test func leccionHechaYDeshacer() async {
        let h = Harness()
        let model = h.model()
        await model.startAndWait()
        let course = Course(name: "Lógica", totalLessons: 2, doneLessons: 1)
        model.settings.courses = [course]
        model.undoLesson(course.id)
        #expect(model.settings.courses[0].doneLessons == 1)
        model.markLessonDone(course.id)
        model.markLessonDone(course.id)
        #expect(model.settings.courses[0].doneLessons == 2)
        #expect(model.undoableCourses == [course.id])
        model.undoLesson(course.id)
        #expect(model.settings.courses[0].doneLessons == 1)
        #expect(model.undoableCourses.isEmpty)
    }

    @Test func porAquiVoyYDeshacer() async {
        let h = Harness()
        let model = h.model()
        await model.startAndWait()
        let course = Course(name: "Huerto", totalLessons: 0, doneLessons: 2, steps: [StudyStep(title: "Suelo", sessions: 20)])
        model.settings.courses = [course]
        model.markLessonDone(course.id)
        let undo = model.setLessonsDone(course.id, 500)
        #expect(model.settings.courses[0].doneLessons == 20 && model.undoableCourses.isEmpty)
        #expect(model.setLessonsDone(course.id, 20) == nil && model.setLessonsDone(UUID(), 1) == nil)
        undo?()
        #expect(model.settings.courses[0].doneLessons == 3 && model.undoableCourses == [course.id])
        let back = model.setLessonsDone(course.id, -1)
        #expect(model.settings.courses[0].doneLessons == 0 && h.store.loadSettings().courses[0].doneLessons == 0)
        model.markLessonDone(course.id)
        // Ya se ha tocado el avance: deshacer el salto no lo pisa.
        back?()
        #expect(model.settings.courses[0].doneLessons == 1)
    }

    @Test func abrirAlIniciarSesion() async {
        let h = Harness()
        let model = h.model()
        await model.startAndWait()
        model.settings.launchAtLogin = true
        #expect(h.loginCalls == [true])
        h.loginFails = true
        model.settings.launchAtLogin = false
        #expect(model.settings.launchAtLogin)
    }

    @Test func soloSeAbrenPaginasWeb() {
        let h = Harness()
        let model = h.model()
        model.perform(.openURL(URL(string: "file:///etc/hosts")!))
        model.perform(.openURL(URL(string: "nimbus://panel")!))
        model.perform(.openURL(URL(string: "https://example.com")!))
        #expect(h.opened.map(\.absoluteString) == ["https://example.com"])
    }
}

/// Fallos que encontró la revisión, en la app.
@MainActor @Suite struct ReviewAppTests {
    @Test func otroArchivoRetiraElPermisoYBorraLoLeido() async throws {
        let h = Harness()
        h.reader.mails = [mail]
        let model = h.model()
        await model.startAndWait()
        h.auth.importsOtherClient = true
        h.auth.revoked = false
        try model.importClientFile(URL(fileURLWithPath: "/no-se-lee"))
        for _ in 0..<100 where model.connectionError == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(h.auth.retired == 1 && model.connection == .notConnected)
        #expect(model.snapshot == nil && h.store.loadSnapshot() == nil)
        #expect(model.connectionError?.contains("myaccount.google.com/permissions") == true)
    }

    @Test func desconectarBorraAntesDeQueGoogleConteste() async {
        let h = Harness()
        h.reader.mails = [mail]
        let model = h.model()
        await model.startAndWait()
        h.auth.disconnectDelay = .milliseconds(300)
        h.reader.delay = .milliseconds(80)
        let leaving = Task { await model.disconnect() }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(model.snapshot == nil && h.store.loadSnapshot() == nil && model.connection == .notConnected)
        #expect(waitingTitle(h.widgets.loadWidgetDeck()) == "Sin conectar")
        let calls = h.reader.calls
        h.now = at(13, 20)
        await model.tick()
        await model.refresh()
        #expect(h.reader.calls == calls, "mientras se desconecta no se lee")
        await leaving.value
        try? await Task.sleep(for: .milliseconds(120))
        #expect(model.snapshot == nil && h.store.loadSnapshot() == nil)
    }

    @Test func siElPermisoSeHaIdoNoSeGuardaLoLeido() async {
        let h = Harness()
        let model = h.model()
        await model.startAndWait()
        h.reader.mails = [mail]
        h.auth.current = .notConnected
        await model.refresh()
        #expect(model.snapshot == nil && h.store.loadSnapshot() == nil && model.connection == .notConnected)
    }

    @Test func unFalloDelLlaveroNoEsSinConectar() async {
        let h = Harness()
        h.auth.stateFails = true
        let model = h.model()
        var asked = 0
        model.onNeedsSetup = { asked += 1 }
        await model.startAndWait()
        #expect(model.connectionIsUnknown && model.connectionError == AppModel.keychainProblem)
        await model.widgets?.settle()
        #expect(h.widgets.loadWidgetDeck() == nil && asked == 0)
        h.auth.stateFails = false
        h.now = at(13, 1)
        await model.tick()
        #expect(!model.connectionIsUnknown && model.connection == .connected && model.connectionError == nil)
        #expect(h.reader.calls == 1)
    }

    @Test func sinCuentaAlArrancarSeEnseñaLaVentana() async {
        let h = Harness()
        h.auth.current = .notConnected
        h.auth.stateDelay = .milliseconds(50)
        let model = h.model()
        var asked = 0
        model.onNeedsSetup = { asked += 1 }
        model.start()
        #expect(model.connectionIsUnknown)
        for _ in 0..<100 where asked == 0 { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(asked == 1 && !model.connectionIsUnknown)
    }

    @Test func conLaPantallaBloqueadaNoSeLeeYSinNadieMenos() async {
        let h = Harness()
        let model = h.model()
        await model.startAndWait()
        h.locked = true
        h.now = at(14)
        await model.tick()
        await model.cameBack()
        #expect(h.reader.calls == 1)
        h.locked = false
        h.idle = 3600
        await model.tick()
        h.now = at(14, 6)
        await model.tick()
        #expect(h.reader.calls == 2)
        h.now = at(14, 30)
        await model.tick()
        #expect(h.reader.calls == 3)
    }

    @Test func conElRelojAtrasadoSeSigueLeyendo() async {
        let h = Harness()
        let model = h.model()
        await model.startAndWait()
        h.now = at(13, day: -1)
        await model.tick()
        #expect(h.reader.calls == 2)
    }

    @Test func unErrorViejoSeVaAlLeerBien() async {
        let h = Harness()
        h.auth.current = .needsReconnect
        h.auth.connectError = GoogleAuth.ConnectError.denied
        let model = h.model()
        await model.startAndWait()
        await model.connect()
        #expect(model.connectionError != nil)
        await model.refresh()
        #expect(model.connectionError == nil)
    }

    @Test func salirNoEsperaALaLectura() async {
        let h = Harness()
        h.reader.events = [DayEvent(id: "a", title: "Física", start: at(13, 15), end: at(14))]
        let model = h.model()
        await model.startAndWait()
        h.reader.delay = .milliseconds(300)
        h.now = at(13, 6)
        let reading = Task { await model.refresh() }
        try? await Task.sleep(for: .milliseconds(30))
        h.now = at(13, 8)
        let tick = Task { await model.tick() }
        try? await Task.sleep(for: .milliseconds(30))
        await reading.value
        await tick.value
        #expect(h.shown.map(\.kind) == [.leaveSoon])
    }

    @Test func elWidgetNoRecibeEnlacesNiDirecciones() async throws {
        let h = Harness()
        h.reader.events = [DayEvent(id: "yo@example.com/1", title: "Física", start: at(15), end: at(16),
                                    url: URL(string: "https://example.com/evento"), calendarID: "yo@example.com", calendarName: "yo@example.com")]
        h.reader.mails = [MailItem(id: "m", threadID: "t", fromName: "García", fromAddress: "garcia@example.com", subject: "Jueves", snippet: "", date: at(12),
                                   url: URL(string: "https://mail.google.com/mail/?authuser=yo@example.com"))]
        let model = h.model()
        await model.startAndWait()
        await model.widgets?.settle()
        let deck = try #require(h.widgets.loadWidgetDeck())
        guard case .event(let next)? = deck.next.value(at: at(13)) else { Issue.record("sin lo siguiente"); return }
        #expect(next.title == "Física")
        let text = String(decoding: try JSONEncoder().encode(deck), as: UTF8.self)
        #expect(!text.contains("example.com") && !text.contains("mail.google"))
    }

    @Test func cadaCosaDelEjemploConSuColor() {
        let events = SampleData.snapshot(now: at(13), calendar: calendar).events
        // Lo enseñan los widgets. La semana repite clases: cada cosa sale siempre con el suyo, y las de hoy no se confunden.
        for same in Dictionary(grouping: events, by: \.title).values {
            #expect(Set(same.map { $0.colorHex }).count == 1)
        }
        let today = events.filter { calendar.isDate($0.start, inSameDayAs: at(13)) }
        #expect(today.count == 3 && Set(today.map { $0.colorHex }).count == today.count)
    }
}

@Suite struct ShellTests {
    @Test func soloSeEntiendenLosEnlacesDeLosWidgets() {
        #expect(WidgetLink(URL(string: "nimbus://panel")!) == .window)
        for other in ["nimbus://panel/x", "nimbus://panel?a=1", "nimbus://settings", "nimbus:panel", "https://panel", "nimbus://user@panel", "nimbus://panel/responder/x"] {
            #expect(WidgetLink(URL(string: other)!) == nil)
        }
    }

    @Test func textoDeLaBarraSoloSiFaltanDiezMinutos() {
        let snapshot = Snapshot(generatedAt: at(13), events: [DayEvent(id: "a", title: "Física", start: at(14), end: at(15))])
        #expect(StatusIcon.countdown(snapshot, now: at(13, 45)) == nil)
        #expect(StatusIcon.countdown(snapshot, now: at(13, 52)) == "8 min")
        #expect(StatusIcon.countdown(snapshot, now: at(14)) == nil)
    }
}
