import AppKit
import NimbusAI
import NimbusCore
import NimbusGoogle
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

private let mail = MailItem(id: "m", threadID: "t", fromName: "García", fromAddress: "garcia@example.com", subject: "Tutoría",
                            snippet: "¿Te viene bien el jueves a las 16:00?", date: at(12))

private final class Asker: AssistantAsking, @unchecked Sendable {
    var result: Result<AIReply, AIError> = .success(AIReply(text: "Vale.", sent: SentData(summary: "1 tarea", lines: [], raw: "")))
    var questions: [String] = []
    var snapshots: [Snapshot] = []
    func ask(_ question: String, kind: AskKind, snapshot: Snapshot, courses: [Course], now: Date, calendar: Calendar) async throws -> AIReply {
        questions.append(question)
        snapshots.append(snapshot)
        return try result.get()
    }
    func reset() async {}
}

private final class Sender: ReplySending, @unchecked Sendable {
    var tried: [OutgoingReply] = []
    var error: MailSendError?
    func send(_ reply: OutgoingReply) async throws {
        tried.append(reply)
        if let error { throw error }
    }
}

private final class Auth: AuthControlling, @unchecked Sendable {
    var hasClientFile = true
    func importClientFile(_ url: URL) throws {}
    func state() async throws -> GoogleAuth.State { .connected }
    func connect() async throws -> Set<GoogleScope> { Set(GoogleScope.allCases) }
    func disconnect() async throws -> Bool { true }
    func accountAddress() async -> String? { "alex@example.com" }
    func authorizeSending() async throws {}
}

private final class Reader: GoogleReading, @unchecked Sendable {
    var mails = [mail]
    func refresh(previous: Snapshot?, now: Date, calendar: Calendar) async -> Snapshot {
        var s = Snapshot(generatedAt: now, mails: mails,
                         statuses: [.calendar: .init(state: .ok), .classroom: .init(state: .ok), .gmail: .init(state: .ok)])
        s.assignments = [Assignment(id: "a", courseID: "1", courseName: "Cálculo", title: "Problemas del tema 7", due: at(23, 59, day: 1), state: .pending)]
        return s
    }
}

private final class Work: WorkStoring, @unchecked Sendable {
    var book = WorkBook()
    func loadWork() -> WorkBook { book }
    func save(_ w: WorkBook) throws { book = w }
}

/// Un llavero que tarda en contestar, como cuando macOS pide permiso.
private final class SlowKeys: AIKeyStoring, @unchecked Sendable {
    let inner = MemoryAIKeys()
    var delay = 0.0
    func key(for p: AIProvider) throws -> APIKey? {
        Thread.sleep(forTimeInterval: delay)
        return try inner.key(for: p)
    }
    func save(_ key: APIKey, for p: AIProvider) throws { try inner.save(key, for: p) }
    func delete(for p: AIProvider) throws { try inner.delete(for: p) }
}

/// Dónde ha ido la clave que se comprueba, y qué web no la reconoce.
private final class Webs: @unchecked Sendable {
    var asked: [MiniMaxServer] = []
    var rejects: Set<MiniMaxServer> = []
}

@MainActor private final class Harness {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("final-\(UUID().uuidString)")
    let asker = Asker()
    let sender = Sender()
    let reader = Reader()
    var work = Work()
    let keys = SlowKeys()
    let store = AIStore(directory: nil)
    let webs = Webs()
    var frames = 0.0
    private(set) var app: AppModel!
    private(set) var window: WindowModel!
    private(set) var assistant: AssistantModel!
    private(set) var settings: AISettingsModel!

    func start(connected: AIProvider? = nil) async {
        if let connected {
            try? keys.save(APIKey("clave-inventada-7f3a"), for: connected)
            store.config.provider = connected
        }
        var env = AppEnvironment(auth: Auth(), reader: reader)
        env.store = FileStore(directory: folder)
        env.now = { at(13, 5) }
        env.calendar = { calendar }
        env.workStore = work
        env.replySender = sender
        env.replyClock = ReplyClock(now: { [self] in frames }, frame: { [self] in frames += 0.5; await Task.yield() })
        env.openURL = { _ in }
        env.showNotice = { _, _ in .expired }
        env.loadWindowSeen = { nil }
        env.saveWindowSeen = { _ in }
        env.reserveNoticeSaid = { true }
        env.markReserveNoticeSaid = {}
        env.aiKeys = keys
        env.aiStore = store
        app = AppModel(environment: env)
        window = WindowModel(app: app)
        settings = AISettingsModel(store: store, keys: keys) { [webs, store] provider, _ in
            guard provider == .minimax else { return }
            let server = store.config.minimaxServer
            webs.asked.append(server)
            if webs.rejects.contains(server) { throw AIError.invalidKey }
        }
        let asker = asker
        assistant = AssistantModel(window, settings: settings, asker: { asker })
        assistant.readyPause = .zero
        window.assistantMemo = assistant
        await app.startAndWait()
        await wait { self.window.screen == .today }
    }

    func wait(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<400 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(condition())
    }

    func open(_ text: String = "") {
        window.ask(text)
        assistant.enter(window.assistant)
    }

    func reply() -> ReplyDraft {
        window.reply(to: "m")
        assistant.enter(window.assistant)
        return window.draft(for: "m")!
    }

    var scene: AssistantScene {
        if case .reply(let id, _) = window.assistant { return ReplyScreen.scene(assistant, mailID: id) }
        return AskScreen.scene(assistant)
    }
    func button(_ title: String) -> AssistantScene.Button? { scene.buttons.first { $0.title == title } }

    deinit { try? FileManager.default.removeItem(at: folder) }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct AssistantFinalTests {
    // MARK: MiniMax

    @Test func miniMaxPreguntaLaWebAntesDeLaClaveYEscVuelveDePasoEnPaso() async {
        let h = Harness()
        await h.start()
        h.open()
        h.assistant.ask("¿Algo libre?")
        h.assistant.choose(AIProvider.minimax)
        #expect(h.assistant.step == .web && h.scene.phrase == "¿En qué web tienes la cuenta?")
        h.assistant.choose(MiniMaxServer.china)
        #expect(h.assistant.step == .key(.minimax) && h.store.config.minimaxServer == .china)
        #expect(h.scene.detail.contains("minimax.cn (China)"))
        h.scene.links.first { $0.title == "Cambiar a minimax.io" }!.action()
        #expect(h.store.config.minimaxServer == .international && h.scene.detail.contains("minimax.io"))
        #expect(h.assistant.escape() && h.assistant.step == .web)
        #expect(h.assistant.escape() && h.assistant.step == .chooseAI && h.assistant.provider == .claude)
        #expect(h.assistant.pending == "¿Algo libre?")
        #expect(h.assistant.escape() && h.assistant.step == .suggestions && h.assistant.question == "¿Algo libre?")
        #expect(h.webs.asked.isEmpty)
    }

    @Test func unaClaveQueNoReconoceSoloVaALaOtraWebSiSePide() async {
        let h = Harness()
        await h.start()
        h.webs.rejects = [.international]
        h.open()
        h.assistant.ask("¿Algo libre?")
        h.assistant.choose(AIProvider.minimax)
        h.assistant.choose(MiniMaxServer.international)
        h.assistant.settings.draft = "clave-inventada-7f3a"
        await h.assistant.saveKey()
        #expect(h.webs.asked == [.international])
        #expect(h.scene.buttons.map(\.title) == ["Probar en minimax.cn", "Pegar otra"] && h.settings.draft == "clave-inventada-7f3a")
        h.button("Probar en minimax.cn")!.action()
        await h.wait { h.assistant.step == .answer }
        #expect(h.webs.asked == [.international, .china] && h.store.config.minimaxServer == .china)
        #expect(h.asker.questions == ["¿Algo libre?"] && h.settings.savedKey != nil)
    }

    @Test func pegarOtraDejaElCampoLimpio() async {
        let h = Harness()
        await h.start()
        h.webs.rejects = [.china]
        h.open()
        h.assistant.choose(AIProvider.minimax)
        h.assistant.choose(MiniMaxServer.china)
        h.assistant.settings.draft = "clave-inventada-0000"
        await h.assistant.saveKey()
        h.button("Pegar otra")!.action()
        #expect(h.settings.draft.isEmpty && h.settings.rejectedServer == nil && h.scene.phrase == "Pega tu clave de MiniMax.")
    }

    @Test func conUnaGuardadaQueNoValeSePruebaEnLaOtraSoloAlPulsar() async {
        let h = Harness()
        await h.start(connected: .minimax)
        h.asker.result = .failure(.keyNotRecognized(.international))
        h.open("¿Algo libre?")
        await h.wait { h.assistant.step == .failure(.keyNotRecognized(.international)) }
        #expect(h.scene.buttons.map(\.title) == ["Probar en minimax.cn", "Pegar otra"])
        #expect(h.store.config.minimaxServer == .international && h.asker.questions.count == 1)
        // Pegar otra y arrepentirse: nada cambia ni se comprueba en ninguna web.
        h.button("Pegar otra")!.action()
        h.assistant.use(.china)
        #expect(h.assistant.escape())
        #expect(h.store.config.minimaxServer == .international && h.webs.asked.isEmpty && h.settings.recheck == nil)
        h.asker.result = .success(AIReply(text: "Vale.", sent: SentData(summary: "", lines: [], raw: "")))
        h.button("Probar en minimax.cn")!.action()
        await h.wait { h.assistant.step == .answer }
        #expect(h.store.config.minimaxServer == .china && h.asker.questions.count == 2)
    }

    @Test func sinCuotaSeOfreceRepetirOCambiarDeIA() async {
        let h = Harness()
        await h.start(connected: .minimax)
        h.asker.result = .failure(.planQuota)
        h.open("¿Algo libre?")
        await h.wait { h.assistant.step == .failure(.planQuota) }
        #expect(h.scene.detail.contains("Se recupera sola"))
        #expect(h.scene.buttons.map(\.title) == ["Preguntar otra vez", "Cambiar de IA"])
    }

    /// Con la clave normal, MiniMax cobra del saldo aunque haya un plan pagado.
    @Test func sinSaldoSeExplicaLaClaveDelPlan() async {
        let h = Harness()
        await h.start(connected: .minimax)
        h.asker.result = .failure(.noBalance)
        h.open("¿Algo libre?")
        await h.wait { h.assistant.step == .failure(.noBalance) }
        #expect(h.scene.detail.contains("sk-cp-"))
        #expect(h.scene.buttons.map(\.title) == ["Pegar otra clave", "Abrir su web"])
        #expect(AIProvider.minimax.spec(server: .china).planPage?.absoluteString == "https://platform.minimax.cn/console/plan")
    }

    // MARK: El llavero

    @Test func unLlaveroLentoNoCongelaLaVentanaNiParpadea() async {
        let h = Harness()
        await h.start()
        try? h.keys.save(APIKey("clave-inventada-7f3a"), for: .claude)
        h.keys.delay = 0.8
        let clock = ContinuousClock(), before = clock.now
        let settings = AISettingsModel(store: h.store, keys: h.keys)
        let blocked = clock.now - before
        #expect(blocked < .milliseconds(400), "\(blocked)")
        #expect(settings.isReadingKey && settings.savedKey == nil)
        let asker = h.asker
        let assistant = AssistantModel(h.window, settings: settings, asker: { asker })
        assistant.ask("¿Algo libre?")
        // Sin saber si hay clave no se pregunta con qué IA.
        #expect(assistant.step == .reading)
        await h.wait { assistant.step == .answer }
        #expect(h.asker.questions == ["¿Algo libre?"] && !settings.isReadingKey && settings.savedKey != nil)

        // Las tres salidas, con la IA nueva a medio conectar: vuelve la de antes.
        let exits: [(String, (AssistantModel) -> Void)] = [("Ahora no", { $0.skipAI() }), ("Esc", { _ = $0.escape() }), ("olvidar", { $0.forget() })]
        h.open()
        for (name, leave) in exits {
            h.keys.delay = 0.2
            h.assistant.choose(.minimax)
            #expect(h.assistant.step == .reading && h.settings.config.provider == .minimax, "\(name)")
            leave(h.assistant)
            #expect(h.assistant.step == .suggestions && h.settings.config.provider == .claude, "\(name)")
            await h.wait { !h.settings.isReadingKey }
        }
        // Y desde «¿En qué web…?».
        h.keys.delay = 0
        h.assistant.choose(.minimax)
        await h.wait { h.assistant.step == .web }
        h.assistant.forget()
        #expect(h.assistant.step == .suggestions && h.settings.config.provider == .claude)
    }

    @Test func unLlaveroRapidoSeSabeAlMomento() async {
        let h = Harness()
        await h.start(connected: .claude)
        #expect(!h.settings.isReadingKey && h.settings.savedKey != nil)
    }

    // MARK: Lo que ve la IA

    @Test func nadaDeLoDecididoAquiSaleHaciaLaIA() async {
        let h = Harness()
        h.work.book.drafts["m"] = "BORRADOR-PRIVADO"
        h.work.book.attempts["otro"] = SendAttempt(threadID: "DUDA-PRIVADA", at: at(12))
        h.work.book.done["a"] = at(9)
        h.work.book.reserved = [WorkBlock(id: "r", taskID: "a", title: "HECHA", start: at(18), end: at(19)),
                                WorkBlock(id: "s", taskID: "x", title: "Ensayo", start: at(19), end: at(20))]
        await h.start(connected: .claude)
        h.open("¿Algo libre?")
        await h.wait { h.asker.snapshots.count == 1 }
        let sent = h.asker.snapshots[0]
        let dump = String(describing: sent)
        #expect(!dump.contains("BORRADOR-PRIVADO") && !dump.contains("DUDA-PRIVADA") && !dump.contains("HECHA") && sent.assignments.isEmpty)
        #expect(sent.events.map(\.title) == ["Ensayo"])
    }

    // MARK: Otra dirección y ya contestado

    @Test func laOtraDireccionSeVeAntesYHacenFaltaDosPulsaciones() async {
        let h = Harness()
        h.reader.mails[0].replyTo = ["otra@evil.example"]
        await h.start()
        _ = h.reply()
        #expect(h.scene.detail.contains("otra@evil.example") && h.button("Sí, enviar") == nil)
        h.button("Enviar")!.action()
        #expect(h.window.sending == .idle && h.window.toast == nil && h.sender.tried.isEmpty)
        #expect(h.scene.detail.contains("otra@evil.example") && h.button("Sí, enviar") != nil)
        h.button("Sí, enviar")!.action()
        #expect(h.scene.detail.contains("otra@evil.example"))
        await h.wait { h.sender.tried.count == 1 }
        #expect(h.sender.tried[0].recipients == ["otra@evil.example"])
    }

    @Test func siYaSeHabiaContestadoElPapelLoDiceYPideConfirmar() async {
        let h = Harness()
        var mine = mail
        mine.id = "mio"
        mine.isLastFromMe = true
        mine.date = at(12, 30)
        h.reader.mails = [mail, mine]
        await h.start()
        _ = h.reply()
        #expect(h.scene.detail.contains("Ya has contestado"))
        h.button("Enviar")!.action()
        #expect(h.sender.tried.isEmpty && h.window.sending == .idle)
        h.button("Sí, enviar")!.action()
        await h.wait { h.sender.tried.count == 1 }
    }

    // MARK: No sé si ha salido

    private func doubt(_ h: Harness) async {
        h.sender.error = .unknown
        let draft = h.reply()
        h.assistant.write("Retocado a mano.", in: draft)
        h.assistant.send(draft)
        await h.wait { if case .unsure = h.window.sending { true } else { false } }
        h.sender.error = nil
    }

    @Test func haSalidoLoDejaContestadoYSinDuda() async {
        let h = Harness()
        await h.start()
        await doubt(h)
        h.button("Ha salido")!.action()
        #expect(h.work.book.answered["m"] != nil && h.work.book.attempts.isEmpty && h.work.book.drafts.isEmpty)
        #expect(h.window.sending == .idle && h.window.screen == .today && h.sender.tried.count == 1)
        // Otra respuesta a ese correo avisa antes: ya está contestado.
        _ = h.reply()
        #expect(h.scene.detail.contains("Ya has contestado"))
    }

    @Test func noHaSalidoDejaEnviarloUnaSolaVezMas() async {
        let h = Harness()
        await h.start()
        await doubt(h)
        h.button("No ha salido")!.action()
        #expect(h.work.book.attempts.isEmpty && h.work.book.answered.isEmpty && h.sender.tried.count == 1)
        let draft = h.window.draft(for: "m")!
        #expect(h.assistant.text(for: draft) == "Retocado a mano.")
        h.assistant.send(draft)
        h.assistant.send(draft)
        await h.wait { if case .sent = h.window.sending { true } else { false } }
        h.assistant.send(draft)
        #expect(h.sender.tried.count == 2 && h.window.sending == .sent(mailID: "m"))
    }

    @Test func cerrarYAbrirLaAppConservaLaDuda() async {
        let h = Harness()
        await h.start()
        await doubt(h)
        let second = Harness()
        second.work = h.work
        await second.start()
        _ = second.reply()
        #expect(second.scene.phrase == "No sé si ha salido." && second.work.book.attempts["m"] != nil)
        second.button("Ha salido")!.action()
        #expect(second.work.book.answered["m"] != nil && second.work.book.attempts.isEmpty)
    }

    @Test func conOtroEnvioEnMarchaLaDudaSigueALaVista() async {
        let h = Harness()
        var other = mail
        other.id = "n"
        other.threadID = "u"
        h.reader.mails = [mail, other]
        h.work.book.attempts["m"] = SendAttempt(threadID: "t", at: at(12))
        await h.start()
        h.window.send("Vale.", to: "n", at: nil)
        _ = h.reply()
        #expect(h.scene.phrase == "No sé si ha salido." && h.button("No ha salido") != nil)
        h.button("No ha salido")!.action()
        #expect(h.work.book.attempts["m"] == nil)
    }

    // MARK: La cuenta de 5 s

    @Test func enLaCuentaSeDiceQueCerrarNoLaPara() async {
        let h = Harness()
        await h.start()
        let draft = h.reply()
        h.window.windowDidOpen()
        h.assistant.send(draft)
        #expect(h.scene.detail == "Aunque cierres la ventana, saldrá.")
        h.window.windowDidClose()
        await h.wait { h.sender.tried.count == 1 }
    }

    // MARK: Ver el jueves

    @Test func verElJuevesAbreLaSemanaEnEseDia() async {
        let h = Harness()
        await h.start()
        let draft = h.reply()
        h.assistant.send(draft)
        await h.wait { if case .sent = h.window.sending { true } else { false } }
        h.button("Ver el jueves")!.action()
        #expect(h.window.screen == .week)
        #expect(h.window.weekDay.map { calendar.isDate($0, inSameDayAs: at(0, day: 2)) } == true)
    }

    // MARK: El balanceo

    @Test func elBalanceoSeParaFueraDeLaVentanaYApagado() {
        _ = NSApplication.shared
        let drift = DriftView(rise: 4, period: 8, isOn: true, content: AnyView(Color.clear))
        #expect(drift.layer?.animation(forKey: DriftView.key) == nil)
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 100, height: 100), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(drift)
        #expect(drift.layer?.animation(forKey: DriftView.key) != nil)
        // Al salir de la escena o con «Reducir movimiento».
        drift.isOn = false
        #expect(drift.layer?.animation(forKey: DriftView.key) == nil)
        drift.isOn = true
        // Al cerrar la ventana la escena se quita.
        drift.removeFromSuperview()
        #expect(drift.layer?.animation(forKey: DriftView.key) == nil)
        #expect(drift.hitTest(.zero) == nil)
    }
}
