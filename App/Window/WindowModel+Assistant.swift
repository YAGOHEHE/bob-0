import Foundation
import NimbusAI
import NimbusCore
import Observation

/// Lo que se ha enviado de verdad en una pregunta, sacado del `ContextPack` que salió.
struct SentData: Sendable, Equatable {
    struct Line: Sendable, Equatable {
        var title: String
        var detail: String
        var tone: Tone
        var isWide = false
    }
    /// «1 correo y 2 eventos».
    var summary: String
    var lines: [Line]
    /// El texto tal cual, sin la pregunta.
    var raw: String

    init(summary: String, lines: [Line], raw: String) {
        self.summary = summary; self.lines = lines; self.raw = raw
    }

    init(_ pack: ContextPack, now: Date, calendar: Calendar) {
        summary = pack.summary
        raw = pack.serialized
        var lines = pack.notes.map { Line(title: "Aviso para la IA", detail: $0, tone: .cream, isWide: true) }
        lines += pack.previous.map { Line(title: "Pregunta anterior: \($0.question)", detail: "Respuesta: \($0.answer)", tone: .cream, isWide: true) }
        lines += pack.items.filter { $0.kind != .gap }.map { Self.line($0.kind, $0.fields, now: now, calendar: calendar) }
        // Los huecos son muchos y solo llevan horas: una ficha para todos.
        let gaps = pack.items.filter { $0.kind == .gap }.count
        if gaps > 0 { lines.append(Line(title: gaps == 1 ? "1 hueco libre" : "\(gaps) huecos libres", detail: "Cuándo empieza y cuándo acaba cada uno", tone: .cream)) }
        self.lines = lines
    }

    /// Los campos de un dato en una frase. Lo que no se conoce sale con su clave: aquí no se calla nada.
    static func line(_ kind: ContextPack.Kind, _ fields: [String: String], now: Date, calendar: Calendar) -> Line {
        var fields = fields
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX"); format.calendar = calendar; format.timeZone = calendar.timeZone; format.dateFormat = "yyyy-MM-dd HH:mm"
        func take(_ key: String) -> String? { fields.removeValue(forKey: key) }
        func moment(_ s: String) -> String {
            guard let d = format.date(from: s) else { return s }
            return "\(AssistantText.day(d, now: now, calendar)) a \(AssistantText.theClock(d, calendar))"
        }
        var parts: [String] = []
        let title: String, tone: Tone
        switch kind {
        case .mail:
            title = [take("de"), take("asunto")].compactMap { $0 }.joined(separator: ": ")
            tone = .pink
            if let text = take("fragmento"), !text.isEmpty { parts.append("«\(text)»") }
            if let date = take("fecha") { parts.append(moment(date)) }
        case .task:
            title = take("título") ?? "Tarea"
            tone = .yellow
            if let subject = take("asignatura") { parts.append(subject) }
            if let due = take("plazo") { parts.append(due == "sin fecha" ? due : "para \(moment(due))") }
        case .event:
            title = take("título") ?? "Evento"
            tone = .mint
            let from = take("inicio") ?? "", to = take("fin") ?? ""
            if let a = format.date(from: from), let b = format.date(from: to) {
                let day = AssistantText.day(a, now: now, calendar)
                if take("todo el día") != nil { parts.append("\(day), todo el día") }
                else if calendar.isDate(a, inSameDayAs: b) { parts.append("\(day), \(AssistantText.clock(a, calendar)) a \(AssistantText.clock(b, calendar))") }
                else { parts.append("de \(moment(from)) hasta \(moment(to))") }
            }
            if let place = take("lugar") { parts.append(place) }
        case .course:
            title = take("nombre") ?? "Curso"
            tone = .paper
            if let done = take("lecciones hechas") { parts.append("\(done) lecciones") }
            if let done = take("sesiones hechas") { parts.append("\(done) sesiones") }
            if let minutes = take("minutos por lección") ?? take("minutos por sesión") { parts.append("\(minutes) min cada una") }
            if let date = take("fecha orientativa") { parts.append("para \(format.date(from: date).map { AssistantText.day($0, now: now, calendar) } ?? date)") }
        case .gap:
            title = "Hueco libre"
            tone = .cream
        }
        parts += fields.sorted { $0.key < $1.key }.map { $0.value == "sí" ? $0.key : "\($0.key): \($0.value)" }
        return Line(title: title, detail: parts.joined(separator: ", "), tone: tone, isWide: kind == .mail)
    }
}

struct AIReply: Sendable, Equatable {
    var text: String
    var proposals: [Proposal] = []
    var discarded = 0
    var sent: SentData
    var costUSD = 0.0
    /// La que ha contestado: la conectada puede haber cambiado desde entonces.
    var provider = AIProvider.claude
}

/// La conversación con la IA, detrás de un protocolo para probarla sin red ni llavero.
protocol AssistantAsking: Sendable {
    func ask(_ question: String, kind: AskKind, snapshot: Snapshot, courses: [Course], now: Date, calendar: Calendar) async throws -> AIReply
    func reset() async
}

struct LiveAsking: AssistantAsking {
    let assistant: Assistant
    func ask(_ question: String, kind: AskKind, snapshot: Snapshot, courses: [Course], now: Date, calendar: Calendar) async throws -> AIReply {
        let a = try await assistant.ask(question, kind: kind, snapshot: snapshot, courses: courses, now: now, calendar: calendar)
        return AIReply(text: a.text, proposals: a.proposals, discarded: a.discarded, sent: SentData(a.sent, now: now, calendar: calendar), costUSD: a.costUSD)
    }
    func reset() async { await assistant.reset() }
}

/// Lo que hace la pantalla del asistente. La clave de la IA no pasa por aquí: vive en `AISettingsModel` hasta guardarse.
@MainActor @Observable final class AssistantModel {
    enum Step: Equatable {
        case suggestions
        case local(Suggestion.Kind)
        case thinking
        case answer
        /// «Qué he enviado».
        case sent
        case failure(AIError)
        case chooseAI
        case key(AIProvider)
        /// En qué web de MiniMax está la cuenta, antes de pedir la clave.
        case web
        /// El llavero aún no ha dicho si hay clave.
        case reading
        /// «Ya pienso con X», antes de seguir con la pregunta.
        case ready
        case myAI
        case removeKey
    }

    /// Cómo acabó una propuesta.
    enum ProposalState: Equatable { case offered, done, stale }

    // MARK: Preguntar

    var step = Step.suggestions
    /// Lo escrito en el campo.
    var question = ""
    private(set) var asked = ""
    private(set) var reply: AIReply?
    /// Lo ya decidido de cada propuesta. Una hecha y luego deshecha vuelve a estar ofrecida.
    private var outcomes: [Int: Outcome] = [:]
    private enum Outcome { case stale, done(stillHolds: @MainActor () -> Bool) }
    var showsRaw = false
    /// La pregunta que espera a que haya IA.
    private(set) var pending: String?
    private(set) var keyProblem: String?

    // MARK: Responder

    private var texts: [String: String] = [:]
    private var stash: [String: String] = [:]
    private var picked: [String: String] = [:]
    private var aiTexts: [String: (text: String, provider: AIProvider)] = [:]
    private var beforeAI: [String: String] = [:]
    private var edited: Set<String> = []
    /// Solo para `--render`.
    @ObservationIgnored private(set) var previewSeconds: Int?
    /// Lo que se dirá cuando salga.
    private(set) var sentDetail = ""
    private(set) var sentAt: Date?
    private(set) var isDrafting = false
    private(set) var draftProblem: String?
    var showsTheirMail = false

    // MARK: Saludo

    var isAwake = false
    @ObservationIgnored private(set) var lastSeen: Date?
    @ObservationIgnored private(set) var memory: GreetingNews.Memory?

    @ObservationIgnored unowned let window: WindowModel
    @ObservationIgnored private let injectedSettings: AISettingsModel?
    @ObservationIgnored private let makeAsker: @MainActor () -> any AssistantAsking
    @ObservationIgnored private var askerMemo: (any AssistantAsking)?
    @ObservationIgnored private var entered: AssistantMode?
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private(set) var asking: Task<Void, Never>?
    @ObservationIgnored private var keeping: Task<Void, Never>?
    @ObservationIgnored private(set) var drafting: Task<Void, Never>?
    @ObservationIgnored private var providerBefore: AIProvider?
    @ObservationIgnored private var serverBefore: MiniMaxServer?
    /// De dónde se ha venido a conectar una IA, para volver ahí con Esc.
    @ObservationIgnored private var flowOrigin: Step?
    /// La web se ha preguntado: desde la clave, Esc vuelve a ella.
    @ObservationIgnored private var askedWeb = false
    /// Lo que se deja ver «Ya pienso con X».
    @ObservationIgnored var readyPause: Duration = .milliseconds(1500)
    static let keepDelay: Duration = .milliseconds(600)

    init(_ window: WindowModel, settings: AISettingsModel? = nil, asker: (@MainActor () -> any AssistantAsking)? = nil) {
        self.window = window
        injectedSettings = settings
        let env = window.app.environment
        makeAsker = asker ?? { LiveAsking(assistant: Assistant(keys: env.aiKeys, store: env.aiStore)) }
    }

    private var app: AppModel { window.app }
    private var environment: AppEnvironment { app.environment }
    /// Se crea al abrir el asistente: hasta entonces no se toca el llavero de la IA.
    var settings: AISettingsModel { injectedSettings ?? app.aiSettings }
    var provider: AIProvider { settings.config.provider }
    var providerName: String { provider.spec.name }
    var isReady: Bool { settings.savedKey != nil }
    var isReadingKey: Bool { settings.isReadingKey }

    private var asker: any AssistantAsking {
        if let askerMemo { return askerMemo }
        let made = makeAsker()
        askerMemo = made
        return made
    }

    // MARK: Entrar y salir

    /// Una vez por visita: volver a dibujar la pantalla no la reinicia.
    func enter(_ mode: AssistantMode) {
        guard mode != entered else { return }
        entered = mode
        cancel()
        stopDrafting()
        switch mode {
        case .ask(let text):
            showsRaw = false
            // Una pregunta que esperaba a tener IA vuelve al campo: nunca sale sola más tarde.
            if let pending { question = pending }
            pending = nil
            keyProblem = nil
            step = .suggestions
            if !text.isEmpty { ask(text) }
        case .reply(let mailID, let at):
            showsTheirMail = false
            draftProblem = nil
            if let at, let draft = window.draft(for: mailID), let option = draft.options.first(where: { $0.at == at }) { choose(option, in: draft) }
        case .greeting:
            isAwake = false
        }
    }

    func leave() {
        entered = nil
        cancel()
        stopDrafting()
        flush()
        if isConnecting {
            abandonKey()
            step = .suggestions
        }
    }

    /// Pidiendo la clave o la web en la que está la cuenta.
    var isConnecting: Bool {
        switch step {
        case .key, .web: true
        // Mientras el llavero contesta, la IA elegida ya está puesta.
        case .reading: providerBefore != nil
        default: false
        }
    }

    /// Deja de conectar una IA, con la de antes puesta y la pregunta en el campo.
    func abandonKeyFlow() {
        abandonKey()
        flowOrigin = nil
        forgetPending()
    }

    /// Esc dentro del asistente: vuelve un paso. Falso si ya no queda ninguno y hay que salir.
    func escape() -> Bool {
        guard case .ask = window.assistant else { return false }
        switch step {
        case .thinking: cancel()
        case .sent: step = .answer
        case .removeKey: step = .myAI
        case .myAI: step = reply == nil ? .suggestions : .answer
        case .reading where isConnecting: abandonKeyFlow()
        case .chooseAI, .ready, .failure, .reading: forgetPending()
        case .key:
            keyProblem = nil
            settings.stopChecking()
            if askedWeb { step = .web } else { leaveKeyFlow() }
        case .web: leaveKeyFlow()
        case .suggestions, .local, .answer: return false
        }
        return true
    }

    /// Al olvidar la cuenta o al entrar y salir del ejemplo: nada de antes se queda.
    func forget() {
        if isConnecting { abandonKey() }
        cancel()
        stopDrafting()
        keeping?.cancel()
        if let asker = askerMemo { Task { await asker.reset() } }
        askerMemo = nil
        reply = nil; asked = ""; question = ""; pending = nil; outcomes = [:]; step = .suggestions
        texts = [:]; stash = [:]; picked = [:]; aiTexts = [:]; beforeAI = [:]; edited = []
        sentDetail = ""; sentAt = nil; draftProblem = nil; memory = nil; lastSeen = nil
    }

    func windowOpened(lastSeen: Date?) { self.lastSeen = lastSeen }

    func windowClosed() {
        flush()
        memory = app.snapshot.map(GreetingNews.memory)
    }

    var news: [GreetingNews.Item] {
        guard let snapshot = app.snapshot else { return [] }
        return GreetingNews.items(snapshot: snapshot, attention: app.plan?.attention ?? [], memory: memory, lastSeen: lastSeen, now: environment.now())
    }

    // MARK: Preguntar

    private static func folded(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es_ES"))
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }

    /// Lo que se puede contestar aquí: la frase de una sugerencia. Sin IA, también lo que se le parece.
    func suggestion(for text: String, loosely: Bool) -> Suggestion? {
        let typed = Self.folded(text), all = window.suggestions
        if let exact = all.first(where: { Self.folded($0.text) == typed }) { return exact }
        // La sugerencia lleva el nombre corto del curso; escrito entero es la misma pregunta.
        if let course = app.settings.courses.first(where: { Self.folded("¿Cuánto me falta de \($0.name)?") == typed }),
           let same = all.first(where: { $0.kind == .course(course.id) }) { return same }
        guard loosely else { return nil }
        if typed.contains("planific") { return all.first { $0.kind == .plan } }
        if ["que hago", "que hago ahora", "que toca", "por donde empiezo"].contains(typed) { return all.first { $0.kind == .now } }
        return nil
    }

    func ask(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        question = ""
        if let known = suggestion(for: text, loosely: !isReady && !isReadingKey) { return show(known.kind) }
        if isReadingKey {
            pending = text
            return waitForKey { [weak self] in
                guard let self else { return }
                if isReady { send(text) } else { step = .chooseAI }
            }
        }
        guard isReady else {
            pending = text
            step = .chooseAI
            return
        }
        send(text)
    }

    func show(_ kind: Suggestion.Kind) {
        cancel()
        step = .local(kind)
    }

    private func send(_ text: String) {
        turn += 1
        let turn = turn
        asking?.cancel()
        asked = text
        pending = nil
        showsRaw = false
        step = .thinking
        let now = environment.now(), snapshot = window.snapshotForAI(now: now), provider = provider
        let courses = app.settings.courses, calendar = environment.calendar()
        let kind: AskKind = Self.folded(text).contains("planific") ? .planWeek : .everyday
        let asker = asker
        asking = Task { [weak self] in
            do {
                var answer = try await asker.ask(text, kind: kind, snapshot: snapshot, courses: courses, now: now, calendar: calendar)
                guard let self, self.turn == turn else { return }
                answer.provider = provider
                reply = answer
                outcomes = [:]
                step = .answer
            } catch {
                guard let self, self.turn == turn, !(error is CancellationError) else { return }
                // La pregunta se queda en el campo, para retocarla o repetirla.
                question = text
                step = .failure(error as? AIError ?? .badResponse)
            }
        }
    }

    /// Deja de pensar. La pregunta vuelve al campo, para no perderla.
    func cancel() {
        turn += 1
        asking?.cancel()
        guard step == .thinking else { return }
        step = .suggestions
        question = asked
    }

    func askAgain() {
        question = ""
        send(asked)
    }

    /// La clave guardada no vale: se pega otra y se sigue con la pregunta.
    func changeKey() {
        pending = asked.isEmpty ? nil : asked
        question = ""
        flowOrigin = step
        askedWeb = false
        settings.draft = ""
        keyProblem = nil
        step = .key(provider)
    }

    func startOver() {
        cancel()
        if let askerMemo { Task { await askerMemo.reset() } }
        reply = nil
        outcomes = [:]
        asked = ""
        step = .suggestions
    }

    private func forgetPending() {
        question = pending ?? question
        pending = nil
        keyProblem = nil
        step = .suggestions
    }

    /// Sin parpadear por «¿Con qué IA pienso?» mientras no se sabe si ya hay una.
    private func waitForKey(then next: @escaping @MainActor () -> Void) {
        step = .reading
        turn += 1
        let turn = turn
        asking?.cancel()
        asking = Task { [weak self] in
            while self?.isReadingKey == true && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(30)) }
            guard let self, self.turn == turn, step == .reading else { return }
            next()
        }
    }

    // MARK: Conectar una IA

    func choose(_ provider: AIProvider) {
        providerBefore = providerBefore ?? self.provider
        switch step {
        case .web, .key, .reading: break
        default: flowOrigin = step
        }
        askedWeb = false
        settings.config.provider = provider
        keyProblem = nil
        if isReadingKey { return waitForKey { [weak self] in self?.askForKey(provider) } }
        askForKey(provider)
    }

    private func askForKey(_ provider: AIProvider) {
        if isReady { return connected() }
        // MiniMax tiene dos webs y la clave solo vale en la suya: antes de pedirla se pregunta cuál.
        if provider == .minimax {
            askedWeb = true
            step = .web
        } else {
            step = .key(provider)
        }
    }

    /// La web elegida, y a por la clave.
    func choose(_ server: MiniMaxServer) {
        use(server)
        keyProblem = nil
        step = .key(.minimax)
    }

    /// Cambiar de web desde la pantalla de la clave. Lo pegado se queda y no se comprueba solo.
    func use(_ server: MiniMaxServer) {
        serverBefore = serverBefore ?? settings.config.minimaxServer
        keyProblem = nil
        settings.useServer(server)
    }

    /// La clave pegada no la ha reconocido una web: la persona pide probarla en la otra.
    func tryKey(on server: MiniMaxServer) async {
        use(server)
        await saveKey()
    }

    func pasteAnotherKey() {
        settings.draft = ""
        keyProblem = nil
        settings.stopChecking()
    }

    /// La clave guardada no la reconoce una web: se pregunta otra vez en la que diga la persona.
    func askAgain(on server: MiniMaxServer) {
        settings.useServer(server)
        askAgain()
    }

    /// «Ahora no».
    func skipAI() {
        if isConnecting { abandonKeyFlow() } else { forgetPending() }
    }

    /// Comprueba y guarda en el llavero lo pegado.
    func saveKey() async {
        guard !settings.draft.isEmpty else { keyProblem = "Falta la clave."; return }
        keyProblem = nil
        await settings.save()
        guard case .key(let shown) = step, shown == provider else { return }
        if settings.draft.isEmpty, settings.savedKey != nil {
            connected()
        } else if case .bad(let text) = settings.status {
            keyProblem = text
        }
    }

    private func abandonKey() {
        settings.draft = ""
        keyProblem = nil
        settings.stopChecking()
        if let serverBefore { settings.useServer(serverBefore) }
        serverBefore = nil
        if let providerBefore, settings.savedKey == nil { settings.config.provider = providerBefore }
        providerBefore = nil
    }

    /// Sale de conectar una IA y vuelve a donde se estaba.
    private func leaveKeyFlow() {
        abandonKey()
        switch flowOrigin {
        case .myAI?: step = .myAI
        case let origin?:
            if case .failure = origin {
                question = pending ?? question
                pending = nil
                step = origin
            } else if origin == .chooseAI {
                step = .chooseAI
            } else {
                forgetPending()
            }
        case nil: step = .chooseAI
        }
        flowOrigin = nil
    }

    private func connected() {
        providerBefore = nil
        serverBefore = nil
        flowOrigin = nil
        keyProblem = nil
        window.persona.smile()
        guard let pending else { step = .myAI; return }
        step = .ready
        turn += 1
        let turn = turn, pause = readyPause
        asking = Task { [weak self] in
            try? await Task.sleep(for: pause)
            guard let self, self.turn == turn, step == .ready else { return }
            send(pending)
        }
    }

    func removeKey() {
        settings.remove()
        if let askerMemo { Task { await askerMemo.reset() } }
        reply = nil
        step = .chooseAI
    }

    // MARK: Propuestas

    func state(of index: Int) -> ProposalState {
        switch outcomes[index] {
        case nil: .offered
        case .stale: .stale
        case .done(let stillHolds): stillHolds() ? .done : .offered
        }
    }

    /// Lo único que hace algo, y solo al pulsar. Antes se comprueba otra vez con lo leído ahora.
    func accept(_ index: Int) {
        guard let reply, reply.proposals.indices.contains(index), state(of: index) == .offered else { return }
        let proposal = reply.proposals[index]
        let now = environment.now(), calendar = environment.calendar()
        // Lo que se ha dado por hecho aquí sigue pendiente en Classroom, pero ya no hay nada que hacer con ello.
        var current = app.snapshot
        current?.assignments.removeAll { window.isDone($0.id) }
        guard let snapshot = current,
              proposal.holds(in: snapshot, courses: app.settings.courses, taken: window.reservedTimes, now: now, calendar: calendar) else {
            outcomes[index] = .stale
            return
        }
        switch proposal {
        case .draftReply(let mailID, let text):
            useAIText(text, from: reply.provider, for: mailID)
            window.reply(to: mailID)
            return
        case .respondInvitation(let eventID, _):
            guard let url = snapshot.events.first(where: { $0.id == eventID })?.url else { outcomes[index] = .stale; return }
            app.perform(.openURL(url))
            // Se contesta en Google Calendar: el botón sigue valiendo.
            return
        case .calendarBlock(let title, let start, let end, let forID):
            let taskID = app.settings.courses.contains { $0.id.uuidString == forID } ? "course:\(forID)"
                : snapshot.events.contains { $0.id == forID } ? "event:\(forID)" : forID
            let block = WorkBlock(id: "ai-\(forID)-\(Int(start.timeIntervalSince1970))", taskID: taskID, title: title, start: start, end: end)
            window.reserve(block)
            outcomes[index] = .done { [window] in window.isReserved(block.id) }
        case .markDone(let kind, let id):
            if kind == .task {
                window.finishTask(id)
                outcomes[index] = .done { [window] in window.isDone(id) }
            } else if let course = UUID(uuidString: id), let before = app.settings.courses.first(where: { $0.id == course })?.doneLessons {
                window.lessonDone(course)
                outcomes[index] = .done { [app] in (app.settings.courses.first { $0.id == course }?.doneLessons ?? 0) > before }
            }
        }
    }

    // MARK: Responder

    func text(for draft: ReplyDraft) -> String { texts[draft.mailID] ?? AssistantText.tied(draft.opening) }

    /// La opción marcada: la elegida, o la que coincide con lo que hay escrito.
    func selected(in draft: ReplyDraft) -> String? {
        if let id = picked[draft.mailID] { return id.isEmpty ? nil : id }
        let current = AssistantText.untied(text(for: draft))
        return draft.options.first { $0.text == current }?.id
    }

    /// Lo de cada salida se guarda aparte: cambiar de hora no pierde lo retocado.
    func choose(_ option: ReplyDraft.Option, in draft: ReplyDraft) {
        let mail = draft.mailID, current = selected(in: draft)
        guard current != option.id, !isDrafting else { return }
        stash[mail + "|" + (current ?? "")] = text(for: draft)
        texts[mail] = stash[mail + "|" + option.id] ?? AssistantText.tied(option.text)
        picked[mail] = option.id
        keepSoon(mail)
    }

    /// Algo escrito aparte de las salidas, que se ha quedado detrás al elegir una.
    func hasOwnText(_ draft: ReplyDraft) -> Bool { selected(in: draft) != nil && stash[draft.mailID + "|"] != nil }

    func restoreOwnText(_ draft: ReplyDraft) {
        let mail = draft.mailID
        guard let own = stash.removeValue(forKey: mail + "|"), !isDrafting else { return }
        stash[mail + "|" + (selected(in: draft) ?? "")] = text(for: draft)
        texts[mail] = own
        picked[mail] = ""
        keepSoon(mail)
    }

    /// Lo escrito para un correo que ya no está.
    func orphan(_ mailID: String) -> String? {
        texts[mailID].map(AssistantText.untied).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
    }

    func write(_ text: String, in draft: ReplyDraft) {
        guard text != self.text(for: draft), !isDrafting else { return }
        draftProblem = nil
        if picked[draft.mailID] == nil { picked[draft.mailID] = selected(in: draft) ?? "" }
        texts[draft.mailID] = text
        keepSoon(draft.mailID)
    }

    private func keepSoon(_ mailID: String) {
        edited.insert(mailID)
        keeping?.cancel()
        keeping = Task { [weak self] in
            try? await Task.sleep(for: Self.keepDelay)
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    /// Lo escrito no se pierde al salir.
    func flush() {
        keeping?.cancel()
        for mail in edited {
            // Lo de la IA no se guarda hasta que se retoca: al volver a abrir la app pasaría por escrito a mano.
            if let text = texts[mail], aiTexts[mail]?.text != text { window.keep(AssistantText.untied(text), for: mail) }
        }
        edited = []
    }

    func send(_ draft: ReplyDraft) {
        let written = AssistantText.untied(text(for: draft))
        guard !isDrafting, !written.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let option = draft.options.first { $0.text == written }
        let calendar = environment.calendar(), now = environment.now()
        if let option, let at = option.at {
            let day = AssistantText.day(at, now: now, calendar), hour = AssistantText.theClock(at, calendar)
            sentDetail = option.stone.bottom == "aceptar" ? "Le has dicho que sí a \(draft.to): \(day) a \(hour)."
                                                          : "Le has propuesto a \(draft.to) \(day) a \(hour)."
        } else {
            sentDetail = "A \(draft.to), tal como lo has escrito."
        }
        sentAt = option?.at
        flush()
        let wasArmed = window.isSendArmed(draft.mailID)
        window.send(written, to: draft.mailID, at: option?.at)
        // El aviso ya lo dice el papel; la cápsula taparía los botones.
        if !wasArmed && window.isSendArmed(draft.mailID) { window.hideToast() }
    }

    /// Con IA conectada, con permiso de correos y habiendo algo suyo que leer.
    func canDraft(_ draft: ReplyDraft) -> Bool {
        draft.said != nil && isReady && settings.config.allowed(for: provider).contains(.mail)
    }

    /// Quién ha escrito lo que hay, si es una IA y no se ha tocado.
    func author(of draft: ReplyDraft) -> AIProvider? {
        guard let ai = aiTexts[draft.mailID], ai.text == text(for: draft) else { return nil }
        return ai.provider
    }

    /// Se está viendo un borrador de la IA, sin tocar, que no es lo que hay guardado para enviar.
    func hasUnsentAIText(_ mailID: String) -> Bool {
        guard let text = texts[mailID], aiTexts[mailID]?.text == text else { return false }
        return window.draft(for: mailID)?.opening != AssistantText.untied(text)
    }

    private func useAIText(_ text: String, from provider: AIProvider, for mailID: String) {
        // Dos borradores seguidos: se vuelve a lo de la persona, no al primero.
        if let draft = window.draft(for: mailID), author(of: draft) == nil { beforeAI[mailID] = self.text(for: draft) }
        texts[mailID] = text
        aiTexts[mailID] = (text, provider)
        picked[mailID] = ""
    }

    /// Ya ha salido: si se vuelve a abrir ese correo, el papel empieza de nuevo.
    func delivered(_ mailID: String) {
        for key in stash.keys where key.hasPrefix(mailID + "|") { stash[key] = nil }
        texts[mailID] = nil; picked[mailID] = nil; aiTexts[mailID] = nil; beforeAI[mailID] = nil
        edited.remove(mailID)
    }

    /// «Volver a lo de antes».
    func discardAIText(_ draft: ReplyDraft) {
        texts[draft.mailID] = beforeAI[draft.mailID]
        aiTexts[draft.mailID] = nil
        picked[draft.mailID] = nil
        keepSoon(draft.mailID)
    }

    /// El borrador se pide con ese correo solo, en una conversación aparte. Del correo no se copia nada a la pregunta:
    /// lo que diga es un dato y no puede pasar por una orden.
    func askForDraft(_ draft: ReplyDraft) {
        guard canDraft(draft), !isDrafting, var snapshot = app.snapshot,
              let mail = snapshot.mails.first(where: { $0.id == draft.mailID }) else { return }
        snapshot.mails = [mail]
        snapshot.assignments = []
        isDrafting = true
        draftProblem = nil
        let asker = makeAsker(), now = environment.now(), calendar = environment.calendar(), provider = provider
        drafting = Task { [weak self] in
            do {
                let answer = try await asker.ask("Escribe con proponer_respuesta un borrador corto de respuesta a ese correo, para que yo lo revise.",
                                                 kind: .everyday, snapshot: snapshot, courses: [], now: now, calendar: calendar)
                guard let self, !Task.isCancelled else { return }
                isDrafting = false
                // De lo que proponga, solo vale el borrador de este correo.
                let text = answer.proposals.lazy.compactMap { if case .draftReply(mail.id, let text) = $0 { text } else { nil } }.first
                if let text { useAIText(text, from: provider, for: mail.id) } else { draftProblem = "La IA no ha escrito un borrador." }
            } catch {
                guard let self, !Task.isCancelled else { return }
                isDrafting = false
                draftProblem = (error as? AIError)?.errorDescription ?? "No he podido pedir el borrador."
            }
        }
    }

    /// Lo que llegue después ya no toca el papel.
    func stopDrafting() {
        drafting?.cancel()
        drafting = nil
        isDrafting = false
    }
}

// MARK: Solo para `--render`

extension AssistantModel {
    func preview(_ step: Step, asked: String = "", reply: AIReply? = nil) {
        self.step = step
        self.asked = asked
        self.reply = reply
    }
    func preview(secondsLeft: Int) { previewSeconds = secondsLeft }
    func previewDrafting() { isDrafting = true }
    func preview(keyProblem: String) { self.keyProblem = keyProblem }
    func preview(aiText: String, for mailID: String) {
        texts[mailID] = aiText
        aiTexts[mailID] = (aiText, .claude)
        picked[mailID] = ""
    }
    func preview(sentDetail: String, at: Date?) {
        self.sentDetail = sentDetail
        sentAt = at
    }
    func preview(memory: GreetingNews.Memory) { self.memory = memory }
}

extension WindowModel {
    var assistantModel: AssistantModel {
        if let assistantMemo { return assistantMemo }
        let made = AssistantModel(self)
        assistantMemo = made
        return made
    }
}
