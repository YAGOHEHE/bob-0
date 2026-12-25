import NimbusAI
import NimbusCore
import NimbusGoogle
import Observation
import SwiftUI

enum Screen: String, CaseIterable, Sendable {
    case today, week, courses, weather
    /// El personaje llena la ventana. No salen en la navegación.
    case assistant, start
    static let tabs: [Screen] = [.today, .week, .courses, .weather]
    var title: String {
        switch self {
        case .today: "Hoy"
        case .week: "Semana"
        case .courses: "Cursos"
        case .weather: "Tiempo"
        case .assistant, .start: ""
        }
    }
}

enum AssistantMode: Equatable {
    /// Con texto vacío, las sugerencias.
    case ask(String)
    /// `at`: la hora elegida, si se viene de una cápsula.
    case reply(mailID: String, at: Date?)
    case greeting(Greeting)
}

struct Toast: Identifiable {
    let id = UUID()
    var text: String
    var undo: (@MainActor () -> Void)?
}

/// Lo que falla o no es de verdad, en una cápsula arriba a la izquierda. Nil si todo va bien.
struct StatusPill: Equatable {
    enum Action: Equatable { case connect, reconnect, leaveSample, openSettings, retry, none, cancelConnect, openGuide, enableAPIs, openPermissions }
    var text: String
    var actionTitle: String?
    var action: Action = .none
}

/// Donde se guarda lo decidido en la app.
protocol WorkStoring: Sendable {
    func loadWork() -> WorkBook
    func save(_ w: WorkBook) throws
    /// Se olvida el cuaderno al cambiar de cuenta: lo que se va no cuenta como borrado por la persona.
    func forgetWork() throws
}

extension WorkStoring {
    func forgetWork() throws {}
}

extension FileStore: WorkStoring {}

extension SampleData {
    /// Así empiezan todos los identificadores inventados.
    static let idPrefix = "sample-"
}

/// Estado de la ventana: qué pantalla se ve y lo que enseña cada una. Las vistas solo leen de aquí y piden cambios aquí.
@MainActor @Observable final class WindowModel {
    let app: AppModel
    let persona = Persona()
    private(set) var screen: Screen = .today { didSet {
        if screen != .week && screen != .assistant { weekDay = nil }
        // El único sitio que lo llama: una vez por entrada.
        if screen == .courses && oldValue != .courses && environment.turnsCourses { enterCourses() }
    } }
    /// La cara de Cursos en vertical: cambia al entrar, nunca con la pantalla delante.
    var coursesFace = CoursesFace.bob
    /// El aviso que Cursos en vertical enseña como «Deshacer» en el sitio de la frase, y de qué curso es.
    private var inPlace: (toast: UUID, course: UUID)?
    /// Con otro curso delante, deshacer ahí sería deshacer el que no se ve: sale el aviso de siempre.
    var isUndoInPlace: Bool { toast?.undo != nil && toast?.id == inPlace?.toast && courseInFront == inPlace?.course }
    /// En el plan vertical, la lista entera abierta.
    var planShowsList = false
    /// El día elegido en Semana. Se conserva al ir a preguntar o a responder y volver.
    var weekDay: Date?
    private(set) var assistant: AssistantMode = .ask("")
    /// Preguntar abierto con los ojos: sin teclado. Solo se nota en la talla vertical del iPad.
    private(set) var isAskResting = false
    /// La hora arrastrada en Tiempo, para que girar el iPad no la pierda.
    @ObservationIgnored let weatherHand = WeatherHand()
    private(set) var today = TodayBoard()
    private(set) var week = WeekBoard(days: [])
    private(set) var courses: [CourseCard] = []
    /// El curso del calendario que Cursos propone apuntar.
    private(set) var courseProposal: CourseProposal?
    @ObservationIgnored var lastProposalAnswer = Date.distantPast
    /// El curso que se ha puesto delante. Nil: el que toque.
    var courseInFront: UUID?
    /// Lo escrito a medias en Hoy, en Semana y en el buscador de Tiempo: sobrevive al cambio de pantalla.
    var todayQuestion = ""
    var weekQuestion = ""
    let citySearch = CitySearch()
    /// El plan de estudio abierto en Cursos. Nil: se ven los cursos.
    private(set) var plan: PlanBoard?
    /// El paso puesto en grande. Nil: el de ahora.
    var planStep: Int?
    /// Las semanas (secciones) abiertas del plan.
    var planOpen: Set<Int> = []
    /// Las fases abiertas: al entrar, solo la de ahora.
    var planPhases: Set<Int> = []
    /// Las semanas ya hechas de la fase de ahora van juntas; esto las despliega.
    var planShowsDone = false
    private(set) var suggestions: [Suggestion] = []
    private(set) var status: StatusPill?
    private(set) var toast: Toast?
    /// La hora que usa lo que se ve. Cambia cada minuto; cada segundo con una tarea en marcha.
    private(set) var now = Date()
    /// En qué está el envío. El avance por fotograma está en `outbox`.
    private(set) var sending = SendingState.idle
    let outbox: ReplyOutbox
    /// Lo del asistente; lo crea `assistantModel` al hacer falta.
    @ObservationIgnored var assistantMemo: AssistantModel?
    var calendar: Calendar { environment.calendar() }
    /// La ventana se ve: ni escondida, ni en el Dock, ni tapada del todo. Sin eso no se mueve nada. Lo dice `MainWindow`.
    private(set) var isInSight = false

    static let snoozeSeconds: TimeInterval = 3 * 3600
    static let forgetAfter: TimeInterval = 30 * 86400

    @ObservationIgnored private let environment: AppEnvironment
    @ObservationIgnored private var realBook = WorkBook()
    @ObservationIgnored private var sampleBook = WorkBook()
    @ObservationIgnored private var proposal: WeekPlan?
    /// La propuesta ha cambiado sola desde que se pidió: la primera vez, «Reservar» solo lo dice.
    @ObservationIgnored private var isProposalUnseen = false
    /// El plan que contó el asistente: es ese el que se reserva desde su respuesta.
    @ObservationIgnored private var answeredPlan: WeekPlan?
    @ObservationIgnored private var isSample = false
    /// Cambia al olvidar la cuenta o al entrar y salir del ejemplo: un deshacer o un envío de antes ya no escribe nada.
    @ObservationIgnored private var generation = 0
    /// Cambia solo al olvidar la cuenta. Lo enviado es de su cuenta aunque se esté viendo el ejemplo.
    @ObservationIgnored private var account = 0
    /// Ya se ha visto algo de esta cuenta: volver a darle permiso no lleva al arranque.
    @ObservationIgnored private var isAccountInUse = false
    @ObservationIgnored private var sendingAccount = 0
    @ObservationIgnored private var permissionTurn = 0
    /// Se quita el resultado de la vista sin que la persona haya dicho que lo ha mirado.
    @ObservationIgnored private var isKeepingDoubt = false
    /// Se está quitando lo de la vista por un cambio de cuenta o del ejemplo, no porque la persona lo haya visto.
    @ObservationIgnored private var isDropping = false
    /// El correo que se está contestando, tal como estaba al abrirlo: puede dejar de salir en la foto mientras se escribe.
    @ObservationIgnored private var answering: MailItem?
    /// Lo que ya se ha avisado antes de enviar, por el id del correo. La segunda pulsación es a sabiendas.
    private var warned: [String: String] = [:]
    /// Cuándo se avisó, o la última pulsación que vino demasiado pronto.
    @ObservationIgnored private var warnedAt: [String: TimeInterval] = [:]
    @ObservationIgnored private var returnScreen = Screen.today
    @ObservationIgnored private var lastAnswered: Suggestion.Kind?
    @ObservationIgnored private var cleanedDay: Date?
    @ObservationIgnored private var cleanedDoneDay: Date?
    /// Lo que dice sigue siendo verdad aunque se cambie de cuenta o se entre en el ejemplo.
    @ObservationIgnored private var isToastLasting = false
    @ObservationIgnored private var toastTimer: Task<Void, Never>?
    @ObservationIgnored private var clock: Timer?
    @ObservationIgnored private var isOpen = false
    /// Lo que la pantalla cierra con Esc antes de irse. Verdadero si había algo que cerrar.
    @ObservationIgnored var escape: (@MainActor () -> Bool)?

    init(app: AppModel) {
        self.app = app
        environment = app.environment
        outbox = ReplyOutbox(sender: app.replySender, clock: app.environment.replyClock)
        realBook = environment.workStore?.loadWork() ?? WorkBook()
        outbox.onChange = { [weak self] in self?.sendingChanged($0) }
        app.onAccountForgotten = { [weak self] in self?.forgetAccount() }
        app.onAccountKnown = { [weak self] in self?.adopt(account: $0) }
        app.trimForNotices = { [weak self] in self?.withoutSettled($0) ?? $0 }
        app.workBook = { [weak self] in self?.bookInUse ?? WorkBook() }
        app.onPressCounted = { [weak self] in self?.follow($0) }
        rebuild()
        observe()
        recallUnsent()
    }

    /// El cuaderno de verdad, para saber si aquí ya había algo.
    var environmentBook: WorkBook { realBook }

    /// Tras traer lo de otro aparato: el cuaderno en memoria se vuelve a leer, o pisaría lo recibido.
    func reloadBook() {
        realBook = environment.workStore?.loadWork() ?? WorkBook()
        // Lo que aquí no salió y ya ha salido desde el otro aparato no se ofrece otra vez.
        if case .failed(let mailID, _) = sending, realBook.answered[mailID] != nil || realBook.attempts[mailID] != nil { outbox.clear() }
        rebuild()
    }

    /// Solo para dibujar y probar: los tableros ya hechos, sin reglas, disco ni red.
    init(testing app: AppModel, now: Date, screen: Screen = .today, today: TodayBoard = TodayBoard(), week: WeekBoard = WeekBoard(days: []), courses: [CourseCard] = [],
         suggestions: [Suggestion] = [], status: StatusPill? = nil, toast: Toast? = nil, sending: SendingState = .idle) {
        self.app = app; environment = app.environment; outbox = ReplyOutbox(sender: nil)
        self.now = now; self.screen = screen; self.today = today; self.week = week; self.courses = courses
        self.suggestions = suggestions; self.status = status; self.toast = toast; self.sending = sending
    }

    /// Solo para `--render`: el modo del asistente sin pasar por el resto.
    func preview(_ mode: AssistantMode) { assistant = mode }
    /// Solo para `--render`.
    func preview(proposal: CourseProposal?) { courseProposal = proposal }

    // MARK: El plan de estudio

    /// Abre el plan entero, con la semana de ahora abierta.
    func openPlan(_ id: UUID) {
        guard let board = environment.boards.plan(id, input()) else { return }
        showCourse(id)
        plan = board
        planStep = nil
        planOpen = Set([board.nowSection].compactMap { $0 })
        planPhases = Set([board.nowPhase].compactMap { $0 })
        planShowsDone = false
    }

    func closePlan() {
        planShowsList = false
        plan = nil
        planStep = nil
        planOpen = []
        planPhases = []
        planShowsDone = false
    }

    /// Lo del plan abierto, al día. Si lo han quitado o ya no es un plan, se vuelve a los cursos.
    private func rebuildPlan(_ input: BoardInput) {
        guard let shown = plan else { return }
        guard let board = environment.boards.plan(shown.courseID, input) else { return closePlan() }
        guard board != shown else { return }
        // Al pasar de semana, la nueva se abre.
        if board.now != shown.now, let section = board.nowSection, section != shown.nowSection {
            planOpen.insert(section)
            if let phase = board.nowPhase { planPhases.insert(phase) }
        }
        if let step = planStep, step == board.now || board.row(step) == nil { planStep = nil }
        plan = board
    }

    /// «Voy por aquí»: lo anterior a ese paso queda hecho, y de él en adelante no.
    func goHere(_ step: Int) {
        sync()
        guard let shown = plan, let row = shown.row(step) else { return }
        let id = shown.courseID, taskID = "course:\(id.uuidString)"
        let before = app.settings.courses.first { $0.id == id }?.doneLessons
        let left = work.session?.taskID == taskID ? work.session?.secondsLeft(now: environment.now()) : work.left[taskID]
        guard let undo = app.setLessonsDone(id, row.first) else { return }
        // Lo que quedaba era del paso de antes.
        closeSession(of: id)
        planStep = nil
        rebuild()
        say("Vas por la sesión \(row.first + 1).") { [weak self] in
            undo()
            // Si el salto ya no se ha podido deshacer, lo que quedaba tampoco vuelve.
            if let self, let left, left > 0, app.settings.courses.first(where: { $0.id == id })?.doneLessons == before { edit { $0.left[taskID] = left } }
            self?.rebuild()
        }
    }

    /// Pone en grande un paso, con su semana abierta. El de ahora vuelve a ir solo.
    func selectStep(_ step: Int?) {
        guard let plan else { return }
        planStep = step == plan.now ? nil : step
        if let step { reveal(step, in: plan) }
    }

    /// Abre lo que haga falta para que ese paso se vea en la lista.
    private func reveal(_ step: Int, in plan: PlanBoard) {
        guard let section = plan.section(of: step), let phase = plan.phase(of: step) else { return }
        planOpen.insert(section.id)
        planPhases.insert(phase.id)
        if phase.id == plan.nowPhase && section.done == section.sessions { planShowsDone = true }
    }

    /// El paso de antes o el de después del que se mira. Nil si no hay más por ahí.
    @discardableResult
    func moveStep(_ delta: Int) -> PlanBoard.Row? {
        guard let rows = plan?.rows else { return nil }
        // Con el plan terminado no hay ninguno elegido: arriba es el último.
        if planStep == nil && plan?.now == nil {
            guard delta < 0, let last = rows.last else { return nil }
            selectStep(last.id)
            return last
        }
        guard let current = planStep ?? plan?.now,
              let i = rows.firstIndex(where: { $0.id == current }), rows.indices.contains(i + delta) else { return nil }
        selectStep(rows[i + delta].id)
        return rows[i + delta]
    }

    /// Solo para `--render` y las pruebas: el plan ya hecho.
    func preview(plan: PlanBoard, step: Int? = nil, open: Set<Int>? = nil) {
        self.plan = plan
        planStep = step
        planOpen = open ?? Set([plan.nowSection].compactMap { $0 })
        planPhases = Set([plan.nowPhase].compactMap { $0 })
        planShowsDone = false
        if let step, open == nil { reveal(step, in: plan) }
    }

    // MARK: Ir de un sitio a otro

    func go(_ screen: Screen) {
        sync()
        guard self.screen != .start, screen != .start else { return }
        if self.screen == .assistant && screen != .assistant { leaveAssistant() }
        if screen != .courses {
            courseInFront = nil
            closePlan()
        }
        self.screen = screen
    }
    func ask(_ text: String = "") { openAssistant(.ask(text)) }
    /// Los ojos: se abre sin teclado. Con la pregunta ya escrita no habría descanso que enseñar.
    func askResting() { openAssistant(.ask(""), resting: true) }
    func reply(to mailID: String, at: Date? = nil) {
        // El resultado de otro correo ya no viene a cuento.
        if let other = sending.mailID, other != mailID { clearResult() }
        if let mail = app.snapshot?.mails.first(where: { $0.id == mailID }) { answering = mail }
        // Sin saber si salió la anterior, primero se dice.
        if let attempt = work.attempts[mailID], sending.mailID != mailID {
            sendingAccount = account
            outbox.recallDoubt(OutgoingReply(mailID: mailID, threadID: attempt.threadID, text: work.drafts[mailID] ?? ""))
        }
        openAssistant(.reply(mailID: mailID, at: at))
    }
    func greet(_ greeting: Greeting) {
        // Un saludo no interrumpe a quien está escribiendo una respuesta.
        if screen == .assistant, case .reply = assistant { return }
        openAssistant(.greeting(greeting))
        returnScreen = .today
    }
    /// Esc: del asistente, a donde se estaba; de lo demás, a Hoy. En Semana, primero olvida la propuesta.
    func back() {
        sync()
        if escape?() == true { return }
        switch screen {
        case .start: return
        case .week where proposal != nil: discardPlan()
        case .assistant:
            // Con algo a medias (pensar, conectar una IA) primero se vuelve un paso.
            if assistantMemo?.escape() == true { return }
            leaveAssistant()
            screen = returnScreen
            // Tras un saludo se vuelve a Hoy: el plan no se queda abierto por detrás.
            if screen != .courses {
                courseInFront = nil
                closePlan()
            }
        case .courses where plan != nil: closePlan()
        default:
            courseInFront = nil
            screen = .today
        }
    }

    private func openAssistant(_ mode: AssistantMode, resting: Bool = false) {
        sync()
        guard screen != .start else { return }
        isAskResting = resting
        if screen != .assistant { returnScreen = screen }
        assistant = mode
        screen = .assistant
    }

    private func leaveAssistant() {
        // Lo que no se sabe si ha salido sigue a la vista en Hoy hasta que la persona lo mire.
        if case .unsure = sending {} else { clearResult() }
        lastAnswered = nil
    }

    private func clearResult() {
        switch sending {
        case .sent, .failed, .unsure: clearKeepingDoubt()
        default: break
        }
    }

    private func clearKeepingDoubt() {
        isKeepingDoubt = true
        outbox.clear()
        isKeepingDoubt = false
    }

    // MARK: Lo que toca

    func startTask(_ id: String? = nil) {
        sync()
        guard screen != .start, let id = id ?? today.task?.id else { return }
        let date = environment.now()
        let start = today.task?.id == id ? today.task?.startSeconds : environment.boards.startSeconds(id, input())
        edit { book in
            if let running = book.session {
                if running.taskID == id { return }
                Self.park(&book, running, at: date)
            }
            let seconds = start ?? book.left[id] ?? (book.minutes[id] ?? 45) * 60
            book.noteStart(id, seconds: seconds, resumed: book.left[id] != nil)
            book.left[id] = nil
            book.session = WorkSession(taskID: id, startedAt: date, seconds: seconds)
        }
    }

    func leaveTask() {
        sync()
        let date = environment.now()
        edit { book in if let running = book.session { Self.park(&book, running, at: date) } }
    }

    private static func park(_ book: inout WorkBook, _ session: WorkSession, at date: Date) {
        let left = session.secondsLeft(now: date)
        // A cero no queda nada que guardar: la próxima vez empieza entera.
        book.left[session.taskID] = left > 0 ? left : nil
        book.session = nil
    }

    /// Hecha aquí, con deshacer. No la entrega en Classroom, y el aviso lo dice.
    func finishTask(_ id: String? = nil) {
        sync()
        guard screen != .start, let id = id ?? today.task?.id ?? work.session?.taskID else { return }
        let date = environment.now()
        let before = work, proposed = proposal
        let course = id.hasPrefix("course:") ? UUID(uuidString: String(id.dropFirst(7))) : nil
        if let course { app.markLessonDone(course) }
        // De un curso o un plan, hacer una sesión gasta un rato reservado, no todos los que vienen.
        let spent = course == nil ? nil : spentReservation(id, at: date)
        proposal?.blocks.removeAll { $0.taskID == id }
        if proposal?.blocks.isEmpty == true { proposal = nil }
        let remaining = proposal
        edit { book in
            if course == nil { book.done[id] = date }
            if course == nil {
                if let running = book.session, running.taskID == id { Self.park(&book, running, at: date) }
                book.reserved.removeAll { $0.taskID == id }
            } else {
                // La sesión siguiente empieza entera: lo que sobraba era de esta.
                if book.session?.taskID == id { book.session = nil }
                book.left[id] = nil
                book.reserved.removeAll { $0.id == spent }
            }
        }
        persona.smile(for: 1.9)
        let isPlan = app.settings.courses.first { $0.id == course }?.isPlan == true
        say(course == nil ? "Hecho. Entrégalo en Classroom." : isPlan ? "Sesión hecha." : "Lección hecha.") { [weak self] in
            guard let self else { return }
            if let course { app.undoLesson(course) }
            // Solo si nadie la ha quitado o cambiado desde entonces.
            if proposal == remaining { proposal = proposed }
            edit { book in
                book.done[id] = before.done[id]
                if let running = before.session, running.taskID == id {
                    let left = running.secondsLeft(now: date)
                    book.left[id] = left > 0 ? left : nil
                } else if course != nil {
                    book.left[id] = before.left[id]
                }
                book.reserved += before.reserved.filter { block in block.taskID == id && !book.reserved.contains { $0.id == block.id } }
            }
        }
    }

    /// El rato que se está gastando: el que está en curso o, si no, el de hoy más cercano.
    private func spentReservation(_ taskID: String, at date: Date) -> String? {
        let mine = work.reserved.filter { $0.taskID == taskID }
        if let current = mine.first(where: { $0.start <= date && date < $0.end }) { return current.id }
        return mine.filter { calendar.isDate($0.start, inSameDayAs: date) }
            .min { abs($0.start.timeIntervalSince(date)) < abs($1.start.timeIntervalSince(date)) }?.id
    }

    /// El cálculo de la persona para esa tarea. Nil: se quita.
    func setMinutes(_ minutes: Int?, task id: String) {
        sync()
        let value = minutes.map { min(max($0, 15), 12 * 60) }
        edit { book in
            book.minutes[id] = value
            book.left[id] = nil
            // En marcha, el cálculo es el total de esta sesión: lo ya pasado se descuenta solo.
            if let value, book.session?.taskID == id { book.session?.seconds = value * 60; book.focus[id, default: TaskFocus()].total = value * 60 }
        }
    }

    // MARK: Quien espera

    func act(on card: WaitingCard) {
        switch card.action {
        case .reply(let mailID): reply(to: mailID)
        case .open(let url): app.perform(.openURL(url))
        case .undoSend: undoSend()
        case .retrySend: retrySend()
        case .givePermission: givePermission()
        }
    }

    /// «Ya está»: resuelto por fuera. Con deshacer.
    func dismiss(_ card: WaitingCard) {
        sync()
        guard card.canDismiss else { return }
        var id = card.id
        // La tarjeta de un envío habla de su correo: se da por visto el resultado y se aparta el correo.
        var doubt: (mailID: String, attempt: SendAttempt)?
        if id.hasPrefix("send:") {
            let mailID = String(id.dropFirst("send:".count))
            id = "mail:" + mailID
            doubt = work.attempts[mailID].map { (mailID, $0) }
            if sending.mailID == mailID { outbox.clear() }
            edit { $0.attempts[mailID] = nil }
        }
        let date = environment.now(), previous = work.handled[id]
        edit { $0.handled[id] = date }
        say("Quitado de aquí.") { [weak self] in
            self?.edit { book in
                book.handled[id] = previous
                if let doubt { book.attempts[doubt.mailID] = doubt.attempt }
            }
        }
    }

    /// «Luego»: vuelve dentro de unas horas.
    func snooze(_ mailID: String) {
        sync()
        let until = environment.now().addingTimeInterval(Self.snoozeSeconds), previous = work.snoozed[mailID]
        // Lo que esperaba permiso o ha fallado vuelve con el correo: el texto está guardado.
        switch sending {
        case .failed(mailID, _), .needsPermission(mailID): outbox.clear()
        default: break
        }
        edit { $0.snoozed[mailID] = until }
        if screen == .assistant, case .reply(mailID, _) = assistant { back() }
        say("Vuelve dentro de 3 horas.") { [weak self] in self?.edit { $0.snoozed[mailID] = previous } }
    }

    func draft(for mailID: String) -> ReplyDraft? {
        var input = input()
        if let mail = mail(mailID), !input.snapshot.mails.contains(where: { $0.id == mailID }) { input.snapshot.mails.append(mail) }
        return environment.boards.reply(to: mailID, input)
    }

    /// Si llega otro correo al hilo, el que se está contestando deja de salir en la foto.
    private func mail(_ id: String) -> MailItem? {
        app.snapshot?.mails.first { $0.id == id } ?? (answering?.id == id ? answering : nil)
    }

    /// Guarda lo escrito sin enviarlo.
    func keep(_ text: String, for mailID: String) {
        sync()
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
        guard work.drafts[mailID] != value else { return }
        edit { $0.drafts[mailID] = value }
    }

    /// Lo que saldría. Nil si no hay nada que mandar o ya no se sabe a qué hilo.
    func outgoing(_ text: String, to mailID: String, at: Date?) -> OutgoingReply? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let mail = mail(mailID) else { return nil }
        return OutgoingReply(mailID: mailID, threadID: mail.threadID, text: text, at: at, recipients: mail.replyTo ?? [mail.fromAddress])
    }

    /// Empieza la cuenta de 5 s. `at`: la hora propuesta, para verla en Semana.
    func send(_ text: String, to mailID: String, at: Date?) {
        sync()
        switch sending {
        case .holding(let other), .sending(let other):
            // Pulsar dos veces la misma no dice nada; otra distinta no puede perderse callada.
            if other != mailID {
                keep(text, for: mailID)
                say("Hay otra respuesta saliendo. Esta está guardada.")
            }
            return
        // Con «Enviado» a la vista, otra pulsación es de más.
        case .sent(mailID): return
        default: break
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        keep(text, for: mailID)
        guard work.attempts[mailID] == nil else {
            say("No sé si la anterior ha salido. Míralo en Gmail antes de repetir.")
            return
        }
        guard let reply = outgoing(text, to: mailID, at: at) else {
            say("No se ha enviado: ya no encuentro ese correo. El texto está guardado.")
            return
        }
        start(reply)
    }

    /// Lo que la persona tiene que saber antes de que salga: que va a otra dirección, o que ya hay una respuesta suya.
    private func warning(_ mailID: String) -> String? {
        let parts = [draft(for: mailID)?.detour, isAnswered(mailID) ? "Ya has contestado a ese correo." : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    func isAnswered(_ mailID: String) -> Bool {
        guard let mail = mail(mailID) else { return false }
        let latest = app.snapshot?.mails.filter { $0.threadID == mail.threadID }.max { $0.date < $1.date }
        return latest?.isLastFromMe == true || book(of: mailID).answered[mailID] != nil
    }

    /// Ya se ha avisado de lo que hay que saber de ese envío: la siguiente pulsación lo manda.
    func isSendArmed(_ mailID: String) -> Bool {
        guard let why = warned[mailID] else { return false }
        return why == warning(mailID)
    }

    /// Entregado a Gmail alguna vez sin saber si salió.
    func isDoubtful(_ mailID: String) -> Bool { book(of: mailID).attempts[mailID] != nil }

    /// «Ha salido»: queda contestado, sin duda y sin borrador.
    func confirmDelivered(_ mailID: String) {
        sync()
        let date = environment.now()
        edit(of: mailID) { book in
            book.answered[mailID] = date
            book.drafts[mailID] = nil
            book.attempts[mailID] = nil
        }
        warned[mailID] = nil
        assistantMemo?.delivered(mailID)
        if sending == .unsure(mailID: mailID) { clearKeepingDoubt() }
        rebuild()
        say("Apuntado como enviado.")
    }

    /// «No ha salido»: se quita la duda y se puede enviar otra vez. No envía nada.
    func confirmNotDelivered(_ mailID: String) {
        sync()
        edit(of: mailID) { $0.attempts[mailID] = nil }
        if sending == .unsure(mailID: mailID) { clearKeepingDoubt() }
        rebuild()
    }

    private func start(_ reply: OutgoingReply) {
        if let why = warning(reply.mailID) {
            let time = environment.replyClock.now(), before = warnedAt[reply.mailID] ?? -.infinity
            let isNews = warned[reply.mailID] != why
            if isNews || time - before < environment.confirmPause { warnedAt[reply.mailID] = time }
            if isNews {
                warned[reply.mailID] = why
                return say("\(why) Si es lo que quieres, púlsalo otra vez.")
            }
            // Un doble clic, o Comando e Intro sin soltar, no es haberlo leído.
            guard time - before >= environment.confirmPause else { return }
        }
        sendingAccount = account
        outbox.send(reply)
    }

    func undoSend() { outbox.undo() }

    /// Sale lo último que se ha escrito, no lo que falló.
    func retrySend() {
        sync()
        guard let mailID = sending.mailID, var reply = outbox.reply else { return }
        switch sending {
        case .failed, .needsPermission: break
        default: return
        }
        assistantMemo?.flush()
        // En el papel hay un borrador de la IA que aún no se ha enviado: se lee antes de que salga nada.
        if assistantMemo?.hasUnsentAIText(mailID) == true {
            clearKeepingDoubt()
            return self.reply(to: mailID)
        }
        guard let text = book(of: mailID).drafts[mailID] else {
            say("No hay nada escrito. No se ha enviado nada.")
            return
        }
        reply.text = text
        start(reply)
    }

    /// Google pide el permiso de enviar la primera vez; con él, se vuelve a intentar.
    func givePermission() {
        guard case .needsPermission(let mailID) = sending else { return }
        permissionTurn += 1
        let asked = account, turn = permissionTurn
        Task {
            let refused = await app.allowSending()
            // Pedirlo otra vez cancela el intento anterior, que ya no tiene nada que decir.
            guard asked == account, turn == permissionTurn else { return }
            if let refused { return say(refused) }
            // Mientras se daba el permiso puede haberse quitado, o ser ya otro correo: nada sale solo.
            guard sending == .needsPermission(mailID: mailID) else { return }
            // Los 5 s para deshacer no pueden pasar detrás del navegador ni con la ventana cerrada.
            app.onOpenWindow()
            retrySend()
        }
    }

    private func sendingChanged(_ state: SendingState) {
        let before = sending
        sending = state
        let mailID = state.mailID
        switch state {
        case .sent, .failed, .unsure, .needsPermission:
            if sendingAccount != account { return lateResult(state) }
        case .idle, .holding, .sending: break
        }
        if environment.marksUnsentReplies { markUnsent(state, after: before) }
        let date = environment.now()
        switch state {
        case .idle:
            // La persona ha dicho que ya lo ha mirado.
            if case .unsure(let seen) = before, !isKeepingDoubt { edit(of: seen) { $0.attempts[seen] = nil } }
        case .holding: break
        case .sending:
            // Antes de entregarlo: si la app se cierra ahora, al volver se sabe que puede haber salido.
            if let mailID, let reply = outbox.reply { edit(of: mailID) { $0.attempts[mailID] = SendAttempt(threadID: reply.threadID, at: date) } }
        case .sent:
            guard let mailID else { break }
            edit(of: mailID) { book in
                book.answered[mailID] = date
                book.drafts[mailID] = nil
                book.attempts[mailID] = nil
            }
            warned[mailID] = nil
            assistantMemo?.delivered(mailID)
            persona.smile(for: 2)
            if screen != .assistant {
                say("Enviado.")
                outbox.clear()
            }
        case .failed, .needsPermission:
            if let mailID { edit(of: mailID) { $0.attempts[mailID] = nil } }
        case .unsure: break
        }
        if mailID?.hasPrefix(SampleData.idPrefix) == false { app.noticeSending(state) }
        rebuild()
    }

    /// Desde que se pulsa «Enviar» hasta que sale, se deshace o se ve que no ha salido.
    private func markUnsent(_ state: SendingState, after before: SendingState) {
        let date = environment.now()
        switch state {
        case .holding(let mailID), .failed(let mailID, _), .needsPermission(let mailID):
            guard let reply = outbox.reply else { return }
            edit(of: mailID) { book in
                let since = book.unsent?[mailID]?.since ?? date
                book.unsent = (book.unsent ?? [:]).merging([mailID: UnsentReply(threadID: reply.threadID, since: since, at: reply.at, recipients: reply.recipients)]) { $1 }
            }
        // Desde aquí lo cuida `attempts`.
        case .sending(let mailID), .sent(let mailID), .unsure(let mailID): forgetUnsent(mailID)
        case .idle:
            switch before {
            case .holding(let mailID): forgetUnsent(mailID)
            case .failed(let mailID, _), .needsPermission(let mailID): if !isDropping { forgetUnsent(mailID) }
            default: break
            }
        }
    }

    private func forgetUnsent(_ mailID: String) {
        edit(of: mailID) { book in
            book.unsent?[mailID] = nil
            if book.unsent?.isEmpty == true { book.unsent = nil }
        }
    }

    private func recallUnsent() {
        guard environment.marksUnsentReplies, !isSample, sending == .idle,
              let (mailID, left) = realBook.unsent?.max(by: { $0.value.since < $1.value.since }) else { return }
        sendingAccount = account
        outbox.recallUnsent(OutgoingReply(mailID: mailID, threadID: left.threadID, text: realBook.drafts[mailID] ?? "", at: left.at, recipients: left.recipients))
    }

    /// El iPad: otra cuenta no hereda lo de la anterior; la misma, o la primera, se lo queda.
    private func adopt(account address: String) {
        if let owner = realBook.owner, owner.caseInsensitiveCompare(address) != .orderedSame { forgetAccount() }
        write(sample: false) { $0.owner = address }
    }

    /// Lo que contesta Gmail cuando la cuenta ya se ha quitado: se dice y no se guarda nada.
    private func lateResult(_ state: SendingState) {
        clearKeepingDoubt()
        switch state {
        case .sent: sayLasting("Tu última respuesta ha salido.")
        case .unsure: sayLasting("No sé si ha salido tu última respuesta. Míralo en Gmail.")
        default: sayLasting("No se ha enviado tu última respuesta.")
        }
    }

    // MARK: Semana

    func planWeek() {
        sync()
        guard screen != .start else { return }
        proposal = nil
        isProposalUnseen = false
        let plan = environment.boards.plan(input())
        if plan.blocks.isEmpty { sayNoPlan(plan) } else { proposal = plan }
        rebuild()
    }

    /// Sin haber leído, «no hay nada» sería inventarlo.
    private func sayNoPlan(_ plan: WeekPlan) {
        say(BoardMaker.noPlan(plan, input()))
    }

    func discardPlan() {
        sync()
        proposal = nil
        isProposalUnseen = false
        rebuild()
    }

    /// El único sitio donde se reserva una propuesta. Nunca reserva algo que no se haya visto.
    func reservePlan() {
        sync()
        var isUnseen = isProposalUnseen
        isProposalUnseen = false
        // Entre pedirla y reservarla puede haber llegado algo o haber pasado la hora.
        if let new = replanIfNeeded() {
            if new.blocks.isEmpty {
                sayNoPlan(new)
                return rebuild()
            }
            isUnseen = true
        }
        if isUnseen, proposal != nil {
            say("Ha cambiado algo. Mira el plan otra vez.")
            return rebuild()
        }
        guard let proposed = proposal, !proposed.blocks.isEmpty else { return }
        let tasks = Set(proposed.blocks.map(\.taskID))
        let replaced = work.reserved.filter { tasks.contains($0.taskID) }
        let added = Set(proposed.blocks.map(\.id))
        proposal = nil
        edit { book in
            book.reserved.removeAll { tasks.contains($0.taskID) }
            book.reserved += proposed.blocks
        }
        persona.smile()
        // La primera vez se dice dónde queda. En el ejemplo no cuenta como dicho.
        let first = !environment.reserveNoticeSaid()
        if first && !isSample { environment.markReserveNoticeSaid() }
        say(first ? "Reservado solo aquí, no en Google." : "Reservado.") { [weak self] in
            guard let self else { return }
            if proposal == nil { proposal = proposed }
            edit { book in
                book.reserved.removeAll { added.contains($0.id) }
                book.reserved += replaced
            }
        }
    }

    /// Nil: todas.
    func removeReservation(_ id: String? = nil) {
        sync()
        let removed = work.reserved.filter { id == nil || $0.id == id }
        guard !removed.isEmpty else { return }
        let ids = Set(removed.map(\.id))
        edit { $0.reserved.removeAll { ids.contains($0.id) } }
        say(removed.count == 1 ? "Reserva quitada." : "Reservas quitadas.") { [weak self] in
            self?.edit { book in book.reserved += removed.filter { block in !book.reserved.contains { $0.id == block.id } } }
        }
    }

    /// Los ratos ya reservados aquí, que no salen en el calendario.
    var reservedTimes: [DateInterval] { work.reserved.map { DateInterval(start: $0.start, end: max($0.start, $0.end)) } }

    func isReserved(_ blockID: String) -> Bool { work.reserved.contains { $0.id == blockID } }
    func isDone(_ taskID: String) -> Bool { work.done[taskID] != nil }

    /// Lo que puede ver la IA, con lo decidido aquí: sin lo ya hecho y con los ratos reservados ocupando su sitio.
    func snapshotForAI(now: Date) -> Snapshot {
        var snapshot = app.snapshot ?? Snapshot(generatedAt: now)
        snapshot.assignments.removeAll { work.done[$0.id] != nil }
        // El título va aparte del permiso de calendario: lo decide quien arma lo que sale.
        snapshot.events += work.reserved.filter { $0.end > now && work.done[$0.taskID] == nil }.map { block in
            let source: AIData = block.taskID.hasPrefix("course:") ? .courses : block.taskID.hasPrefix("event:") ? .calendar : .tasks
            // De un plan, lo que toca ahora, como en la Semana: el paso del día en que se reservó puede estar ya hecho.
            let title = app.settings.courses.first { "course:\($0.id.uuidString)" == block.taskID }?.planNext?.short ?? block.title
            return ReservedTime.event(id: block.id, title: title, start: block.start, end: block.end, titleFrom: source)
        }
        return snapshot
    }

    /// Un rato suelto (el que propone la IA), con deshacer. Se queda en la app.
    func reserve(_ block: WorkBlock) {
        sync()
        guard screen != .start, !work.reserved.contains(where: { $0.id == block.id }) else { return }
        edit { $0.reserved.append(block) }
        persona.smile()
        let first = !environment.reserveNoticeSaid()
        if first && !isSample { environment.markReserveNoticeSaid() }
        say(first ? "Reservado solo aquí, no en Google." : "Reservado.") { [weak self] in
            self?.edit { $0.reserved.removeAll { $0.id == block.id } }
        }
    }

    // MARK: Modo reloj (iPad)

    var runningSession: WorkSession? { work.session }
    func focus(of taskID: String) -> TaskFocus? { work.focus[taskID] }
    var lastFocusFace: String? { work.lastFace }
    func keepFocusFace(_ face: String, of taskID: String) {
        sync()
        edit { $0.focus[taskID, default: TaskFocus()].face = face; $0.lastFace = face }
    }

    // MARK: Cursos

    /// Pasa de cara si desde la última vez se ha marcado algo. El turno se guarda en el cuaderno.
    private func enterCourses() {
        write(sample: isSample) { coursesFace = $0.enterCourses(app.settings.courses) }
    }

    func lessonDone(_ id: UUID) {
        sync()
        guard let course = app.settings.courses.first(where: { $0.id == id }), course.doneLessons < course.totalLessons else { return }
        let taskID = "course:\(id.uuidString)", date = environment.now()
        let left = work.session?.taskID == taskID ? work.session?.secondsLeft(now: date) : work.left[taskID]
        app.markLessonDone(id)
        closeSession(of: id)
        // Con la última lección no salta a otro curso.
        courseInFront = id
        planStep = nil
        rebuild()
        persona.smile()
        say("\(course.isPlan ? "Sesión" : "Lección") \(course.doneLessons + 1) hecha.") { [weak self] in
            self?.app.undoLesson(id)
            if let left, left > 0 { self?.edit { $0.left[taskID] = left } }
            self?.rebuild()
        }
    }

    /// En Cursos vertical: como `lessonDone`, con el deshacer en el sitio de la frase.
    func lessonDoneInPlace(_ id: UUID) {
        let before = toast?.id
        lessonDone(id)
        if let toast, toast.id != before { inPlace = (toast.id, id) }
    }

    /// Lo contado desde un widget cierra la sesión como aquí, y deshacerlo devuelve lo que quedaba.
    private func follow(_ press: WidgetAction) {
        switch press.kind {
        case .lessonDone(let course):
            closeSession(of: course, press: press)
        case .lessonUndone(let course, let of):
            sync()
            edit { book in
                if let left = book.pressLeft.removeValue(forKey: of.uuidString) { book.left["course:\(course.uuidString)"] = left }
            }
        }
    }

    /// Si la sesión de ese curso estaba en marcha o a medias, queda cerrada: si no, se contaría otra vez al acabarla.
    private func closeSession(of id: UUID, press: WidgetAction? = nil) {
        sync()
        let taskID = "course:\(id.uuidString)"
        edit { book in
            if let press {
                let left = book.session?.taskID == taskID ? book.session?.secondsLeft(now: press.at) : book.left[taskID]
                // Solo las que aún se pueden deshacer.
                book.pressLeft = book.pressLeft.filter { key, _ in app.settings.appliedPresses.contains { $0.uuidString == key } }
                if let left, left > 0 { book.pressLeft[press.id.uuidString] = left }
            }
            if book.session?.taskID == taskID { book.session = nil }
            book.left[taskID] = nil
        }
    }

    // MARK: Asistente

    func answer(_ kind: Suggestion.Kind) -> LocalAnswer {
        lastAnswered = kind
        if kind == .plan { answeredPlan = proposal ?? environment.boards.plan(input()) }
        return environment.boards.answer(kind, input())
    }

    func perform(_ action: LocalAnswer.Action) {
        sync()
        switch action {
        case .startTask(let id):
            startTask(id)
            go(.today)
        case .reply(let mailID, let at): reply(to: mailID, at: at)
        case .reservePlan:
            if proposal == nil {
                let plan = answeredPlan ?? environment.boards.plan(input())
                if plan.blocks.isEmpty { sayNoPlan(plan) } else { proposal = plan }
            }
            reservePlan()
            go(.week)
        case .showWeek(let day):
            // Quien acaba de pedir el plan quiere verlo puesto en la semana.
            if lastAnswered == .plan && proposal == nil {
                let plan = environment.boards.plan(input())
                if !plan.blocks.isEmpty { proposal = plan }
                rebuild()
            }
            weekDay = day
            go(.week)
        case .showCourse(let id):
            go(.courses)
            showCourse(id)
            if courses.first(where: { $0.id == id })?.isPlan == true { openPlan(id) } else { closePlan() }
        case .none: back()
        }
    }

    // MARK: Avisos y estado

    func say(_ text: String, undo: (@MainActor () -> Void)? = nil) {
        let said = generation
        let wrapped: (@MainActor () -> Void)? = undo.map { undo in
            { [weak self] in
                guard let self, said == generation else { return }
                hideToast()
                undo()
            }
        }
        isToastLasting = false
        toast = Toast(text: text, undo: wrapped)
        countToast(environment.toastDuration)
    }
    private func sayLasting(_ text: String) {
        say(text)
        isToastLasting = true
    }
    func hideToast() {
        toastTimer?.cancel()
        toast = nil
    }
    /// Con el ratón encima el aviso espera.
    func holdToast(_ holding: Bool) {
        guard toast != nil else { return }
        if holding { toastTimer?.cancel() } else { countToast(environment.toastDuration * 3 / 10) }
    }
    private func countToast(_ duration: Duration) {
        toastTimer?.cancel()
        toastTimer = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    func act(on pill: StatusPill) {
        switch pill.action {
        case .connect, .reconnect:
            if app.hasClientFile { Task { await app.connect() } } else { app.onOpenSettings(.accounts) }
        case .cancelConnect: app.cancelConnect()
        case .leaveSample: app.hideSample(); rebuild()
        case .openSettings: app.perform(.openSettings)
        case .openGuide: app.openGuide()
        case .enableAPIs: app.openGuide(.apis)
        case .openPermissions: app.perform(.openURL(AppModel.permissionsURL))
        // `tick` vuelve a preguntar al llavero si hacía falta; `refresh` lee aunque se acabe de leer.
        case .retry: Task { if app.connectionIsUnknown { await app.tick() } else { await app.refresh() } }
        case .none: break
        }
    }

    // MARK: La ventana

    /// Al abrirla, no al destaparla: ahí se saluda si ha pasado tiempo desde la última vez que se vio.
    func windowDidOpen() {
        guard !isOpen else { return }
        isOpen = true
        app.applyWidgetPresses()
        rebuild()
        let date = environment.now(), seen = environment.loadWindowSeen()
        environment.saveWindowSeen(date)
        assistantModel.windowOpened(lastSeen: seen)
        guard app.settings.greetsOnReturn, !isSample, screen != .start, screen != .assistant,
              app.connection == .connected || app.connection == .needsReconnect, let seen,
              let greeting = GreetingRule.greeting(lastSeen: seen, now: date, minimumAway: app.settings.greetingHours * 3600, calendar: calendar) else { return }
        greet(greeting)
    }

    func windowDidClose() {
        guard isOpen else { return }
        isOpen = false
        assistantMemo?.windowClosed()
        environment.saveWindowSeen(environment.now())
        if screen == .assistant, case .greeting = assistant { back() }
    }

    /// El reloj solo corre mientras la ventana se ve.
    func setInSight(_ inSight: Bool) {
        if isInSight != inSight { isInSight = inSight }
        clock?.invalidate()
        clock = nil
        guard inSight else { return }
        rebuild()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    /// Cada segundo. Solo recalcula cuando cambia el minuto del reloj o el que le queda a la tarea en marcha.
    func tick() {
        let date = environment.now()
        let newMinute = !calendar.isDate(date, equalTo: now, toGranularity: .minute)
        // La cuenta va en minutos desde que se empezó, no en los del reloj. Acabada, ya no cambia.
        func count(_ date: Date) -> Int? { work.session.map { ($0.secondsLeft(now: date) + 59) / 60 } }
        guard newMinute || count(date) != count(now) else { return }
        if newMinute && isOpen { environment.saveWindowSeen(date) }
        rebuild()
    }

    // MARK: Cuaderno

    private var work: WorkBook { isSample ? sampleBook : realBook }
    /// Lo que dura entera la sesión en marcha, para la barra de Hoy vertical.
    var sessionSeconds: Int? { work.session?.seconds }
    /// El de lo que se está viendo, aunque el cambio del ejemplo aún no haya llegado aquí.
    private var bookInUse: WorkBook {
        let sample = app.snapshot?.isSample == true
        return sample == isSample ? work : sample ? SampleData.work : realBook
    }

    private func edit(_ change: (inout WorkBook) -> Void) {
        write(sample: isSample, change)
        rebuild()
    }

    /// Un correo de verdad se apunta en el cuaderno de verdad, aunque se esté viendo el ejemplo.
    private func edit(of mailID: String, _ change: (inout WorkBook) -> Void) { write(sample: mailID.hasPrefix(SampleData.idPrefix), change) }
    private func book(of mailID: String) -> WorkBook { mailID.hasPrefix(SampleData.idPrefix) ? sampleBook : realBook }

    private func write(sample: Bool, _ change: (inout WorkBook) -> Void) {
        let before = sample ? sampleBook : realBook
        if sample { change(&sampleBook) } else { change(&realBook) }
        guard before != (sample ? sampleBook : realBook) else { return }
        if !sample { try? environment.workStore?.save(realBook) }
        app.widgetsChanged()
    }

    /// Antes de cada acción: el ejemplo puede haberse puesto o quitado desde Ajustes sin que haya llegado el aviso.
    private func sync() {
        if (app.snapshot?.isSample == true) != isSample { rebuild() }
    }

    private func forgetAccount() {
        account += 1
        isAccountInUse = false
        dropAccountThings(saved: false)
        realBook = WorkBook()
        try? environment.workStore?.forgetWork()
        try? environment.workStore?.save(realBook)
        app.settings.forgetAllSettled()
        app.widgetsChanged()
        rebuild()
    }

    /// Lo que está a medias deja de valer al cambiar de cuenta o entrar y salir del ejemplo.
    private func dropAccountThings(saved: Bool = true) {
        generation += 1
        let wasHolding = if case .holding(let mailID) = sending { !mailID.hasPrefix(SampleData.idPrefix) } else { false }
        outbox.undo()
        // También lo que esperaba permiso: era de esta cuenta.
        isDropping = true
        clearKeepingDoubt()
        isDropping = false
        assistantMemo?.forget()
        proposal = nil
        lastAnswered = nil
        answeredPlan = nil
        answering = nil
        courseInFront = nil
        todayQuestion = ""
        weekQuestion = ""
        closePlan()
        warned = [:]
        if !isToastLasting { hideToast() }
        // Quien pulsó «Enviar» puede creer que ha salido.
        if wasHolding { sayLasting(saved ? "No se ha enviado. Está guardado." : "No se ha enviado tu respuesta.") }
        returnScreen = .today
        if screen == .assistant { screen = .today }
    }

    /// Solo lo viejo: lo hecho, aplazado, resuelto y contestado hace más de 30 días, y las reservas que ya han pasado.
    /// `known`: las tareas que siguen en Classroom, que si no volverían a salir. Nil: no se ha leído, y lo hecho no se toca.
    static func cleaned(_ book: WorkBook, now: Date, known: Set<String>? = []) -> WorkBook {
        var book = book
        let limit = now.addingTimeInterval(-forgetAfter)
        if let known { book.done = book.done.filter { $0.value >= limit || known.contains($0.key) } }
        book.attempts = book.attempts.filter { $0.value.at >= limit }
        book.snoozed = book.snoozed.filter { $0.value >= limit }
        book.handled = book.handled.filter { $0.value >= limit }
        book.answered = book.answered.filter { $0.value >= limit }
        book.reserved = book.reserved.filter { $0.end > now }
        book.unsent = book.unsent?.filter { $0.value.since >= limit }
        if book.unsent?.isEmpty == true { book.unsent = nil }
        return book
    }

    // MARK: Recalcular

    private func observe() {
        withObservationTracking {
            _ = (app.snapshot, app.plan, app.settings, app.connection, app.connectionIsUnknown)
            _ = (app.connectionError, app.isRefreshing, app.eventWeather, app.hasClientFile)
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.observe()
                self?.rebuild()
            }
        }
    }

    private func input() -> BoardInput {
        let date = environment.now(), calendar = calendar
        let snapshot = app.snapshot ?? Snapshot(generatedAt: date)
        let plan = app.plan ?? DayPlanner().plan(snapshot, settings: app.settings, now: date, calendar: calendar)
        return BoardInput(snapshot: snapshot, plan: plan, settings: app.settings, work: work, proposal: proposal, sending: sending,
                          weatherNotes: isSample ? SampleData.weatherNotes : app.eventWeather.compactMapValues(\.note), now: date, calendar: calendar)
    }

    private var needsStart: Bool {
        if isSample { return false }
        switch app.connection {
        // La primera lectura de una cuenta se cuenta en el arranque, y de ahí se entra en Hoy.
        case .connected: return app.snapshot == nil && (screen == .start || app.isRefreshing && !isAccountInUse)
        case .needsReconnect: return false
        case .connecting: return app.snapshot == nil
        case .notConnected: return !(app.connectionIsUnknown && app.snapshot != nil)
        }
    }

    /// Lo que la foto nueva deja resuelto: la duda de un envío y la tarea en marcha que ya se ha entregado.
    private func settle(_ date: Date) {
        // El ejemplo no cambia: ni llegan respuestas ni se entrega nada.
        guard let snapshot = app.snapshot, !isSample else { return }
        for (mailID, attempt) in realBook.attempts where sending != .sending(mailID: mailID) {
            // Gmail enseña una respuesta tuya desde entonces. Un minuto de margen: los relojes no van iguales.
            guard snapshot.mails.contains(where: { $0.threadID == attempt.threadID && $0.isLastFromMe && $0.date >= attempt.at.addingTimeInterval(-60) }) else { continue }
            write(sample: false) { book in
                book.attempts[mailID] = nil
                book.answered[mailID] = date
                book.drafts[mailID] = nil
            }
            warned[mailID] = nil
            assistantMemo?.delivered(mailID)
            if sending == .unsure(mailID: mailID) { clearKeepingDoubt() }
        }
        guard let session = work.session else { return }
        let isOver: Bool
        if session.taskID.hasPrefix("course:") {
            let course = app.settings.courses.first { "course:\($0.id.uuidString)".caseInsensitiveCompare(session.taskID) == .orderedSame }
            isOver = course.map { $0.doneLessons >= $0.totalLessons } ?? true
        } else {
            // Sin Classroom leído, que no esté no significa que se haya entregado.
            guard snapshot.statuses[.classroom]?.state == .ok else { return }
            let task = snapshot.assignments.first { $0.id == session.taskID }
            // Lo vencido hace más de una semana tampoco sale ya en Hoy.
            let late = task?.due.map { calendar.dateComponents([.day], from: calendar.startOfDay(for: $0), to: calendar.startOfDay(for: date)).day ?? 0 } ?? 0
            isOver = task?.state != .pending || late > 7
        }
        if isOver { write(sample: false) { $0.session = nil } }
    }

    /// El plan nuevo, si la propuesta ya no valía. Vacío: ya no hay ninguna.
    @discardableResult private func replanIfNeeded() -> WeekPlan? {
        guard let current = proposal, !environment.boards.stillFits(current, input()) else { return nil }
        let new = environment.boards.plan(input())
        proposal = new.blocks.isEmpty ? nil : new
        return new
    }

    private static func times(_ plan: WeekPlan) -> [String] {
        plan.blocks.map { "\($0.taskID) \($0.start.timeIntervalSince1970) \($0.end.timeIntervalSince1970)" }.sorted()
    }

    /// Lo ya resuelto en la ventana no vuelve por la muesca. Lo hecho sin entregar, solo cuando apremia.
    private func withoutSettled(_ snapshot: Snapshot) -> Snapshot {
        var snapshot = snapshot
        let book = realBook, date = environment.now()
        func isAside(_ kind: String, _ id: String) -> Bool {
            ["\(kind):\(id)", id].contains { book.handled[$0] != nil || book.snoozed[$0].map { $0 > date } == true }
        }
        snapshot.mails.removeAll { isAside("mail", $0.id) || book.answered[$0.id] != nil || book.attempts[$0.id] != nil }
        // Una invitación apartada sigue siendo un evento: solo deja de pedir respuesta.
        for i in snapshot.events.indices where snapshot.events[i].response == .needsAction && isAside("event", snapshot.events[i].id) { snapshot.events[i].response = .none }
        snapshot.assignments.removeAll { a in
            guard book.done[a.id] != nil || isAside("assignment", a.id) else { return false }
            return isAside("assignment", a.id) || (a.due.map { $0.timeIntervalSince(date) > BoardMaker.turnInWarning } ?? true)
        }
        return snapshot
    }

    func rebuild() {
        let sample = app.snapshot?.isSample == true
        if sample != isSample {
            isSample = sample
            sampleBook = sample ? SampleData.work : WorkBook()
            dropAccountThings()
            if !sample { recallUnsent() }
        }
        let date = environment.now()
        if now != date { now = date }
        let day = calendar.startOfDay(for: date)
        if cleanedDay != day {
            cleanedDay = day
            write(sample: false) { $0 = Self.cleaned($0, now: date, known: nil) }
        }
        // Lo hecho espera a que se lea Classroom.
        if cleanedDoneDay != day, !sample, let snapshot = app.snapshot, snapshot.statuses[.classroom]?.state == .ok {
            cleanedDoneDay = day
            let known = Set(snapshot.assignments.map(\.id))
            write(sample: false) { $0.done = Self.cleaned($0, now: date, known: known).done }
        }
        settle(date)
        let shown = proposal
        if let new = replanIfNeeded() {
            if new.blocks.isEmpty { sayNoPlan(new) } else if Self.times(new) != shown.map(Self.times) { isProposalUnseen = true }
        }
        if !sample, app.snapshot != nil, app.connection == .connected || app.connection == .needsReconnect { isAccountInUse = true }
        if needsStart {
            if screen != .start { screen = .start }
        } else if screen == .start {
            screen = .today
        }
        let input = input(), maker = environment.boards
        let pill = StatusPill.current(app: app, now: date, calendar: calendar)
        let newToday = maker.today(input), newWeek = maker.week(input), newCourses = maker.courses(input), newSuggestions = maker.suggestions(input)
        // Solo se escribe lo que cambia: cada escritura redibuja la pantalla.
        if status != pill { status = pill }
        if today != newToday { today = newToday }
        if week != newWeek { week = newWeek }
        if courses != newCourses { courses = newCourses }
        if suggestions != newSuggestions { suggestions = newSuggestions }
        let newProposal = maker.courseProposal(input)
        if courseProposal != newProposal { courseProposal = newProposal }
        rebuildPlan(input)
    }
}

// MARK: La cápsula

extension StatusPill {
    /// Una sola cápsula: primero lo que impide leer, luego lo que falta por leer.
    @MainActor static func current(app: AppModel, now: Date, calendar: Calendar) -> StatusPill? {
        if app.snapshot?.isSample == true {
            if app.connection == .connecting { return StatusPill(text: "Ejemplo. Esperando el permiso en el navegador.", actionTitle: "Cancelar", action: .cancelConnect) }
            if let error = app.connectionError { return StatusPill(text: "Ejemplo. \(error)", actionTitle: "Quitar ejemplo", action: .leaveSample) }
            return StatusPill(text: "Ejemplo", actionTitle: "Quitar", action: .leaveSample)
        }
        if app.connection == .connecting { return StatusPill(text: "Esperando el permiso en el navegador.", actionTitle: "Cancelar", action: .cancelConnect) }
        if app.connectionError == AppModel.keychainProblem { return StatusPill(text: AppModel.keychainProblem, actionTitle: "Reintentar", action: .retry) }
        if app.connection == .needsReconnect { return StatusPill(text: "El permiso de Google ya no vale.", actionTitle: "Volver a conectar", action: .reconnect) }
        if let error = app.connectionError {
            if error.contains("myaccount.google.com/permissions") { return StatusPill(text: error, actionTitle: "Abrir permisos", action: .openPermissions) }
            if app.connection == .notConnected { return StatusPill(text: error, actionTitle: "Conectar Google", action: .connect) }
            return StatusPill(text: error)
        }
        if app.connectionIsUnknown {
            return app.snapshot == nil ? StatusPill(text: "Comprobando la cuenta.") : sources(app, now: now, calendar: calendar)
        }
        if app.connection == .notConnected {
            return app.hasClientFile ? StatusPill(text: "Sin conectar", actionTitle: "Conectar Google", action: .connect)
                : StatusPill(text: "Sin conectar", actionTitle: "Cómo conectar", action: .openGuide)
        }
        if app.snapshot == nil {
            return app.isRefreshing ? StatusPill(text: "Leyendo. La primera vez tarda un poco.")
                : StatusPill(text: "Aún no he leído nada.", actionTitle: "Actualizar", action: .retry)
        }
        return sources(app, now: now, calendar: calendar)
    }

    @MainActor private static func sources(_ app: AppModel, now: Date, calendar: Calendar) -> StatusPill? {
        guard let statuses = app.snapshot?.statuses else { return nil }
        let read: [Source] = [.calendar, .classroom, .gmail, .coursera]
        func list(_ sources: [Source], _ last: String) -> String {
            let names = sources.map(\.displayName)
            return names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " \(last) " + names[names.count - 1]
        }
        /// «de las 8:30», «del 23 dic a las 8:30».
        func from(_ date: Date) -> String {
            let text = TimeText(calendar: calendar).of(date, now: now)
            return text.hasPrefix("el ") ? "del " + text.dropFirst(3) : "de " + text
        }
        func since(_ sources: [Source]) -> String {
            guard let date = sources.compactMap({ statuses[$0]?.lastSuccess }).min() else { return "" }
            return " Lo último es \(from(date))."
        }

        let offline = read.filter { statuses[$0]?.state == .offline }
        let disabled = read.filter {
            if case .failed(let why) = statuses[$0]?.state { return why.hasPrefix(GoogleReader.apiDisabledPrefix) }
            return false
        }
        let locked = read.filter { statuses[$0]?.state == .needsReconnect }
        let denied = read.filter { statuses[$0]?.state == .missingPermission }
        let failed = read.filter { if case .failed = statuses[$0]?.state { !disabled.contains($0) } else { false } }
        /// Una sola acción, pero ninguna fuente caída puede pasar por vacía.
        func pill(_ text: String, _ named: [Source], _ title: String?, _ action: StatusPill.Action) -> StatusPill {
            let rest = read.filter { !named.contains($0) && (offline + disabled + locked + denied + failed).contains($0) }
            return StatusPill(text: rest.isEmpty ? text : "\(text) Tampoco he podido leer \(list(rest, "ni")).", actionTitle: title, action: action)
        }

        if !offline.isEmpty { return pill("Sin conexión: no he podido leer \(list(offline, "ni")).\(since(offline))", offline, "Reintentar", .retry) }
        if !disabled.isEmpty { return pill("\(GoogleReader.apiDisabledPrefix) \(list(disabled, "y")) en tu proyecto de Google.", disabled, "Cómo activarlo", .enableAPIs) }
        if !locked.isEmpty {
            return pill("\(list(locked, "y")) \(locked.count == 1 ? "pide" : "piden") volver a conectar.\(since(locked))", locked, "Volver a conectar", .reconnect)
        }
        if !denied.isEmpty, !failed.isEmpty {
            let both = read.filter { denied.contains($0) || failed.contains($0) }
            return pill("No he podido leer \(list(both, "ni")).", both, "Volver a conectar", .reconnect)
        }
        if !denied.isEmpty { return pill("Falta el permiso de \(list(denied, "y")). Marca su casilla al conectar.", denied, "Volver a conectar", .reconnect) }
        if failed.count > 1 { return pill("No he podido leer \(list(failed, "ni")).\(since(failed))", failed, "Reintentar", .retry) }
        if let source = failed.first, case .failed(let why) = statuses[source]?.state {
            if why == SourceStatus.noCalendars { return StatusPill(text: why) }
            return pill("No he podido leer \(source.displayName). \(why)\(since(failed))", failed, "Reintentar", .retry)
        }

        let partial = read.compactMap { if case .partial(let why) = statuses[$0]?.state { why } else { nil } }
        // Al volver del reposo, lo de antes sigue a la vista hasta que se lee otra vez.
        if let oldest = read.compactMap({ statuses[$0]?.lastSuccess }).min(), now.timeIntervalSince(oldest) > Snapshot.staleAfter {
            let text = (["Lo que ves es \(from(oldest))."] + partial).joined(separator: " ")
            return app.isRefreshing ? StatusPill(text: "Leyendo. \(text)") : StatusPill(text: text, actionTitle: "Actualizar", action: .retry)
        }
        return partial.isEmpty ? nil : StatusPill(text: partial.joined(separator: " "), actionTitle: "Reintentar", action: .retry)
    }
}
