import AppKit
import Carbon
import NimbusCore
import NimbusGoogle
import Testing

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Madrid")!
    return c
}()

private func at(_ h: Int, _ m: Int = 0, _ s: Int = 0, day: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2027, month: 1, day: 12 + day, hour: h, minute: m, second: s))!
}

private let mail = MailItem(id: "m", threadID: "t", fromName: "García", fromAddress: "garcia@example.com", subject: "Jueves", snippet: "", date: at(12))

/// Reglas de mentira: enseñan lo justo para ver qué le llega a la ventana.
private final class FakeBoards: BoardMaking, @unchecked Sendable {
    var inputs: [BoardInput] = []
    var blocks = [WorkBlock(id: "b1", taskID: "a", title: "Problemas", start: at(16), end: at(17))]
    var startSeconds = 45 * 60

    func today(_ i: BoardInput) -> TodayBoard {
        inputs.append(i)
        guard i.work.done["a"] == nil else { return TodayBoard() }
        let running = i.work.session?.taskID == "a"
        return TodayBoard(task: TaskCard(id: "a", title: "Problemas", tone: .orange, lines: [], isRunning: running, startSeconds: i.work.left["a"] ?? startSeconds))
    }
    func week(_ i: BoardInput) -> WeekBoard { WeekBoard(days: [], hasReservations: !i.work.reserved.isEmpty, isProposing: i.proposal != nil) }
    func courses(_ i: BoardInput) -> [CourseCard] { [] }
    func plan(_ i: BoardInput) -> WeekPlan { WeekPlan(blocks: blocks) }
    func suggestions(_ i: BoardInput) -> [Suggestion] { [] }
    func answer(_ kind: Suggestion.Kind, _ i: BoardInput) -> LocalAnswer { LocalAnswer(text: "vale") }
    func reply(to mailID: String, _ i: BoardInput) -> ReplyDraft? { nil }
}

private final class FakeWork: WorkStoring, @unchecked Sendable {
    var book = WorkBook()
    var saves = 0
    func loadWork() -> WorkBook { book }
    func save(_ w: WorkBook) throws { book = w; saves += 1 }
}

private final class Sender: ReplySending, @unchecked Sendable {
    var error: MailSendError?
    var tried: [OutgoingReply] = []
    func send(_ reply: OutgoingReply) async throws {
        tried.append(reply)
        if let error { throw error }
    }
}

private final class Auth: AuthControlling, @unchecked Sendable {
    var current: GoogleAuth.State = .connected
    var address: String? = "alex@example.com"
    var hasClientFile = true
    var stateFails = false
    var refusesSending = false
    var asked = 0
    func importClientFile(_ url: URL) throws {}
    func state() async throws -> GoogleAuth.State {
        if stateFails { throw GoogleError.offline }
        return current
    }
    func connect() async throws -> Set<GoogleScope> { current = .connected; return Set(GoogleScope.allCases) }
    func disconnect() async throws -> Bool { current = .notConnected; return true }
    func accountAddress() async -> String? { address }
    func authorizeSending() async throws {
        asked += 1
        if refusesSending { throw GoogleAuth.ConnectError.sendNotGranted }
    }
}

private final class Reader: GoogleReading, @unchecked Sendable {
    var events: [DayEvent] = []
    var statuses: [Source: SourceStatus] = [.calendar: .init(state: .ok), .classroom: .init(state: .ok), .gmail: .init(state: .ok)]
    func refresh(previous: Snapshot?, now: Date, calendar: Calendar) async -> Snapshot {
        Snapshot(generatedAt: now, events: events, assignments: [Assignment(id: "a", courseID: "c", courseName: "Cálculo", title: "Problemas", due: nil)], mails: [mail],
                 statuses: statuses)
    }
}

@MainActor private final class Harness {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nimbus-window-\(UUID().uuidString)")
    let auth = Auth()
    let reader = Reader()
    let boards = FakeBoards()
    /// Las reglas de verdad, cuando hacen falta.
    var rules: BoardMaking?
    let work = FakeWork()
    let sender = Sender()
    /// Cada fotograma de la cuenta es medio segundo: no se espera de verdad.
    var frames = 0.0
    var now = at(13)
    var seen: Date?
    var said = false
    var shown: [Notice] = []
    var opened: [URL] = []
    var toast: Duration = .seconds(30)

    var environment: AppEnvironment {
        var env = AppEnvironment(auth: auth, reader: reader)
        env.store = FileStore(directory: folder)
        env.now = { [self] in now }
        env.calendar = { calendar }
        env.boards = rules ?? boards
        env.workStore = work
        env.replySender = sender
        env.replyClock = ReplyClock(now: { [self] in frames }, frame: { [self] in frames += 0.5; await Task.yield() })
        env.showNotice = { [self] notice, _ in shown.append(notice); return .expired }
        env.openURL = { [self] in opened.append($0) }
        env.loadWindowSeen = { [self] in seen }
        env.saveWindowSeen = { [self] in seen = $0 }
        env.reserveNoticeSaid = { [self] in said }
        env.markReserveNoticeSaid = { [self] in said = true }
        env.toastDuration = toast
        return env
    }

    func start(settings: AppSettings = AppSettings()) async -> (AppModel, WindowModel) {
        try? FileStore(directory: folder).save(settings)
        let app = AppModel(environment: environment)
        let model = WindowModel(app: app)
        await app.startAndWait()
        await wait { model.screen == .today }
        return (app, model)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }
}

/// Lo que llega por observación tarda una vuelta.
@MainActor private func wait(_ condition: () -> Bool) async {
    for _ in 0..<400 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
    #expect(condition())
}

@MainActor @Suite struct WindowModelTests {
    @Test func sinCuentaNiEjemploEmpieza() async {
        let h = Harness()
        h.auth.current = .notConnected
        let app = AppModel(environment: h.environment)
        let model = WindowModel(app: app)
        await app.startAndWait()
        await wait { model.status?.text == "Sin conectar" }
        #expect(model.screen == .start)
        model.go(.week)
        model.ask()
        model.back()
        #expect(model.screen == .start)
        app.showSample()
        await wait { model.screen == .today }
        #expect(model.status == StatusPill(text: "Ejemplo", actionTitle: "Quitar", action: .leaveSample))
        model.act(on: model.status!)
        await wait { model.screen == .start }
    }

    @Test func elTiempoDelEjemploTambienEsInventado() {
        var env = AppEnvironment.inert
        env.now = { at(13) }
        env.calendar = { calendar }
        let app = AppModel(environment: env)
        app.showSample()
        let next = WindowModel(app: app).today.next
        #expect(next?.title == "Física" && next?.lines.last == "Llueve al salir.")
        #expect(app.eventWeather.isEmpty)
    }

    @Test func empezarDejarYSeguir() async {
        let h = Harness()
        let (_, model) = await h.start()
        model.startTask()
        #expect(h.work.book.session == WorkSession(taskID: "a", startedAt: at(13), seconds: 45 * 60))
        #expect(model.today.task?.isRunning == true)
        h.now = at(13, 10)
        model.leaveTask()
        #expect(h.work.book.session == nil)
        #expect(h.work.book.left["a"] == 35 * 60)
        model.startTask()
        #expect(h.work.book.session?.seconds == 35 * 60)
        #expect(h.work.book.left["a"] == nil)
        // A cero no se marca nada ni se guarda un resto.
        h.now = at(15)
        model.tick()
        #expect(h.work.book.done.isEmpty)
        model.leaveTask()
        #expect(h.work.book.left["a"] == nil)
    }

    @Test func elCalculoDeLaPersona() async {
        let h = Harness()
        let (_, model) = await h.start()
        model.setMinutes(90, task: "a")
        #expect(h.work.book.minutes["a"] == 90)
        model.startTask()
        h.now = at(13, 10)
        model.setMinutes(105, task: "a")
        #expect(h.work.book.session?.secondsLeft(now: h.now) == 95 * 60)
        model.setMinutes(0, task: "a")
        #expect(h.work.book.minutes["a"] == 15)
        model.setMinutes(nil, task: "a")
        #expect(h.work.book.minutes["a"] == nil)
    }

    /// El modo reloj: ni el tiempo ni la cara de una tarea se pierden al dejarla, cerrar la app o deshacer «Hecho».
    @Test func laConcentracionConservaSuCaraYSuTiempo() async {
        let h = Harness()
        var settings = AppSettings()
        let course = Course(name: "Álgebra", totalLessons: 10, doneLessons: 2, minutesPerLesson: 35)
        settings.courses = [course]
        var (app, model) = await h.start(settings: settings)
        #expect(FocusFace.current(in: model) == nil)
        model.startTask("a")
        #expect(FocusFace.current(in: model) == .blocks)
        h.now = at(13, 10)
        model.leaveTask()
        h.now = at(13, 40)
        model.startTask("a")
        #expect(FocusFace.current(in: model) == .blocks)
        #expect(model.runningSession?.secondsLeft(now: h.now) == 35 * 60 && model.focus(of: "a")?.total == 45 * 60)
        // Se cierra la app y se abre cinco minutos después.
        h.now = at(13, 45)
        (app, model) = await h.start(settings: settings)
        #expect(FocusFace.current(in: model) == .blocks)
        #expect(model.runningSession?.secondsLeft(now: h.now) == 30 * 60 && model.focus(of: "a")?.total == 45 * 60)
        model.finishTask("a")
        model.toast?.undo?()
        model.startTask("a")
        #expect(FocusFace.current(in: model) == .blocks && model.runningSession?.seconds == 30 * 60)
        // Otra tarea, el otro turno. Volver a la de antes no lo gasta.
        model.startTask("course:\(course.id.uuidString)")
        #expect(FocusFace.current(in: model) == .face)
        model.startTask("a")
        #expect(FocusFace.current(in: model) == .blocks)
        // Acabado el tiempo no queda nada que seguir: es una concentración nueva y le toca la que no salió la última vez.
        h.now = at(15)
        model.leaveTask()
        #expect(model.lastFocusFace == "face")
        model.startTask("a")
        #expect(model.focus(of: "a")?.face == nil)
        #expect(FocusFace.current(in: model) == .blocks && model.lastFocusFace == "blocks")
        _ = app
    }

    /// La cuenta se enseña en minutos: recalcular cada segundo no cambiaba nada de lo que se ve.
    @Test func conTareaEnMarchaAvanzaCuandoCambiaLaCuenta() async {
        let h = Harness()
        let (_, model) = await h.start()
        h.now = at(13, 0, 20)
        model.tick()
        #expect(model.now == at(13))
        model.startTask()
        h.now = at(13, 0, 21)
        model.tick()
        #expect(model.now == at(13, 0, 20))
        h.now = at(13, 1, 20)
        model.tick()
        #expect(model.now == at(13, 1, 20))
    }

    @Test func hechaSeDeshace() async {
        let h = Harness()
        let (_, model) = await h.start()
        model.startTask()
        model.planWeek()
        model.reservePlan()
        h.now = at(13, 5)
        model.finishTask()
        #expect(h.work.book.done["a"] == at(13, 5))
        #expect(h.work.book.session == nil)
        #expect(h.work.book.reserved.isEmpty)
        #expect(model.toast?.text == "Hecho. Entrégalo en Classroom.")
        model.toast?.undo?()
        #expect(model.toast == nil)
        #expect(h.work.book.done["a"] == nil)
        #expect(h.work.book.reserved.map(\.id) == ["b1"])
        #expect(h.work.book.left["a"] == 40 * 60)
    }

    @Test func planificarReservarYQuitar() async {
        let h = Harness()
        let (_, model) = await h.start()
        model.go(.week)
        model.planWeek()
        #expect(model.week.isProposing)
        #expect(h.work.book.reserved.isEmpty)
        model.back()
        #expect(model.screen == .week && !model.week.isProposing)
        model.planWeek()
        model.reservePlan()
        #expect(model.toast?.text == "Reservado solo aquí, no en Google.")
        #expect(h.said)
        model.toast?.undo?()
        #expect(h.work.book.reserved.isEmpty && model.week.isProposing)
        model.reservePlan()
        #expect(model.toast?.text == "Reservado.")
        model.removeReservation()
        #expect(h.work.book.reserved.isEmpty)
        model.toast?.undo?()
        #expect(h.work.book.reserved.count == 1)
    }

    @Test func yaEstaYLuegoSeDeshacen() async {
        let h = Harness()
        let (_, model) = await h.start()
        let card = WaitingCard(id: "m", title: "¿Jueves?", detail: "", actionTitle: "Responder", action: .reply(mailID: "m"))
        model.act(on: card)
        #expect(model.screen == .assistant && model.assistant == .reply(mailID: "m", at: nil))
        model.snooze("m")
        #expect(model.screen == .today)
        #expect(h.work.book.snoozed["m"] == at(16))
        model.toast?.undo?()
        #expect(h.work.book.snoozed.isEmpty)
        model.dismiss(card)
        #expect(h.work.book.handled["m"] != nil)
        model.toast?.undo?()
        #expect(h.work.book.handled.isEmpty)
        var fixed = card
        fixed.canDismiss = false
        model.dismiss(fixed)
        #expect(h.work.book.handled.isEmpty)
    }

    @Test func escVuelveADondeSeEstaba() async {
        let h = Harness()
        let (_, model) = await h.start()
        model.go(.courses)
        model.ask("hola")
        model.reply(to: "m")
        model.back()
        #expect(model.screen == .courses)
        model.back()
        #expect(model.screen == .today)
        model.go(.week)
        model.greet(.sameDay)
        model.back()
        #expect(model.screen == .today)
        model.reply(to: "m")
        model.greet(.sameDay)
        #expect(model.assistant == .reply(mailID: "m", at: nil))
    }

    @Test func elCursoSeDeshace() async {
        let h = Harness()
        var settings = AppSettings()
        let course = Course(name: "Álgebra", totalLessons: 3, doneLessons: 1)
        settings.courses = [course]
        let (app, model) = await h.start(settings: settings)
        model.lessonDone(course.id)
        #expect(app.settings.courses[0].doneLessons == 2)
        #expect(model.toast?.text == "Lección 2 hecha.")
        model.toast?.undo?()
        #expect(app.settings.courses[0].doneLessons == 1)
        model.finishTask("course:\(course.id.uuidString)")
        #expect(app.settings.courses[0].doneLessons == 2)
        #expect(h.work.book.done.isEmpty)
    }

    @Test func elAsistenteHaceLoQueOfrece() async {
        let h = Harness()
        let (_, model) = await h.start()
        model.ask()
        #expect(model.answer(.plan).text == "vale")
        model.perform(.showWeek(at(0)))
        #expect(model.screen == .week && model.week.isProposing)
        model.ask()
        model.perform(.reservePlan)
        #expect(model.screen == .week && h.work.book.reserved.count == 1)
        model.ask()
        model.perform(.startTask("a"))
        #expect(model.screen == .today && h.work.book.session?.taskID == "a")
    }

    @Test func losAvisosDuranYEsperan() async {
        let h = Harness()
        h.toast = .milliseconds(80)
        let (_, model) = await h.start()
        model.say("Uno")
        model.holdToast(true)
        try? await Task.sleep(for: .milliseconds(160))
        #expect(model.toast?.text == "Uno")
        model.holdToast(false)
        await wait { model.toast == nil }
    }

    @Test func seRecalculaCuandoCambiaLaFotoOLosAjustes() async {
        let h = Harness()
        let (app, model) = await h.start()
        h.reader.events = [DayEvent(id: "e", title: "Física", start: at(15), end: at(16))]
        await app.refresh()
        await wait { h.boards.inputs.last?.snapshot.events.count == 1 }
        app.settings.userName = "Alex"
        await wait { h.boards.inputs.last?.settings.userName == "Alex" }
        #expect(model.status == nil)
    }

    @Test func prepararElEnvio() async {
        let h = Harness()
        let (_, model) = await h.start()
        #expect(model.outgoing("Vale", to: "m", at: at(16)) == OutgoingReply(mailID: "m", threadID: "t", text: "Vale", at: at(16), recipients: ["garcia@example.com"]))
        #expect(model.outgoing("  \n", to: "m", at: nil) == nil)
        #expect(model.outgoing("Vale", to: "otro", at: nil) == nil)
        model.keep("Hola", for: "m")
        #expect(h.work.book.drafts["m"] == "Hola")
        model.keep(" ", for: "m")
        #expect(h.work.book.drafts.isEmpty)
    }

    @Test func loEnviadoSeApuntaYSeDice() async {
        let h = Harness()
        let (_, model) = await h.start()
        model.keep("Vale", for: "m")
        model.outbox.onChange(.sent(mailID: "m"))
        #expect(h.work.book.answered["m"] == at(13))
        #expect(h.work.book.drafts.isEmpty)
        #expect(model.toast?.text == "Enviado.")
    }

    @Test func enviarDePrincipioAFin() async {
        let h = Harness()
        let (_, model) = await h.start()
        model.reply(to: "m")
        model.send("Vale", to: "m", at: at(16))
        #expect(model.sending == .holding(mailID: "m") && h.work.book.drafts["m"] == "Vale")
        await wait { model.sending == .sent(mailID: "m") }
        #expect(h.sender.tried == [OutgoingReply(mailID: "m", threadID: "t", text: "Vale", at: at(16), recipients: ["garcia@example.com"])])
        #expect(h.work.book.answered["m"] != nil && h.work.book.drafts.isEmpty)
        model.back()
        #expect(model.sending == .idle)
    }

    @Test func elPermisoSePideAlEnviarYLuegoSale() async {
        let h = Harness()
        let (_, model) = await h.start()
        h.sender.error = .needsPermission
        h.auth.refusesSending = true
        model.send("Vale", to: "m", at: nil)
        await wait { model.sending == .needsPermission(mailID: "m") }
        #expect(h.auth.asked == 0)
        model.givePermission()
        await wait { model.toast != nil }
        #expect(model.sending == .needsPermission(mailID: "m") && h.sender.tried.count == 1 && h.work.book.drafts["m"] == "Vale")
        h.auth.refusesSending = false
        h.sender.error = nil
        model.givePermission()
        await wait { h.work.book.answered["m"] != nil }
        #expect(h.sender.tried.count == 2 && h.auth.asked == 2)
    }

    @Test func loQueNoSeSabeSiHaSalidoSigueALaVista() async {
        let h = Harness()
        let (_, model) = await h.start()
        h.sender.error = .unknown
        model.reply(to: "m")
        model.send("Vale", to: "m", at: nil)
        await wait { model.sending == .unsure(mailID: "m") }
        model.back()
        #expect(model.screen == .today && model.sending == .unsure(mailID: "m"))
        // «Ya está» en la tarjeta del envío aparta también su correo.
        model.dismiss(WaitingCard(id: "send:m", title: "", detail: "", actionTitle: "", action: .retrySend))
        #expect(model.sending == .idle && h.work.book.handled["mail:m"] != nil && h.work.book.answered.isEmpty)
        model.toast?.undo?()
        #expect(h.work.book.handled.isEmpty && h.sender.tried.count == 1)
    }

    @Test func siSeParaLaCuentaSeDice() async {
        let h = Harness()
        let (_, model) = await h.start()
        model.send("Vale", to: "m", at: nil)
        model.undoSend()
        #expect(model.toast == nil && h.work.book.drafts["m"] == "Vale")
        model.send("Vale", to: "m", at: nil)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
        #expect(model.sending == .failed(mailID: "m", reason: "Se ha parado la cuenta atrás. No ha salido nada.") && h.sender.tried.isEmpty)
    }

    @Test func elEjemploLlevaOtroCuadernoQueNoSeGuarda() async {
        let h = Harness()
        h.work.book.minutes["a"] = 30
        let (app, model) = await h.start()
        app.showSample()
        model.startTask()
        #expect(h.boards.inputs.last?.work.session?.taskID == "a")
        #expect(h.boards.inputs.last?.work.minutes == SampleData.work.minutes)
        model.planWeek()
        model.reservePlan()
        #expect(!h.said)
        #expect(h.work.saves == 0)
        app.hideSample()
        model.go(.today)
        #expect(h.boards.inputs.last?.work.minutes == ["a": 30])
        #expect(h.boards.inputs.last?.work.session == nil)
        #expect(model.toast == nil)
    }

    @Test func desconectarBorraElCuadernoYCierraElAsistente() async {
        let h = Harness()
        let (app, model) = await h.start()
        app.settings.settle("Botánica")
        model.startTask()
        model.finishTask()
        model.reply(to: "m")
        let undo = model.toast?.undo
        await app.disconnect()
        #expect(app.settings.settledCourses.isEmpty)
        #expect(h.work.book == WorkBook())
        await wait { model.screen == .start }
        #expect(model.toast == nil)
        // Ni un deshacer ni un envío de antes escriben ya nada.
        undo?()
        model.outbox.onChange(.sent(mailID: "m"))
        #expect(h.work.book == WorkBook())
    }

    @Test func reconectarLaMismaCuentaNoBorraYOtraSi() async {
        let h = Harness()
        h.auth.current = .needsReconnect
        let (app, model) = await h.start()
        model.keep("Hola", for: "m")
        await app.connect()
        #expect(h.work.book.drafts["m"] == "Hola")
        h.auth.address = "otra@example.com"
        await app.connect()
        #expect(h.work.book.drafts.isEmpty)
    }

    @Test func alArrancarSinPermisoNoQuedaCuaderno() async {
        let h = Harness()
        h.auth.current = .notConnected
        h.work.book.drafts["m"] = "Hola"
        let app = AppModel(environment: h.environment)
        let model = WindowModel(app: app)
        await app.startAndWait()
        #expect(h.work.book == WorkBook())
        await wait { model.screen == .start }
    }

    @Test func soloSeLimpiaLoViejo() {
        var book = WorkBook()
        let old = at(13, day: -31), recent = at(13, day: -29)
        book.done = ["v": old, "n": recent]
        book.snoozed = ["v": old, "n": recent]
        book.answered = ["v": old, "n": recent]
        book.handled = ["v": old, "n": recent]
        book.reserved = [WorkBlock(id: "v", taskID: "a", title: "", start: at(9), end: at(10)), WorkBlock(id: "n", taskID: "a", title: "", start: at(12), end: at(14))]
        book.minutes = ["a": 30]
        book.drafts = ["m": "Hola"]
        let kept = WindowModel.cleaned(book, now: at(13))
        #expect(Set(kept.done.keys) == ["n"] && Set(kept.snoozed.keys) == ["n"] && Set(kept.answered.keys) == ["n"] && Set(kept.handled.keys) == ["n"])
        #expect(kept.reserved.map(\.id) == ["n"])
        #expect(kept.minutes == ["a": 30] && kept.drafts == ["m": "Hola"])
    }

    @Test func elCuadernoSobreviveAReconectarEnElMismoArchivo() async {
        let h = Harness()
        h.auth.current = .needsReconnect
        var env = h.environment
        env.workStore = env.store
        let app = AppModel(environment: env)
        let model = WindowModel(app: app)
        await app.startAndWait()
        await wait { model.screen == .today }
        model.keep("Hola", for: "m")
        await app.connect()
        #expect(env.store?.loadWork().drafts["m"] == "Hola")
        await app.disconnect()
        #expect(env.store?.loadWork() == WorkBook())
    }

    @Test func saludaAlAbrirTrasUnasHoras() async {
        let h = Harness()
        let (_, model) = await h.start()
        model.windowDidOpen()
        #expect(model.screen == .today)
        model.windowDidClose()
        h.now = at(14)
        model.windowDidOpen()
        #expect(model.screen == .today)
        model.windowDidClose()
        h.now = at(19)
        model.windowDidOpen()
        #expect(model.assistant == .greeting(.sameDay) && model.screen == .assistant)
        model.windowDidClose()
        #expect(model.screen == .today)
    }

    @Test func conLaVentanaDelanteElSaludoVaDentro() async {
        let h = Harness()
        let (app, model) = await h.start()
        app.isWindowInSight = true
        app.isWindowInFront = { true }
        app.onGreetInWindow = { model.greet($0) }
        let notices = h.shown.count
        await app.greet(.sameDay)
        #expect(model.assistant == .greeting(.sameDay) && model.screen == .assistant)
        #expect(h.shown.count == notices)
    }

    // MARK: La cápsula

    @Test(arguments: [
        ([Source.gmail: SourceStatus.State.offline, .calendar: .offline], "Sin conexión: no he podido leer Calendar ni Gmail.", StatusPill.Action.retry),
        ([.classroom: .failed("Google no responde.")], "No he podido leer Classroom. Google no responde.", .retry),
        ([.classroom: .failed("x"), .gmail: .missingPermission], "No he podido leer Classroom ni Gmail.", .reconnect),
        ([.gmail: .missingPermission], "Falta el permiso de Gmail. Marca su casilla al conectar.", .reconnect),
        ([.classroom: .failed("Falta activar Classroom en tu proyecto de Google.")], "Falta activar Classroom en tu proyecto de Google.", .enableAPIs),
        ([.calendar: .needsReconnect], "Calendar pide volver a conectar.", .reconnect),
        ([.calendar: .partial("No he podido leer uno de tus calendarios.")], "No he podido leer uno de tus calendarios.", .retry),
        ([.calendar: .failed(SourceStatus.noCalendars)], SourceStatus.noCalendars, .none),
    ])
    func unaFuenteCaidaSeDice(states: [Source: SourceStatus.State], text: String, action: StatusPill.Action) async {
        let h = Harness()
        for (source, state) in states { h.reader.statuses[source] = SourceStatus(state: state) }
        let (_, model) = await h.start()
        await wait { model.status != nil }
        #expect(model.status?.text == text)
        #expect(model.status?.action == action)
    }

    @Test func estadosDeLaCuenta() {
        func pill(_ connection: AppModel.Connection, error: String? = nil, file: Bool = true, refreshing: Bool = false, unknown: Bool = false, snapshot: Snapshot? = nil) -> StatusPill? {
            let app = AppModel(testing: snapshot, plan: nil, settings: AppSettings(), connection: connection, connectionError: error, hasClientFile: file,
                               isRefreshing: refreshing, connectionIsUnknown: unknown)
            return StatusPill.current(app: app, now: at(13), calendar: calendar)
        }
        let read = Snapshot(generatedAt: at(9), statuses: [.calendar: .init(state: .offline, lastSuccess: at(9, 10))])
        #expect(pill(.notConnected)?.action == .connect)
        #expect(pill(.notConnected, file: false)?.action == .openGuide)
        #expect(pill(.notConnected, error: "No se ha completado.")?.text == "No se ha completado.")
        #expect(pill(.notConnected, error: "Quítalo en myaccount.google.com/permissions.")?.action == .openPermissions)
        #expect(pill(.connecting)?.action == .cancelConnect)
        #expect(pill(.notConnected, unknown: true)?.text == "Comprobando la cuenta.")
        #expect(pill(.notConnected, error: AppModel.keychainProblem, unknown: true)?.action == .retry)
        #expect(pill(.needsReconnect, snapshot: read)?.action == .reconnect)
        #expect(pill(.connected, refreshing: true)?.text == "Leyendo. La primera vez tarda un poco.")
        #expect(pill(.connected)?.action == .retry)
        #expect(pill(.connected, snapshot: read)?.text == "Sin conexión: no he podido leer Calendar. Lo último es de las 9:10.")
        #expect(pill(.connected, error: "Algo.", snapshot: read)?.text == "Algo.")
        var sample = read
        sample.isSample = true
        #expect(pill(.notConnected, snapshot: sample)?.text == "Ejemplo")
        #expect(pill(.notConnected, error: "Algo.", snapshot: sample)?.text.hasPrefix("Ejemplo") == true)
    }

    @Test func elAspectoSeGuardaYUnoDesconocidoNoRompeNada() throws {
        var settings = AppSettings()
        #expect(settings.look == .automatic)
        settings.look = .light
        settings.userName = "Alex"
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(AppSettings.self, from: data) == settings)
        let odd = Data(#"{"look":"neon","userName":"Alex"}"#.utf8)
        let read = try JSONDecoder().decode(AppSettings.self, from: odd)
        #expect(read.look == .automatic && read.userName == "Alex")
    }
}

@MainActor private final class FakeDisplay {
    var state = MainWindow.State()
    var active = false
    var policies: [NSApplication.ActivationPolicy] = []
    var others = false
    var iconHidden = false
    var quits = 0

    var host: MainWindow.Host {
        var host = MainWindow.Host()
        host.setPolicy = { [self] in policies.append($0) }
        host.activate = { [self] in active = true }
        host.isActive = { [self] in active }
        host.present = { [self] _ in state = .init(isVisible: true, isKey: true, isUncovered: true) }
        host.dismiss = { [self] _ in state = .init() }
        host.state = { [self] _ in state }
        host.hasOthers = { [self] _ in others }
        host.isIconHidden = { [self] in iconHidden }
        host.finishQuitting = { [self] in quits += 1 }
        host.closing = .zero
        return host
    }
}

/// La ventana se crea, pero nunca se enseña.
@MainActor @Suite struct MainWindowTests {
    private func make() async -> (Harness, AppModel, WindowModel, FakeDisplay, MainWindow) {
        _ = NSApplication.shared
        let h = Harness()
        let (app, model) = await h.start()
        let screen = FakeDisplay()
        return (h, app, model, screen, MainWindow(model: model, autosaveName: nil, host: screen.host))
    }

    private func centers(_ window: NSWindow) -> [CGPoint] {
        [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].map {
            let button = window.standardWindowButton($0)!
            let frame = button.convert(button.bounds, to: nil)
            return CGPoint(x: frame.midX, y: window.frame.height - frame.midY)
        }
    }

    @Test func avisaAlEmpezarYAlDejarDeVerse() async {
        let (h, app, model, screen, _) = await make()
        _ = (h, app)
        var seen: [Bool] = []
        var host = screen.host
        host.sightChanged = { seen.append($0) }
        let main = MainWindow(model: model, autosaveName: nil, host: host)
        main.show()
        main.updateSight()
        main.hide()
        #expect(seen == [true, false])
    }

    @Test func forma() async {
        let (_, _, _, _, main) = await make()
        let window = main.window
        #expect(window.styleMask.isSuperset(of: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]))
        #expect(window.titlebarAppearsTransparent && window.titleVisibility == .hidden)
        #expect(window.contentMinSize == NSSize(width: 400, height: 520))
        #expect(window.frame.size == NSSize(width: 900, height: 640))
        #expect(window.contentView?.frame.height == 640)
        #expect(!window.isVisible)
    }

    @Test func losBotonesVanCentradosEnLaBarraDe52() async {
        let (_, _, _, _, main) = await make()
        let expected = [CGPoint(x: 26, y: 26), CGPoint(x: 46, y: 26), CGPoint(x: 66, y: 26)]
        #expect(centers(main.window) == expected)
        main.window.setContentSize(NSSize(width: 420, height: 600))
        main.window.layoutIfNeeded()
        #expect(centers(main.window) == expected)
    }

    @Test func losBotonesSiguenAhiAlCambiarElAspecto() async {
        let (_, app, _, _, main) = await make()
        app.settings.look = .light
        app.settings.agentName = "Otro"
        await wait { main.window.appearance?.name == .aqua }
        // El nombre del personaje no es el de la app.
        #expect(main.window.title == "Bob-0")
        #expect(centers(main.window).map(\.x) == [26, 46, 66] && centers(main.window).allSatisfy { $0.y == 26 })
    }

    @Test func laBarraNoSeQuedaConLosClics() async {
        let (_, _, _, _, main) = await make()
        main.show()
        main.window.layoutIfNeeded()
        let content = main.window.contentView!.subviews[0]
        for x in [200.0, 500, 860] {
            let hit = main.window.contentView!.superview!.hitTest(NSPoint(x: x, y: main.window.frame.height - 26))
            #expect(hit?.isDescendant(of: content) == true)
        }
    }

    @Test func enseñarYEsconder() async {
        let (h, app, _, screen, main) = await make()
        main.toggle()
        #expect(screen.policies == [.regular])
        #expect(app.isWindowInSight && main.isInFront)
        #expect(h.seen == at(13))
        // Detrás de otra app: pasa delante, no se esconde.
        screen.active = false
        main.toggle()
        #expect(screen.policies == [.regular, .regular] && screen.state.isVisible)
        main.toggle()
        #expect(screen.policies.last == .accessory && !screen.state.isVisible && !app.isWindowInSight)
    }

    /// Con la barra llena el icono queda detrás de la muesca, y sin Dock no habría forma de volver.
    @Test func siElIconoNoCabeSeQuedaEnElDock() async {
        let (_, _, _, screen, main) = await make()
        screen.iconHidden = true
        main.iconDidMove()
        main.iconDidMove()
        #expect(screen.policies == [.regular], "también arrancando sin ventana")
        main.show()
        main.hide()
        #expect(screen.policies.last == .regular)
        // Deja sitio otra app.
        screen.iconHidden = false
        main.iconDidMove()
        #expect(screen.policies.last == .accessory)
        // Con la ventana abierta no se quita.
        main.show()
        main.iconDidMove()
        #expect(screen.policies.last == .regular)

        let right = CGRect(x: 848, y: 950, width: 664, height: 32)
        #expect(StatusIcon.isHidden(CGRect(x: 625, y: 945, width: 34, height: 37), rightOfNotch: right))
        #expect(!StatusIcon.isHidden(CGRect(x: 908, y: 945, width: 34, height: 37), rightOfNotch: right))
        #expect(!StatusIcon.isHidden(CGRect(x: 625, y: 945, width: 34, height: 37), rightOfNotch: nil), "sin muesca")
    }

    @Test func alIniciarLaSesionNoAbreLaVentana() {
        func launch(_ reason: OSType?) -> NSAppleEventDescriptor {
            let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenApplication), targetDescriptor: nil,
                                               returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
            if let reason { event.setParam(NSAppleEventDescriptor(enumCode: reason), forKeyword: AEKeyword(keyAEPropData)) }
            return event
        }
        #expect(AppDelegate.startedWithMac(launch(OSType(keyAELaunchedAsLogInItem))))
        #expect(!AppDelegate.startedWithMac(launch(nil)) && !AppDelegate.startedWithMac(nil))
    }

    /// Lo que se mueve solo en la escena no para con la ventana cerrada: se quita, y al abrir vuelve la misma.
    @Test func cerradaNoTieneEscena() async {
        let (_, _, _, _, main) = await make()
        #expect(!main.hasStage, "arrancar con el Mac no abre la ventana")
        main.show()
        let stage = main.window.contentView!.subviews.first
        #expect(main.hasStage && stage?.frame == main.window.contentView!.bounds)
        main.hide()
        await wait { !main.hasStage }
        main.window.setContentSize(NSSize(width: 500, height: 600))
        main.show()
        #expect(main.window.contentView!.subviews.first === stage && stage?.frame.size == NSSize(width: 500, height: 600))
        // Cerrar y volver a abrir enseguida no la deja vacía.
        main.hide()
        main.show()
        try? await Task.sleep(for: .milliseconds(30))
        #expect(main.hasStage)
    }

    /// Con Ajustes abiertos, dejar de ser una app normal los mandaría detrás de todo y sin menú.
    @Test func conAjustesAbiertosSigueSiendoUnaAppNormal() async {
        let (_, _, _, screen, main) = await make()
        main.show()
        screen.others = true
        main.hide()
        #expect(screen.policies == [.regular])
        // Se cierran los ajustes: ya solo queda el icono de la barra.
        screen.others = false
        NotificationCenter.default.post(name: NSWindow.willCloseNotification, object: NSWindow())
        await wait { screen.policies == [.regular, .accessory] }
        // Con la ventana delante, cerrar los ajustes no la quita del Dock.
        main.show()
        NotificationCenter.default.post(name: NSWindow.willCloseNotification, object: NSWindow())
        try? await Task.sleep(for: .milliseconds(30))
        #expect(screen.policies == [.regular, .accessory, .regular])
    }

    @Test func soloCuentaComoVistaSiDeVerdadSeVe() async {
        let (_, app, _, screen, main) = await make()
        main.show()
        screen.state.isUncovered = false
        main.windowDidChangeOcclusionState(Notification(name: NSWindow.didChangeOcclusionStateNotification))
        #expect(!app.isWindowInSight)
        screen.state.isUncovered = true
        main.updateSight()
        #expect(app.isWindowInSight)
        screen.state.isMiniaturized = true
        main.updateSight()
        #expect(!app.isWindowInSight)
        main.windowWillClose(Notification(name: NSWindow.willCloseNotification))
        #expect(screen.policies.last == .accessory)
    }

    @Test func elAspectoSigueAlAjuste() async {
        let (_, app, _, _, main) = await make()
        #expect(main.window.appearance == nil)
        app.settings.look = .color
        await wait { main.window.appearance?.name == .darkAqua }
        app.settings.look = .light
        await wait { main.window.appearance?.name == .aqua }
    }

    @Test func menuYEsc() async {
        let (_, _, model, _, main) = await make()
        let items = main.mainMenu().items.flatMap { $0.submenu?.items ?? [] }
        func key(_ title: String) -> String? { items.first { $0.title == title }?.keyEquivalent }
        #expect(key("Ajustes…") == "," && key("Actualizar") == "r" && key("Preguntar") == "k" && key("Volver") == "\u{1b}" && key("Cerrar") == "w")
        #expect(Screen.tabs.map { key($0.title) } == ["1", "2", "3", "4"])
        main.goToTab(items.first { $0.title == "Cursos" }!)
        #expect(model.screen == .courses)
        main.ask()
        #expect(model.screen == .assistant)
        main.window.cancelOperation(nil)
        #expect(model.screen == .courses)
        // Desde un campo de texto, Esc sube hasta la ventana.
        let text = NSTextView(frame: .zero)
        main.window.contentView!.addSubview(text)
        main.window.makeFirstResponder(text)
        text.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        #expect(model.screen == .today)
    }

    /// Cmd-Q en los 5 s de deshacer perdía la respuesta sin decir nada.
    @Test(.timeLimit(.minutes(1))) func salirEsperaALaRespuestaQueEstaSaliendo() async {
        let (h, _, model, screen, main) = await make()
        #expect(main.quit() == .terminateNow)
        model.send("Vale.", to: "m", at: nil)
        #expect(model.sending == .holding(mailID: "m"))
        #expect(main.quit() == .terminateLater && screen.quits == 0)
        await wait { screen.quits == 1 }
        #expect(h.sender.tried.count == 1 && model.sending != .holding(mailID: "m"))
        #expect(main.quit() == .terminateNow)
    }
}

@MainActor @Suite struct PlanWorkTests {
    private let id = PlanRenderCases.planID
    private var task: String { "course:\(id.uuidString)" }

    private func start(_ h: Harness) async -> (AppModel, WindowModel) {
        var settings = AppSettings()
        settings.courses = [PlanRenderCases.course(2)]
        h.rules = BoardMaker()
        return await h.start(settings: settings)
    }

    private func block(_ n: String, _ hour: Int, day: Int = 0) -> WorkBlock {
        WorkBlock(id: n, taskID: task, title: "Rumbo directo e inverso", start: at(hour, 0, day: day), end: at(hour + 2, 0, day: day))
    }

    @Test func marcarDesdeElPlanCierraLaSesionEnMarcha() async {
        let h = Harness()
        let (app, model) = await start(h)
        model.startTask(task)
        h.now = at(13, 0).addingTimeInterval(115 * 60)
        model.lessonDone(id)
        #expect(app.settings.courses[0].doneLessons == 3 && h.work.book.session == nil && h.work.book.left[task] == nil)
        model.toast?.undo?()
        #expect(app.settings.courses[0].doneLessons == 2 && h.work.book.left[task] == 5 * 60)
    }

    @Test func voyPorAquiCierraLaSesionYElDeshacerLaDevuelve() async {
        for isParked in [false, true] {
            let h = Harness()
            let (app, model) = await start(h)
            model.startTask(task)
            h.now = at(13, 0).addingTimeInterval(110 * 60)
            if isParked { model.leaveTask() }
            model.openPlan(id)
            model.goHere(19)
            #expect(model.plan?.now == 19 && h.work.book.session == nil && h.work.book.left[task] == nil, "\(isParked)")
            model.toast?.undo?()
            #expect(app.settings.courses[0].doneLessons == 2 && h.work.book.left[task] == 10 * 60, "\(isParked)")
        }
    }

    @Test func acabarAntesNoRecortaLaSiguiente() async {
        let h = Harness()
        let (_, model) = await start(h)
        model.startTask(task)
        #expect(h.work.book.session?.seconds == 7200)
        h.now = at(13, 0).addingTimeInterval(100 * 60)
        model.finishTask(task)
        #expect(h.work.book.session == nil && h.work.book.left[task] == nil)
        model.startTask(task)
        #expect(h.work.book.session?.seconds == 7200)
        // A medias y acabada después: el deshacer devuelve lo que quedaba.
        h.now = at(16, 0)
        model.leaveTask()
        let left = h.work.book.left[task]
        model.finishTask(task)
        #expect(h.work.book.left[task] == nil)
        model.toast?.undo?()
        #expect(left != nil && h.work.book.left[task] == left)
    }

    @Test func hacerUnaSesionSoloGastaUnaReserva() async {
        // En curso, más tarde hoy, y un día sin ninguna.
        for (now, spent) in [(at(14), "hoy"), (at(9), "hoy"), (at(13, 0, day: -1), nil as String?)] {
            let h = Harness()
            h.work.book.reserved = [block("hoy", 13), block("manana", 13, day: 1), block("jueves", 13, day: 2)]
            h.now = now
            let (_, model) = await start(h)
            model.finishTask(task)
            let left = h.work.book.reserved.map(\.id)
            #expect(left == ["hoy", "manana", "jueves"].filter { $0 != spent }, "\(now): \(left)")
            model.toast?.undo?()
            #expect(Set(h.work.book.reserved.map(\.id)) == ["hoy", "manana", "jueves"])
        }
    }

    @Test func laIAVeEnLaReservaElPasoDeAhora() async {
        let h = Harness()
        h.work.book.reserved = [block("manana", 13, day: 1)]
        let (app, model) = await start(h)
        app.settings.courses[0].setDone(20, at: at(13))
        let short = app.settings.courses[0].planNext?.short
        let titles = model.snapshotForAI(now: at(13)).events.filter { $0.id == "reserved:manana" }.map(\.title)
        #expect(short != "Rumbo directo e inverso" && titles == [short])
    }
}
