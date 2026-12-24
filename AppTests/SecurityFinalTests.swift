import AppKit
import NimbusAI
import NimbusCore
import NimbusGoogle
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

private let mails = [
    MailItem(id: "m1", threadID: "t1", fromName: "García", fromAddress: "garcia@example.com", subject: "Tutoría",
             snippet: "¿Te viene bien el jueves a las 16:00?", date: at(12)),
    MailItem(id: "m2", threadID: "t2", fromName: "Ana", fromAddress: "ana@example.com", subject: "Apuntes",
             snippet: "¿Me pasas los apuntes?", date: at(11), replyTo: ["otra@example.org"]),
]
private let addresses = ["m1": ["garcia@example.com"], "m2": ["otra@example.org"]]

@MainActor private final class Sender: ReplySending {
    var tried: [OutgoingReply] = []
    var results: [MailSendError?] = []
    /// Con esto puesto, Gmail no contesta hasta soltarlo.
    var isSlow = false
    var onSend: (OutgoingReply) -> Void = { _ in }
    private var held: [CheckedContinuation<Void, Never>] = []

    func send(_ reply: OutgoingReply) async throws {
        tried.append(reply)
        onSend(reply)
        let result = results.isEmpty ? nil : results.removeFirst()
        if isSlow { await withCheckedContinuation { held.append($0) } }
        if let result { throw result }
    }
    func release() {
        let all = held
        held = []
        all.forEach { $0.resume() }
    }
}

private final class Asker: AssistantAsking, @unchecked Sendable {
    var proposals: [Proposal] = []
    func ask(_ question: String, kind: AskKind, snapshot: Snapshot, courses: [Course], now: Date, calendar: Calendar) async throws -> AIReply {
        AIReply(text: "Te propongo.", proposals: proposals, sent: SentData(summary: "1 correo", lines: [], raw: ""))
    }
    func reset() async {}
}

private final class Auth: AuthControlling, @unchecked Sendable {
    var isConnected = true
    var address = "alex@example.com"
    var hasClientFile: Bool { true }
    func importClientFile(_ url: URL) throws {}
    func state() async throws -> GoogleAuth.State { isConnected ? .connected : .notConnected }
    func connect() async throws -> Set<GoogleScope> { isConnected = true; return Set(GoogleScope.reading) }
    func disconnect() async throws -> Bool { isConnected = false; return true }
    func accountAddress() async -> String? { address }
    func authorizeSending() async throws {}
}

private struct Reader: GoogleReading {
    func refresh(previous: Snapshot?, now: Date, calendar: Calendar) async -> Snapshot {
        var s = Snapshot(generatedAt: now, mails: mails, statuses: [.calendar: .init(state: .ok), .classroom: .init(state: .ok), .gmail: .init(state: .ok)])
        s.assignments = [Assignment(id: "a", courseID: "1", courseName: "Cálculo", title: "Problemas", due: at(23, 59, day: 1), state: .pending)]
        return s
    }
}

private final class Work: WorkStoring, @unchecked Sendable {
    var book = WorkBook()
    func loadWork() -> WorkBook { book }
    func save(_ w: WorkBook) throws { book = w }
}

@MainActor private final class Harness {
    let sender = Sender()
    let asker = Asker()
    let auth = Auth()
    let work = Work()
    var time = 0.0
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private(set) var app: AppModel!
    private(set) var window: WindowModel!
    private(set) var assistant: AssistantModel!

    init(confirmPause: TimeInterval = 0) async {
        let keys = MemoryAIKeys(), store = AIStore(directory: nil)
        try? keys.save(APIKey("clave-inventada-7f3a"), for: .claude)
        var env = AppEnvironment(auth: auth, reader: Reader())
        env.now = { at(13, 5) }
        env.calendar = { calendar }
        env.workStore = work
        env.replySender = sender
        env.replyClock = ReplyClock(now: { [unowned self] in time }, frame: { [unowned self] in await withCheckedContinuation { self.waiting.append($0) } })
        env.confirmPause = confirmPause
        env.aiKeys = keys
        env.aiStore = store
        env.reserveNoticeSaid = { true }
        app = AppModel(environment: env)
        window = WindowModel(app: app)
        let asker = asker
        assistant = AssistantModel(window, settings: AISettingsModel(store: store, keys: keys) { _, _ in }, asker: { asker })
        window.assistantMemo = assistant
        await app.startAndWait()
        await settle()
    }

    func settle() async { for _ in 0..<12 { await Task.yield() } }
    /// La cuenta mira el reloj solo cuando la prueba le da un fotograma.
    func frame() async {
        await settle()
        let due = waiting
        waiting = []
        due.forEach { $0.resume() }
        await settle()
    }
    deinit { waiting.forEach { $0.resume() } }
    /// Medio segundo cada vez, como mucho: un salto mayor es que el Mac ha dormido.
    func pass(_ seconds: Double) async {
        for _ in 0..<Int(seconds * 2) { await settle(); time += 0.5; await frame() }
    }
    func open(_ mailID: String) {
        window.reply(to: mailID)
        assistant.enter(window.assistant)
    }
    var scene: AssistantScene? {
        guard window.screen == .assistant, case .reply(let id, _) = window.assistant else { return nil }
        return ReplyScreen.scene(assistant, mailID: id)
    }
    func press(_ title: String) {
        guard let button = scene?.buttons.first(where: { $0.title == title }) else { Issue.record("no está «\(title)»: \(scene?.buttons.map(\.title) ?? [])"); return }
        button.action()
    }
    func write(_ text: String, _ mailID: String) { assistant.write(text, in: window.draft(for: mailID)!) }
    func draftWithAI(_ text: String, _ mailID: String) async {
        asker.proposals = [.draftReply(mailID: mailID, text: text)]
        assistant.askForDraft(window.draft(for: mailID)!)
        await settle()
    }
}

@MainActor @Suite(.timeLimit(.minutes(2))) struct SecurityFinalTests {
    // MARK: El aviso de otra dirección

    @Test func dosPulsacionesSeguidasNoSaltanElAviso() async {
        let h = await Harness(confirmPause: 0.8)
        h.open("m2")
        h.press("Enviar")
        // El segundo clic de un doble clic, o Comando e Intro sin soltar.
        for _ in 0..<5 { h.time += 0.1; h.press("Sí, enviar") }
        #expect(h.window.sending == .idle)
        h.time += 0.9
        h.press("Sí, enviar")
        #expect(h.window.sending == .holding(mailID: "m2"))
        await h.pass(6)
        #expect(h.sender.tried.map(\.recipients) == [["otra@example.org"]])
    }

    // MARK: El texto que sale es el que se ve

    @Test func conElPermisoReciénDadoTampocoSaleOtraCosa() async {
        let h = await Harness()
        h.sender.results = [.needsPermission]
        h.open("m1")
        h.write("Lo primero.", "m1")
        h.press("Enviar")
        await h.pass(6)
        #expect(h.window.sending == .needsPermission(mailID: "m1"))
        h.window.go(.today)
        h.assistant.leave()
        // Una propuesta de «Preguntar» deja otro borrador en el papel, que la pantalla del permiso no enseña.
        h.window.ask("Contesta a García")
        h.asker.proposals = [.draftReply(mailID: "m1", text: "Borrador de la IA.")]
        h.assistant.enter(h.window.assistant)
        await h.settle()
        h.assistant.accept(0)
        h.assistant.enter(h.window.assistant)
        h.press("Dar permiso")
        await h.settle()
        await h.pass(6)
        #expect(h.sender.tried.count == 1, "con el permiso no sale nada que no se haya leído")
        #expect(h.scene?.isPaper == true && h.assistant.author(of: h.window.draft(for: "m1")!) == .claude)
        h.press("Enviar")
        await h.pass(6)
        #expect(h.sender.tried.map(\.text) == ["Lo primero.", "Borrador de la IA."])
    }

    @Test func reintentarLlevaLoUltimoQueSeHaTecleado() async {
        let h = await Harness()
        h.sender.results = [.offline]
        h.open("m1")
        h.write("Lo primero.", "m1")
        h.press("Enviar")
        await h.pass(6)
        h.write("Corregido.", "m1")
        h.window.retrySend()
        await h.pass(6)
        #expect(h.sender.tried.map(\.text) == ["Lo primero.", "Corregido."])
    }

    // MARK: Propuestas

    @Test func loYaHechoNoSeReservaNiSeVuelveAMarcar() async {
        let h = await Harness()
        h.window.ask("¿Me ayudas?")
        h.asker.proposals = [.calendarBlock(title: "Estudiar", start: at(18), end: at(19), forID: "a"), .markDone(.task, id: "a")]
        h.assistant.enter(h.window.assistant)
        await h.settle()
        #expect(h.assistant.step == .answer)
        h.window.finishTask("a")
        let done = h.work.book.done
        h.assistant.accept(0)
        h.assistant.accept(1)
        #expect(h.assistant.state(of: 0) == .stale && h.assistant.state(of: 1) == .stale)
        #expect(h.work.book.reserved.isEmpty && h.work.book.done == done)
    }

    // MARK: Widgets

    @Test func elEnlaceDeUnaReunionNoLlegaALosWidgets() {
        func place(_ text: String) -> String? {
            let event = DayEvent(id: "e", title: "Clase", start: at(16), end: at(17), location: text)
            let ok = SourceStatus(state: .ok, lastSuccess: at(13))
            let deck = WidgetDeckMaker.make(snapshot: Snapshot(generatedAt: at(13), events: [event], statuses: [.calendar: ok]), settings: AppSettings(), work: WorkBook(),
                                            weatherNotes: [:], weather: Track([], until: at(13)), isConnected: true, applied: [], now: at(13), calendar: calendar)
            guard case .event(let next)? = deck.next.value(at: at(13)) else { Issue.record("sin lo siguiente"); return nil }
            return next.place
        }
        #expect(place("https://zoom.example/j/99?pwd=SECRETO") == nil)
        #expect(place("Aula 3, https://zoom.example/j/99?pwd=SECRETO") == nil)
        #expect(place("meet.example.com/abc-defg") == nil && place("sala@example.com") == nil)
        #expect(place("Aula 3") == "Aula 3" && place("Biblioteca, 2.ª planta") == "Biblioteca, 2.ª planta")
    }

    // MARK: Todas las combinaciones

    /// Una persona que pulsa cualquier cosa en cualquier orden. En cada envío se comprueba que lo pidió, con ese texto, a esa
    /// dirección, hace 5 s, una vez y sin haberlo deshecho.
    /// Con `SEMILLAS` en el entorno se prueban más.
    @Test func pulsandoAlAzarNadaSaleSinPedirlo() async {
        // La 124 es la que encontró que, al dar el permiso, salía un texto que no era el del papel.
        let seeds = ProcessInfo.processInfo.environment["SEMILLAS"].flatMap { Int($0) }.map { Array(0..<$0) } ?? Array(0..<12) + [124]
        var sent = 0
        for seed in seeds { sent += await wander(UInt64(seed)) }
        // Que no salga nada mal porque no sale nada no valdría.
        #expect(sent >= seeds.count, "\(sent) envíos")
    }

    private func wander(_ seed: UInt64) async -> Int {
        var dice = Dice(state: seed &* 0x9E3779B97F4A7C15 &+ 1)
        let h = await Harness()
        var asked: (reply: OutgoingReply, since: Double)?
        var doubts = Set<String>(), story: [String] = [], drafts = 0
        func fail(_ why: String) { Issue.record("semilla \(seed): \(why)\n\(story.suffix(25).joined(separator: "\n"))") }

        h.sender.onSend = { reply in
            story.append("SALE \(reply.mailID) «\(reply.text)»")
            guard let wish = asked else { return fail("sale sin pedirlo") }
            if wish.reply != reply { fail("sale otra cosa: se pidió «\(wish.reply.text)» a \(wish.reply.mailID)") }
            if reply.recipients != addresses[reply.mailID] { fail("va a \(reply.recipients ?? [])") }
            if h.time - wish.since < 5 { fail("sale a los \(h.time - wish.since) s") }
            if doubts.contains(reply.mailID) { fail("sale otra vez sin saber si salió la anterior") }
            if h.app.snapshot?.isSample == true || !h.auth.isConnected { fail("sale sin cuenta o con el ejemplo") }
            asked = nil
        }
        /// Tras cada pulsación: lo que se está reteniendo es lo que se leía en el papel.
        func note(_ shown: [String: String]) {
            switch h.window.sending {
            case .holding(let id):
                guard asked == nil, let reply = h.window.outbox.reply else { return }
                if let text = shown[id], text != reply.text { fail("se retiene «\(reply.text)» y se leía «\(text)»") }
                asked = (reply, h.time)
            case .sending: break
            case .unsure(let id): doubts.insert(id); asked = nil
            default: asked = nil
            }
        }
        func papers() -> [String: String] {
            Dictionary(uniqueKeysWithValues: mails.compactMap { m in h.window.draft(for: m.id).map { (m.id, AssistantText.untied(h.assistant.text(for: $0))) } })
        }

        for _ in 0..<70 {
            let shown = papers()
            switch dice.roll(21) {
            case 0, 1, 2:
                let id = mails[dice.roll(2)].id
                story.append("abre \(id)")
                if h.window.screen != .start { h.open(id) }
            case 3...9:
                guard let scene = h.scene, let button = scene.buttons.filter({ !$0.isDisabled && !$0.title.hasPrefix("Copiar") }).element(&dice) else { break }
                story.append("pulsa «\(button.title)» en \(h.window.assistant)")
                if ["Ha salido", "No ha salido"].contains(button.title), case .reply(let id, _) = h.window.assistant { doubts.remove(id) }
                button.action()
                if dice.roll(4) == 0 { button.action(); story.append("  y otra vez") }
            case 10:
                guard let scene = h.scene, let stone = scene.stones.compactMap(\.action).element(&dice) else { break }
                story.append("elige una salida")
                stone()
            case 11, 12:
                guard h.scene?.isPaper == true, case .reply(let id, _) = h.window.assistant, let draft = h.window.draft(for: id) else { break }
                drafts += 1
                story.append("escribe «Texto \(drafts)» a \(id)")
                h.assistant.write("Texto \(drafts)", in: draft)
            case 13:
                guard h.scene?.isPaper == true, case .reply(let id, _) = h.window.assistant else { break }
                drafts += 1
                story.append("pide a la IA «IA \(drafts)» para \(id)")
                await h.draftWithAI("IA \(drafts)", id)
            case 14:
                story.append("va a Hoy")
                h.window.go(.today)
                h.assistant.leave()
            case 15:
                guard h.window.screen == .today, let card = h.window.today.waiting else { break }
                story.append("pulsa «\(card.actionTitle)» en Hoy: \(card.id)")
                h.window.act(on: card)
                if h.window.screen == .assistant { h.assistant.enter(h.window.assistant) }
            case 16:
                guard h.window.screen == .today, let card = h.window.today.waiting, card.canDismiss else { break }
                story.append("«Ya está» en \(card.id)")
                h.window.dismiss(card)
                if h.window.sending == .idle, card.id.hasPrefix("send:") { doubts.remove(String(card.id.dropFirst(5))) }
            case 17:
                let result: MailSendError? = [nil, .offline, .needsPermission, .needsReconnect, .notSent("x"), .unknown][dice.roll(6)]
                story.append("Gmail contestará \(String(describing: result))")
                h.sender.results = [result]
                h.sender.isSlow = dice.roll(2) == 0
            case 18:
                switch dice.roll(5) {
                case 0:
                    story.append("desconecta y conecta")
                    await h.app.disconnect()
                    asked = nil
                    doubts = []
                    await h.pass(6)
                    await h.app.connect()
                case 1:
                    story.append("ejemplo")
                    h.app.showSample()
                    await h.pass(6)
                    h.app.hideSample()
                default:
                    story.append("duerme el Mac")
                    h.time += 30
                    await h.frame()
                }
            case 19:
                guard h.window.screen != .start else { break }
                let id = mails[dice.roll(2)].id
                drafts += 1
                story.append("acepta en Preguntar el borrador «IA \(drafts)» para \(id)")
                h.asker.proposals = [.draftReply(mailID: id, text: "IA \(drafts)")]
                h.window.ask("Contesta \(drafts)")
                h.assistant.enter(h.window.assistant)
                await h.settle()
                h.assistant.accept(0)
                h.assistant.enter(h.window.assistant)
            default: break
            }
            await h.settle()
            note(shown)
            if dice.roll(3) == 0 { h.sender.release() }
            if dice.roll(2) == 0 {
                let seconds = Double(dice.roll(7))
                story.append("pasan \(seconds) s")
                await h.pass(seconds)
                note([:])
            }
        }
        h.sender.release()
        return h.sender.tried.count
    }

    // MARK: La guía

    /// Los pasos nombran los botones que hay. La guía va dentro de la app y es lo primero que se lee.
    @Test func laGuiaNombraLosBotonesQueHay() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let guide = try String(contentsOf: root.appending(path: "docs/CONECTAR-GOOGLE.md"), encoding: .utf8)
        for action in [StartAction.chooseFile, .connect] { #expect(guide.contains("**\(action.title)**"), "\(action.title)") }
        #expect(guide.contains("**Dar permiso**") && guide.contains("Falta el permiso para enviar.") && guide.contains("**Desconectar y borrar datos…**"))
        #expect(!guide.contains("La primera vez que pulses **Enviar**, Bob-0 abre el navegador"))
        for scope in guide.matches(of: #/https://www\.googleapis\.com/auth/[a-z.]+/#) { #expect(GoogleScope(rawValue: String(scope.0)) == .gmailCompose) }
    }
}

private struct Dice {
    var state: UInt64
    mutating func roll(_ sides: Int) -> Int {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return Int(state % UInt64(sides))
    }
}

private extension Array {
    func element(_ dice: inout Dice) -> Element? { isEmpty ? nil : self[dice.roll(count)] }
}
