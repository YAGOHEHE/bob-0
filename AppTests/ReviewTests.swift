import AppKit
import NimbusCore
import NimbusGoogle
import Testing

// Intentos de romper la ventana, con las reglas de verdad y todo lo de fuera de mentira.

private let calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Madrid")!
    return c
}()

/// 12-1-2027 es martes.
private func at(_ h: Int, _ m: Int = 0, day: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2027, month: 1, day: 12 + day, hour: h, minute: m))!
}

private func letter(_ id: String, from: String = "García", thread: String? = nil, subject: String = "Tutoría", text: String = "", date: Date = at(12), fromMe: Bool = false) -> MailItem {
    MailItem(id: id, threadID: thread ?? "t-\(id)", fromName: from, fromAddress: "\(id)@example.com", subject: subject, snippet: text, date: date, isLastFromMe: fromMe)
}

private func homework(_ id: String, _ title: String, _ due: Date?) -> Assignment {
    Assignment(id: id, courseID: "c", courseName: "Cálculo", title: title, due: due)
}

private final class Auth: AuthControlling, @unchecked Sendable {
    var current: GoogleAuth.State = .connected
    var address: String? = "alex@example.com"
    var hasClientFile = true
    var asked = 0
    /// La persona sigue en el navegador.
    var isWaiting = false
    var refuses = false
    func importClientFile(_ url: URL) throws {}
    func state() async throws -> GoogleAuth.State { current }
    func connect() async throws -> Set<GoogleScope> { current = .connected; return Set(GoogleScope.reading) }
    func disconnect() async throws -> Bool { current = .notConnected; return true }
    func accountAddress() async -> String? { address }
    func authorizeSending() async throws {
        asked += 1
        let mine = asked
        while isWaiting, mine == asked { try await Task.sleep(for: .milliseconds(2)) }
        // Otro intento cancela el anterior.
        if mine != asked { throw GoogleError.cancelled }
        if refuses { throw GoogleAuth.ConnectError.denied }
    }
}

private final class Reader: GoogleReading, @unchecked Sendable {
    var events: [DayEvent] = []
    var assignments: [Assignment] = []
    var mails = [letter("m")]
    var down: [Source: SourceStatus.State] = [:]
    func refresh(previous: Snapshot?, now: Date, calendar: Calendar) async -> Snapshot {
        var statuses: [Source: SourceStatus] = [:]
        for s in [Source.calendar, .classroom, .gmail] { statuses[s] = SourceStatus(state: down[s] ?? .ok, lastSuccess: now) }
        return Snapshot(generatedAt: now, events: events, assignments: assignments, mails: mails, statuses: statuses)
    }
}

private final class Sender: ReplySending, @unchecked Sendable {
    var error: MailSendError?
    var tried: [OutgoingReply] = []
    /// Gmail tarda en contestar.
    var isSlow = false
    func send(_ reply: OutgoingReply) async throws {
        tried.append(reply)
        while isSlow { try? await Task.sleep(for: .milliseconds(2)) }
        if let error { throw error }
    }
}

@MainActor private final class Rig {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nimbus-review-\(UUID().uuidString)")
    let auth = Auth(), reader = Reader(), sender = Sender()
    var now = at(13)
    var frames = 0.0
    /// La cuenta de 5 s no avanza.
    var isFrozen = false
    var shown: [Notice] = []
    var store: FileStore { FileStore(directory: folder) }
    var book: WorkBook { store.loadWork() }

    var environment: AppEnvironment {
        var env = AppEnvironment(auth: auth, reader: reader)
        env.store = store
        env.workStore = store
        env.now = { [self] in now }
        env.calendar = { calendar }
        env.replySender = sender
        env.replyClock = ReplyClock(now: { [self] in frames }, frame: { [self] in
            while isFrozen { try? await Task.sleep(for: .milliseconds(2)) }
            frames += 0.5
            await Task.yield()
        })
        env.showNotice = { [self] notice, _ in shown.append(notice); return .expired }
        env.reserveNoticeSaid = { true }
        env.toastDuration = .seconds(60)
        return env
    }

    func start(settings: AppSettings = AppSettings()) async -> (app: AppModel, model: WindowModel) {
        try? store.save(settings)
        let app = AppModel(environment: environment)
        let model = WindowModel(app: app)
        await app.startAndWait()
        await until { model.screen != .start }
        return (app, model)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }
}

@MainActor private func until(_ what: Comment? = nil, _ condition: () -> Bool) async {
    for _ in 0..<400 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
    #expect(condition(), what)
}
/// Lo que llega por observación, ya recibido.
@MainActor private func settle() async { try? await Task.sleep(for: .milliseconds(60)) }

// MARK: - Enviar

@Suite(.timeLimit(.minutes(1))) @MainActor struct SendingReviewTests {
    @Test func reintentarEnviaLoUltimoEscrito() async {
        let r = Rig()
        r.sender.error = .needsPermission
        let (_, model) = await r.start()
        model.send("Vale, el jueves.", to: "m", at: nil)
        await until { model.sending == .needsPermission(mailID: "m") }
        r.sender.error = nil
        model.keep("Mejor el viernes.", for: "m")
        model.givePermission()
        await until { r.sender.tried.count == 2 }
        #expect(r.sender.tried.last?.text == "Mejor el viernes.")
    }

    @Test func siSeHaBorradoElTextoNoSeReintenta() async {
        let r = Rig()
        r.sender.error = .offline
        let (_, model) = await r.start()
        model.send("Vale.", to: "m", at: nil)
        await until { r.sender.tried.count == 1 && model.sending != .sending(mailID: "m") }
        r.sender.error = nil
        model.keep("", for: "m")
        model.retrySend()
        await settle()
        #expect(r.sender.tried.count == 1)
        #expect(model.toast != nil)
    }

    /// Dar permiso por un correo no reintenta otro que ha fallado mientras tanto.
    @Test func elPermisoSoloReintentaElCorreoPorElQueSePidio() async {
        let r = Rig()
        r.reader.mails = [letter("m"), letter("n", from: "Ruiz")]
        r.sender.error = .needsPermission
        let (_, model) = await r.start()
        model.send("Uno.", to: "m", at: nil)
        await until { model.sending == .needsPermission(mailID: "m") }
        r.auth.isWaiting = true
        model.givePermission()
        await until { r.auth.asked == 1 }
        model.dismiss(model.today.waiting!)
        r.sender.error = .offline
        model.send("Dos.", to: "n", at: nil)
        await until { if case .failed = model.sending { true } else { false } }
        r.sender.error = nil
        r.auth.isWaiting = false
        await settle()
        #expect(r.sender.tried.map(\.text) == ["Uno.", "Dos."], "nada se reintenta solo")
    }

    /// Cerrar la pestaña y volver a pulsar: el intento viejo no dice que se ha rechazado.
    @Test func pedirElPermisoDosVeces() async {
        let r = Rig()
        r.sender.error = .needsPermission
        let (_, model) = await r.start()
        model.send("Uno.", to: "m", at: nil)
        await until { model.sending == .needsPermission(mailID: "m") }
        r.auth.isWaiting = true
        model.givePermission()
        await until { r.auth.asked == 1 }
        model.givePermission()
        await until { r.auth.asked == 2 }
        await settle()
        #expect(model.toast == nil)
        r.sender.error = nil
        r.auth.isWaiting = false
        await until { r.sender.tried.count == 2 }
        await settle()
        #expect(r.sender.tried.count == 2 && r.book.answered["m"] != nil)
    }

    @Test func alCambiarDeCuentaNoQuedaNadaPorEnviar() async {
        let r = Rig()
        r.sender.error = .needsPermission
        let (app, model) = await r.start()
        model.send("Para la cuenta de antes.", to: "m", at: nil)
        await until { model.sending == .needsPermission(mailID: "m") }
        r.auth.address = "otra@example.com"
        await app.connect()
        await settle()
        #expect(model.sending == .idle && model.outbox.reply == nil)
        r.sender.error = nil
        model.givePermission()
        await settle()
        #expect(r.sender.tried.count == 1)
    }

    @Test func loQueVuelveTrasDesconectarSeDiceYNoSeQueda() async {
        for (error, word) in [(nil, "salido"), (MailSendError.needsReconnect, "No se ha enviado"), (.unknown, "No sé si ha salido")] {
            let r = Rig()
            r.sender.isSlow = true
            let (app, model) = await r.start()
            model.send("Vale.", to: "m", at: nil)
            await until { model.sending == .sending(mailID: "m") }
            await app.disconnect()
            r.sender.error = error
            r.sender.isSlow = false
            await until { model.toast != nil }
            #expect(model.toast?.text.contains(word) == true, "\(model.toast?.text ?? "nada")")
            #expect(model.sending == .idle && model.outbox.reply == nil && r.book == WorkBook())
        }
    }

    /// Lo enviado es de la cuenta de verdad aunque al salir se esté viendo el ejemplo.
    @Test func elEjemploAMitadDeUnEnvio() async {
        let r = Rig()
        r.sender.isSlow = true
        let (app, model) = await r.start()
        model.send("Vale.", to: "m", at: nil)
        await until { model.sending == .sending(mailID: "m") }
        app.showSample()
        await until { model.status?.text == "Ejemplo" }
        r.sender.isSlow = false
        await settle()
        app.hideSample()
        await until { model.status?.text != "Ejemplo" }
        #expect(r.book.answered["m"] != nil && r.book.drafts["m"] == nil)
        #expect(model.today.waiting == nil, "ya está contestado")
    }

    @Test func laCuentaCortadaPorElEjemploSeDice() async {
        let r = Rig()
        r.isFrozen = true
        let (app, model) = await r.start()
        model.send("Vale.", to: "m", at: nil)
        app.showSample()
        await until { model.status?.text == "Ejemplo" }
        r.isFrozen = false
        await settle()
        #expect(r.sender.tried.isEmpty && model.sending == .idle)
        #expect(model.toast?.text.contains("No se ha enviado") == true)
    }

    @Test func sinSaberSiHaSalidoNoSePuedeRepetir() async {
        let r = Rig()
        r.reader.mails = [letter("m"), letter("n", from: "Ruiz", date: at(11))]
        r.sender.error = .unknown
        let (_, model) = await r.start()
        model.reply(to: "m")
        model.send("Vale.", to: "m", at: nil)
        await until { model.sending == .unsure(mailID: "m") }
        r.sender.error = nil
        model.send("Vale.", to: "m", at: nil)
        await settle()
        #expect(r.sender.tried.count == 1, "pulsar otra vez podría mandarlo dos veces")

        // Contestar a otro no borra la duda sobre el primero.
        model.reply(to: "n")
        model.back()
        #expect(model.today.waiting?.title.contains("No sé si ha salido") == true, "\(model.today.waiting?.title ?? "nada")")
        model.reply(to: "m")
        model.send("Vale.", to: "m", at: nil)
        await settle()
        #expect(r.sender.tried.count == 1)

        // Mirado ya en Gmail, decide la persona.
        #expect(model.sending == .unsure(mailID: "m"))
        model.outbox.clear()
        model.send("Vale.", to: "m", at: nil)
        await until { r.sender.tried.count == 2 }
    }

    /// Se cierra la app con el correo ya en manos de Gmail.
    @Test func laDudaSobreviveACerrarLaApp() async {
        let r = Rig()
        r.sender.isSlow = true
        let (_, first) = await r.start()
        first.send("Vale.", to: "m", at: nil)
        await until { first.sending == .sending(mailID: "m") }
        let sender = r.sender

        let app = AppModel(environment: r.environment), second = WindowModel(app: app)
        await app.startAndWait()
        await until { second.today.waiting != nil }
        #expect(second.today.waiting?.title.contains("No sé si ha salido") == true, "\(second.today.waiting?.title ?? "nada")")
        second.send("Vale.", to: "m", at: nil)
        await settle()
        #expect(sender.tried.count == 1)

        // Gmail enseña una respuesta tuya después: ya no hay duda.
        r.reader.mails = [letter("mio", thread: "t-m", date: at(13, 1), fromMe: true)]
        r.now = at(13, 6)
        await app.refresh()
        await until { second.today.waiting == nil }
        #expect(r.book.answered["m"] != nil)
        sender.isSlow = false
    }

    /// Mientras se escribe llega otro correo al mismo hilo y el de antes deja de estar en la foto.
    @Test func siLlegaOtroCorreoAlHiloEnviarNoSeQuedaCallado() async {
        let r = Rig()
        let (app, model) = await r.start()
        model.reply(to: "m")
        r.reader.mails = [letter("m2", from: "Ruiz", thread: "t-m", date: at(13))]
        await app.refresh()
        await settle()
        #expect(model.draft(for: "m")?.to == "García", "el papel no se queda en blanco")
        model.send("Vale.", to: "m", at: nil)
        await until { r.sender.tried.count == 1 }
        #expect(r.sender.tried.first?.mailID == "m" && r.sender.tried.first?.threadID == "t-m")
    }

    @Test func enviarAAlgoQueYaNoEstaSeDice() async {
        let r = Rig()
        let (_, model) = await r.start()
        model.send("Vale.", to: "nadie", at: nil)
        #expect(model.toast?.text.contains("No se ha enviado") == true)
        #expect(r.book.drafts["nadie"] == "Vale.")
    }

    @Test func pulsarOtraVezConElResultadoALaVistaNoMandaOtro() async {
        let r = Rig()
        let (_, model) = await r.start()
        model.reply(to: "m")
        model.send("Vale.", to: "m", at: nil)
        await until { model.sending == .sent(mailID: "m") }
        model.send("Vale.", to: "m", at: nil)
        await settle()
        #expect(r.sender.tried.count == 1)
    }

    @Test func otraRespuestaEnMarchaSeDice() async {
        let r = Rig()
        r.reader.mails = [letter("m"), letter("n", from: "Ruiz")]
        r.isFrozen = true
        let (_, model) = await r.start()
        model.send("Uno.", to: "m", at: nil)
        model.send("Uno.", to: "m", at: nil)
        #expect(model.toast == nil, "una doble pulsación no dice nada")
        model.send("Dos.", to: "n", at: nil)
        #expect(model.toast != nil && r.book.drafts["n"] == "Dos.")
        model.undoSend()
    }

    /// Cerrar la tapa dentro de los 5 s: al volver no puede parecer que ha salido.
    @Test func siElMacSeDuermeQuedaDicho() async {
        let r = Rig()
        let (_, model) = await r.start()
        r.isFrozen = true
        model.send("Vale.", to: "m", at: nil)
        r.frames += 3600
        r.isFrozen = false
        await until { model.sending != .holding(mailID: "m") }
        #expect(r.sender.tried.isEmpty)
        #expect(model.today.waiting?.title == "No se ha enviado la respuesta a García")
        #expect(model.today.waiting?.action == .retrySend)
    }

    @Test func conLaVentanaCerradaUnFalloSeAvisa() async {
        for error in [MailSendError.offline, .unknown, .needsPermission] {
            let r = Rig()
            let (app, model) = await r.start()
            await app.noticeTask?.value
            r.shown = []
            r.sender.error = error
            app.isWindowInSight = true
            model.send("Vale.", to: "m", at: nil)
            app.isWindowInSight = false
            await until { !r.shown.isEmpty }
            #expect(r.shown.first?.kind == .problem)
            #expect(r.shown.first.map { $0.title + $0.detail }?.contains("García") == false)
        }
        let r = Rig()
        let (app, model) = await r.start()
        await app.noticeTask?.value
        r.shown = []
        r.sender.error = .offline
        app.isWindowInSight = true
        model.send("Vale.", to: "m", at: nil)
        await until { if case .failed = model.sending { true } else { false } }
        await settle()
        #expect(r.shown.isEmpty, "a la vista ya lo dice la tarjeta")
    }

    /// `Reply-To` puede llevar la respuesta a quien no se ve: la primera pulsación solo lo dice.
    @Test func siVaAOtraDireccionHayQueQuererlo() async {
        let r = Rig()
        r.reader.mails[0].replyTo = ["otra@evil.example"]
        let (_, model) = await r.start()
        model.reply(to: "m")
        #expect(model.draft(for: "m")?.to == "otra@evil.example")
        model.send("Vale.", to: "m", at: nil)
        #expect(model.sending == .idle && model.toast?.text.contains("otra@evil.example") == true && r.book.drafts["m"] == "Vale.")
        model.send("Vale.", to: "m", at: nil)
        await until { r.sender.tried.count == 1 }
        #expect(r.sender.tried.first?.recipients == ["otra@evil.example"])
    }

    @Test func siYaSeHaContestadoSeAvisa() async {
        let r = Rig()
        let (app, model) = await r.start()
        model.reply(to: "m")
        // Contesta desde el móvil mientras tiene el papel abierto.
        r.reader.mails = [letter("mio", thread: "t-m", date: at(13), fromMe: true)]
        await app.refresh()
        await settle()
        model.send("Vale.", to: "m", at: nil)
        #expect(model.sending == .idle && model.toast?.text.contains("Ya has contestado") == true)
        model.send("Vale.", to: "m", at: nil)
        await until { r.sender.tried.count == 1 }
        // Y tras enviarla desde aquí, otra también se avisa.
        await until { model.sending == .sent(mailID: "m") }
        model.back()
        model.reply(to: "m")
        model.send("Otra.", to: "m", at: nil)
        #expect(model.sending == .idle && r.sender.tried.count == 1)
    }

    @Test func desconectarEnLaCuentaAtrasQuedaDicho() async {
        let r = Rig()
        r.isFrozen = true
        let (app, model) = await r.start()
        model.send("Vale.", to: "m", at: nil)
        await app.disconnect()
        r.isFrozen = false
        await settle()
        #expect(r.sender.tried.isEmpty && model.outbox.reply == nil && r.book == WorkBook())
        #expect(model.toast?.text == "No se ha enviado tu respuesta.")
    }

    /// Los 5 s para deshacer no sirven de nada detrás del navegador.
    @Test func conElPermisoDadoLaVentanaPasaDelante() async {
        let r = Rig()
        r.sender.error = .needsPermission
        let (app, model) = await r.start()
        var opened = 0
        app.onOpenWindow = { opened += 1 }
        model.send("Vale.", to: "m", at: nil)
        await until { model.sending == .needsPermission(mailID: "m") }
        r.auth.refuses = true
        model.givePermission()
        await until { model.toast != nil }
        #expect(opened == 0 && model.sending == .needsPermission(mailID: "m"), "rechazarlo lo deja como estaba")
        #expect(app.connection == .connected && app.snapshot?.mails.count == 1)
        r.auth.refuses = false
        r.sender.error = nil
        model.givePermission()
        await until { r.sender.tried.count == 2 }
        #expect(opened == 1)
    }

    @Test func luegoGuardaLaRespuestaQueEsperaPermiso() async {
        let r = Rig()
        r.sender.error = .needsPermission
        let (_, model) = await r.start()
        model.reply(to: "m")
        model.send("Vale.", to: "m", at: nil)
        await until { model.sending == .needsPermission(mailID: "m") }
        model.snooze("m")
        #expect(model.sending == .idle && model.today.waiting == nil && r.book.drafts["m"] == "Vale.")
    }
}

// MARK: - Reglas

@Suite(.timeLimit(.minutes(1))) @MainActor struct WindowReviewTests {
    @Test func planificarSinHaberLeidoDiceQueNoHaLeido() async {
        for source in [Source.calendar, .classroom] {
            let r = Rig()
            r.reader.down = [source: .offline]
            let (_, model) = await r.start()
            model.planWeek()
            #expect(model.toast?.text == "No he podido leer \(source == .calendar ? "Calendar" : "Classroom").")
        }
        let r = Rig()
        r.reader.down = [.calendar: .offline]
        let (_, model) = await r.start()
        model.ask()
        model.perform(.reservePlan)
        #expect(model.toast?.text == "No he podido leer Calendar.")
    }

    @Test func laPropuestaNoPisaLoQueLlegaDespues() async {
        let r = Rig()
        r.reader.assignments = [homework("a", "Problemas", at(23, 59, day: 2))]
        let (app, model) = await r.start()
        model.planWeek()
        #expect(model.week.isProposing)
        let first = r.book
        r.reader.events = [DayEvent(id: "e", title: "Física", start: at(13), end: at(20, 45))]
        await app.refresh()
        await settle()
        model.reservePlan()
        if r.book == first { model.reservePlan() }
        let block = r.book.reserved.first
        #expect(block != nil)
        #expect(block.map { $0.end <= at(13) || $0.start >= at(20, 45) } == true, "pisa Física")
    }

    @Test func laPropuestaNoSeReservaEnElPasado() async {
        let r = Rig()
        r.reader.assignments = [homework("a", "Problemas", at(23, 59, day: 2))]
        let (_, model) = await r.start()
        model.planWeek()
        r.now = at(14)
        model.reservePlan()
        #expect(r.book.reserved.isEmpty && model.toast?.text == "Ha cambiado algo. Mira el plan otra vez.", "no se reserva algo que no se ha visto")
        model.reservePlan()
        #expect(r.book.reserved.first.map { $0.start >= at(14) } == true)
    }

    @Test func deshacerNoResucitaUnaPropuestaQuitada() async {
        let r = Rig()
        r.reader.assignments = [homework("a", "Problemas", at(23, 59, day: 2)), homework("b", "Informe", at(23, 59, day: 3))]
        let (_, model) = await r.start()
        model.planWeek()
        model.finishTask("a")
        let undo = model.toast?.undo
        model.discardPlan()
        undo?()
        #expect(r.book.done.isEmpty && !model.week.isProposing)
        // Sin tocar nada entre medias, sí vuelve entera.
        model.planWeek()
        model.finishTask("a")
        model.toast?.undo?()
        #expect(model.week.isProposing && model.week.planTones.count == 2)
    }

    @Test func empezarConElTiempoQueToca() async {
        let r = Rig()
        r.reader.assignments = [homework("a", "Problemas", at(23, 59)), homework("b", "Informe", at(23, 59, day: 3))]
        r.reader.events = [DayEvent(id: "e", title: "Física", start: at(13, 20), end: at(15))]
        var settings = AppSettings()
        let course = Course(name: "Álgebra", totalLessons: 10, doneLessons: 2, minutesPerLesson: 35)
        settings.courses = [course]
        let (_, model) = await r.start(settings: settings)
        model.startTask("b")
        #expect(r.book.session?.seconds == 20 * 60, "hasta lo siguiente")
        model.startTask("course:\(course.id.uuidString)")
        #expect(r.book.session?.seconds == 35 * 60, "lo que dura la lección")
    }

    /// La tarea en marcha se entrega en Classroom: la sesión no puede seguir contando para siempre.
    @Test func laSesionDeAlgoEntregadoSeAcaba() async {
        let r = Rig()
        r.reader.assignments = [homework("a", "Problemas", at(23, 59))]
        let (app, model) = await r.start()
        model.startTask("a")
        #expect(r.book.session != nil)
        // Sin leer Classroom no se sabe: sigue.
        r.reader.assignments = []
        r.reader.down = [.classroom: .offline]
        await app.refresh()
        await settle()
        #expect(r.book.session != nil)
        r.reader.down = [:]
        await app.refresh()
        await until { r.book.session == nil }
    }

    @Test func loHechoNoVuelveAlMesSiSigueEnClassroom() async {
        let r = Rig()
        r.reader.assignments = [homework("lejos", "Trabajo final", at(23, 59, day: 90)), homework("sin", "Lectura", nil)]
        let (app, model) = await r.start()
        model.finishTask("lejos")
        model.finishTask("sin")
        r.now = at(13, day: 40)
        await app.refresh()
        model.tick()
        await settle()
        #expect(r.book.done.count == 2 && model.today.task == nil)
    }

    /// Con el tiempo acabado y la ventana abierta toda la noche, no se rehace todo cada segundo.
    @Test func conElTiempoAcabadoElRelojVaPorMinutos() async {
        let r = Rig()
        r.reader.assignments = [homework("a", "Problemas", at(23, 59))]
        let (_, model) = await r.start()
        model.setMinutes(15, task: "a")
        model.startTask("a")
        r.now = at(13, 14).addingTimeInterval(30)
        model.tick()
        r.now = at(13, 15)
        model.tick()
        #expect(model.today.task?.lines.last == "Se ha acabado el tiempo.")
        r.now = at(13, 15).addingTimeInterval(20)
        model.tick()
        #expect(model.now == at(13, 15))
        r.now = at(13, 16)
        model.tick()
        #expect(model.now == at(13, 16))
    }

    @Test func reconectarNoEchaDeDondeSeEstaba() async {
        let r = Rig()
        let (app, model) = await r.start()
        model.reply(to: "m")
        var seen: [Screen] = []
        let watch = Task { while !Task.isCancelled { if seen.last != model.screen { seen.append(model.screen) }; await Task.yield() } }
        await app.connect()
        await settle()
        watch.cancel()
        #expect(!seen.contains(.start), "\(seen)")
        #expect(model.screen == .assistant)
    }
}

// MARK: - Avisos y ventana

@Suite(.timeLimit(.minutes(1))) @MainActor struct NoticeReviewTests {
    @Test func loResueltoEnLaVentanaNoSeAvisa() async {
        let r = Rig()
        r.reader.mails = []
        let (app, model) = await r.start()
        app.isWindowInSight = true
        r.reader.mails = [letter("m", date: at(13))]
        await app.refresh()
        await until { model.today.waiting != nil }
        model.dismiss(model.today.waiting!)
        app.isWindowInSight = false
        r.now = at(13, 20)
        await app.tick()
        await app.noticeTask?.value
        #expect(r.shown.isEmpty, "\(r.shown.map(\.title))")
    }

    /// Resolver el último correo no saca por la muesca los de antes.
    @Test func resolverElUltimoNoAvisaDelAnterior() async {
        let r = Rig()
        r.reader.mails = []
        let (app, model) = await r.start()
        app.isWindowInSight = true
        r.reader.mails = [letter("nuevo", date: at(13)), letter("viejo", from: "Ruiz", date: at(9))]
        await app.refresh()
        await until { model.today.waiting?.id == "mail:nuevo" }
        model.snooze("nuevo")
        app.isWindowInSight = false
        r.now = at(13, 20)
        await app.tick()
        await app.noticeTask?.value
        #expect(r.shown.isEmpty, "\(r.shown.map(\.title))")
        // Al volver lo aplazado, sí.
        r.now = at(16, 5)
        await app.tick()
        await app.noticeTask?.value
        #expect(r.shown.map(\.title) == ["García"])
    }

    @Test func enPantallaCompletaSeCierraDeVerdad() {
        final class Full: NSWindow {
            var calls: [String] = []
            var isFull = true
            override var styleMask: NSWindow.StyleMask {
                get { isFull ? super.styleMask.union(.fullScreen) : super.styleMask }
                set { super.styleMask = newValue }
            }
            override func close() { calls.append("cerrar") }
            override func orderOut(_ sender: Any?) { calls.append("esconder") }
        }
        let window = Full(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        MainWindow.Host().dismiss(window)
        window.isFull = false
        MainWindow.Host().dismiss(window)
        #expect(window.calls == ["cerrar", "esconder"], "esconderla dejaría su espacio vacío")
    }

    @Test func unaEntregaHechaSoloAvisaCuandoApremia() async {
        let r = Rig()
        r.reader.mails = []
        let (app, model) = await r.start()
        app.isWindowInSight = true
        r.reader.assignments = [homework("a", "Problemas", at(19))]
        await app.refresh()
        await until { model.today.task != nil }
        model.finishTask("a")
        app.isWindowInSight = false
        r.now = at(13, 20)
        await app.tick()
        await app.noticeTask?.value
        #expect(r.shown.isEmpty)
        r.now = at(16, 30)
        await app.tick()
        await app.noticeTask?.value
        #expect(r.shown.map(\.kind) == [.dueSoon])
    }

    /// Con la ventana a la vista pero trabajando en otra app, «sal ya» no puede perderse.
    @Test func salYaSeAvisaSiLaVentanaEstaDetras() async {
        for front in [false, true] {
            let r = Rig()
            r.reader.mails = []
            r.reader.events = [DayEvent(id: "e", title: "Física", start: at(15), end: at(16))]
            let (app, _) = await r.start()
            app.isWindowInSight = true
            app.isWindowInFront = { front }
            r.now = at(14, 52)
            await app.tick()
            await app.noticeTask?.value
            #expect(r.shown.map(\.kind) == (front ? [] : [.leaveSoon]))
        }
    }

    @Test func conLaVentanaDetrasElSaludoVaEnLaMuesca() async {
        let r = Rig()
        r.reader.mails = []
        let (app, _) = await r.start()
        app.isWindowInSight = true
        app.isWindowInFront = { false }
        await app.greet(.sameDay)
        await app.noticeTask?.value
        #expect(r.shown.map(\.kind) == [.greeting])
    }

    @Test func elSaludoNoCuentaLoResuelto() async {
        let r = Rig()
        let (app, model) = await r.start()
        await app.noticeTask?.value
        model.dismiss(model.today.waiting!)
        r.shown = []
        await app.greet(.sameDay)
        await app.noticeTask?.value
        #expect(r.shown.first?.detail == "Nada te necesita.")
    }

    @Test func elWidgetNoRecibeLaDireccionDeQuienNoTieneNombre() {
        let mail = letter("m", from: "m@example.com")
        let snapshot = Snapshot(generatedAt: at(13), mails: [mail], statuses: [.gmail: .init(state: .ok)])
        let deck = WidgetDeckMaker.make(snapshot: snapshot, settings: AppSettings(), work: WorkBook(), weatherNotes: [:], weather: Track([], until: at(13)),
                                        isConnected: true, applied: [], now: at(13), calendar: calendar)
        guard case .person? = deck.waiting.value(at: at(13)) else { Issue.record("no sale el correo"); return }
        #expect(!String(decoding: (try? JSONEncoder().encode(deck)) ?? Data(), as: UTF8.self).contains("m@example.com"))
    }

    @Test func otraFuenteCaidaNoSeCalla() {
        func pill(_ states: [Source: SourceStatus.State]) -> String {
            var statuses: [Source: SourceStatus] = [.calendar: .init(state: .ok), .classroom: .init(state: .ok), .gmail: .init(state: .ok)]
            for (source, state) in states { statuses[source] = SourceStatus(state: state) }
            let app = AppModel(testing: Snapshot(generatedAt: at(13), statuses: statuses), plan: nil, settings: AppSettings(), connection: .connected,
                               connectionError: nil, hasClientFile: true, isRefreshing: false)
            return StatusPill.current(app: app, now: at(13), calendar: calendar)?.text ?? ""
        }
        for first in [SourceStatus.State.offline, .needsReconnect, .missingPermission, .failed("Falta activar Classroom en tu proyecto de Google."), .failed("Google no responde.")] {
            for second in [SourceStatus.State.offline, .needsReconnect, .missingPermission, .failed("Google no responde.")] {
                let text = pill([.classroom: first, .gmail: second])
                #expect(text.contains("Classroom") && text.contains("Gmail"), "\(first), \(second): \(text)")
            }
        }
    }

    @Test func loViejoSeDice() {
        func pill(refreshing: Bool, hours: Double) -> StatusPill? {
            let status = SourceStatus(state: .ok, lastSuccess: at(13).addingTimeInterval(-hours * 3600))
            let app = AppModel(testing: Snapshot(generatedAt: at(13), statuses: [.calendar: status, .classroom: status, .gmail: status]), plan: nil, settings: AppSettings(),
                               connection: .connected, connectionError: nil, hasClientFile: true, isRefreshing: refreshing)
            return StatusPill.current(app: app, now: at(13), calendar: calendar)
        }
        #expect(pill(refreshing: false, hours: 0.5) == nil)
        #expect(pill(refreshing: true, hours: 0.5) == nil)
        #expect(pill(refreshing: true, hours: 14)?.text.contains("ayer a las 23:00") == true)
        #expect(pill(refreshing: false, hours: 14)?.action == .retry)
    }
}
